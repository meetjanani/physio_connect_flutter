import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/model/area_model.dart';
import 'package:physio_connect/model/bookings_model.dart';
import 'package:physio_connect/model/city_state_model.dart';
import 'package:physio_connect/model/doctor_model.dart';
import 'package:physio_connect/model/session_type_model.dart';
import 'package:physio_connect/model/time_slots_model.dart';
import 'package:physio_connect/model/user_model_supabase.dart';
import 'package:physio_connect/supabase/supabase_controller.dart';
import 'package:physio_connect/ui/book_session/booking_controller.dart';
import 'package:physio_connect/ui/booking_history/booking_detail_screen.dart';
import 'package:physio_connect/ui/booking_history/booking_history_controller.dart';
import 'package:physio_connect/ui/booking_history/session_booking_card.dart';
import 'package:physio_connect/utils/app_shared_preference.dart';
import 'package:physio_connect/utils/secure_storage/secure_storage_repository.dart';

class _FakeSecureStorageRepository extends Fake
    implements SecureStorageRepository {
  _FakeSecureStorageRepository(this._user);
  final UserModelSupabase _user;

  @override
  Future<String?> read(String key) async {
    if (key == SecureStorage.patientJson) {
      return jsonEncode(_user.toJson());
    }
    return null;
  }

  @override
  Future<void> write(String key, dynamic value) async {}
}

class _FakeSupabaseController extends Fake implements SupabaseController {
  @override
  Future<List<BookingsModel>> getFilteredBookings(
    int userId,
    DateTime from,
    DateTime to,
    bool isDoctor, {
    bool isAdmin = false,
    int? filterDoctorUserId,
  }) async => [];

  @override
  Future<List<SessionTypeModel>> getSessionTypeMaster({
    List<int>? sessionTypeIds,
  }) async => [];

  @override
  Future<DoctorModel?> getDoctorByUserId(int userId) async => null;
}

UserModelSupabase _user({
  required int id,
  required String name,
  required String userType,
  String mobile = '+911122334455',
  int doctorId = 0,
}) {
  final u = UserModelSupabase(
    id: id,
    name: name,
    doctorName: '',
    doctorId: doctorId,
    mobileNumber: mobile,
  );
  u.userType = userType;
  return u;
}

BookingsModel _sampleBooking({
  int id = 101,
  String bookingStatus = 'confirmed',
  String paymentStatus = 'paid',
  String? bookingDate,
  String mode = 'home',
  String? meetingUrl,
  String? transferStatus,
  String? doctorNotes,
}) {
  final doctor = DoctorModel(
    id: 7,
    name: 'Dr. Priya Shah',
    degree: 'MPT Orthopedics',
    experience: '8 years',
    drRegNumber: 'GSCPT-1234',
    biodata: 'Home visit physio',
    profilePhotoUrl: '',
    razorpayAccountId: 'acc_123',
    razorpayAccountStatus: 'active',
    percentageSplit: 85,
    userId: 55,
  );
  final patient = _user(
    id: 11,
    name: 'Aarav Patel',
    userType: 'Patient',
    mobile: '+911122334455',
  );
  final slot = TimeSlotModel(id: 3, time: '10:00 AM', isBooked: false);
  final session = SessionTypeModel(
    id: 2,
    name: mode == 'online' ? 'Online Rehab' : 'Home Visit Physio',
    description: 'Guided physiotherapy session',
    duration: '45 mins',
    price: 800,
    imageUrl: null,
    mode: mode,
  );
  return BookingsModel(
    id: id,
    userId: 11,
    bookingStatus: bookingStatus,
    price: 800,
    timeSlotId: 3,
    timeSlotJson: jsonEncode(slot.toJson()),
    doctorId: 55,
    doctorJson: jsonEncode(doctor.toJson()),
    sessionTypeId: 2,
    sessionTypeJson: jsonEncode(session.toJson()),
    patientJson: jsonEncode(patient.toJson()),
    paymentStatus: paymentStatus,
    paymentId: 'pay_test_1',
    orderId: 'order_test_1',
    signature: null,
    doctorNotes: doctorNotes ?? 'Gentle stretching daily.',
    address: mode == 'online' ? 'Online session' : 'B-204, Green Valley',
    latLong: mode == 'online' ? '' : '@-@',
    guestEmail: 'patient@example.com',
    bookingDate:
        bookingDate ?? DateFormat('yyyy-MM-dd').format(DateTime.now()),
    createdAt: '2026-12-04T09:00:00Z',
  )
    ..meetingUrl = meetingUrl
    ..transferStatus = transferStatus;
}

