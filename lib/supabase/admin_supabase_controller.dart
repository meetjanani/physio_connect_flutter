import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../model/bookings_model.dart';
import '../model/doctor_model.dart';
import '../utils/constants.dart';
import '../utils/database_schema.dart';

/// Commission totals for one doctor, or for the whole platform when
/// [doctorUserId] is 0.
///
/// Money totals only count bookings whose payment is `paid`. Orders that were
/// created but never paid already carry `platformFeeAmount` /
/// `doctorAmount` (written by `create-razorpay-order`), so they must never be
/// summed.
class AdminCommissionSummary {
  AdminCommissionSummary({required this.doctorUserId, this.doctor});

  /// `doctor.userId` (= `bookings.doctorId`). 0 for platform totals.
  final int doctorUserId;
  final DoctorModel? doctor;

  /// Name used when the doctor row is missing (bookings keep a JSON snapshot).
  String fallbackDoctorName = '';

  int totalBookings = 0;
  int paidCount = 0;
  int paidCompletedCount = 0;
  int paidActiveCount = 0;
  int paidCancelledCount = 0;
  int refundedCount = 0;
  int unpaidCount = 0;

  double grossRevenue = 0;
  double doctorShare = 0;
  double platformCommission = 0;
  double refundedAmount = 0;

  /// Doctor share already released from the Razorpay Route hold.
  double releasedAmount = 0;

  /// Doctor share held on Razorpay Route, waiting for release.
  double onHoldAmount = 0;

  /// Doctor share of paid bookings without a Route transfer (doctor not
  /// onboarded on Razorpay Route): has to be settled manually.
  double notRoutedAmount = 0;

  String get doctorName {
    final name = (doctor?.name ?? '').trim();
    if (name.isNotEmpty) return name;
    if (fallbackDoctorName.trim().isNotEmpty) return fallbackDoctorName.trim();
    return doctorUserId > 0 ? 'Doctor #$doctorUserId' : 'All doctors';
  }

  /// Doctor share in percent (e.g. 85).
  int get doctorPercentageSplit {
    final split = doctor?.percentageSplit;
    if (split != null && split >= 0 && split <= 100) return split;
    return DEFAULT_DOCTOR_PERCENTAGE_SPLIT;
  }

  /// False when the doctor row is missing or `doctor.isActive` is false.
  bool get isDoctorActive => doctor != null && doctor!.isActive != false;

  bool get isRazorpayRouteActive =>
      (doctor?.razorpayAccountStatus ?? '').trim().toLowerCase() == 'active';
}

/// Admin-only Supabase queries and client-side aggregations.
///
/// Plain table queries only (no RPC functions, no schema changes). Shared
/// booking/payment actions stay in `SupabaseController`.
class AdminSupabaseController {
  static AdminSupabaseController get to => Get.find();

  SupabaseClient get supabaseClient => Supabase.instance.client;

  /// Rows fetched per request. Supabase caps a single response, so large
  /// date ranges are read page by page.
  static const int _pageSize = 1000;
  static const int _maxPages = 20;

  static final DateFormat _dbDate = DateFormat('yyyy-MM-dd');

  /// `yyyy-MM-dd` in local time (avoids the UTC day shift of
  /// `toIso8601String()` around midnight IST).
  static String dbDate(DateTime date) => _dbDate.format(date);

  // ---------------------------------------------------------------------------
  // Queries
  // ---------------------------------------------------------------------------

  /// All doctors, active and inactive, with payout/admin columns.
  Future<List<DoctorModel>> getAllDoctorsForAdmin() async {
    final response = await supabaseClient
        .from(DatabaseSchema.doctorTable)
        .select('*')
        .order(DatabaseSchema.doctorName, ascending: true);
    return DoctorModel.fromJsonList(response);
  }

