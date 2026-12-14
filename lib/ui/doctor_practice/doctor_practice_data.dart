import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../model/bookings_model.dart';
import '../../model/doctor_model.dart';
import '../../model/user_model_supabase.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../supabase/supabase_controller.dart';
import '../../utils/constants.dart';
import '../../utils/database_schema.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/view_extension.dart';
import '../booking_history/booking_history_controller.dart';

/// The signed-in doctor: their `users` row and their `doctor` row.
///
/// Bookings store `doctor.userId` (= `users.id`) in `bookings.doctorId`.
class DoctorPracticeContext {
  DoctorPracticeContext({required this.user, required this.doctor});

  final UserModelSupabase user;
  final DoctorModel? doctor;

  /// Value to match against `bookings.doctorId`.
  int get bookingDoctorId {
    final linked = doctor?.userId ?? 0;
    return linked > 0 ? linked : user.id;
  }

  String get displayName {
    final name = (doctor?.name ?? '').trim();
    if (name.isNotEmpty) return name;
    return (user.name ?? '').trim();
  }
}

/// Reads for the doctor's own practice screens (Today, Patients, Earnings).
/// Plain table queries reused from [AdminSupabaseController]; the query is
/// always narrowed to this doctor's `bookings.doctorId`.
class DoctorPracticeData {
  DoctorPracticeData._();

  static Future<DoctorPracticeContext?> loadContext() async {
    final user = await UserModelSupabase.getFromSecureStorage();
    if (user == null || user.id <= 0) return null;
    DoctorModel? doctor;
    try {
      doctor = await SupabaseController.to.getDoctorByUserId(user.id);
    } catch (_) {
      doctor = await DoctorModel.getFromSecureStorage();
    }
    return DoctorPracticeContext(user: user, doctor: doctor);
  }

  static Future<List<BookingsModel>> bookings(
    DoctorPracticeContext context, {
    required DateTime from,
    required DateTime to,
  }) {
    return AdminSupabaseController.to.getBookingsForAdmin(
      from: from,
      to: to,
      doctorUserId: context.bookingDoctorId,
    );
  }

  /// This doctor's rated bookings, newest session first.
  static Future<List<BookingsModel>> ratedBookings(
    DoctorPracticeContext context, {
    int limit = 200,
  }) async {
    final response = await Supabase.instance.client
        .from(DatabaseSchema.bookingsTable)
        .select('*')
        .eq(DatabaseSchema.bookingsDoctorId, context.bookingDoctorId)
        .not(DatabaseSchema.bookingsRating, 'is', null)
        .order(DatabaseSchema.bookingsDate, ascending: false)
        .limit(limit);
    return BookingsModel.fromJsonList(response);
  }

  /// Open, unrefunded booking whose day is today or later.
  static bool isUpcoming(BookingsModel booking) =>
      AdminSupabaseController.isActiveBooking(booking) &&
      !AdminSupabaseController.isRefunded(booking);

  /// Changes the status through the same path as the booking detail page,
  /// so the patient gets the usual notification.
  static Future<bool> updateStatus(
    DoctorPracticeContext context,
    BookingsModel booking,
    String newStatus,
  ) async {
    final controller = BookingHistoryController.to;
    controller.userModelSupabase ??= context.user;
    controller.isDoctor.value = true;
    final oldStatus = booking.bookingStatus.toLowerCase();
    booking.bookingStatus = newStatus;
    try {
      await controller.updateAppointmentStatus(booking, oldStatus);
      return true;
    } catch (e) {
      booking.bookingStatus = oldStatus;
      _showError('Could not update booking #${booking.id}: $e');
      return false;
    }
  }

  static String digits(String mobile) =>
      mobile.replaceAll(RegExp(r'[^0-9]'), '');

  static Future<void> call(String mobile) async {
    final number = digits(mobile);
    if (number.isEmpty) {
      _showError('No mobile number for this patient.');
      return;
    }
    try {
      await launchUrl(Uri.parse('tel:+$number'));
    } catch (e) {
      _showError('Could not start the call: $e');
    }
  }

  static Future<void> whatsApp(String mobile, String message) async {
    final number = digits(mobile);
    if (number.isEmpty) {
      _showError('No mobile number for this patient.');
      return;
    }
    final uri = Uri.parse(
      'https://wa.me/$number?text=${Uri.encodeComponent(message)}',
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      _showError('Could not open WhatsApp: $e');
    }
  }

  /// Google Maps directions to the home-visit pin, or to the address text.
  static Future<void> directions(BookingsModel booking) async {
    final latLong = (booking.latLong ?? '').trim();
    final parts = latLong.split(LAT_LONG_SEPRATOR);
    String destination = '';
    if (parts.length >= 2 &&
        parts[0].trim().isNotEmpty &&
        parts[1].trim().isNotEmpty) {
      destination = '${parts[0].trim()},${parts[1].trim()}';
    } else {
      destination = (booking.address ?? '').trim();
    }
    if (destination.isEmpty) {
      _showError('No address saved for this booking.');
      return;
    }
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination='
      '${Uri.encodeComponent(destination)}',
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      _showError('Could not open maps: $e');
    }
  }

  static Future<void> openMeet(BookingsModel booking) async {
    final url = (booking.meetingUrl ?? '').trim();
    if (url.isEmpty) {
      _showError('No Meet link yet. Open the booking to create one.');
      return;
    }
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      _showError('Could not open the Meet link: $e');
    }
  }
}

/// The project's snackbar helpers are an extension on `void`; static code
/// has no implicit receiver, so call the extension explicitly.
void _showError(String message) =>
    ViewExtensions(null).showErrorSnackbar(message);

/// Shown when the signed-in doctor has no `doctor` row linked yet.
Widget doctorNotLinkedNotice() {
  return Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.warningLight,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.warning),
    ),
    child: Text(
      'Your doctor profile is not linked to this account yet. '
      'Please ask the admin to link it.',
      style: GoogleFonts.inter(
        textStyle: const TextStyle(fontSize: 13, color: AppColors.warningDark),
      ),
    ),
  );
}
