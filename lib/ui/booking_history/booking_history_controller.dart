// lib/ui/booking/history/booking_history_controller.dart
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/utils/view_extension.dart';

import '../../model/bookings_model.dart';
import '../../model/doctor_model.dart';
import '../../model/refund_response_model.dart';
import '../../model/time_slots_model.dart';
import '../../model/user_model_supabase.dart';
import '../../route/route_guards.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../supabase/supabase_controller.dart';
import '../../utils/constants.dart';
import '../../utils/theme/app_colors.dart';

class BookingHistoryController extends GetxController {
  static BookingHistoryController get to => Get.put(BookingHistoryController());

  final isLoading = true.obs;

  // Date filter
  final fromDate = DateTime.now().subtract(Duration(days: 7)).obs;
  final toDate = DateTime.now().add(Duration(days: 7)).obs;

  // Appointments
  final selectedAppointment = Rx<BookingsModel?>(null);

  SupabaseController supabaseController = SupabaseController.to;
  UserModelSupabase? userModelSupabase;
  RxList<BookingsModel> upComingBookings = RxList();
  RxBool isDoctor = false.obs;

  // Admin mode: bookings of every doctor, optionally one doctor.
  RxBool isAdmin = false.obs;

  /// `doctor.userId` (= `bookings.doctorId`); null shows all doctors.
  RxnInt selectedDoctorUserId = RxnInt();

  /// 'all', 'active', 'past' or 'cancelled'.
  RxString statusSegment = 'all'.obs;
  RxList<DoctorModel> allDoctors = <DoctorModel>[].obs;

  /// Bookings shown in the list. Same as [upComingBookings] unless an admin
  /// picked a status segment.
  List<BookingsModel> get displayBookings {
    if (!isAdmin.value) return upComingBookings;
    final doctorUserId = selectedDoctorUserId.value;
    final segment = statusSegment.value;
    if (doctorUserId == null && segment == 'all') return upComingBookings;
    final List<BookingsModel> result = [];
    for (final booking in upComingBookings) {
      // The list may still hold the previous doctor's rows while reloading.
      if (doctorUserId != null && booking.doctorId != doctorUserId) continue;
      if (segment == 'all') {
        result.add(booking);
      } else if (statusSegment.value == 'active' &&
          AdminSupabaseController.isActiveBooking(booking)) {
        result.add(booking);
      } else if (statusSegment.value == 'past' &&
          AdminSupabaseController.isPastBooking(booking)) {
        result.add(booking);
      } else if (statusSegment.value == 'cancelled' &&
          AdminSupabaseController.isCancelledStatus(booking)) {
        result.add(booking);
      }
    }
    return result;
  }

  int _fetchToken = 0;
  final therapistsImage =
      "https://firebasestorage.googleapis.com/v0/b/physio-connect-app.firebasestorage.app/o/Doctor_Profile_Photos%2Fpatient_common_profile_picture.jpg?alt=media&token=0c67dc67-9f2b-401a-86f3-91ff07f5c3d9";

  @override
  Future<void> onInit() async {
    super.onInit();
    userModelSupabase = await UserModelSupabase.getFromSecureStorage();
    isAdmin.value = isAdminTypeUser(userModelSupabase);
    isDoctor.value = !isAdmin.value && isDoctorTypeUser(userModelSupabase);
    if (isAdmin.value) {
      AdminGuard.markAdminSession(true);
      loadAllDoctorsForAdmin();
    }
    getFilteredBookings();
  }

  Future<void> loadAllDoctorsForAdmin() async {
    if (!isAdmin.value || allDoctors.isNotEmpty) return;
    try {
      final doctors = await AdminSupabaseController.to.getAllDoctorsForAdmin();
      allDoctors.assignAll(doctors);
    } catch (_) {
      // The doctor dropdown just stays at "All doctors".
    }
  }