  /// Bookings across all doctors with `bookingDate` in [from]..[to]
  /// (inclusive). [doctorUserId] (= `doctor.userId`) narrows to one doctor.
  Future<List<BookingsModel>> getBookingsForAdmin({
    required DateTime from,
    required DateTime to,
    int? doctorUserId,
  }) async {
    final fromDate = dbDate(from);
    final toDate = dbDate(to);
    final List<BookingsModel> result = [];
    for (int page = 0; page < _maxPages; page++) {
      final start = page * _pageSize;
      var query = supabaseClient
          .from(DatabaseSchema.bookingsTable)
          .select('*')
          .gte(DatabaseSchema.bookingsDate, fromDate)
          .lte(DatabaseSchema.bookingsDate, toDate);
      if (doctorUserId != null && doctorUserId > 0) {
        query = query.eq(DatabaseSchema.bookingsDoctorId, doctorUserId);
      }
      final response = await query
          .order(DatabaseSchema.bookingsId, ascending: false)
          .range(start, start + _pageSize - 1);
      final rows = BookingsModel.fromJsonList(response);
      result.addAll(rows);
      if (rows.length < _pageSize) break;
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Booking classification helpers (shared with BookingHistoryController)
  // ---------------------------------------------------------------------------

  static String normalizeStatus(String? value) {
    return (value ?? '').toLowerCase().replaceAll(RegExp(r'[-_\s]'), '');
  }

  static bool isPaid(BookingsModel booking) =>
      normalizeStatus(booking.paymentStatus) == 'paid';

  static bool isRefunded(BookingsModel booking) {
    return normalizeStatus(booking.paymentStatus) == 'refunded' ||
        normalizeStatus(booking.bookingStatus) == 'refunded' ||
        (booking.razorpayRefundId ?? '').trim().isNotEmpty;
  }

  static bool isCancelledStatus(BookingsModel booking) {
    final status = normalizeStatus(booking.bookingStatus);
    return status == 'cancelled' ||
        status == 'canceled' ||
        status == 'noshow' ||
        status == 'refunded';
  }

  static bool isCompletedStatus(BookingsModel booking) =>
      normalizeStatus(booking.bookingStatus) == 'completed';

  /// Pending / confirmed / booked and the session day is today or later.
  static bool isActiveBooking(BookingsModel booking) {
    final status = normalizeStatus(booking.bookingStatus);
    final open =
        status == 'pending' || status == 'confirmed' || status == 'booked';
    if (!open) return false;
    final day = bookingDay(booking);
    if (day.isEmpty) return true;
    return day.compareTo(dbDate(DateTime.now())) >= 0;
  }

  /// Completed, cancelled, no-show, refunded, or the day has passed.
  static bool isPastBooking(BookingsModel booking) {
    if (isCompletedStatus(booking) || isCancelledStatus(booking)) return true;
    final day = bookingDay(booking);
    if (day.isEmpty) return false;
    return day.compareTo(dbDate(DateTime.now())) < 0;
  }

  /// `yyyy-MM-dd` part of `bookingDate`, or '' when it cannot be read.
  static String bookingDay(BookingsModel booking) {
    final raw = booking.bookingDate.trim();
    if (raw.length >= 10) {
      final parsed = DateTime.tryParse(raw.substring(0, 10));
      if (parsed != null) return dbDate(parsed);
    }
    final parsed = DateTime.tryParse(raw);
    return parsed == null ? '' : dbDate(parsed);
  }

  /// Doctor share in percent for this booking: the doctor row first, then
  /// the doctor snapshot saved on the booking, then the default (85).
  static int doctorSplitFor(BookingsModel booking, DoctorModel? doctor) {
    int? split = doctor?.percentageSplit;
    if (split == null || split <= 0 || split > 100) {
      split = booking.safeDoctor().percentageSplit;
    }
    if (split == null || split <= 0 || split > 100) {
      split = DEFAULT_DOCTOR_PERCENTAGE_SPLIT;
    }
    return split;
  }

  /// Platform fee in rupees. Uses the stored `platformFeeAmount`, or
  /// computes it from `price` and the split for older rows.
  static double platformFeeFor(BookingsModel booking, {DoctorModel? doctor}) {
    final stored = booking.platformFeeAmount;
    if (stored != null) return stored;
    final split = doctorSplitFor(booking, doctor);
    return booking.price * (100 - split) / 100;
  }

  /// Doctor share in rupees (stored `doctorAmount`, else price - fee).
  static double doctorShareFor(BookingsModel booking, {DoctorModel? doctor}) {
    final stored = booking.doctorAmount;
    if (stored != null) return stored;
    return booking.price - platformFeeFor(booking, doctor: doctor);
  }

  // ---------------------------------------------------------------------------
  // Aggregations
  // ---------------------------------------------------------------------------

  /// Doctors keyed by `doctor.userId` (the value stored in
  /// `bookings.doctorId`). Doctors without a linked user are skipped.
  static Map<int, DoctorModel> doctorsByUserId(List<DoctorModel> doctors) {
    final Map<int, DoctorModel> map = {};
    for (final doctor in doctors) {
      final userId = doctor.userId ?? 0;
      if (userId > 0) map[userId] = doctor;
    }
    return map;
  }

  static void _addBooking(
    AdminCommissionSummary summary,
    BookingsModel booking,
    DoctorModel? doctor,
  ) {
    summary.totalBookings++;
    if (isRefunded(booking)) {
      summary.refundedCount++;
      summary.refundedAmount += booking.price;
      return;
    }
    if (!isPaid(booking)) {
      summary.unpaidCount++;
      return;
    }

    summary.paidCount++;
    if (isCompletedStatus(booking)) {
      summary.paidCompletedCount++;
    } else if (isCancelledStatus(booking)) {
      summary.paidCancelledCount++;
    } else {
      summary.paidActiveCount++;
    }

    final fee = platformFeeFor(booking, doctor: doctor);
    final share = doctorShareFor(booking, doctor: doctor);
    summary.grossRevenue += booking.price;
    summary.platformCommission += fee;
    summary.doctorShare += share;

    final transferStatus = normalizeStatus(booking.transferStatus);
    final hasTransfer = (booking.razorpayTransferId ?? '').trim().isNotEmpty;
    if (transferStatus == 'released') {
      summary.releasedAmount += share;
    } else if (hasTransfer) {
      summary.onHoldAmount += share;
    } else {
      summary.notRoutedAmount += share;
    }
  }

  /// Platform-wide totals for [bookings].
  AdminCommissionSummary buildPlatformSummary(
    List<BookingsModel> bookings,
    List<DoctorModel> doctors,
  ) {
    final byUserId = doctorsByUserId(doctors);
    final summary = AdminCommissionSummary(doctorUserId: 0);
    for (final booking in bookings) {
      _addBooking(summary, booking, byUserId[booking.doctorId]);
    }
    return summary;
  }

  /// One summary per doctor (every doctor is listed, even with no bookings),
  /// plus one per unknown `bookings.doctorId`. Sorted by platform commission,
  /// then by name.
  List<AdminCommissionSummary> buildDoctorWiseSummaries(
    List<BookingsModel> bookings,
    List<DoctorModel> doctors,
  ) {
    final Map<int, AdminCommissionSummary> byUserId = {};
    final List<AdminCommissionSummary> unlinkedDoctors = [];
    for (final doctor in doctors) {
      final userId = doctor.userId ?? 0;
      if (userId > 0) {
        byUserId[userId] = AdminCommissionSummary(
          doctorUserId: userId,
          doctor: doctor,
        );
      } else {
        // Not linked to a user yet: no bookings can point at it.
        unlinkedDoctors.add(
          AdminCommissionSummary(doctorUserId: 0, doctor: doctor),
        );
      }
    }

    for (final booking in bookings) {
      AdminCommissionSummary? summary = byUserId[booking.doctorId];
      if (summary == null) {
        summary = AdminCommissionSummary(doctorUserId: booking.doctorId);
        summary.fallbackDoctorName = booking.safeDoctor().name ?? '';
        byUserId[booking.doctorId] = summary;
      }
      _addBooking(summary, booking, summary.doctor);
    }

    final list = byUserId.values.toList();
    list.sort((a, b) {
      final byCommission = b.platformCommission.compareTo(a.platformCommission);
      if (byCommission != 0) return byCommission;
      final byCount = b.totalBookings.compareTo(a.totalBookings);
      if (byCount != 0) return byCount;
      return a.doctorName.toLowerCase().compareTo(b.doctorName.toLowerCase());
    });
    list.addAll(unlinkedDoctors);
    return list;
  }

  // ---------------------------------------------------------------------------
  // CSV export
  // ---------------------------------------------------------------------------

  static String _csvCell(Object? value) {
    final text = (value ?? '').toString();
    if (text.contains(',') ||
        text.contains('"') ||
        text.contains('\n') ||
        text.contains('\r')) {
      return '"${text.replaceAll('"', '""')}"';
    }
    return text;
  }

  static String _money(double value) => value.toStringAsFixed(2);

  /// One row per booking in the range, with commission columns filled only
  /// for paid bookings.
  String buildBookingsCsv(
    List<BookingsModel> bookings,
    List<DoctorModel> doctors,
  ) {
    final byUserId = doctorsByUserId(doctors);
    final buffer = StringBuffer();
    buffer.writeln(
      [
        'Booking ID',
        'Booking Date',
        'Time',
        'Doctor',
        'Doctor User ID',
        'Patient',
        'Patient Mobile',
        'Session Type',
        'Booking Status',
        'Payment Status',
        'Price',
        'Platform Commission',
        'Doctor Share',
        'Transfer Status',
        'Order ID',
        'Payment ID',
        'Payment Verified At',
      ].join(','),
    );
    for (final booking in bookings) {
      final doctor = byUserId[booking.doctorId];
      final paid = isPaid(booking) && !isRefunded(booking);
      final doctorName = (doctor?.name ?? '').trim().isNotEmpty
          ? doctor!.name
          : booking.safeDoctor().name;
      final patient = booking.safePatient();
      final row = [
        booking.id,
        bookingDay(booking),
        booking.safeTimeslot().time,
        doctorName,
        booking.doctorId,
        patient.name,
        patient.mobileNumber,
        booking.safeSessionType().name,
        booking.bookingStatus,
        booking.paymentStatus,
        booking.price,
        paid ? _money(platformFeeFor(booking, doctor: doctor)) : '',
        paid ? _money(doctorShareFor(booking, doctor: doctor)) : '',
        booking.transferStatus,
        booking.orderId,
        booking.paymentId,
        booking.paymentVerifiedAt,
      ];
      buffer.writeln(row.map(_csvCell).join(','));
    }
    return buffer.toString();
  }

  /// One row per doctor with the commission totals.
  String buildDoctorSummaryCsv(List<AdminCommissionSummary> summaries) {
    final buffer = StringBuffer();
    buffer.writeln(
      [
        'Doctor',
        'Doctor User ID',
        'Active',
        'Razorpay Route',
        'Doctor Split %',
        'Bookings',
        'Paid Sessions',
        'Completed',
        'Active / Upcoming',
        'Cancelled (paid)',
        'Refunded',
        'Gross Paid Revenue',
        'Doctor Share',
        'Platform Commission',
        'Released',
        'On Hold',
        'Not Routed',
        'Refunded Amount',
      ].join(','),
    );
    for (final s in summaries) {
      final row = [
        s.doctorName,
        s.doctorUserId,
        s.isDoctorActive ? 'Yes' : 'No',
        s.isRazorpayRouteActive ? 'Active' : 'Not onboarded',
        s.doctorPercentageSplit,
        s.totalBookings,
        s.paidCount,
        s.paidCompletedCount,
        s.paidActiveCount,
        s.paidCancelledCount,
        s.refundedCount,
        _money(s.grossRevenue),
        _money(s.doctorShare),
        _money(s.platformCommission),
        _money(s.releasedAmount),
        _money(s.onHoldAmount),
        _money(s.notRoutedAmount),
        _money(s.refundedAmount),
      ];
      buffer.writeln(row.map(_csvCell).join(','));
    }
    return buffer.toString();
  }
}
