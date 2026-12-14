import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';
import 'package:otp_text_field/otp_field.dart';
import 'package:physio_connect/main.dart' as app;
import 'package:physio_connect/ui/book_session/booking_controller.dart';
import 'package:physio_connect/ui/booking_history/session_booking_card.dart';
import 'package:physio_connect/ui/doctors/doctor_directory_card.dart';
import 'package:physio_connect/supabase/supabase_controller.dart';
import 'package:physio_connect/utils/database_schema.dart';

const _doctorMobile = '5544332211';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 25),
  String? reason,
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
    if (condition()) return;
  }
  fail(reason ?? 'Timed out waiting for condition');
}

Future<void> _pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

Future<void> _dismissSnackbars(WidgetTester tester) async {
  if (Get.isSnackbarOpen) {
    Get.closeAllSnackbars();
    await _pumpFor(tester, const Duration(milliseconds: 500));
  }
}

/// The dashboard FAB collapses to an icon once the page is scrolled, so its
/// label may not be in the tree; its tooltip always is.
Finder _bookAppointmentFab() => find.byTooltip('Book Appointment');

bool _onDashboard() =>
    find.text('Book Appointment').evaluate().isNotEmpty ||
    _bookAppointmentFab().evaluate().isNotEmpty ||
    find.byType(BottomNavigationBar).evaluate().isNotEmpty;

Future<void> _tapBookAppointment(WidgetTester tester) async {
  await tester.tap(_bookAppointmentFab().first);
}

/// The bookings date filter is folded by default; open it to reach the
/// quick-filter chips.
Future<void> _openDateFilter(WidgetTester tester) async {
  if (find.text('Last 7 days').evaluate().isNotEmpty) return;
  final change = find.text('Change');
  if (change.evaluate().isEmpty) return;
  await tester.tap(change.first);
  await _pumpFor(tester, const Duration(milliseconds: 500));
}

Future<void> _tapBackButton(WidgetTester tester) async {
  await _dismissSnackbars(tester);
  // Let any page transition finish; mid-slide the button is off-screen.
  await _pumpFor(tester, const Duration(milliseconds: 800));
  // .last = the top-most route's back button.
  final backBtn = find.byTooltip('Back');
  if (backBtn.evaluate().isNotEmpty) {
    await tester.tap(backBtn.last);
  } else {
    await tester.tap(find.byIcon(Icons.arrow_back).last);
  }
  await _pumpFor(tester, const Duration(milliseconds: 400));
}

/// Scrolls the first (outermost) scrollable until [finder] is built and
/// visible. Needed for lazily built ListViews such as Select Date & Time.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 40,
    );
  }
  await tester.ensureVisible(finder.first);
  await _pumpFor(tester, const Duration(milliseconds: 300));
}

/// Session type cards load after the screen title appears.
Future<void> _waitForSessionTypes(WidgetTester tester) async {
  await _pumpUntil(
    tester,
    () =>
        find.text('Home visit').evaluate().isNotEmpty ||
        find.text('Online').evaluate().isNotEmpty,
    reason: 'No session types (Home visit / Online) loaded for the area',
  );
}

