import 'dart:convert';

import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../model/bookings_model.dart';
import '../model/doctor_model.dart';
import '../model/user_model_supabase.dart';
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

/// Number of areas assigned to one doctor (see
/// [AdminSupabaseController.getBookingFlowAreaCounts]).
class AdminAreaCount {
  int active = 0;
  int inactive = 0;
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

  // ---------------------------------------------------------------------------
  // Phase 2: Ops queue
  // ---------------------------------------------------------------------------

  /// Bookings with a Razorpay order whose payment is still `created` /
  /// `pending`, for sessions from [days] days ago onwards.
  Future<List<BookingsModel>> getStuckPaymentBookings({int days = 30}) async {
    final fromDate = dbDate(DateTime.now().subtract(Duration(days: days)));
    final response = await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .select('*')
        .inFilter(DatabaseSchema.bookingsPaymentStatus, ['created', 'pending'])
        .not(DatabaseSchema.bookingsOrderId, 'is', null)
        .gte(DatabaseSchema.bookingsDate, fromDate)
        .order(DatabaseSchema.bookingsDate, ascending: false)
        .limit(300);
    final List<BookingsModel> result = [];
    for (final booking in BookingsModel.fromJsonList(response)) {
      if ((booking.orderId ?? '').trim().isEmpty) continue;
      if (isRefunded(booking) || isCancelledStatus(booking)) continue;
      result.add(booking);
    }
    return result;
  }

  /// Paid, upcoming online sessions without a Meet link.
  Future<List<BookingsModel>> getBookingsMissingMeetLink() async {
    final response = await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .select('*')
        .eq(DatabaseSchema.bookingsPaymentStatus, 'paid')
        .gte(DatabaseSchema.bookingsDate, dbDate(DateTime.now()))
        .order(DatabaseSchema.bookingsDate, ascending: true)
        .limit(500);
    final List<BookingsModel> result = [];
    for (final booking in BookingsModel.fromJsonList(response)) {
      if (!booking.isOnlineSession) continue;
      if ((booking.meetingUrl ?? '').trim().isNotEmpty) continue;
      if (isRefunded(booking) || !isActiveBooking(booking)) continue;
      result.add(booking);
    }
    return result;
  }

  /// Completed, paid bookings whose Razorpay Route transfer is still held.
  Future<List<BookingsModel>> getHeldTransferBookings() async {
    final response = await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .select('*')
        .eq(DatabaseSchema.bookingsStatus, 'completed')
        .eq(DatabaseSchema.bookingsPaymentStatus, 'paid')
        .not(DatabaseSchema.bookingsRazorpayTransferId, 'is', null)
        .order(DatabaseSchema.bookingsDate, ascending: false)
        .limit(500);
    final List<BookingsModel> result = [];
    for (final booking in BookingsModel.fromJsonList(response)) {
      if ((booking.razorpayTransferId ?? '').trim().isEmpty) continue;
      if (normalizeStatus(booking.transferStatus) == 'released') continue;
      result.add(booking);
    }
    return result;
  }

  /// Rated bookings, newest session first.
  Future<List<BookingsModel>> getRatedBookings({int limit = 300}) async {
    final response = await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .select('*')
        .not(DatabaseSchema.bookingsRating, 'is', null)
        .order(DatabaseSchema.bookingsDate, ascending: false)
        .limit(limit);
    return BookingsModel.fromJsonList(response);
  }