  /// Admin: show one doctor's bookings (`doctor.userId`), or all when null.
  void selectDoctorForAdmin(int? doctorUserId) {
    selectedDoctorUserId.value = (doctorUserId != null && doctorUserId > 0)
        ? doctorUserId
        : null;
    getFilteredBookings();
  }

  /// Admin: filter by 'all', 'active', 'past' or 'cancelled'.
  void selectStatusSegment(String segment) {
    statusSegment.value = segment;
  }

  Future<void> getFilteredBookings() async {
    if (userModelSupabase?.id != null) {
      // Only the latest request may fill the list (filters can change while
      // a request is still running).
      final token = ++_fetchToken;
      isLoading.value = true;
      upComingBookings.clear();
      try {
        var response = await supabaseController.getFilteredBookings(
          userModelSupabase?.id ?? 0,
          fromDate.value,
          toDate.value,
          isDoctor.value,
          isAdmin: isAdmin.value,
          filterDoctorUserId: selectedDoctorUserId.value,
        );
        if (token != _fetchToken) return;
        upComingBookings.assignAll(response);
        _reconcileUnpaidBookings(response);
      } catch (e) {
        if (token != _fetchToken) return;
        debugPrint('Could not load bookings: $e');
        showErrorSnackbar(
          'Could not load your bookings. Please check your connection and try again.',
        );
      } finally {
        if (token == _fetchToken) isLoading.value = false;
      }
    }
  }

  /// Safety net for payments whose result never reached the app: the app or
  /// browser tab was closed after paying, or the network dropped before the
  /// payment was verified. Asks the server to re-check Razorpay for bookings
  /// that have an order but aren't marked paid, and refreshes if any were.
  /// (The Razorpay webhook does the same server-side without the app.)
  bool _reconciling = false;
  Future<void> _reconcileUnpaidBookings(List<BookingsModel> bookings) async {
    if (_reconciling || isDoctor.value || isAdmin.value) return;
    final groups = <String, List<BookingsModel>>{};
    for (final booking in bookings) {
      final orderId = booking.orderId?.trim() ?? '';
      final payment = booking.paymentStatus.toLowerCase();
      final status = booking.bookingStatus.toLowerCase();
      if (orderId.isEmpty) continue;
      if (payment == 'paid' || payment == 'refunded') continue;
      if (status == 'cancelled' || status == 'refunded') continue;
      groups.putIfAbsent(orderId, () => []).add(booking);
    }
    if (groups.isEmpty) return;
    _reconciling = true;
    var changed = false;
    try {
      // A handful at most; each is one server call.
      for (final entry in groups.entries.take(5)) {
        final status = await supabaseController.checkWebPaymentStatus(
          bookingIds: entry.value.map((b) => b.id).toList(),
          userId: entry.value.first.userId,
          razorpayOrderId: entry.key,
        );
        if (status == 'SUCCESS') changed = true;
      }
    } catch (_) {
    } finally {
      _reconciling = false;
    }
    if (changed) await getFilteredBookings();
  }

  Future<void> updateDoctorNote(BookingsModel bookingModel) async {
    if (userModelSupabase?.id != null) {
      isLoading.value = true;
      try {
        await supabaseController.updateDoctorNote(
          bookingModel.id,
          bookingModel,
        );
        _syncBookingInLists(bookingModel);
      } finally {
        isLoading.value = false;
      }
    }
  }

  void _syncBookingInLists(BookingsModel bookingModel) {
    if (selectedAppointment.value?.id == bookingModel.id) {
      selectedAppointment.value = bookingModel;
      selectedAppointment.refresh();
    }
    final index = upComingBookings.indexWhere((b) => b.id == bookingModel.id);
    if (index != -1) {
      upComingBookings[index] = bookingModel;
      upComingBookings.refresh();
    }
  }