/// E2E-BOOK / E2E-PAY: books today's first free slot with the test doctor
/// and pays in Razorpay **test mode**. Returns the confirmed booking id.
///
/// The Razorpay checkout is a native screen the Flutter driver cannot touch;
/// scripts/e2e_razorpay_driver.sh taps it over adb once this prints
/// `E2E-PAY-KEY: TEST` (or tap a payment option on the phone by hand). A live key fails the test before anything is
/// paid.
Future<int> _bookAndPayWithTestDoctor(WidgetTester tester) async {
  debugPrint('E2E-BOOK: Booking a session with the test doctor...');
  final supa = Get.find<SupabaseController>();
  final users = await supa.supabaseClient
      .from(DatabaseSchema.usersTable)
      .select('${DatabaseSchema.usersDoctorId}')
      .inFilter(DatabaseSchema.userMobileNumber, [
        '+91$_doctorMobile',
        _doctorMobile,
      ])
      .limit(1);
  final doctorId = users.isEmpty
      ? 0
      : int.tryParse('${users.first[DatabaseSchema.usersDoctorId]}') ?? 0;
  expect(doctorId, greaterThan(0), reason: 'Test doctor not found');
  final areas = await supa.getAreasServedByDoctor(doctorId);
  final cities = await supa.getCityState();
  final cityById = {for (final c in cities) c.id: c};
  final area = areas.firstWhere(
    (a) => cityById[a.cityStateId] != null,
    orElse: () => fail('Test doctor has no active area in a listed city'),
  );
  final city = cityById[area.cityStateId]!;
  debugPrint('E2E-BOOK: ${city.cityStateName} › ${area.areaName}');

  await _dismissSnackbars(tester);
  await _tapBookAppointment(tester);
  await _pumpUntil(
    tester,
    () => find.text('Choose your preferred city').evaluate().isNotEmpty,
  );
  await _pumpFor(tester, const Duration(seconds: 1));
  await _scrollTo(tester, find.text(city.cityStateName));
  await tester.tap(find.text(city.cityStateName).first);
  await _pumpUntil(
    tester,
    () => find.text('Choose a service area').evaluate().isNotEmpty,
  );
  await _pumpFor(tester, const Duration(seconds: 1));
  await _scrollTo(tester, find.text(area.areaName));
  await tester.tap(find.text(area.areaName).first);
  await _pumpUntil(
    tester,
    () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
  );
  await _waitForSessionTypes(tester);

  final online = find.text('Online').evaluate().isNotEmpty;
  final typeLabel = online ? 'Online' : 'Home visit';
  debugPrint('E2E-BOOK: Choosing $typeLabel session...');
  await _scrollTo(tester, find.text(typeLabel));
  await tester.tap(find.text(typeLabel).first);
  await _pumpUntil(
    tester,
    () => find.text('Select Date & Time').evaluate().isNotEmpty,
  );

  // Today's slots (the date screen opens on today) so the doctor can mark
  // the session completed in the same run.
  final bookingCtrl = Get.find<BookingController>();
  await _pumpUntil(
    tester,
    () => bookingCtrl.timeSlots.isNotEmpty,
    reason: 'No time slots loaded for today',
  );
  await _pumpFor(tester, const Duration(seconds: 1));
  final freeSlot = bookingCtrl.timeSlots.cast<dynamic>().firstWhere(
    (s) => !(s.isBooked ?? false),
    orElse: () => fail('No free slot left today for the test doctor'),
  );
  debugPrint('E2E-BOOK: Picking today ${freeSlot.time}');
  await _scrollTo(tester, find.text(freeSlot.time));
  await tester.tap(find.text(freeSlot.time).first);
  await _pumpFor(tester, const Duration(seconds: 1));

  if (!online) {
    final aptField = find.widgetWithText(
      TextFormField,
      'Apartment/House Name & Block number *',
    );
    final addrField = find.widgetWithText(TextFormField, 'Address *');
    await _scrollTo(tester, aptField);
    await tester.enterText(aptField, 'B-204, Green Valley Residency');
    await _scrollTo(tester, addrField);
    await tester.enterText(addrField, 'SG Highway, Ahmedabad');
    FocusManager.instance.primaryFocus?.unfocus();
    await _pumpFor(tester, const Duration(milliseconds: 300));
  }

  await _dismissSnackbars(tester);
  await _scrollTo(tester, find.text('Continue to Payment'));
  await tester.tap(find.text('Continue to Payment'));
  await _pumpUntil(
    tester,
    () => find.text('Booking Summary').evaluate().isNotEmpty,
    reason: 'Did not reach Payment screen',
  );
  await _pumpFor(tester, const Duration(seconds: 2));
  await _scrollTo(tester, find.text('Pay Now'));
  debugPrint('E2E-PAY: Tapping Pay Now...');
  await tester.tap(find.text('Pay Now'));

  var keyLogged = false;
  await _pumpUntil(
    tester,
    () {
      final key = bookingCtrl.createRazorPayOrderModel.value?.keyId ?? '';
      if (!keyLogged && key.isNotEmpty) {
        keyLogged = true;
        final isTest = key.startsWith('rzp_test_');
        debugPrint('E2E-PAY-KEY: ${isTest ? 'TEST' : 'LIVE'}');
        if (!isTest) fail('Razorpay key is LIVE; refusing to pay.');
      }
      return find.text('Booking Confirmed!').evaluate().isNotEmpty;
    },
    timeout: const Duration(minutes: 6),
    reason: 'Payment was not confirmed (Razorpay test checkout)',
  );
  final bookedId = bookingCtrl.bookingsModel.value?.id ?? 0;
  debugPrint('E2E-PAY: Booking Confirmed! id=$bookedId');
  expect(bookedId, greaterThan(0));
  await _pumpFor(tester, const Duration(seconds: 3));
  Get.until((route) => route.settings.name == '/dashboard');
  await _pumpFor(tester, const Duration(seconds: 1));
  return bookedId;
}

