import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/model/bookings_model.dart';
import 'package:physio_connect/model/doctor_model.dart';
import 'package:physio_connect/model/user_model_supabase.dart';
import 'package:physio_connect/supabase/admin_supabase_controller.dart';
import 'package:physio_connect/ui/admin/admin_doctors_screen.dart';
import 'package:physio_connect/utils/constants.dart';

BookingsModel _booking({
  required int id,
  required int doctorUserId,
  required int price,
  String paymentStatus = 'paid',
  String bookingStatus = 'confirmed',
  String? bookingDate,
  double? platformFee,
  double? doctorAmount,
  String? transferId,
  String? transferStatus,
  String doctorJson = '',
  String patientJson = '',
}) {
  return BookingsModel.fromJson({
    'id': id,
    'userId': 100 + id,
    'bookingStatus': bookingStatus,
    'price': price,
    'timeSlotId': 1,
    'timeSlotJson': '',
    'doctorId': doctorUserId,
    'doctorJson': doctorJson,
    'sessionTypeId': 1,
    'sessionTypeJson': '',
    'patientJson': patientJson,
    'paymentStatus': paymentStatus,
    'bookingDate':
        bookingDate ?? DateFormat('yyyy-MM-dd').format(DateTime.now()),
    'createdAt': '2026-11-01',
    'platformFeeAmount': platformFee,
    'doctorAmount': doctorAmount,
    'razorpayTransferId': transferId,
    'transferStatus': transferStatus,
  });
}

DoctorModel _doctor(int id, int userId, String name, int split) {
  return DoctorModel(
    id: id,
    name: name,
    degree: '',
    experience: '',
    drRegNumber: '',
    biodata: '',
    razorpayAccountId: '',
    razorpayAccountStatus: 'active',
    percentageSplit: split,
    userId: userId,
    isActive: true,
  );
}