  Future<void> updateAppointmentStatus(BookingsModel bookingModel, String? oldStatus) async {
    if (userModelSupabase?.id != null) {
      final isRefunded =
          bookingModel.razorpayRefundId?.trim().isNotEmpty == true ||
          bookingModel.paymentStatus.toLowerCase() == 'refunded' ||
          bookingModel.bookingStatus.toLowerCase() == 'refunded';
      if (isRefunded) {
        bookingModel.bookingStatus = 'refunded';
      }
      await supabaseController.updateBookingStatus(
        bookingModel.id,
        bookingModel,
      );
      _syncBookingInLists(bookingModel);
      // Never let malformed JSON snapshots stop the notifications after the save.
      final doctor = bookingModel.safeDoctor();
      final patient = bookingModel.safePatient();
      final sessionType = bookingModel.safeSessionType();
      final timeSlot = bookingModel.safeTimeslot();
      // Placeholders are blank; keep the existing "?? fallback" wording.
      if ((doctor.name ?? '').trim().isEmpty) doctor.name = null;
      if ((patient.name ?? '').trim().isEmpty) patient.name = null;
      final parsedDate = DateTime.tryParse(bookingModel.bookingDate);
      final appointmentDate = parsedDate == null
          ? bookingModel.bookingDate
          : DateFormat('MMM d, yyyy').format(parsedDate);
      final appointmentDetails =
          '${sessionType.name} session on $appointmentDate at ${timeSlot.time}';
      final currentStatus = bookingModel.bookingStatus.trim().toLowerCase();
      final guestEmail = bookingModel.guestEmail?.trim() ?? '';
      if (oldStatus != null &&
          oldStatus != currentStatus &&
          guestEmail.isNotEmpty) {
        try {
          await supabaseController.sendAppointmentEmail(
            toEmail: guestEmail,
            patientName: patient.name ?? 'Patient',
            status: bookingModel.bookingStatus,
            appointmentDate: '$appointmentDate, ${timeSlot.time}',
          );
        } on Exception catch (error) {
          showErrorSnackbar(
            'Status updated, but the email could not be sent: $error',
          );
        }
      }
      final notification = _bookingStatusNotification(
        bookingModel.bookingStatus,
        patient.name ?? 'The patient',
        doctor.name ?? 'your doctor',
        appointmentDetails,
      );
      final doctorUserId = doctor.userId ?? 0;
      final patientUserId = bookingModel.userId;

      if (patientUserId > 0) {
        await supabaseController.sentNotification(
          patientUserId,
          notification.$1,
          notification.$2,
        );
      }
      if (doctorUserId > 0) {
        await supabaseController.sentNotification(
          doctorUserId,
          notification.$1,
          notification.$3,
        );
      }
    }
  }

  (String, String, String) _bookingStatusNotification(
    String bookingStatus,
    String patientName,
    String doctorName,
    String appointmentDetails,
  ) {
    final status = bookingStatus.toLowerCase().replaceAll(
      RegExp(r'[-_\s]'),
      '',
    );
    final title = switch (status) {
      'pending' => 'Booking awaiting confirmation',
      'confirmed' => 'Booking confirmed',
      'completed' => 'Session completed',
      'cancelled' || 'canceled' => 'Booking cancelled',
      'noshow' => 'Missed appointment',
      'refunded' => 'Refund processed',
      _ => 'Booking updated',
    };
    final patientMessage = switch (status) {
      'pending' =>
        'Your $appointmentDetails with $doctorName is awaiting confirmation.',
      'confirmed' => 'Your $appointmentDetails with $doctorName is confirmed.',
      'completed' =>
        'Your $appointmentDetails with $doctorName has been completed.',
      'cancelled' || 'canceled' =>
        'Your $appointmentDetails with $doctorName has been cancelled.',
      'noshow' =>
        'Your $appointmentDetails with $doctorName has been marked as a no-show.',
      'refunded' =>
        'The refund for your $appointmentDetails with $doctorName has been processed.',
      _ =>
        'The status of your $appointmentDetails with $doctorName has been updated to $bookingStatus.',
    };
    final doctorMessage = switch (status) {
      'pending' =>
        '$patientName has a $appointmentDetails booking awaiting confirmation.',
      'confirmed' =>
        '$patientName has a confirmed $appointmentDetails booking.',
      'completed' => '$patientName\'s $appointmentDetails has been completed.',
      'cancelled' || 'canceled' =>
        '$patientName\'s $appointmentDetails booking has been cancelled.',
      'noshow' => '$patientName did not attend their $appointmentDetails.',
      'refunded' =>
        'The refund for $patientName\'s $appointmentDetails booking has been processed.',
      _ =>
        '$patientName\'s $appointmentDetails booking status was updated to $bookingStatus.',
    };
    return (title, patientMessage, doctorMessage);
  }