/// Doctor: opens [bookingId] from Doctor Dashboard and marks it completed.
Future<void> _doctorCompletesBooking(WidgetTester tester, int bookingId) async {
  debugPrint('E2E-HV-06: Doctor completing booking $bookingId...');
  Finder card() => find.byWidgetPredicate(
    (w) => w is SessionBookingCard && w.appointment.id == bookingId,
  );
  await _openDateFilter(tester);
  for (final chip in ['Last 7 days', 'Last 30 days', 'This month', 'All']) {
    if (find.text(chip).evaluate().isEmpty) continue;
    await _scrollTo(tester, find.text(chip));
    await tester.tap(find.text(chip).first);
    await _pumpFor(tester, const Duration(seconds: 3));
    if (card().evaluate().isNotEmpty) break;
    try {
      await _scrollTo(tester, card());
      break;
    } catch (_) {}
  }
  expect(card(), findsOneWidget, reason: 'Booking not in Doctor Dashboard');
  final details = find.descendant(
    of: card(),
    matching: find.text('View Details'),
  );
  await _scrollTo(tester, details);
  await tester.tap(details);
  await _pumpUntil(tester, () => find.text('Patient').evaluate().isNotEmpty);
  await _pumpFor(tester, const Duration(seconds: 2));

  await tester.tap(find.text('Change'));
  await _pumpUntil(
    tester,
    () => find.text('Completed Session').evaluate().isNotEmpty,
  );
  await _pumpFor(tester, const Duration(milliseconds: 600));
  await tester.tap(find.text('Completed Session').last);
  await _pumpFor(tester, const Duration(seconds: 4));
  // Banner text switches to the new status once saved.
  await _pumpUntil(
    tester,
    () =>
        find.text('Completed Session').evaluate().isNotEmpty &&
        find.byType(PopupMenuItem<String>).evaluate().isEmpty,
    reason: 'Status did not change to Completed Session',
  );
  debugPrint('E2E-HV-06: Booking $bookingId marked Completed Session');
  await _pumpFor(tester, const Duration(seconds: 3));
  await _tapBackButton(tester);
}

Future<void> _enterOtp(WidgetTester tester, String otp) async {
  final otpFields = find.descendant(
    of: find.byType(OTPTextField),
    matching: find.byType(TextField),
  );
  expect(otpFields, findsNWidgets(6));
  // Wait for the OTP bottom sheet to finish sliding up.
  await _pumpFor(tester, const Duration(milliseconds: 800));
  for (var i = 0; i < 6; i++) {
    await tester.ensureVisible(otpFields.at(i));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(otpFields.at(i));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.enterText(otpFields.at(i), otp[i]);
    await tester.pump(const Duration(milliseconds: 80));
  }
  FocusManager.instance.primaryFocus?.unfocus();
  await _pumpFor(tester, const Duration(milliseconds: 300));
}

Future<void> _logoutFromDashboard(WidgetTester tester) async {
  debugPrint('E2E: Logging out via Profile tab...');
  await _dismissSnackbars(tester);
  await tester.tap(find.text('Profile').last);
  await _pumpUntil(
    tester,
    () => find.text('Logout').evaluate().isNotEmpty,
    reason: 'Logout button did not appear on Profile tab',
  );
  final logoutFinder = find.text('Logout');
  await tester.ensureVisible(logoutFinder);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(logoutFinder);
  await _pumpUntil(
    tester,
    () => find.text('Sign In').evaluate().isNotEmpty,
    timeout: const Duration(seconds: 25),
    reason: 'Did not navigate back to /login after Logout',
  );
}