  /// Groups bookings that share one value of [keyOf] (an order id or a
  /// transfer id); empty keys are skipped. Keeps first-seen order.
  static List<List<BookingsModel>> groupBookings(
    List<BookingsModel> bookings,
    String Function(BookingsModel booking) keyOf,
  ) {
    final Map<String, List<BookingsModel>> groups = {};
    final List<String> order = [];
    for (final booking in bookings) {
      final key = keyOf(booking).trim();
      if (key.isEmpty) continue;
      if (!groups.containsKey(key)) {
        groups[key] = [];
        order.add(key);
      }
      groups[key]!.add(booking);
    }
    final List<List<BookingsModel>> result = [];
    for (final key in order) {
      result.add(groups[key]!);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Phase 2: Doctors
  // ---------------------------------------------------------------------------

  /// Creates a doctor row (when [doctorTableId] is null) or updates one.
  /// Returns the doctor table id (`doctor.id`).
  Future<int> saveDoctor({
    int? doctorTableId,
    required Map<String, dynamic> values,
  }) async {
    if (doctorTableId != null && doctorTableId > 0) {
      await supabaseClient
          .from(DatabaseSchema.doctorTable)
          .update(values)
          .eq(DatabaseSchema.doctorId, doctorTableId);
      return doctorTableId;
    }
    final inserted = await supabaseClient
        .from(DatabaseSchema.doctorTable)
        .insert(values)
        .select(DatabaseSchema.doctorId)
        .single();
    return int.tryParse('${inserted[DatabaseSchema.doctorId]}') ?? 0;
  }

  /// Areas assigned to each doctor through `area.doctorId` (= `doctor.id`),
  /// the link the patient booking flow reads. Keyed by `doctor.id`; counts
  /// every area, active and inactive, like the doctor edit screen.
  Future<Map<int, AdminAreaCount>> getBookingFlowAreaCounts() async {
    final response = await supabaseClient
        .from(DatabaseSchema.areaTable)
        .select('${DatabaseSchema.areaDoctorId},${DatabaseSchema.areaIsActive}')
        .not(DatabaseSchema.areaDoctorId, 'is', null);
    final Map<int, AdminAreaCount> counts = {};
    for (final row in response) {
      final doctorId = int.tryParse('${row[DatabaseSchema.areaDoctorId]}') ?? 0;
      if (doctorId <= 0) continue;
      final count = counts.putIfAbsent(doctorId, () => AdminAreaCount());
      if (row[DatabaseSchema.areaIsActive] == false) {
        count.inactive++;
      } else {
        count.active++;
      }
    }
    return counts;
  }

  // ---------------------------------------------------------------------------
  // Phase 2: Users
  // ---------------------------------------------------------------------------

  /// Users whose name or mobile number contains [query] (newest first when
  /// [query] is empty).
  Future<List<UserModelSupabase>> searchUsers(
    String query, {
    int limit = 50,
  }) async {
    // Keep only characters that are safe inside a PostgREST `or` filter.
    final safe = query.replaceAll(RegExp(r'[^0-9A-Za-z+@. ]'), '').trim();
    var request = supabaseClient.from(DatabaseSchema.usersTable).select('*');
    if (safe.isNotEmpty) {
      request = request.or(
        '${DatabaseSchema.userName}.ilike.%$safe%,'
        '${DatabaseSchema.userMobileNumber}.ilike.%$safe%',
      );
    }
    final response = await request
        .order(DatabaseSchema.usersId, ascending: false)
        .limit(limit);
    final List<UserModelSupabase> users = [];
    for (final row in response) {
      try {
        users.add(UserModelSupabase.fromJson(row));
      } catch (_) {
        // Skip a malformed row instead of failing the whole search.
      }
    }
    return users;
  }

  Future<UserModelSupabase?> getUserByIdForAdmin(int userId) async {
    if (userId <= 0) return null;
    final response = await supabaseClient
        .from(DatabaseSchema.usersTable)
        .select('*')
        .eq(DatabaseSchema.usersId, userId)
        .limit(1);
    if (response.isEmpty) return null;
    try {
      return UserModelSupabase.fromJson(response.first);
    } catch (_) {
      return null;
    }
  }

  /// Number of bookings where [column] (`userId` or `doctorId`) is [userId].
  Future<int> countBookingsFor(String column, int userId) async {
    if (userId <= 0) return 0;
    final response = await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .select(DatabaseSchema.bookingsId)
        .eq(column, userId)
        .count(CountOption.exact);
    return response.count;
  }

  /// Sets `users.userType` and `users.doctorId` (`doctor.id`, 0 to unlink).
  Future<void> updateUserRole({
    required int userId,
    required String userType,
    required int doctorTableId,
  }) async {
    if (userId <= 0) return;
    await supabaseClient
        .from(DatabaseSchema.usersTable)
        .update({
          DatabaseSchema.usersUserType: userType,
          DatabaseSchema.usersDoctorId: doctorTableId > 0
              ? doctorTableId
              : null,
        })
        .eq(DatabaseSchema.usersId, userId);
  }

  // ---------------------------------------------------------------------------
  // Phase 2: Master catalog (city_state, area, session_type, time_slot)
  // ---------------------------------------------------------------------------

  /// All rows of a catalog table, active and inactive, as raw maps (some
  /// legacy rows have nulls the strict models would reject).
  Future<List<Map<String, dynamic>>> getCatalogRows(
    String table, {
    String? orderColumn,
    bool ascending = true,
  }) async {
    final query = supabaseClient.from(table).select('*');
    final response = await query.order(
      orderColumn ?? 'id',
      ascending: ascending,
    );
    return List<Map<String, dynamic>>.from(response);
  }

  Future<void> insertCatalogRow(String table, Map<String, dynamic> values) {
    return supabaseClient.from(table).insert(values);
  }

  Future<void> updateCatalogRow(
    String table,
    int id,
    Map<String, dynamic> values,
  ) {
    return supabaseClient.from(table).update(values).eq('id', id);
  }

  Future<void> deleteCatalogRow(String table, int id) {
    return supabaseClient.from(table).delete().eq('id', id);
  }

  // ---------------------------------------------------------------------------
  // Phase 3: Unclosed sessions, insights, statements
  // ---------------------------------------------------------------------------

  /// Paid sessions from the last [days] days whose day has passed but are
  /// still `pending` / `confirmed` / `booked`. Payouts can only be released
  /// for `completed` bookings, so these block the doctor's money.
  Future<List<BookingsModel>> getUnclosedPastBookings({int days = 60}) async {
    final today = dbDate(DateTime.now());
    final fromDate = dbDate(DateTime.now().subtract(Duration(days: days)));
    final response = await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .select('*')
        .eq(DatabaseSchema.bookingsPaymentStatus, 'paid')
        .gte(DatabaseSchema.bookingsDate, fromDate)
        .lt(DatabaseSchema.bookingsDate, today)
        .order(DatabaseSchema.bookingsDate, ascending: true)
        .limit(1000);
    final List<BookingsModel> result = [];
    for (final booking in BookingsModel.fromJsonList(response)) {
      if (isUnclosedPastBooking(booking)) result.add(booking);
    }
    return result;
  }

  /// Open status (pending / confirmed / booked), paid, not refunded, and the
  /// session day is before today.
  static bool isUnclosedPastBooking(BookingsModel booking) {
    final status = normalizeStatus(booking.bookingStatus);
    final open =
        status == 'pending' || status == 'confirmed' || status == 'booked';
    if (!open || !isPaid(booking) || isRefunded(booking)) return false;
    final day = bookingDay(booking);
    if (day.isEmpty) return false;
    return day.compareTo(dbDate(DateTime.now())) < 0;
  }

  /// Sets `bookings.bookingStatus` without sending notifications. Used to
  /// close past sessions in bulk, where a push per session would be noise.
  Future<void> setBookingStatusQuietly(int bookingId, String status) async {
    if (bookingId <= 0 || status.trim().isEmpty) return;
    await supabaseClient
        .from(DatabaseSchema.bookingsTable)
        .update({DatabaseSchema.bookingsStatus: status})
        .eq(DatabaseSchema.bookingsId, bookingId);
  }

  static String _snapshotField(String? json, List<String> keys) {
    final raw = (json ?? '').trim();
    if (raw.isEmpty) return '';
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final key in keys) {
          final value = (decoded[key] ?? '').toString().trim();
          if (value.isNotEmpty && value != 'null') return value;
        }
      }
    } catch (_) {
      // Malformed legacy snapshot: report as unknown.
    }
    return '';
  }

  /// City name from the booking's city snapshot, '' when unknown.
  static String cityNameOf(BookingsModel booking) {
    return _snapshotField(booking.cityStateJson, ['cityStateName', 'name']);
  }

  /// Area name from the booking's area snapshot, '' when unknown.
  static String areaNameOf(BookingsModel booking) {
    return _snapshotField(booking.areaJson, ['areaName', 'name']);
  }

  /// Plain-text payout statement for one doctor over [from]..[to], ready to
  /// share on WhatsApp / email. Lists every paid, non-refunded session.
  String buildDoctorStatementText({
    required AdminCommissionSummary summary,
    required List<BookingsModel> bookings,
    required DateTime from,
    required DateTime to,
  }) {
    final dateLabel = DateFormat('dd MMM yyyy');
    final buffer = StringBuffer();
    buffer.writeln('PhysioConnect — Payout Statement');
    buffer.writeln('Doctor: ${summary.doctorName}');
    buffer.writeln(
      'Period: ${dateLabel.format(from)} to ${dateLabel.format(to)}',
    );
    buffer.writeln(
      'Split: Doctor ${summary.doctorPercentageSplit}% / Platform '
      '${100 - summary.doctorPercentageSplit}%',
    );
    buffer.writeln('');
    buffer.writeln(
      'Paid sessions: ${summary.paidCount} '
      '(completed ${summary.paidCompletedCount}, '
      'upcoming ${summary.paidActiveCount})',
    );
    buffer.writeln('Gross: ₹${_money(summary.grossRevenue)}');
    buffer.writeln('Your share: ₹${_money(summary.doctorShare)}');
    buffer.writeln('  Released: ₹${_money(summary.releasedAmount)}');
    buffer.writeln('  On hold: ₹${_money(summary.onHoldAmount)}');
    if (summary.notRoutedAmount > 0) {
      buffer.writeln('  Settled manually: ₹${_money(summary.notRoutedAmount)}');
    }
    if (summary.refundedCount > 0) {
      buffer.writeln(
        'Refunded: ${summary.refundedCount} '
        '(₹${_money(summary.refundedAmount)})',
      );
    }

    final List<BookingsModel> paid = [];
    for (final booking in bookings) {
      if (booking.doctorId != summary.doctorUserId) continue;
      if (!isPaid(booking) || isRefunded(booking)) continue;
      paid.add(booking);
    }
    paid.sort((a, b) => bookingDay(a).compareTo(bookingDay(b)));
    if (paid.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('Sessions:');
      for (final booking in paid) {
        final share = doctorShareFor(booking, doctor: summary.doctor);
        final transfer = normalizeStatus(booking.transferStatus) == 'released'
            ? 'released'
            : (booking.razorpayTransferId ?? '').trim().isNotEmpty
            ? 'on hold'
            : 'manual';
        final sessionName = (booking.safeSessionType().name).trim();
        buffer.writeln(
          '• ${bookingDay(booking)} ${booking.safeTimeslot().time.trim()} · '
          '${sessionName.isEmpty ? 'Session' : sessionName} · '
          '${booking.bookingStatus} · ₹${_money(share)} ($transfer)',
        );
      }
    }
    return buffer.toString();
  }
}