BookingHistoryController _setupHistoryController({required bool asDoctor}) {
  Get.reset();
  Get.testMode = true;
  final user = asDoctor
      ? _user(
          id: 55,
          name: 'Dr. Priya Shah',
          userType: 'Doctor',
          mobile: '+915544332211',
          doctorId: 7,
        )
      : _user(
          id: 11,
          name: 'Aarav Patel',
          userType: 'Patient',
          mobile: '+911122334455',
        );
  Get.put<SecureStorageRepository>(_FakeSecureStorageRepository(user));
  Get.put<SupabaseController>(_FakeSupabaseController());
  final controller = Get.put(BookingHistoryController());
  controller.userModelSupabase = user;
  controller.isDoctor.value = asDoctor;
  controller.isAdmin.value = false;
  controller.isLoading.value = false;
  return controller;
}

void main() {
  tearDown(() {
    Get.reset();
  });

  testWidgets('SessionBookingCard shows doctor for patient & status badges', (
    tester,
  ) async {
    _setupHistoryController(asDoctor: false);
    final booking = _sampleBooking(bookingStatus: 'confirmed');

    await tester.pumpWidget(
      GetMaterialApp(home: Scaffold(body: SessionBookingCard(booking))),
    );

    expect(find.text('Dr. Priya Shah'), findsOneWidget);
    expect(find.text('MPT Orthopedics'), findsOneWidget);
    expect(find.text('Upcoming'), findsOneWidget);
    expect(find.text('Call Doctor'), findsOneWidget);
    expect(find.text('Aarav Patel'), findsNothing);
  });

  testWidgets('SessionBookingCard shows patient & No Show badge for doctor', (
    tester,
  ) async {
    _setupHistoryController(asDoctor: true);
    final booking = _sampleBooking(bookingStatus: 'noShow');

    await tester.pumpWidget(
      GetMaterialApp(home: Scaffold(body: SessionBookingCard(booking))),
    );

    expect(find.text('Aarav Patel'), findsOneWidget);
    expect(find.text('+911122334455'), findsOneWidget);
    expect(find.text('No Show'), findsOneWidget);
    expect(find.text('Call Patient'), findsOneWidget);
  });

  testWidgets('SessionBookingCard shows Join only while a session is open', (
    tester,
  ) async {
    _setupHistoryController(asDoctor: false);
    const meet = 'https://meet.google.com/abc-defg-hij';
    BookingsModel online(int id, String status) => _sampleBooking(
      id: id,
      bookingStatus: status,
      mode: 'online',
      meetingUrl: meet,
    );

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                SessionBookingCard(online(201, 'confirmed')),
                SessionBookingCard(online(202, 'completed')),
                SessionBookingCard(online(203, 'noShow')),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(SessionBookingCard), findsNWidgets(3));
    // Only the confirmed (open) session offers Join.
    expect(find.text('Join'), findsOneWidget);
  });

  testWidgets(
    'BookingDetailScreen shows Patient details (not Doctor) in doctor view',
    (tester) async {
      _setupHistoryController(asDoctor: true);
      final booking = _sampleBooking(
        bookingStatus: 'noShow',
        transferStatus: 'created',
      );

      await tester.pumpWidget(
        GetMaterialApp(
          home: BookingDetailScreen(initialAppointment: booking),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Patient'), findsOneWidget);
      expect(find.text('Aarav Patel'), findsOneWidget);
      expect(find.text('+911122334455'), findsOneWidget);
      expect(find.text('Missed Appointment'), findsOneWidget);
      expect(find.text('Dr. Priya Shah'), findsNothing);
      expect(
        find.text('On hold until the session is completed'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'BookingDetailScreen hides rating for noShow/cancelled and shows for completed',
    (tester) async {
      _setupHistoryController(asDoctor: false);
      final noShowBooking = _sampleBooking(bookingStatus: 'noShow');

      await tester.pumpWidget(
        GetMaterialApp(
          home: BookingDetailScreen(initialAppointment: noShowBooking),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Missed Appointment'), findsOneWidget);
      expect(find.text('Rate your session'), findsNothing);
      expect(find.text('Generate Invoice'), findsOneWidget);

      final completedBooking = _sampleBooking(
        id: 102,
        bookingStatus: 'completed',
        mode: 'online',
        meetingUrl: 'https://meet.google.com/abc-defg-hij',
      );
      final controller = Get.find<BookingHistoryController>();
      controller.selectedAppointment.value = completedBooking;

      await tester.pumpWidget(
        GetMaterialApp(
          key: UniqueKey(),
          home: BookingDetailScreen(initialAppointment: completedBooking),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Completed Session'), findsOneWidget);
      expect(find.text('Join Google Meet'), findsOneWidget);
      expect(find.text('Rate your session'), findsOneWidget);
    },
  );

  test('BookingController resets multi-session and payment state cleanly', () async {
    Get.reset();
    Get.testMode = true;
    Get.put<SupabaseController>(_FakeSupabaseController());
    final controller = BookingController();

    controller.bulkAppointmentCount.value = 3;
    controller.isBulkAppointment.value = true;
    controller.selectedSessionType.value = SessionTypeModel(
      id: 1,
      name: 'Home Visit',
      description: 'Desc',
      duration: '45 mins',
      price: 800,
      imageUrl: null,
    );
    controller.selectedTimeSlot.value = TimeSlotModel(
      id: 2,
      time: '10:00 AM',
      isBooked: false,
    );
    controller.conflictDates.add('2026-12-05');
    controller.pendingBookingIds.addAll([1, 2, 3]);
    controller.paymentFailureMessage.value = 'Failed';

    controller.clearCoverageSelection();

    expect(controller.bulkAppointmentCount.value, 1);
    expect(controller.isBulkAppointment.value, isFalse);
    expect(controller.selectedSessionType.value, isNull);
    expect(controller.selectedTimeSlot.value, isNull);
    expect(controller.conflictDates, isEmpty);
    expect(controller.pendingBookingIds, isEmpty);
    expect(controller.paymentFailureMessage.value, isEmpty);

    // Also verify direct booking from Doctor Profile resets prior flow state.
    controller.bulkAppointmentCount.value = 4;
    controller.paymentFailureMessage.value = 'Old error';
    await controller.startSessionBookingForDoctor(
      doctor: DoctorModel(
        id: 7,
        name: 'Dr. Priya',
        degree: 'MPT',
        experience: '5y',
        drRegNumber: 'R1',
        biodata: '',
        razorpayAccountId: '',
        razorpayAccountStatus: 'active',
        percentageSplit: 85,
        userId: 55,
      ),
      area: AreaModel(id: 1, areaName: 'Satellite', description: '', cityStateId: 1, isActive: true),
      city: CityStateModel(id: 1, cityStateName: 'Ahmedabad', description: '', isActive: true),
    );
    expect(controller.bulkAppointmentCount.value, 1);
    expect(controller.paymentFailureMessage.value, isEmpty);
    expect(controller.selectedDoctor.value?.id, 7);
  });
}