Future<void> _tapConfirmButton(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await _pumpFor(tester, const Duration(milliseconds: 400));
  await _dismissSnackbars(tester);
  final confirmBtn = find.text('Confirm');
  await tester.ensureVisible(confirmBtn);
  await _pumpFor(tester, const Duration(milliseconds: 250));
  await tester.tap(confirmBtn);
}

Future<void> _loginWithMobileAndOtp(
  WidgetTester tester, {
  required String mobile,
  required String otp,
  bool testInvalidOtpFirst = false,
}) async {
  debugPrint('E2E: Signing in with $mobile...');
  await _pumpUntil(
    tester,
    () => find.text('Sign In').evaluate().isNotEmpty,
    reason: 'Login screen did not appear',
  );
  final phoneField = find.byType(TextFormField).first;
  await tester.tap(phoneField);
  await tester.enterText(phoneField, mobile);
  await tester.pump(const Duration(milliseconds: 200));
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(milliseconds: 200));

  await tester.tap(find.text('Sign In'));
  await _pumpUntil(
    tester,
    () => find.text('Enter Verification Code').evaluate().isNotEmpty,
    timeout: const Duration(seconds: 35),
    reason:
        'OTP bottom sheet did not appear for $mobile (check Firebase Auth / AppCheck / reCAPTCHA on device)',
  );

  if (testInvalidOtpFirst) {
    debugPrint('E2E-AUTH-02: Testing incomplete & invalid OTP validation...');
    await _tapConfirmButton(tester);
    await _pumpFor(tester, const Duration(milliseconds: 800));
    expect(find.text('Enter Verification Code'), findsOneWidget);

    await _enterOtp(tester, '000000');
    await _tapConfirmButton(tester);
    await _pumpFor(tester, const Duration(seconds: 4));
    expect(find.text('Enter Verification Code'), findsOneWidget);
  }

  debugPrint('E2E: Entering valid OTP $otp...');
  await _enterOtp(tester, otp);
  await _tapConfirmButton(tester);

  await _pumpUntil(
    tester,
    _onDashboard,
    timeout: const Duration(seconds: 35),
    reason: 'Dashboard did not load after OTP confirm for $mobile',
  );
  await _dismissSnackbars(tester);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Patient & Doctor live E2E UI flow on Android', (tester) async {
    final prevFlutterOnError = FlutterError.onError;
    final prevPlatformOnError = PlatformDispatcher.instance.onError;
    await app.main();
    // Restore test binding error handlers overwritten by FirebaseCrashlytics in AppAnalytics.init().
    FlutterError.onError = prevFlutterOnError;
    PlatformDispatcher.instance.onError = prevPlatformOnError;

    try {
      await _runFlow(tester);
    } catch (e, st) {
      // Print explicitly: on-device failures are otherwise easy to lose.
      debugPrint('E2E FAILURE: $e');
      debugPrint('$st');
      rethrow;
    }
  });
}

