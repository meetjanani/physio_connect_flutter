import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:physio_connect/model/bookings_model.dart';
import 'package:physio_connect/ui/booking_history/booking_history_controller.dart';
import 'package:physio_connect/ui/doctors/doctor_avatar.dart';

import '../../route/route_module.dart';
import '../../services/online_session.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/constants.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/units_extensions.dart';
import 'online_session_actions.dart';

class SessionBookingCard extends StatefulWidget {
  final BookingsModel appointment;

  const SessionBookingCard(this.appointment, {super.key});

  @override
  State<SessionBookingCard> createState() => _SessionBookingCardState();
}

class _SessionBookingCardState extends State<SessionBookingCard> {
  late BookingHistoryController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.find<BookingHistoryController>();
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = controller.isAdmin.value;
    final isDoctor = !isAdmin && isDoctorTypeUser(controller.userModelSupabase);
    final sessionType = widget.appointment.safeSessionType();
    final patient = widget.appointment.safePatient();
    final doctor = widget.appointment.safeDoctor();
    final timeslot = widget.appointment.safeTimeslot();
    final showDoctorPerson = !isAdmin && !isDoctor;
    final primaryName = showDoctorPerson
        ? ((doctor.name ?? '').trim().isNotEmpty
              ? doctor.name!.trim()
              : 'Physiotherapist')
        : ((patient.name ?? '').trim().isNotEmpty
              ? patient.name!.trim()
              : 'Unknown Patient');
    final secondaryInfo = showDoctorPerson
        ? ((doctor.degree ?? '').trim().isNotEmpty
              ? doctor.degree!.trim()
              : 'Physiotherapist')
        : ((patient.mobileNumber ?? '').trim().isNotEmpty
              ? patient.mobileNumber!.trim()
              : 'No phone');
    final secondaryIcon =
        showDoctorPerson ? Icons.medical_information_outlined : Icons.phone;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowLight,
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
        border: Border.all(color: AppColors.medicalBlueLight, width: 1),
      ),
      child: Column(
        children: [
          // Appointment time header
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.medicalBlueLight,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.access_time,
                  color: AppColors.medicalBlueDark,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "${timeslot.time} · ${formatDateAndMonth(widget.appointment.bookingDate)} · ${formatDateToWeekday(widget.appointment.bookingDate)}",
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      textStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.medicalBlueDark,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.medicalBlue,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    sessionType.duration,
                    style: GoogleFonts.inter(
                      textStyle: TextStyle(
                        fontSize: 12,
                        color: AppColors.textOnDark,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Patient details
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Patients see the doctor's photo (initials while it loads or
                // if there is none); doctors/admins see the patient's initials.
                if (showDoctorPerson)
                  DoctorAvatar(doctor: doctor, size: 48, borderRadius: 24)
                else
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: AppColors.medicalBlueLight,
                    child: Text(
                      doctorInitials(primaryName),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.medicalBlueDark,
                      ),
                    ),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              primaryName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                textStyle: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _getStatusColor(
                                widget.appointment.bookingStatus,
                              ).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _getStatusColor(
                                  widget.appointment.bookingStatus,
                                ).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Text(
                              _formatStatus(widget.appointment.bookingStatus),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                textStyle: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: _getStatusColor(
                                    widget.appointment.bookingStatus,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (isAdmin) _buildAdminDoctorLine(),
                      const SizedBox(height: 4),
                      Text(
                        sessionType.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          textStyle: TextStyle(
                            fontSize: 14,
                            color: AppColors.medicalBlue,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            secondaryIcon,
                            size: 14,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              secondaryInfo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                textStyle: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (isAdmin) _buildAdminPaymentLine(),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (widget.appointment.isOnlineSession)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: OnlineSessionActions(
                booking: widget.appointment,
                isDoctor:
                    !isAdmin && isDoctorTypeUser(controller.userModelSupabase),
                compact: true,
                onChanged: () {
                  if (mounted) setState(() {});
                },
              ),
            ),

          // Actions
          Container(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(16),
                bottomRight: Radius.circular(16),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Expanded(
                  child: _buildActionButton(
                    label: "View Details",
                    icon: Icons.visibility,
                    color: AppColors.medicalBlue,
                    onTap: () {
                      final bookingController =
                          Get.find<BookingHistoryController>();
                      bookingController.selectedAppointment.value =
                          widget.appointment;
                      Get.toNamed(
                        AppPage.bookingDetailFor(widget.appointment.id),
                        arguments: widget.appointment,
                      )?.then((value) {
                        if (mounted) setState(() {});
                      });
                    },
                    onLongPress: () {},
                  ),
                ),
                if (isAdmin)
                  Expanded(
                    child: _buildActionButton(
                      label: "WhatsApp Patient",
                      icon: Icons.chat_outlined,
                      color: AppColors.wellnessGreen,
                      onTap: () => _openWhatsApp(patient.mobileNumber),
                      onLongPress: () => _openDialer(patient.mobileNumber),
                    ),
                  ),
                if (isAdmin)
                  Expanded(
                    child: _buildActionButton(
                      label: "Call Patient",
                      icon: Icons.call,
                      color: AppColors.medicalBlueDark,
                      onTap: () => _openDialer(patient.mobileNumber),
                      onLongPress: () => _openDialer(patient.mobileNumber),
                    ),
                  ),
                if (isDoctor)
                  Expanded(
                    child: _buildActionButton(
                      label: "Call Patient",
                      icon: Icons.call,
                      color: AppColors.wellnessGreen,
                      onLongPress: () => _openDialer(patient.mobileNumber),
                      onTap: () =>
                          OnlineSession.launchWhatsApp(patient.mobileNumber),
                    ),
                  ),
                if (!isAdmin && !isDoctor)
                  Expanded(
                    child: _buildActionButton(
                      label: "Call Doctor",
                      icon: Icons.call,
                      color: AppColors.wellnessGreen,
                      onTap: () async {
                        controller.selectedAppointment.value = widget.appointment;
                        controller.sendReminderNotification();
                      },
                      onLongPress: () async {
                        controller.selectedAppointment.value = widget.appointment;
                        controller.sendReminderNotification();
                      },
                    ),
                  ),
                /*if (isDoctorTypeUser(controller.userModelSupabase))
                  Expanded(
                    child: _buildActionButton(
                      label: "Add Notes",
                      icon: Icons.note_add,
                      color: AppColors.therapyPurple,
                      onTap: () {
                        showHtmlEditorForDoctorNote(
                          context: Get.context!,
                          initialHtml: widget.appointment.doctorNotes ?? "",
                          onSave: (String updatedHtml) async {
                            widget.appointment.doctorNotes = updatedHtml;
                            await controller.updateDoctorNote(widget.appointment);
                            setState(() {});
                          },
                          title: "Edit Doctor's Note",
                        );
                      },
                      onLongPress: () {},
                    ),
                  ),*/
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Admin: "Dr. Name → Patient" context line.
  Widget _buildAdminDoctorLine() {
    final doctorName = (widget.appointment.safeDoctor().name ?? '').trim();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          const Icon(
            Icons.medical_services_outlined,
            size: 14,
            color: AppColors.therapyPurpleDark,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              doctorName.isEmpty
                  ? 'Doctor #${widget.appointment.doctorId}'
                  : doctorName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.therapyPurpleDark,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Admin: "₹800 · Fee ₹120 · Paid".
  Widget _buildAdminPaymentLine() {
    final booking = widget.appointment;
    final paid =
        AdminSupabaseController.isPaid(booking) &&
        !AdminSupabaseController.isRefunded(booking);
    final payment = booking.paymentStatus.trim().isEmpty
        ? 'Unpaid'
        : booking.paymentStatus[0].toUpperCase() +
              booking.paymentStatus.substring(1).toLowerCase();
    final parts = <String>['₹${booking.price}'];
    if (paid) {
      parts.add(
        'Fee ₹${AdminSupabaseController.platformFeeFor(booking).toStringAsFixed(0)}',
      );
    }
    parts.add(payment);
    final transfer = (booking.transferStatus ?? '').trim();
    if (paid && transfer.isNotEmpty) parts.add('Payout: $transfer');
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            Icons.payments_outlined,
            size: 14,
            color: paid ? AppColors.wellnessGreenDark : AppColors.textMuted,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              parts.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: paid
                      ? AppColors.wellnessGreenDark
                      : AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _digitsOnly(String? phone) =>
      (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');

  Future<void> _openWhatsApp(String? phone) async {
    final digits = _digitsOnly(phone);
    if (digits.isEmpty) return;
    final whatsappUrl = Uri.parse("https://wa.me/$digits");
    if (await canLaunchUrl(whatsappUrl)) {
      await launchUrl(whatsappUrl, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openDialer(String? phone) async {
    final number = (phone ?? '').replaceAll(' ', '').trim();
    if (number.isEmpty) return;
    final uri = Uri(scheme: 'tel', path: number);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    required VoidCallback onLongPress,
  }) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 84),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    fontSize: 12,
                    color: color,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _normalizeStatus(String status) =>
      status.toLowerCase().replaceAll(RegExp(r'[-_\s]'), '');

  String _formatStatus(String status) {
    switch (_normalizeStatus(status)) {
      case 'confirmed':
      case 'booked':
        return 'Upcoming';
      case 'pending':
        return 'Pending';
      case 'completed':
        return 'Completed';
      case 'cancelled':
      case 'canceled':
        return 'Cancelled';
      case 'noshow':
        return 'No Show';
      case 'refunded':
        return 'Refunded';
      default:
        return status.isNotEmpty
            ? status[0].toUpperCase() + status.substring(1)
            : 'Unknown';
    }
  }

  Color _getStatusColor(String status) {
    switch (_normalizeStatus(status)) {
      case 'confirmed':
      case 'booked':
        return AppColors.wellnessGreen;
      case 'pending':
        return AppColors.warning;
      case 'completed':
        return AppColors.medicalBlue;
      case 'cancelled':
      case 'canceled':
        return AppColors.error;
      case 'noshow':
      case 'refunded':
        return AppColors.warning;
      default:
        return AppColors.textMuted;
    }
  }
}