  Future<bool> submitRating(
    BookingsModel appointment,
    int rating,
    String comment,
  ) async {
    isLoading.value = true;
    try {
      await supabaseController.submitBookingRating(
        appointment.id,
        rating: rating,
        comment: comment,
      );
      appointment.rating = rating;
      appointment.ratingComment = comment;
      _syncBookingInLists(appointment);
      Get.snackbar('Thank you', 'Your rating was saved.');
      return true;
    } catch (e) {
      Get.snackbar(
        'Rating unavailable',
        'Could not save rating yet. Please try again later.',
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<List<TimeSlotModel>> loadRescheduleSlots({
    required BookingsModel appointment,
    required DateTime date,
  }) async {
    List<int>? configuredIds;
    try {
      configuredIds = appointment.aDoctor().timeSlotId
          ?.split(',')
          .map((value) => int.tryParse(value.trim()))
          .whereType<int>()
          .where((id) => id > 0)
          .toSet()
          .toList();
      if (configuredIds != null && configuredIds.isEmpty) {
        configuredIds = null;
      }
    } catch (_) {
      configuredIds = null;
    }

    return supabaseController.getTimeSlotsMaster(
      date,
      appointment.doctorId,
      timeSlotIds: configuredIds,
      excludeBookingId: appointment.id,
    );
  }

  Future<void> rescheduleAppointment(
    BookingsModel appointment,
    DateTime newDate,
    TimeSlotModel newSlot,
  ) async {
    isLoading.value = true;
    try {
      final bookingDate = DateFormat('yyyy-MM-dd').format(newDate);
      await supabaseController.updateBookingDate(
        appointment.id,
        bookingDate,
        timeSlotId: newSlot.id,
        timeSlotJson: jsonEncode(newSlot.toJson()),
      );
      appointment.bookingDate = bookingDate;
      appointment.timeSlotId = newSlot.id;
      appointment.timeSlotJson = jsonEncode(newSlot.toJson());
      selectedAppointment.value = appointment;

      final index = upComingBookings.indexWhere((booking) {
        return booking.id == appointment.id;
      });
      if (index != -1) {
        upComingBookings[index] = appointment;
      }

      showSuccessSnackbar(
        'Appointment rescheduled\n'
        'Moved to $bookingDate at ${newSlot.time}.',
      );
    } finally {
      isLoading.value = false;
    }
  }

  void applyQuickFilter(int days) {
    toDate.value = DateTime.now();
    fromDate.value = DateTime.now().subtract(Duration(days: days));
    getFilteredBookings();
  }

  void filterToday() {
    final now = DateTime.now();
    fromDate.value = DateTime(now.year, now.month, now.day);
    toDate.value = now;
    getFilteredBookings();
  }

  /// Admin only: whole platform history, [PLATFORM_LIFETIME_START_DATE] to
  /// today.
  void filterLifetime() {
    fromDate.value = PLATFORM_LIFETIME_START_DATE;
    toDate.value = DateTime.now();
    getFilteredBookings();
  }

  void filterCurrentMonth() {
    final now = DateTime.now();
    final firstDayOfMonth = DateTime(now.year, now.month, 1);

    fromDate.value = firstDayOfMonth;
    toDate.value = now;
    getFilteredBookings();
  }

  void sendReminderNotification() async {
    // Admins never send callback / reminder notifications as a patient.
    if (isAdmin.value) return;
    final appointment = selectedAppointment.value;
    if (appointment == null) return;
    final userId = appointment.userId;
    final doctor = appointment.safeDoctor();
    final patient = appointment.safePatient();
    final timeSlot = appointment.safeTimeslot();
    final parsedDate = DateTime.tryParse(appointment.bookingDate);
    final appointmentDate = parsedDate == null
        ? appointment.bookingDate
        : DateFormat('MMM d, yyyy').format(parsedDate);

    if (isDoctorTypeUser(userModelSupabase) == false) {
      // Push goes to the doctor's user id. bookings.doctorId already holds
      // doctor.userId; the snapshot's userId is preferred when present.
      final snapshotDoctorUserId = doctor.userId ?? 0;
      final doctorUserId = snapshotDoctorUserId > 0
          ? snapshotDoctorUserId
          : appointment.doctorId;
      final patientLabel = (patient.name ?? '').trim().isNotEmpty
          ? patient.name!.trim()
          : 'A patient';
      final slotLabel = timeSlot.time.trim().isNotEmpty
          ? timeSlot.time.trim()
          : 'the scheduled time';
      await supabaseController.sentNotification(
        doctorUserId,
        'Patient callback request',
        '$patientLabel has requested a callback about their '
            'appointment scheduled for $appointmentDate at $slotLabel.',
      );
    } else {
      final isOnline = appointment.isOnlineSession == true;
      final doctorLabel = (doctor.name ?? '').trim().isNotEmpty
          ? doctor.name!.trim()
          : 'your doctor';
      final slotLabel = timeSlot.time.trim().isNotEmpty
          ? timeSlot.time.trim()
          : 'the scheduled time';
      await supabaseController.sentNotification(
        userId,
        isOnline ? 'Join your online session' : 'Appointment reminder',
        isOnline
            ? 'Your online session with $doctorLabel is on '
                  '$appointmentDate at $slotLabel. '
                  'Open PhysioConnect and tap Join Google Meet.'
            : 'Your appointment with $doctorLabel is scheduled '
                  'for $appointmentDate at $slotLabel. This is a reminder from '
                  'your doctor.',
      );
    }
    final recipient = isDoctorTypeUser(userModelSupabase)
        ? 'patient'
        : 'doctor';
    Get.showSuccessSnackbar(
      'Your notification has been sent to the $recipient.',
    );
  }

  Future<RefundResponseModel> processRefundForPatient(
    String bookingId,
    String doctorId,
  ) async {
    // 1. Show Loading State
    isLoading.value = true;

    // (Optional: Show a loading dialog here if you prefer that over a spinner)

    // 2. Call the function
    final result = await supabaseController.callInitiateRefundEdgeFunction(
      bookingId: bookingId,
      doctorId: doctorId,
    );
    final refreshed = await supabaseController.getBookingById(bookingId);
    selectedAppointment.value = refreshed;
    if (refreshed != null) {
      _syncBookingInLists(refreshed);
    }

    // 3. Hide Loading State
    isLoading.value = false;

    // 4. Handle UI based on the smart model
    if (result.success) {
      // Show success using your existing view extensions / GetX snackbars
      Get.snackbar(
        'Refund Successful',
        result.message ?? 'The money has been routed back to the patient.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: AppColors.success.withOpacity(0.9),
        colorText: AppColors.textOnDark,
      );

      print('Refund ID saved: ${result.refundId}');
    } else {
      // Show the beautifully parsed error message directly to the doctor
      Get.snackbar(
        'Refund Failed',
        result.errorMessage ?? 'Something went wrong. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: AppColors.error.withOpacity(0.9),
        colorText: AppColors.textOnDark,
        duration: const Duration(
          seconds: 4,
        ), // Give them time to read longer errors
      );
    }

    return result;
  }
}