Future<void> _runFlow(WidgetTester tester) async {
  // 1. Wait for Splash -> either Login or already-logged-in Dashboard.
  await _pumpUntil(
    tester,
    () =>
        find.text('Sign In').evaluate().isNotEmpty || _onDashboard(),
    timeout: const Duration(seconds: 25),
    reason: 'App did not leave splash screen',
  );

  if (_onDashboard()) {
    debugPrint('E2E: Existing session found on device, logging out first...');
    await _logoutFromDashboard(tester);
  }

  // -------------------------------------------------------------------------
  // 2. E2E-AUTH-01 & E2E-AUTH-02: Patient Login (1122334455 / 111222)
  // -------------------------------------------------------------------------
  await _loginWithMobileAndOtp(
    tester,
    mobile: '1122334455',
    otp: '111222',
    testInvalidOtpFirst: true,
  );

  expect(find.text('Home'), findsOneWidget);
  expect(find.text('Bookings'), findsOneWidget);
  expect(find.text('Profile'), findsOneWidget);
  expect(find.text('About Us'), findsOneWidget);
  expect(_bookAppointmentFab(), findsOneWidget);

  // Wait briefly for Our physiotherapists directory preview to load.
  await _pumpFor(tester, const Duration(seconds: 3));

  // -------------------------------------------------------------------------
  // 3. E2E-DIR-01: Doctor Directory & Profile Direct Booking Entry
  // -------------------------------------------------------------------------
  if (find.text('See all').evaluate().isNotEmpty) {
    debugPrint('E2E-DIR-01: Opening Our physiotherapists directory...');
    await tester.ensureVisible(find.text('See all'));
    await tester.tap(find.text('See all'));
    await _pumpUntil(
      tester,
      () =>
          find.byType(DoctorDirectoryCard).evaluate().isNotEmpty ||
          find.text('Our physiotherapists').evaluate().isNotEmpty,
    );
    await _pumpFor(tester, const Duration(seconds: 1));

    if (find.byType(DoctorDirectoryCard).evaluate().isNotEmpty) {
      await tester.tap(find.byType(DoctorDirectoryCard).first);
      await _pumpUntil(
        tester,
        () => find.text('Book a visit').evaluate().isNotEmpty,
      );
      expect(find.text('About'), findsOneWidget);
      // "Book a visit" renders before the doctor's areas load and stays
      // disabled until then.
      await _pumpFor(tester, const Duration(seconds: 3));
      const noAreas = 'Not currently taking visits in published areas.';
      if (find.text(noAreas).evaluate().isNotEmpty) {
        debugPrint('E2E-DIR-01: Doctor has no bookable area, skipping.');
      } else {
        await _scrollTo(tester, find.text('Book a visit'));
        await tester.tap(find.text('Book a visit'));
        await _pumpFor(tester, const Duration(seconds: 2));

        // Handle multi-area bottom sheet if shown.
        if (find.text('Choose an area').evaluate().isNotEmpty) {
          await tester.tap(
            find
                .descendant(
                  of: find.byType(BottomSheet),
                  matching: find.byType(ListTile),
                )
                .first,
          );
        }
        await _pumpUntil(
          tester,
          () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
          timeout: const Duration(seconds: 30),
          reason: 'Did not reach Select Session Type from Doctor Profile',
        );
      }
      Get.until((route) => route.settings.name == '/dashboard');
      await _pumpFor(tester, const Duration(milliseconds: 800));
    } else {
      await _tapBackButton(tester);
    }
  }

  // -------------------------------------------------------------------------
  // 4. E2E-HV-01, E2E-HV-02, E2E-ON-01, E2E-FLOW-01: Patient Booking Flow
  // -------------------------------------------------------------------------
  debugPrint('E2E-HV-01: Starting Book Appointment flow...');
  await _dismissSnackbars(tester);
  await _tapBookAppointment(tester);
  await _pumpUntil(
    tester,
    () => find.text('Choose your preferred city').evaluate().isNotEmpty,
  );
  await _pumpFor(tester, const Duration(milliseconds: 500));

  await tester.tap(
    find
        .descendant(of: find.byType(ListView), matching: find.byType(InkWell))
        .first,
  );
  await _pumpUntil(
    tester,
    () => find.text('Choose a service area').evaluate().isNotEmpty,
  );

  await tester.tap(
    find
        .descendant(of: find.byType(ListView), matching: find.byType(InkWell))
        .first,
  );
  await _pumpUntil(
    tester,
    () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
  );

  // Verify back stack wasn't popped by double Get.back(): Back returns to Select Area.
  await _tapBackButton(tester);
  await _pumpUntil(
    tester,
    () => find.text('Choose a service area').evaluate().isNotEmpty,
    reason: 'Back from Select Session Type should return to Select Area',
  );
  await tester.tap(
    find
        .descendant(of: find.byType(ListView), matching: find.byType(InkWell))
        .first,
  );
  await _pumpUntil(
    tester,
    () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
  );

  await _waitForSessionTypes(tester);

  // Test Home visit flow if available.
  if (find.text('Home visit').evaluate().isNotEmpty) {
    debugPrint(
      'E2E-HV-02: Testing Home visit date, slots & address validation...',
    );
    await _waitForSessionTypes(tester);
    await _scrollTo(tester, find.text('Home visit'));
    await tester.tap(find.text('Home visit').first);
    await _pumpUntil(
      tester,
      () => find.text('Select Date').evaluate().isNotEmpty,
    );
    await _pumpFor(tester, const Duration(seconds: 2));

    await _scrollTo(tester, find.text('Enter Address'));
    expect(find.text('Enter Address'), findsOneWidget);

    // E2E-FLOW-01: Bump Number of sessions to 2, then back out and re-enter to verify reset.
    final bookingCtrl = Get.find<BookingController>();
    await _scrollTo(tester, find.byIcon(Icons.add_rounded));
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump(const Duration(milliseconds: 250));
    expect(bookingCtrl.bulkAppointmentCount.value, 2);

    await _tapBackButton(tester);
    await _pumpUntil(
      tester,
      () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
    );
    Get.until((route) => route.settings.name == '/dashboard');
    await _pumpFor(tester, const Duration(milliseconds: 400));

    // Re-enter booking and confirm bulkAppointmentCount reset to 1.
    await _tapBookAppointment(tester);
    await _pumpUntil(
      tester,
      () => find.text('Choose your preferred city').evaluate().isNotEmpty,
    );
    await tester.tap(
      find
          .descendant(of: find.byType(ListView), matching: find.byType(InkWell))
          .first,
    );
    await _pumpUntil(
      tester,
      () => find.text('Choose a service area').evaluate().isNotEmpty,
    );
    await tester.tap(
      find
          .descendant(of: find.byType(ListView), matching: find.byType(InkWell))
          .first,
    );
    await _pumpUntil(
      tester,
      () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
    );
    await _waitForSessionTypes(tester);
    await _scrollTo(tester, find.text('Home visit'));
    await tester.tap(find.text('Home visit').first);
    await _pumpUntil(
      tester,
      () => find.text('Select Date').evaluate().isNotEmpty,
    );
    await _pumpFor(tester, const Duration(seconds: 2));
    expect(bookingCtrl.bulkAppointmentCount.value, 1);

    // Pick first unbooked slot if available.
    final freeSlot = bookingCtrl.timeSlots.cast<dynamic>().firstWhere(
      (s) => !(s.isBooked ?? false),
      orElse: () => null,
    );
    if (freeSlot != null) {
      await _scrollTo(tester, find.text(freeSlot.time));
      await tester.tap(find.text(freeSlot.time).first);
      await _pumpFor(tester, const Duration(seconds: 1));

      // Address validation check (empty address blocks payment navigation).
      final continueBtn = find.text('Continue to Payment');
      await _scrollTo(tester, continueBtn);
      await tester.tap(continueBtn);
      await _pumpFor(tester, const Duration(milliseconds: 600));
      expect(
        find.text('Apartment/House name & block number is required'),
        findsOneWidget,
      );
      expect(find.text('Address is required'), findsOneWidget);

      // Fill valid address & reach /performPayment (do NOT tap Pay Now).
      final aptField = find.widgetWithText(
        TextFormField,
        'Apartment/House Name & Block number *',
      );
      final addrField = find.widgetWithText(TextFormField, 'Address *');
      await _scrollTo(tester, aptField);
      await tester.enterText(aptField, 'B-204, Green Valley Residency');
      await _scrollTo(tester, addrField);
      await tester.enterText(addrField, 'SG Highway, Ahmedabad');
      FocusManager.instance.primaryFocus?.unfocus();
      await _pumpFor(tester, const Duration(milliseconds: 250));

      await _dismissSnackbars(tester);
      await _scrollTo(tester, continueBtn);
      await tester.tap(continueBtn);
      await _pumpUntil(
        tester,
        () => find.text('Booking Summary').evaluate().isNotEmpty,
        reason: 'Did not reach Payment screen',
      );
      expect(find.text('Pay Now'), findsOneWidget);
      await _tapBackButton(tester);
      await _pumpUntil(
        tester,
        () => find.text('Select Date & Time').evaluate().isNotEmpty,
      );
    }
    await _tapBackButton(tester);
    await _pumpUntil(
      tester,
      () => find.text('Choose Your Therapy Type').evaluate().isNotEmpty,
    );
  }

  // Test Online session UI if available.
  if (find.text('Online').evaluate().isNotEmpty) {
    debugPrint('E2E-ON-01: Testing Online session skips Enter Address...');
    await _scrollTo(tester, find.text('Online'));
    await tester.tap(find.text('Online').first);
    await _pumpUntil(
      tester,
      () => find.text('Select Date').evaluate().isNotEmpty,
    );
    await _pumpFor(tester, const Duration(seconds: 1));
    await _scrollTo(tester, find.textContaining('This is an online session.'));
    expect(find.textContaining('This is an online session.'), findsOneWidget);
    await _scrollTo(tester, find.text('Continue to Payment'));
    expect(find.text('Enter Address'), findsNothing);
  }

  Get.until((route) => route.settings.name == '/dashboard');
  await _pumpFor(tester, const Duration(milliseconds: 500));

  // 4b. E2E-BOOK / E2E-PAY: real booking + Razorpay test payment.
  final bookedId = await _bookAndPayWithTestDoctor(tester);

  // -------------------------------------------------------------------------
  // 5. E2E-FILT-01 & Patient Bookings / About Us
  // -------------------------------------------------------------------------
  debugPrint('E2E-FILT-01: Testing Patient My Bookings & filters...');
  await _dismissSnackbars(tester);
  await tester.tap(find.text('Bookings').last);
  await _pumpUntil(
    tester,
    () => find.text('My Bookings').evaluate().isNotEmpty,
    reason: 'Patient Bookings header should be My Bookings',
  );
  await _pumpFor(tester, const Duration(seconds: 3));

  await _openDateFilter(tester);
  for (final chip in ['Last 7 days', 'Last 30 days', 'This month']) {
    await tester.tap(find.text(chip));
    await _pumpFor(tester, const Duration(seconds: 2));
  }

  if (find.byType(SessionBookingCard).evaluate().isNotEmpty) {
    debugPrint('E2E-HV-04: Checking Patient Appointment Details...');
    await tester.tap(find.text('View Details').first);
    await _pumpUntil(
      tester,
      () => find.text('Therapist').evaluate().isNotEmpty,
    );
    expect(find.text('Payment Information'), findsOneWidget);
    expect(find.text('Doctor\'s Notes'), findsOneWidget);
    await _tapBackButton(tester);
  }

  debugPrint('E2E-HELP-01: Checking About Us tab...');
  await tester.tap(find.text('About Us').last);
  await _pumpUntil(
    tester,
    () => find.text('Help & Support').evaluate().isNotEmpty,
  );

  // -------------------------------------------------------------------------
  // 6. E2E-AUTH-03 & Doctor Flows: Logout -> Doctor Login (5544332211)
  // -------------------------------------------------------------------------
  await _logoutFromDashboard(tester);
  await _loginWithMobileAndOtp(
    tester,
    mobile: '5544332211',
    otp: '111222',
    testInvalidOtpFirst: false,
  );

  debugPrint('E2E-AUTH-03: Verifying Doctor Dashboard & Doctor Profile...');
  await tester.tap(find.text('Bookings').last);
  await _pumpUntil(
    tester,
    () => find.text('Doctor Dashboard').evaluate().isNotEmpty,
    reason: 'Doctor Bookings tab must show Doctor Dashboard (not My Bookings)',
  );
  await _pumpFor(tester, const Duration(seconds: 3));

  await _doctorCompletesBooking(tester, bookedId);

  // Doctor Profile + Manage Time Slot
  await tester.tap(find.text('Profile').last);
  await _pumpUntil(
    tester,
    () => find.text('Doctor Profile').evaluate().isNotEmpty,
    reason: 'Doctor Profile header did not appear',
  );
  expect(find.text('Manage Time Slot'), findsOneWidget);

  debugPrint('E2E-DOC-01: Opening Manage Time Slot...');
  await _scrollTo(tester, find.text('Manage Time Slot'));
  await tester.tap(find.text('Manage Time Slot'));
  await _pumpUntil(
    tester,
    () => find.byType(SwitchListTile).evaluate().isNotEmpty,
    reason: 'Time slots did not load in Manage Time Slot',
  );
  // Search filter narrows the slot list.
  await tester.enterText(find.byType(TextField).first, '7:00');
  await _pumpFor(tester, const Duration(milliseconds: 300));
  FocusManager.instance.primaryFocus?.unfocus();
  await _pumpFor(tester, const Duration(milliseconds: 300));
  await _tapBackButton(tester);

  // Clean logout at end of E2E run.
  await _logoutFromDashboard(tester);
  debugPrint('E2E: All Patient & Doctor live UI checks completed!');
}