void main() {
  final admin = AdminSupabaseController();
  final doctors = [
    _doctor(1, 8, 'Dr. A', 85),
    _doctor(2, 65, 'Dr. B', 80),
    _doctor(3, 0, 'Dr. Unlinked', 85),
  ];

  test('only paid bookings count towards commission', () {
    final bookings = [
      // Paid, stored split.
      _booking(
        id: 1,
        doctorUserId: 8,
        price: 1000,
        platformFee: 150,
        doctorAmount: 850,
        transferId: 'trf_1',
        transferStatus: 'released',
        bookingStatus: 'completed',
      ),
      // Paid, legacy row without stored amounts: computed from 80% split.
      _booking(id: 2, doctorUserId: 65, price: 500, transferId: 'trf_2'),
      // Order created, never paid: fee is stored but must be ignored.
      _booking(
        id: 3,
        doctorUserId: 8,
        price: 700,
        paymentStatus: 'created',
        bookingStatus: 'pending',
        platformFee: 105,
        doctorAmount: 595,
      ),
      // Refunded.
      _booking(
        id: 4,
        doctorUserId: 8,
        price: 400,
        paymentStatus: 'refunded',
        bookingStatus: 'refunded',
        platformFee: 60,
        doctorAmount: 340,
      ),
      // Paid, no Route transfer.
      _booking(id: 5, doctorUserId: 8, price: 200),
    ];

    final summary = admin.buildPlatformSummary(bookings, doctors);
    expect(summary.totalBookings, 5);
    expect(summary.paidCount, 3);
    expect(summary.unpaidCount, 1);
    expect(summary.refundedCount, 1);
    expect(summary.refundedAmount, 400);
    expect(summary.grossRevenue, 1700);
    // 150 + 500*20% + 200*15%
    expect(summary.platformCommission, closeTo(280, 0.001));
    expect(summary.doctorShare, closeTo(1420, 0.001));
    expect(summary.releasedAmount, closeTo(850, 0.001));
    expect(summary.onHoldAmount, closeTo(400, 0.001));
    expect(summary.notRoutedAmount, closeTo(170, 0.001));
    expect(summary.paidCompletedCount, 1);
    expect(summary.paidActiveCount, 2);

    final perDoctor = admin.buildDoctorWiseSummaries(bookings, doctors);
    final a = perDoctor.firstWhere((s) => s.doctorUserId == 8);
    final b = perDoctor.firstWhere((s) => s.doctorUserId == 65);
    expect(a.platformCommission, closeTo(180, 0.001));
    expect(a.totalBookings, 4);
    expect(b.platformCommission, closeTo(100, 0.001));
    expect(b.doctorPercentageSplit, 80);
    // Unlinked doctor is still listed, last, and cannot be drilled into.
    expect(perDoctor.last.doctor?.name, 'Dr. Unlinked');
    expect(perDoctor.last.doctorUserId, 0);
  });

  test('bookings for an unknown doctor get their own row', () {
    final bookings = [
      _booking(
        id: 9,
        doctorUserId: 999,
        price: 100,
        doctorJson: jsonEncode({'name': 'Dr. Snapshot'}),
      ),
    ];
    final perDoctor = admin.buildDoctorWiseSummaries(bookings, doctors);
    final unknown = perDoctor.firstWhere((s) => s.doctorUserId == 999);
    expect(unknown.doctorName, 'Dr. Snapshot');
    expect(unknown.isDoctorActive, isFalse);
  });

  test('active / past / cancelled segments', () {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final yesterday = DateFormat(
      'yyyy-MM-dd',
    ).format(DateTime.now().subtract(const Duration(days: 1)));
    final upcoming = _booking(id: 1, doctorUserId: 8, price: 1);
    final pastOpen = _booking(
      id: 2,
      doctorUserId: 8,
      price: 1,
      bookingDate: yesterday,
    );
    final cancelled = _booking(
      id: 3,
      doctorUserId: 8,
      price: 1,
      bookingStatus: 'cancelled',
      bookingDate: today,
    );
    final noShow = _booking(
      id: 4,
      doctorUserId: 8,
      price: 1,
      bookingStatus: 'no-show',
    );

    expect(AdminSupabaseController.isActiveBooking(upcoming), isTrue);
    expect(AdminSupabaseController.isPastBooking(upcoming), isFalse);
    expect(AdminSupabaseController.isActiveBooking(pastOpen), isFalse);
    expect(AdminSupabaseController.isPastBooking(pastOpen), isTrue);
    expect(AdminSupabaseController.isCancelledStatus(cancelled), isTrue);
    expect(AdminSupabaseController.isPastBooking(cancelled), isTrue);
    expect(AdminSupabaseController.isCancelledStatus(noShow), isTrue);
  });

  test('safe JSON helpers never throw on empty or bad JSON', () {
    final bad = _booking(
      id: 1,
      doctorUserId: 8,
      price: 1,
      doctorJson: '{not json',
    );
    expect(() => bad.aDoctor(), throwsA(anything));
    expect(bad.safeDoctor().userId, 8);
    expect(bad.safePatient().name, '');
    expect(bad.safeTimeslot().time, '');
    expect(bad.safeSessionType().name, '');
  });

  test('CSV escapes commas and quotes', () {
    final csv = admin.buildBookingsCsv([
      _booking(
        id: 1,
        doctorUserId: 8,
        price: 100,
        platformFee: 15,
        doctorAmount: 85,
        patientJson: jsonEncode({'id': 101, 'name': 'Shah, "Raj"'}),
      ),
    ], doctors);
    final lines = csv.trim().split('\n');
    expect(lines.length, 2);
    expect(lines[1], contains('"Shah, ""Raj"""'));
    expect(lines[1], contains('15.00'));
  });

  test('admin role detection', () {
    UserModelSupabase user(String mobile, String? type) {
      final u = UserModelSupabase(
        id: 1,
        name: 'x',
        doctorName: '',
        doctorId: 0,
        mobileNumber: mobile,
      );
      u.userType = type;
      return u;
    }

    expect(isAdminTypeUser(user('+919999000001', 'Patient')), isTrue);
    expect(isAdminTypeUser(user('9999000001', 'Patient')), isTrue);
    expect(isAdminTypeUser(user('+919999000002', 'admin')), isTrue);
    expect(isAdminTypeUser(user('+919999000002', 'Patient')), isFalse);
    expect(isAdminTypeUser(null), isFalse);
    expect(isDoctorTypeUser(user('+919999000002', 'admin')), isFalse);
    expect(isDoctorTypeUser(user('+919999000002', 'doctor')), isTrue);
  });

  test('ops grouping keeps bulk orders and transfers together', () {
    final a = _booking(id: 1, doctorUserId: 8, price: 100, transferId: 't1');
    final b = _booking(id: 2, doctorUserId: 8, price: 100, transferId: 't1');
    final c = _booking(id: 3, doctorUserId: 8, price: 100, transferId: 't2');
    final d = _booking(id: 4, doctorUserId: 8, price: 100);
    final groups = AdminSupabaseController.groupBookings(
      [a, b, c, d],
      (x) => x.razorpayTransferId ?? '',
    );
    expect(groups.length, 2);
    expect(groups[0].map((x) => x.id).toList(), [1, 2]);
    expect(groups[1].map((x) => x.id).toList(), [3]);
  });

  test('doctor id CSV round trip', () {
    expect(parseIdCsv('3, 1,abc,0,-2,1'), {1, 3});
    expect(parseIdCsv(null), isEmpty);
    expect(idCsv({5, 2, 9}), '2,5,9');
    expect(idCsv({}), '0');
  });
}
