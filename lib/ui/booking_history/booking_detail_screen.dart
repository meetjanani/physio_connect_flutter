// lib/ui/booking/history/booking_detail_screen.dart
import 'package:flutter/material.dart';
import 'package:physio_connect/utils/app_network_image.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/custom_widget/time_slot_chip_grid.dart';
import 'package:physio_connect/model/bookings_model.dart';
import 'package:physio_connect/model/time_slots_model.dart';
import 'package:physio_connect/services/letter_head_service.dart';
import 'package:physio_connect/ui/booking_history/show_html_editor_for_doctor_note.dart';
import 'package:physio_connect/utils/common_appbar.dart';
import 'package:physio_connect/utils/theme/app_colors.dart';
import 'package:physio_connect/utils/view_extension.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/invoice_service.dart';
import '../../services/booking_payment_flow.dart';
import '../../services/razorpay_checkout.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../admin/admin_widgets.dart';
import '../../utils/constants.dart';
import '../../utils/enum.dart';
import 'booking_history_controller.dart';
import '../../route/route_module.dart';
import 'online_session_actions.dart';

class BookingDetailScreen extends StatefulWidget {
  BookingDetailScreen({Key? key, this.initialAppointment}) : super(key: key);

  /// Booking to show. Falls back to `Get.arguments` (in-app navigation).
  final BookingsModel? initialAppointment;

  @override
  State<BookingDetailScreen> createState() => _BookingDetailScreenState();
}

class _BookingDetailScreenState extends State<BookingDetailScreen> {
  final BookingHistoryController controller =
      Get.isRegistered<BookingHistoryController>()
      ? Get.find<BookingHistoryController>()
      : Get.put(BookingHistoryController());

  late final BookingsModel appointment =
      widget.initialAppointment ?? Get.arguments as BookingsModel;
  int _refundLongPressCount = 0;
  bool _refundUnlocked = false;
  bool _isReleasingDoctorPayment = false;
  bool _isUpdatingAppointmentStatus = false;
  List<int> _payingBookingIds = [];
  Future<List<BookingsModel>>? _bulkAppointmentsFuture;
  late final BookingPaymentFlow _payment;

  @override
  void initState() {
    super.initState();
    // Opened from a URL or an admin list: the shared controller may not hold
    // this booking yet.
    if (controller.selectedAppointment.value?.id != appointment.id) {
      controller.selectedAppointment.value = appointment;
    }
    _payment = BookingPaymentFlow(
      bookingIds: () {
        final current = controller.selectedAppointment.value ?? appointment;
        return _payingBookingIds.isEmpty ? [current.id] : _payingBookingIds;
      },
      userId: () {
        final bookingUser =
            (controller.selectedAppointment.value ?? appointment).userId;
        if (bookingUser > 0) return bookingUser;
        return controller.userModelSupabase?.id ?? 0;
      },
      onPaid: _onPaid,
      onVerifyFailed: () async {
        final current = controller.selectedAppointment.value ?? appointment;
        await _refreshAppointment(current.id);
      },
      onCheckoutFailed: _onCheckoutFailed,
      // Pay-again is for an existing booking. Never delete it on cancel.
      deleteDraftsIfNoPaymentId: false,
    );
  }

  @override
  void dispose() {
    _payment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar("Appointment Details", isBackButtonVisible: true),
      body: SafeArea(
        child: Obx(
          () => controller.isLoading.value
              ? Center(
                  child: CircularProgressIndicator(
                    color: AppColors.medicalBlue,
                  ),
                )
              : controller.selectedAppointment.value == null
              ? _buildErrorState()
              : _buildDetailsContent(context),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline,
            size: 64,
            color: AppColors.error.withOpacity(0.7),
          ),
          SizedBox(height: 16),
          Text(
            'Appointment not found',
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          SizedBox(height: 8),
          Text(
            "The appointment you're looking for does not exist",
            style: GoogleFonts.inter(
              textStyle: TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
          ),
          SizedBox(height: 24),
          ElevatedButton(
            onPressed: () => Get.back(),
            child: Text('Go Back'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.medicalBlue,
              foregroundColor: AppColors.textOnDark,
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsContent(BuildContext context) {
    final appointment = controller.selectedAppointment.value!;
    final isAppointmentRefunded =
        appointment.razorpayRefundId?.trim().isNotEmpty == true ||
        appointment.paymentStatus.toLowerCase() == 'refunded';
    final dateFormatter = DateFormat('EEEE, MMMM d, yyyy');
    // A malformed bookingDate must not break the page.
    final dateObj = DateTime.tryParse(appointment.bookingDate.trim());
    final dateText = dateObj == null
        ? appointment.bookingDate
        : dateFormatter.format(dateObj);
    final sessionType = appointment.safeSessionType();

    return SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStatusBanner(appointment, isAppointmentRefunded),

          SizedBox(height: 24),

          // Appointment info
          Text(
            'Appointment Details',
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          SizedBox(height: 16),
          if (appointment.paymentStatus.toLowerCase() == 'refunded')
            _buildRefundNotice(appointment),
          if (appointment.paymentStatus.toLowerCase() == 'refunded')
            SizedBox(height: 12),
          _buildInfoCard([
            _buildInfoRow('Date', dateText, () {}, Icons.calendar_today),
            _buildInfoRow(
              'Time',
              appointment.safeTimeslot().time,
              () {},
              Icons.access_time,
            ),
            _buildInfoRow(
              'Duration',
              sessionType.duration,
              () {},
              Icons.timelapse,
            ),
            if (appointment.isOnlineSession)
              _buildInfoRow(
                'Session',
                'Online · Google Meet',
                () {},
                Icons.videocam_outlined,
              )
            else
              _buildInfoRow('Address', appointment.address ?? 'N/A', () async {
                final latLong = appointment.latLong?.trim() ?? '';
                final latLongPoint = latLong.split(LAT_LONG_SEPRATOR);
                final hasCoords = latLongPoint.length >= 2 &&
                    latLongPoint[0].trim().isNotEmpty &&
                    latLongPoint[1].trim().isNotEmpty;
                final uri = hasCoords
                    ? Uri.parse(
                        'https://www.google.com/maps/dir/?api=1&destination=${latLongPoint[0].trim()},${latLongPoint[1].trim()}&travelmode=driving',
                      )
                    : (appointment.address?.trim().isNotEmpty == true
                          ? Uri.parse(
                              'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(appointment.address!.trim())}',
                            )
                          : null);
                if (uri == null) {
                  showErrorSnackbar(
                    'Location coordinates are not available for this address.',
                  );
                  return;
                }
                try {
                  await launchUrl(uri);
                } catch (e) {
                  showErrorSnackbar(
                    'Could not open the map: ${e.toString()}',
                  );
                }
              }, Icons.location_pin),
            if (appointment.isOnlineSession &&
                (appointment.guestEmail ?? '').trim().isNotEmpty)
              _buildInfoRow(
                'Invite email',
                appointment.guestEmail!.trim(),
                () {},
                Icons.email_outlined,
              ),
            _buildInfoRow(
              'Session Type',
              "${sessionType.name}\n\n${sessionType.description}",
              () {},
              Icons.healing,
            ),
          ]),

          SizedBox(height: 24),

          // Admin sees both sides of the booking.
          if (controller.isAdmin.value) ...[
            Text(
              'Patient',
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            SizedBox(height: 16),
            _buildAdminPatientCard(appointment),
            SizedBox(height: 24),
          ],

          // Therapist info
          Text(
            controller.isDoctor.value ? 'Patient' : 'Therapist',
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          SizedBox(height: 16),
          _buildTherapistCard(appointment),

          if (appointment.isOnlineSession) ...[
            SizedBox(height: 16),
            OnlineSessionActions(
              booking: appointment,
              // Admin gets the doctor tools: Create Meet / Paste link.
              isDoctor: controller.isDoctor.value || controller.isAdmin.value,
              onChanged: () async {
                await _refreshAppointment(appointment.id);
              },
            ),
          ],

          SizedBox(height: 24),

          // Payment info
          Text(
            'Payment Information',
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          SizedBox(height: 16),
          _buildInfoCard([
            _buildInfoRow(
              'Amount',
              '₹${appointment.price.toStringAsFixed(0)}',
              () {},
              Icons.payments,
              valueColor: AppColors.medicalBlueDark,
              valueBold: true,
            ),
            _buildInfoRow(
              'Status',
              _getPaymentStatusText(appointment.paymentStatus),
              () {},
              appointment.paymentStatus.toLowerCase() == 'refunded'
                  ? Icons.replay
                  : Icons.check_circle,
              valueColor: _getPaymentStatusColor(appointment.paymentStatus),
              valueBold: true,
            ),
            /* if (appointment.paymentId?.isNotEmpty == true)
              _buildInfoRow(
                'Payment Reference',
                appointment.paymentId ?? 'N/A',
                () {},
                Icons.receipt_long,
                valueStyle: TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                  fontFamily: 'monospace',
                ),
              ),
            if (appointment.orderId?.isNotEmpty == true)
              _buildInfoRow(
                'Order ID',
                appointment.orderId!,
                () {},
                Icons.shopping_bag_outlined,
                valueStyle: _referenceTextStyle,
              ),*/
            if (appointment.paymentVerifiedAt?.isNotEmpty == true)
              _buildInfoRow(
                'Payment Date',
                _formatDateTime(appointment.paymentVerifiedAt!),
                () {},
                Icons.event_available,
              ),
            /*if (appointment.paymentFailureReason?.trim().isNotEmpty == true)
              _buildInfoRow(
                'Failure reason',
                appointment.paymentFailureReason!,
                () {},
                Icons.error_outline,
                valueColor: AppColors.error,
              ),*/
            if (appointment.paymentStatus.toLowerCase() == 'refunded') ...[
              _buildInfoRow(
                'Refunded Amount',
                '₹${appointment.price.toStringAsFixed(0)}',
                () {},
                Icons.currency_exchange,
                valueColor: AppColors.warningDark,
                valueBold: true,
              ),
              if (appointment.razorpayRefundId?.isNotEmpty == true)
                _buildInfoRow(
                  'Refund Reference',
                  appointment.razorpayRefundId!,
                  () {},
                  Icons.receipt_long,
                  valueStyle: _referenceTextStyle,
                ),
            ],
            if (appointment.transferStatus?.isNotEmpty == true)
              _buildInfoRow(
                'Doctor Payout',
                _getTransferStatusText(appointment.transferStatus!),
                () {},
                Icons.event_available,
              ),
            if (controller.isAdmin.value) ..._buildAdminPaymentRows(appointment),
          ]),

          SizedBox(height: 24),

          // Notes
          Text(
            'Doctor\'s Notes',
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          SizedBox(height: 16),
          _buildNotesCard(appointment),
          SizedBox(height: 24),
          ..._buildAppointmentActions(context, appointment),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(
    BookingsModel appointment,
    bool isAppointmentRefunded,
  ) {
    final status = isAppointmentRefunded
        ? BookingStatus.refunded.name
        : appointment.bookingStatus;
    if ((controller.isDoctor.value || controller.isAdmin.value) &&
        !isAppointmentRefunded) {
      return _buildDoctorStatusBanner(appointment, status);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: _getStatusColor(status),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(_getStatusIcon(status), color: AppColors.textOnDark),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _getStatusText(status),
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      color: AppColors.textOnDark,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _getStatusDescription(status),
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      color: AppColors.textOnDark.withOpacity(0.9),
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDoctorStatusBanner(BookingsModel appointment, String status) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _getStatusColor(status),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.textOnDark.withOpacity(0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(
              _getStatusIcon(status),
              color: AppColors.textOnDark,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _getStatusText(status),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      color: AppColors.textOnDark,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _isAppointmentDateReached(appointment.bookingDate)
                      ? 'Update appointment status'
                      : 'Outcome statuses unlock on appointment day',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      color: AppColors.textOnDark.withOpacity(0.9),
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _isUpdatingAppointmentStatus
              // Same chip footprint as "Change", so the banner doesn't jump
              // and the bare spinner no longer looks like an empty radio.
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.textOnDark.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.textOnDark,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Saving…',
                        style: GoogleFonts.inter(
                          textStyle: const TextStyle(
                            color: AppColors.textOnDark,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : PopupMenuButton<String>(
                  tooltip: 'Change appointment status',
                  padding: EdgeInsets.zero,
                  onSelected: (value) =>
                      _updateDoctorAppointmentStatus(appointment, value),
                  itemBuilder: (context) =>
                      [
                        BookingStatus.pending.name,
                        BookingStatus.confirmed.name,
                        BookingStatus.completed.name,
                        BookingStatus.cancelled.name,
                        BookingStatus.noShow.name,
                      ].map((value) {
                        final isOutcomeStatus =
                            value == BookingStatus.completed.name ||
                            value == BookingStatus.noShow.name;
                        final isEnabled =
                            !isOutcomeStatus ||
                            _isAppointmentDateReached(appointment.bookingDate);
                        final isCurrent =
                            value.toLowerCase() == status.toLowerCase();
                        return PopupMenuItem<String>(
                          value: value,
                          enabled: isEnabled,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _getStatusText(value),
                                  style: isCurrent
                                      ? const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        )
                                      : null,
                                ),
                              ),
                              if (isCurrent)
                                const Icon(
                                  Icons.check_rounded,
                                  size: 18,
                                  color: AppColors.medicalBlue,
                                )
                              else if (!isEnabled)
                                const Icon(Icons.lock_outline, size: 16),
                            ],
                          ),
                        );
                      }).toList(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.textOnDark.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.edit_outlined,
                          color: AppColors.textOnDark,
                          size: 15,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Change',
                          style: GoogleFonts.inter(
                            textStyle: const TextStyle(
                              color: AppColors.textOnDark,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  bool _isAppointmentDateReached(String bookingDate) {
    final appointmentDate = DateTime.tryParse(bookingDate);
    if (appointmentDate == null) return false;

    final now = DateTime.now();
    final appointmentDay = DateTime(
      appointmentDate.year,
      appointmentDate.month,
      appointmentDate.day,
    );
    final today = DateTime(now.year, now.month, now.day);
    return !today.isBefore(appointmentDay);
  }

  Future<void> _updateDoctorAppointmentStatus(
    BookingsModel appointment,
    String newStatus,
  ) async {
    var oldStatus = appointment.bookingStatus.toLowerCase();
    if (_isUpdatingAppointmentStatus ||
        newStatus == appointment.bookingStatus.toLowerCase()) {
      return;
    }
    if (controller.isAdmin.value) {
      final confirmed = await adminConfirm(
        title: 'Change status?',
        message:
            'Change this booking from "${_getStatusText(oldStatus)}" to '
            '"${_getStatusText(newStatus)}"? The patient and the doctor are '
            'notified.',
        confirmLabel: 'Change Status',
      );
      if (!confirmed || !mounted) return;
    }

    setState(() {
      _isUpdatingAppointmentStatus = true;
      appointment.bookingStatus = newStatus;
    });
    try {
      await controller.updateAppointmentStatus(appointment, oldStatus);
    } catch (error) {
      if (mounted) {
        setState(() => appointment.bookingStatus = oldStatus);
      }
      showErrorSnackbar('Could not update appointment status: $error');
    } finally {
      if (mounted) {
        setState(() => _isUpdatingAppointmentStatus = false);
      }
    }
  }

  List<Widget> _buildAppointmentActions(
    BuildContext context,
    BookingsModel appointment,
  ) {
    if (controller.isAdmin.value) {
      return _buildAdminActions(context, appointment);
    }
    return controller.isDoctor.value
        ? _buildDoctorActions(context, appointment)
        : _buildPatientActions(context, appointment);
  }

  /// Admin tools: payment check, reschedule, fund release and invoice.
  /// Never the patient-only Pay now / Rate / Call Doctor actions.
  List<Widget> _buildAdminActions(
    BuildContext context,
    BookingsModel appointment,
  ) {
    return [
      _buildAdminPaymentCheckButton(appointment),
      _buildRescheduleButton(context, appointment),
      _buildDoctorFundReleaseButton(appointment),
      _buildInvoiceButton(context, appointment),
    ];
  }

  bool _isCheckingPayment = false;

  /// Admin: ask Razorpay (through verify-razorpay-payment) whether an
  /// unconfirmed order was actually paid.
  Widget _buildAdminPaymentCheckButton(BookingsModel appointment) {
    final payment = AdminSupabaseController.normalizeStatus(
      appointment.paymentStatus,
    );
    final canCheck =
        (appointment.orderId ?? '').trim().isNotEmpty &&
        payment != 'paid' &&
        payment != 'refunded';
    if (!canCheck) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: OutlinedButton.icon(
        onPressed: _isCheckingPayment
            ? null
            : () => _checkPaymentAsAdmin(appointment),
        icon: _isCheckingPayment
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.verified_outlined),
        label: Text(
          _isCheckingPayment ? 'Checking with Razorpay...' : 'Check Payment Status',
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.medicalBlueDark,
          side: BorderSide(color: AppColors.medicalBlue),
          minimumSize: const Size(double.infinity, 50),
        ),
      ),
    );
  }

  Future<void> _checkPaymentAsAdmin(BookingsModel appointment) async {
    if (_isCheckingPayment) return;
    setState(() => _isCheckingPayment = true);
    try {
      final bookingIds = await _unpaidBookingIds(appointment);
      final status = await controller.supabaseController.checkWebPaymentStatus(
        bookingIds: bookingIds,
        userId: appointment.userId,
        razorpayOrderId: appointment.orderId,
      );
      if (status == 'SUCCESS') {
        showSuccessSnackbar('Razorpay confirmed the payment. Marked paid.');
        await _refreshAppointment(appointment.id);
      } else if (status == 'FAILED') {
        showErrorSnackbar('Razorpay reports this payment as failed.');
      } else {
        showSnackbar(
          'Still pending',
          'Razorpay has no captured payment for this order yet.',
        );
      }
    } catch (e) {
      showErrorSnackbar('Could not check the payment: $e');
    } finally {
      if (mounted) setState(() => _isCheckingPayment = false);
    }
  }

  /// Admin: commission split and payment references.
  List<Widget> _buildAdminPaymentRows(BookingsModel appointment) {
    final paid =
        AdminSupabaseController.isPaid(appointment) &&
        !AdminSupabaseController.isRefunded(appointment);
    final hasTransfer =
        (appointment.razorpayTransferId ?? '').trim().isNotEmpty;
    return [
      if (paid)
        _buildInfoRow(
          'Platform Commission',
          '₹${AdminSupabaseController.platformFeeFor(appointment).toStringAsFixed(2)}',
          () {},
          Icons.account_balance_wallet,
          valueColor: AppColors.medicalBlueDark,
          valueBold: true,
        ),
      if (paid)
        _buildInfoRow(
          'Doctor Share',
          '₹${AdminSupabaseController.doctorShareFor(appointment).toStringAsFixed(2)}',
          () {},
          Icons.medical_services_outlined,
        ),
      if (paid && !hasTransfer)
        _buildInfoRow(
          'Doctor Payout',
          'No Razorpay Route transfer (settle manually)',
          () {},
          Icons.account_balance_outlined,
          valueColor: AppColors.warningDark,
        ),
      if (appointment.orderId?.trim().isNotEmpty == true)
        _buildInfoRow(
          'Order ID',
          appointment.orderId!.trim(),
          () {},
          Icons.shopping_bag_outlined,
          valueStyle: _referenceTextStyle,
        ),
      if (appointment.paymentId?.trim().isNotEmpty == true)
        _buildInfoRow(
          'Payment Reference',
          appointment.paymentId!.trim(),
          () {},
          Icons.receipt_long,
          valueStyle: _referenceTextStyle,
        ),
      if (hasTransfer)
        _buildInfoRow(
          'Transfer Reference',
          appointment.razorpayTransferId!.trim(),
          () {},
          Icons.account_balance_outlined,
          valueStyle: _referenceTextStyle,
        ),
      if (appointment.paymentFailureReason?.trim().isNotEmpty == true)
        _buildInfoRow(
          'Failure reason',
          appointment.paymentFailureReason!.trim(),
          () {},
          Icons.error_outline,
          valueColor: AppColors.error,
        ),
    ];
  }

  /// Admin: patient name and phone with WhatsApp / call shortcuts.
  Widget _buildAdminPatientCard(BookingsModel appointment) {
    final patient = appointment.safePatient();
    final name = (patient.name ?? '').trim();
    final phone = (patient.mobileNumber ?? '').replaceAll(' ', '').trim();
    final digits = phone.replaceAll(RegExp(r'[^0-9]'), '');
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowLight,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: AppColors.medicalBlueLight,
            child: Text(
              name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppColors.medicalBlueDark,
              ),
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Unknown Patient' : name,
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  phone.isEmpty ? 'No phone' : phone,
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      fontSize: 14,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (digits.isNotEmpty)
            IconButton(
              tooltip: 'WhatsApp',
              icon: Icon(Icons.chat_outlined, color: AppColors.wellnessGreen),
              onPressed: () async {
                final uri = Uri.parse('https://wa.me/$digits');
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
            ),
          if (phone.isNotEmpty)
            IconButton(
              tooltip: 'Call',
              icon: Icon(Icons.call, color: AppColors.medicalBlueDark),
              onPressed: () async {
                final uri = Uri(scheme: 'tel', path: phone);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri);
                }
              },
            ),
        ],
      ),
    );
  }

  List<Widget> _buildPatientActions(
    BuildContext context,
    BookingsModel appointment,
  ) {
    return [
      _buildPayAgainButton(appointment),
      _buildRescheduleButton(context, appointment),
      // TODO: Hide Patient Cancel button for now, as it is not implemented yet. Uncomment when implemented.
      // _buildPatientCancelButton(context, appointment),
      _buildPatientRating(appointment),
      _buildInvoiceButton(context, appointment),
    ];
  }

  List<Widget> _buildDoctorActions(
    BuildContext context,
    BookingsModel appointment,
  ) {
    return [
      _buildRescheduleButton(context, appointment),
      _buildDoctorFundReleaseButton(appointment),
      _buildInvoiceButton(context, appointment),
      if (_canIncludeInInvoice(appointment))
        _buildDoctorDocumentButton(
          label: 'Share Invoice',
          onPressed: () => _shareInvoice(context, appointment),
        ),
      _buildRefundAction(context, appointment),
      _buildDoctorDocumentButton(
        label: 'Generate Prescription',
        onPressed: () =>
            Get.toNamed(AppPage.generatePrescription, arguments: appointment),
      ),
      _buildDoctorDocumentButton(
        label: 'Generate Letter Head',
        onPressed: () async {
          final doctor = appointment.aDoctor();
          final file = await LetterHeadService.generateLetterHead(
            doctorName: doctor.name,
            doctorRegNumber: doctor.drRegNumber,
            doctorDegree: doctor.degree,
          );
          await LetterHeadService.openPdf(file);
        },
      ),
    ];
  }

  Widget _buildDoctorDocumentButton({
    required String label,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.description_outlined),
        label: Text(label),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.medicalBlueDark,
          foregroundColor: AppColors.textOnDark,
          minimumSize: const Size(double.infinity, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 2,
        ),
      ),
    );
  }

  Widget _buildRefundAction(BuildContext context, BookingsModel appointment) {
    if (!_canAttemptRefund(appointment)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: _buildRefundButton(context, appointment),
    );
  }

  Widget _buildInfoCard(List<Widget> children) {
    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowLight,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: List.generate(children.length * 2 - 1, (index) {
          if (index.isEven) {
            return children[index ~/ 2];
          } else {
            return Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1),
            );
          }
        }),
      ),
    );
  }

  Widget _buildInfoRow(
    String label,
    String value,
    VoidCallback iconTap,
    IconData icon, {
    Color? valueColor,
    bool valueBold = false,
    TextStyle? valueStyle,
  }) {
    return Row(
      children: [
        Container(
          padding: EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: AppColors.medicalBlueLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: InkWell(
            onTap: iconTap,
            child: Icon(icon, color: AppColors.medicalBlueDark, size: 16),
          ),
        ),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              SizedBox(height: 4),
              Text(
                value,
                style:
                    valueStyle ??
                    GoogleFonts.inter(
                      textStyle: TextStyle(
                        fontSize: 14,
                        color: valueColor ?? AppColors.textPrimary,
                        fontWeight: valueBold
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTherapistCard(BookingsModel appointment) {
    final isDoctorView = controller.isDoctor.value && !controller.isAdmin.value;
    final doctor = appointment.safeDoctor();
    final patient = appointment.safePatient();
    final displayName = isDoctorView
        ? ((patient.name ?? '').trim().isNotEmpty
              ? patient.name!.trim()
              : 'Unknown Patient')
        : (doctor.name ?? '');
    final displaySubtitle = isDoctorView
        ? ((patient.mobileNumber ?? '').trim().isNotEmpty
              ? patient.mobileNumber!.trim()
              : 'No phone')
        : (doctor.degree ?? '');
    final avatarUrl = isDoctorView
        ? controller.therapistsImage
        : (doctor.profilePhotoUrl ?? controller.therapistsImage);

    return Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowLight,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: isDoctorView
                  ? null
                  : () {
                      final doctorId = doctor.id ?? 0;
                      if (doctorId <= 0) return;
                      Get.toNamed(
                        AppPage.doctorProfileFor(doctorId),
                        arguments: {'doctorId': doctorId, 'preview': doctor},
                      );
                    },
              borderRadius: BorderRadius.circular(12),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: AppColors.medicalBlueLight,
                    child: isDoctorView
                        ? Text(
                            displayName.substring(0, 1).toUpperCase(),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: AppColors.medicalBlueDark,
                            ),
                          )
                        : ClipOval(
                            child: AppNetworkImage(
                              imageUrl: avatarUrl,
                              fit: BoxFit.cover,
                              width: 80,
                              height: 80,
                              placeholder: (_) => const Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                              errorWidget: (_) =>
                                  const Icon(Icons.person, color: Colors.white),
                            ),
                          ),
                  ),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayName,
                          style: GoogleFonts.inter(
                            textStyle: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          displaySubtitle,
                          style: GoogleFonts.inter(
                            textStyle: TextStyle(
                              fontSize: 14,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                        if (!isDoctorView)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'View profile',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.medicalBlueDark,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!controller.isAdmin.value)
            ElevatedButton.icon(
              onPressed: () {
                if (!isDoctorView) {
                  showSuccessSnackbar(
                    "Your call request has been sent.\n"
                    "The doctor may call you back within 8 hours.",
                  );
                }
                controller.sendReminderNotification();
              },
              icon: Icon(Icons.call, size: 16),
              label: Text('Call'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.wellnessGreen,
                foregroundColor: AppColors.textOnDark,
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                minimumSize: Size(80, 36),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildNotesCard(BookingsModel appointment) {
    final notes = (appointment.doctorNotes ?? '').trim().isNotEmpty
        ? appointment.doctorNotes!
        : 'No additional notes provided.';
    return InkWell(
      onTap: () {
        if (isDoctorTypeUser(controller.userModelSupabase)) {
          showHtmlEditorForDoctorNote(
            context: Get.context!,
            initialHtml: appointment.doctorNotes ?? "",
            onSave: (String updatedHtml) async {
              appointment.doctorNotes = updatedHtml;
              await controller.updateDoctorNote(appointment);
              if (mounted) setState(() {});
            },
            title: "Edit Doctor's Note",
          );
        }
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          boxShadow: [
            BoxShadow(
              color: AppColors.shadowLight,
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
          border: Border.all(
            color: AppColors.medicalBlue.withOpacity(0.3),
            width: 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.sticky_note_2_outlined,
                  color: AppColors.medicalBlue,
                  size: 20,
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Recommendations & Precautions',
                    style: GoogleFonts.inter(
                      textStyle: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.medicalBlue,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 12),
            HtmlWidget(notes),
          ],
        ),
      ),
    );
  }

  Widget _buildRefundNotice(BookingsModel appointment) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.warning.withOpacity(0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: AppColors.warningDark),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Payment refunded',
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      color: AppColors.warningDark,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  '₹${appointment.price.toStringAsFixed(0)} has been refunded. '
                  'Keep this receipt for your records.',
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      color: AppColors.warningDark,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(String status) {
    switch (_normalizeStatus(status)) {
      case 'pending':
        return AppColors.warning;
      case 'confirmed':
      case 'booked':
        return AppColors.wellnessGreen;
      case 'completed':
        return AppColors.medicalBlue;
      case 'cancelled':
      case 'canceled':
        return AppColors.error;
      case 'refunded':
      case 'noshow':
        return AppColors.warning;
      default:
        return AppColors.textMuted;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (_normalizeStatus(status)) {
      case 'pending':
        return Icons.hourglass_top;
      case 'confirmed':
      case 'booked':
        return Icons.event_available;
      case 'completed':
        return Icons.check_circle;
      case 'cancelled':
      case 'canceled':
        return Icons.cancel;
      case 'refunded':
        return Icons.currency_exchange;
      case 'noshow':
        return Icons.event_busy;
      default:
        return Icons.event_note;
    }
  }

  String _getStatusText(String status) {
    switch (_normalizeStatus(status)) {
      case 'pending':
        return 'Pending Payment';
      case 'confirmed':
      case 'booked':
        return 'Upcoming Appointment';
      case 'completed':
        return 'Completed Session';
      case 'cancelled':
      case 'canceled':
        return 'Cancelled Appointment';
      case 'refunded':
        return 'Refunded Appointment';
      case 'noshow':
        return 'Missed Appointment';
      default:
        return status.capitalize ?? status;
    }
  }

  String _getStatusDescription(String status) {
    switch (_normalizeStatus(status)) {
      case 'pending':
        return 'Complete payment to confirm your session';
      case 'confirmed':
      case 'booked':
        return 'Your session is scheduled and confirmed';
      case 'completed':
        return 'Your session has been successfully completed';
      case 'cancelled':
      case 'canceled':
        return 'This appointment was cancelled';
      case 'refunded':
        return 'This payment has been refunded';
      case 'noshow':
        return 'You did not attend this appointment';
      default:
        return '';
    }
  }

  Color _getPaymentStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'paid':
        return AppColors.wellnessGreen;
      case 'created':
      case 'pending':
        return AppColors.warning;
      case 'refunded':
        return AppColors.warning;
      case 'failed':
        return AppColors.error;
      default:
        return AppColors.textMuted;
    }
  }

  String _getPaymentStatusText(String status) {
    switch (status.toLowerCase()) {
      case 'created':
        return 'Payment Created';
      case 'paid':
        return 'Paid';
      case 'refunded':
        return 'Refunded';
      case 'failed':
        return 'Payment Failed';
      case 'pending':
        return 'Payment Pending';
      default:
        return status.capitalize ?? status;
    }
  }

  /// Razorpay Route transfer to the doctor. It is created on hold at payment
  /// time and released by the doctor after the session.
  String _getTransferStatusText(String status) {
    switch (status.toLowerCase()) {
      case 'created':
      case 'pending':
        return 'On hold until the session is completed';
      case 'processed':
        return 'Processing';
      case 'released':
        return 'Released to doctor';
      case 'failed':
        return 'Transfer failed';
      case 'reversed':
      case 'partially_reversed':
        return 'Reversed';
      default:
        return status.capitalize ?? status;
    }
  }

  String _formatDateTime(String value) {
    final parsed = DateTime.tryParse(value);
    return parsed == null
        ? value
        : DateFormat('dd MMM yyyy, hh:mm a').format(parsed.toLocal());
  }

  TextStyle get _referenceTextStyle => TextStyle(
    fontSize: 12,
    color: AppColors.textMuted,
    fontFamily: 'monospace',
  );

  // TODO: Test Refund properly form doctor & patient side. Refund is only allowed for doctor role, and only within 48 hours of payment verification.
  bool _canAttemptRefund(BookingsModel appointment) {
    if (!controller.isDoctor.value) return false;

    final verifiedAt = DateTime.tryParse(appointment.paymentVerifiedAt ?? '');
    if (verifiedAt == null ||
        verifiedAt.isAfter(DateTime.now()) ||
        DateTime.now().difference(verifiedAt) > const Duration(hours: 48)) {
      return false;
    }

    return appointment.paymentStatus.toLowerCase() == 'paid' &&
        appointment.razorpayRefundId?.trim().isEmpty != false;
  }

  Widget _buildRefundButton(BuildContext context, BookingsModel appointment) {
    final isProcessing = controller.isLoading.value;
    final isEnabled = _refundUnlocked && !isProcessing;

    return GestureDetector(
      onLongPress: isProcessing
          ? null
          : () {
              if (!_canAttemptRefund(appointment)) {
                return;
              }

              setState(() {
                _refundLongPressCount++;
                if (_refundLongPressCount >= 2) {
                  _refundUnlocked = true;
                }
              });

              if (_refundUnlocked) {
                showSuccessSnackbar(
                  'Refund unlocked. Tap the button to continue.',
                );
              } else {
                showSnackbar(
                  'Refund Locked',
                  'Long press once more to enable the refund button.',
                );
              }
            },
      child: ElevatedButton.icon(
        onPressed: isEnabled
            ? () => _confirmAndProcessRefund(context, appointment)
            : null,
        icon: Icon(Icons.currency_exchange),
        label: Text(
          isProcessing
              ? 'Processing Refund...'
              : _refundUnlocked
              ? 'Refund Payment'
              : 'Long Press Twice to Unlock Refund',
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.error,
          disabledBackgroundColor: AppColors.errorLight,
          foregroundColor: AppColors.textOnDark,
          disabledForegroundColor: AppColors.errorDark,
          minimumSize: Size(double.infinity, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndProcessRefund(
    BuildContext context,
    BookingsModel appointment,
  ) async {
    final shouldRefund = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Confirm Refund'),
        content: Text(
          'This payment can only be refunded once. Do you want to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: AppColors.textOnDark,
            ),
            child: Text('Refund Payment'),
          ),
        ],
      ),
    );

    if (shouldRefund != true || !_canAttemptRefund(appointment)) {
      return;
    }

    var oldStatus = appointment.bookingStatus.toLowerCase();
    final result = await controller.processRefundForPatient(
      appointment.id.toString(),
      appointment.doctorId.toString(),
    );

    if (result.success && result.refundId?.trim().isNotEmpty == true) {
      setState(() {
        appointment.razorpayRefundId = result.refundId;
        appointment.paymentStatus = 'refunded';
        appointment.bookingStatus = 'refunded';
        _refundUnlocked = false;
        _refundLongPressCount = 0;
      });
      await controller.updateAppointmentStatus(appointment, oldStatus);
    }
  }

  Widget _buildInvoiceButton(BuildContext context, BookingsModel appointment) {
    if (!_canIncludeInInvoice(appointment)) return const SizedBox.shrink();

    return Column(
      children: [
        SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: () => _generateInvoice(context, appointment),
          icon: Icon(Icons.receipt_long),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.medicalBlue,
            foregroundColor: AppColors.textOnDark,
            minimumSize: Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 2,
          ),
          label: Text('Generate Invoice'),
        ),
        SizedBox(height: 16),
      ],
    );
  }

  Widget _buildDoctorFundReleaseButton(BookingsModel appointment) {
    final canRelease =
        (controller.isDoctor.value || controller.isAdmin.value) &&
        appointment.bookingStatus.toLowerCase() ==
            BookingStatus.completed.name &&
        appointment.transferStatus?.toLowerCase() != 'released';
    if (!canRelease) return const SizedBox.shrink();

    return Column(
      children: [
        SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: _isReleasingDoctorPayment
              ? null
              : () => _releaseDoctorPayment(appointment),
          icon: _isReleasingDoctorPayment
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.textOnDark,
                  ),
                )
              : Icon(Icons.account_balance),
          label: Text(
            _isReleasingDoctorPayment
                ? 'Releasing Doctor Funds...'
                : 'Doctor Fund Release',
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.wellnessGreen,
            foregroundColor: AppColors.textOnDark,
            minimumSize: Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        SizedBox(height: 16),
      ],
    );
  }

  Future<void> _releaseDoctorPayment(BookingsModel appointment) async {
    if (_isReleasingDoctorPayment) return;

    setState(() => _isReleasingDoctorPayment = true);
    try {
      final bookings = await _getAppointmentGroup(appointment);
      final bookingIds = bookings.map((booking) => booking.id).toList();
      if (bookingIds.isEmpty) {
        showErrorSnackbar('No bookings were found for this appointment group.');
        return;
      }

      final shouldRelease = await Get.dialog<bool>(
        AlertDialog(
          title: Text('Release Doctor Funds'),
          content: Text(
            'Release funds for ${bookingIds.length == 1 ? 'this appointment' : 'these ${bookingIds.length} appointments'}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: false),
              child: Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Get.back(result: true),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.wellnessGreen,
                foregroundColor: AppColors.textOnDark,
              ),
              child: Text('Release Funds'),
            ),
          ],
        ),
      );
      if (shouldRelease != true) return;

      final released = await controller.supabaseController.releaseDoctorPayment(
        bookingIds: bookingIds,
        doctorId: appointment.doctorId,
      );
      if (!released) return;

      appointment.transferStatus = 'released';
      controller.selectedAppointment.value = appointment;
      await _refreshAppointment(appointment.id);
    } catch (e) {
      showErrorSnackbar('Failed to release doctor funds: $e');
    } finally {
      if (mounted) {
        setState(() => _isReleasingDoctorPayment = false);
      }
    }
  }

  Widget _buildRescheduleButton(
    BuildContext context,
    BookingsModel appointment,
  ) {
    final canRescheduleUserRoleWise =
        (controller.isDoctor.value || controller.isAdmin.value)
        ? true
        : _isAfterToday(appointment.bookingDate);
    final canReschedule =
        appointment.paymentStatus.toLowerCase() == PaymentStatus.paid.name &&
        appointment.bookingStatus.toLowerCase() ==
            BookingStatus.confirmed.name &&
        canRescheduleUserRoleWise;
    if (!canReschedule) return const SizedBox.shrink();

    return Column(
      children: [
        SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _showRescheduleDialog(context, appointment),
            icon: Icon(Icons.edit_calendar),
            label: Text('Reschedule'),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.symmetric(vertical: 12),
              side: BorderSide(color: AppColors.medicalBlue),
              foregroundColor: AppColors.medicalBlue,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showRescheduleDialog(
    BuildContext context,
    BookingsModel appointment,
  ) async {
    final currentDate =
        DateTime.tryParse(appointment.bookingDate) ?? DateTime.now();
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    DateTime selectedDate = currentDate.isBefore(todayDate)
        ? todayDate
        : currentDate;
    TimeSlotModel? selectedSlot;
    try {
      selectedSlot = appointment.aTimeslot();
    } catch (_) {}
    final currentSlotId = selectedSlot?.id ?? appointment.timeSlotId;
    List<TimeSlotModel> slots = const [];
    var loadingSlots = true;
    Object? slotsError;
    var slotsRequestId = 0;
    var didKickoffLoad = false;

    final result = await showDialog<_ReschedulePick>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> loadSlots(DateTime date) async {
              final requestId = ++slotsRequestId;
              setDialogState(() {
                loadingSlots = true;
                slotsError = null;
              });
              try {
                final loaded = await controller.loadRescheduleSlots(
                  appointment: appointment,
                  date: date,
                );
                if (requestId != slotsRequestId) return;
                TimeSlotModel? nextSelected;
                if (selectedSlot != null) {
                  nextSelected = loaded.cast<TimeSlotModel?>().firstWhere(
                    (s) =>
                        s?.id == selectedSlot!.id && !(s?.isBooked ?? true),
                    orElse: () => null,
                  );
                }
                setDialogState(() {
                  slots = loaded;
                  selectedSlot = nextSelected;
                  loadingSlots = false;
                });
              } catch (e) {
                if (requestId != slotsRequestId) return;
                setDialogState(() {
                  slots = const [];
                  selectedSlot = null;
                  loadingSlots = false;
                  slotsError = e;
                });
              }
            }

            if (!didKickoffLoad) {
              didKickoffLoad = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                loadSlots(selectedDate);
              });
            }

            final dateChanged = DateFormat('yyyy-MM-dd').format(selectedDate) !=
                DateFormat('yyyy-MM-dd').format(currentDate);
            final slotChanged = selectedSlot != null &&
                selectedSlot!.id != currentSlotId;
            final canConfirm = !loadingSlots &&
                selectedSlot != null &&
                !(selectedSlot!.isBooked ?? false) &&
                (dateChanged || slotChanged);

            return AlertDialog(
              title: Text(
                'Reschedule Appointment',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pick a new date, then choose an available time slot. Occupied slots are shown in red and cannot be selected.',
                        style: GoogleFonts.inter(fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.warningLight,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.warning.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: AppColors.warningDark,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Date and time will be updated for this appointment only.',
                                style: GoogleFonts.inter(
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.warningDark,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Date',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: dialogContext,
                            initialDate: selectedDate.isBefore(todayDate)
                                ? todayDate
                                : selectedDate,
                            firstDate: todayDate,
                            lastDate: todayDate.add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setDialogState(() {
                              selectedDate = picked;
                              loadingSlots = true;
                              slots = const [];
                            });
                            await loadSlots(picked);
                          }
                        },
                        icon: const Icon(Icons.calendar_month),
                        label: Text(
                          DateFormat('EEEE, MMMM d, yyyy').format(selectedDate),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Time slot',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (loadingSlots)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.medicalBlue,
                            ),
                          ),
                        )
                      else if (slotsError != null)
                        Text(
                          'Could not load time slots. Try another date.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: AppColors.errorDark,
                          ),
                        )
                      else if (slots.isEmpty)
                        Text(
                          'No time slots for this date.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        )
                      else
                        TimeSlotChipGrid(
                          slots: slots,
                          selectedId: selectedSlot?.id,
                          onSelect: (slot) {
                            setDialogState(() => selectedSlot = slot);
                          },
                        ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: canConfirm
                      ? () => Navigator.pop(
                            dialogContext,
                            _ReschedulePick(
                              date: selectedDate,
                              slot: selectedSlot!,
                            ),
                          )
                      : null,
                  child: const Text('Confirm'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null) {
      await controller.rescheduleAppointment(
        appointment,
        result.date,
        result.slot,
      );
      if (mounted) {
        setState(() {});
      }
    }
  }

  Widget _buildPayAgainButton(BookingsModel appointment) {
    if (!_canPayAgain(appointment)) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Obx(
        () => ElevatedButton(
          onPressed: _payment.isBusy.value
              ? null
              : () => _payAgain(appointment),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.medicalBlue,
            foregroundColor: AppColors.textOnDark,
            minimumSize: Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 2,
          ),
          child: Text(
            _payment.isBusy.value ? 'Starting payment...' : 'Pay now',
          ),
        ),
      ),
    );
  }

  bool _canPayAgain(BookingsModel appointment) {
    if (controller.isDoctor.value) return false;
    final payment = appointment.paymentStatus.toLowerCase();
    final booking = appointment.bookingStatus.toLowerCase();
    final unpaid =
        payment == PaymentStatus.paid.name ||
        payment == PaymentStatus.refunded.name;
    final closed =
        booking == BookingStatus.cancelled.name ||
        booking == BookingStatus.completed.name ||
        booking == BookingStatus.refunded.name;
    return !unpaid && !closed;
  }

  Future<List<BookingsModel>> _getAppointmentGroup(
    BookingsModel appointment,
  ) async {
    final hasBulkId =
        appointment.isBulkAppointment &&
        appointment.bulkAppointmentId?.trim().isNotEmpty == true;
    if (!hasBulkId) return [appointment];

    final future = _bulkAppointmentsFuture ??= controller.supabaseController
        .getBookingsByBulkAppointmentId(
          appointment.userId,
          appointment.bulkAppointmentId!,
        );
    try {
      final bookings = List<BookingsModel>.of(await future);
      final selectedIndex = bookings.indexWhere(
        (booking) => booking.id == appointment.id,
      );
      if (selectedIndex >= 0) {
        bookings[selectedIndex] = appointment;
      }
      return bookings;
    } catch (_) {
      if (identical(_bulkAppointmentsFuture, future)) {
        _bulkAppointmentsFuture = null;
      }
      rethrow;
    }
  }

  String _normalizeStatus(String status) =>
      status.toLowerCase().replaceAll(RegExp(r'[-_\s]'), '');

  bool _canIncludeInInvoice(BookingsModel booking) {
    final bookingStatus = _normalizeStatus(booking.bookingStatus);
    final paymentStatus = _normalizeStatus(booking.paymentStatus);
    return {
          BookingStatus.completed.name,
          BookingStatus.refunded.name,
          BookingStatus.noShow.name.toLowerCase(),
        }.contains(bookingStatus) &&
        {
          PaymentStatus.paid.name,
          PaymentStatus.refunded.name,
        }.contains(paymentStatus);
  }

  // TODO : Improve Query filter instade of filtering in code. This is a temporary solution to get unpaid booking ids for bulk appointments.
  Future<List<int>> _unpaidBookingIds(BookingsModel appointment) async {
    if (appointment.isBulkAppointment &&
        appointment.bulkAppointmentId?.trim().isNotEmpty == true) {
      final group = await _getAppointmentGroup(appointment);
      final ids = group
          .where((booking) {
            final status = booking.paymentStatus.toLowerCase();
            return status != PaymentStatus.paid.name &&
                status != PaymentStatus.refunded.name;
          })
          .map((booking) => booking.id)
          .toList();
      if (ids.isNotEmpty) return ids;
    }
    return [appointment.id];
  }

  String _paymentContact(BookingsModel appointment) {
    try {
      return appointment.aPatient().mobileNumber ??
          controller.userModelSupabase?.mobileNumber ??
          '';
    } catch (_) {
      return controller.userModelSupabase?.mobileNumber ?? '';
    }
  }

  String _paymentDescription(BookingsModel appointment) {
    try {
      return 'Payment for ${appointment.aSessionType().name}';
    } catch (_) {
      return 'Physiotherapy session';
    }
  }

  Future<void> _payAgain(BookingsModel appointment) async {
    final bookingIds = await _unpaidBookingIds(appointment);
    _payingBookingIds = bookingIds;
    await _payment.collectPayment(
      createOrder: () =>
          controller.supabaseController.callCreateRazorPayOrderForBookings(
            bookingIds: bookingIds,
            userId: appointment.userId,
            isBulkAppointment: appointment.isBulkAppointment,
            bulkAppointmentId: appointment.bulkAppointmentId,
          ),
      description: _paymentDescription(appointment),
      contact: _paymentContact(appointment),
    );
  }

  Future<void> _onPaid(PaidPaymentResult paid) async {
    final current = controller.selectedAppointment.value ?? appointment;
    current
      ..bookingStatus = BookingStatus.confirmed.name
      ..paymentStatus = PaymentStatus.paid.name
      ..paymentId = paid.paymentId
      ..orderId = paid.orderId
      ..signature = paid.signature;
    controller.selectedAppointment.value = current;
    controller.selectedAppointment.refresh();
    await _refreshAppointment(current.id);
    _showPaymentSnackbar(
      'Payment successful',
      'Your session payment is confirmed.',
    );
  }

  Future<void> _onCheckoutFailed(RazorpayFailureDetails failure) async {
    final current = controller.selectedAppointment.value ?? appointment;
    final bookingIds = _payingBookingIds.isEmpty
        ? [current.id]
        : _payingBookingIds;
    final refreshed = await controller.supabaseController.getBookingById(
      current.id.toString(),
    );
    if (refreshed == null) {
      _removeDeletedBookings(bookingIds);
      _showPaymentSnackbar(failure.title, failure.message);
      if (mounted) Get.back();
      return;
    }
    controller.selectedAppointment.value = refreshed;
    if (mounted) setState(() {});
    _showPaymentSnackbar(failure.title, failure.message);
  }

  void _removeDeletedBookings(List<int> bookingIds) {
    controller.upComingBookings.removeWhere(
      (booking) => bookingIds.contains(booking.id),
    );
    controller.selectedAppointment.value = null;
  }

  Future<void> _refreshAppointment(int bookingId) async {
    final refreshed = await controller.supabaseController.getBookingById(
      bookingId.toString(),
    );
    if (refreshed != null) {
      controller.selectedAppointment.value = refreshed;
      final index = controller.upComingBookings.indexWhere(
        (booking) => booking.id == refreshed.id,
      );
      if (index >= 0) {
        controller.upComingBookings[index] = refreshed;
      }
    } else {
      _removeDeletedBookings([bookingId]);
    }
    if (mounted) setState(() {});
  }

  void _showPaymentSnackbar(String title, String message) {
    Get.snackbar(
      title,
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: title == 'Payment successful'
          ? AppColors.wellnessGreen
          : AppColors.error,
      colorText: AppColors.textOnDark,
    );
  }

  Widget _buildPatientCancelButton(
    BuildContext context,
    BookingsModel appointment,
  ) {
    if (controller.isDoctor.value || !_canPatientCancel(appointment)) {
      return const SizedBox.shrink();
    }

    return Column(
      children: [
        SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () => _confirmPatientCancel(context, appointment),
            icon: Icon(Icons.cancel_outlined),
            label: Text('Cancel Appointment'),
            style: OutlinedButton.styleFrom(
              padding: EdgeInsets.symmetric(vertical: 12),
              side: BorderSide(color: AppColors.error),
              foregroundColor: AppColors.error,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Cancelling frees the slot. Refunds are processed by support '
            '($SUPPORT_EMAIL / WhatsApp). Free refund if cancelled more than '
            '$FREE_CANCEL_HOURS hours ahead; later cancels may be partial.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  bool _canPatientCancel(BookingsModel appointment) {
    final status = appointment.bookingStatus.toLowerCase();
    return (status == BookingStatus.pending.name ||
            status == BookingStatus.confirmed.name) &&
        _isAfterToday(appointment.bookingDate);
  }

  bool _isAfterToday(String date) {
    final bookingDate = DateTime.tryParse(date);
    if (bookingDate == null) return false;

    final today = DateTime.now();
    final appointmentDay = DateTime(
      bookingDate.year,
      bookingDate.month,
      bookingDate.day,
    );
    final todayDay = DateTime(today.year, today.month, today.day);
    return appointmentDay.isAfter(todayDay);
  }

  Future<void> _confirmPatientCancel(
    BuildContext context,
    BookingsModel appointment,
  ) async {
    final bookingDate = DateTime.tryParse(appointment.bookingDate);
    final hoursAhead = bookingDate == null
        ? 0
        : bookingDate.difference(DateTime.now()).inHours;
    final freeCancel = hoursAhead >= FREE_CANCEL_HOURS;

    final shouldCancel = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Cancel appointment?'),
        content: Text(
          freeCancel
              ? 'You are cancelling more than $FREE_CANCEL_HOURS hours ahead. '
                    'This frees the slot. For a refund, contact support at '
                    '$SUPPORT_EMAIL or WhatsApp — it is not automatic in the app.'
              : 'This cancellation is within $FREE_CANCEL_HOURS hours of the session. '
                    'The slot will be freed. Refunds (if any) are handled by support '
                    'and may be partial. Contact $SUPPORT_EMAIL.',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Keep'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
              foregroundColor: Colors.white,
            ),
            child: Text('Cancel booking'),
          ),
        ],
      ),
    );

    if (shouldCancel != true) return;

    var oldStatus = appointment.bookingStatus.toLowerCase();
    appointment.bookingStatus = BookingStatus.cancelled.name;
    await controller.updateAppointmentStatus(appointment, oldStatus);
    setState(() {});
    Get.snackbar('Cancelled', 'Your appointment was cancelled.');
  }

  Future<void> _generateInvoice(
    BuildContext context,
    BookingsModel appointment,
  ) async {
    final invoiceAppointments = await _prepareInvoiceAppointments(appointment);
    if (invoiceAppointments == null) return;

    Get.dialog(
      Center(
        child: Container(
          padding: EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: AppColors.shadowMedium,
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.medicalBlue),
              SizedBox(height: 16),
              Text(
                'Generating Invoice...',
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      barrierDismissible: false,
    );

    try {
      final pdfFile = await InvoiceService.generateInvoice(
        appointment,
        appointments: invoiceAppointments,
      );
      Get.back(); // Close loading dialog

      // Show and open PDF
      await InvoiceService.openPdf(pdfFile);
    } catch (e) {
      Get.back(); // Close loading dialog
      Get.snackbar(
        'Error',
        'Failed to generate invoice: ${e.toString()}',
        backgroundColor: AppColors.errorLight,
        colorText: AppColors.error,
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> _shareInvoice(
    BuildContext context,
    BookingsModel appointment,
  ) async {
    final invoiceAppointments = await _prepareInvoiceAppointments(appointment);
    if (invoiceAppointments == null) return;

    final emailController = TextEditingController(
      text: appointment.guestEmail?.trim() ?? '',
    );
    final formKey = GlobalKey<FormState>();
    try {
      final recipient = await Get.dialog<String>(
        AlertDialog(
          title: const Text('Share Invoice'),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Recipient email',
                hintText: 'name@example.com',
              ),
              validator: (value) {
                final email = value?.trim() ?? '';
                return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)
                    ? null
                    : 'Enter a valid email address';
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (formKey.currentState?.validate() == true) {
                  Get.back(result: emailController.text.trim());
                }
              },
              child: const Text('Send Invoice'),
            ),
          ],
        ),
      );
      if (recipient == null) return;

      Get.dialog(
        const Center(child: CircularProgressIndicator()),
        barrierDismissible: false,
      );
      try {
        final pdfFile = await InvoiceService.generateInvoice(
          appointment,
          appointments: invoiceAppointments,
        );
        final patient = appointment.aPatient();
        final parsedDate = DateTime.tryParse(appointment.bookingDate);
        final appointmentDate = parsedDate == null
            ? appointment.bookingDate
            : DateFormat('dd MMM yyyy').format(parsedDate.toLocal());
        await controller.supabaseController.sendAppointmentEmail(
          toEmail: recipient,
          patientName: patient.name ?? 'Patient',
          status: appointment.bookingStatus,
          appointmentDate: '$appointmentDate, ${appointment.aTimeslot().time}',
          pdfBytes: pdfFile,
        );
        Get.back();
        showSuccessSnackbar('Invoice sent to $recipient.');
      } catch (error) {
        Get.back();
        showErrorSnackbar('Could not send invoice: $error');
      }
    } finally {
      emailController.dispose();
    }
  }

  Future<List<BookingsModel>?> _prepareInvoiceAppointments(
    BookingsModel appointment,
  ) async {
    late final List<BookingsModel> invoiceAppointments;
    try {
      invoiceAppointments = await _getAppointmentGroup(appointment);
    } catch (error) {
      Get.snackbar(
        'Could not validate invoice',
        'Please try again. ${error.toString()}',
        backgroundColor: AppColors.errorLight,
        colorText: AppColors.error,
        snackPosition: SnackPosition.BOTTOM,
      );
      return null;
    }

    if (invoiceAppointments.isEmpty) {
      Get.snackbar(
        'Invoice unavailable',
        'No appointments were found for this booking.',
        backgroundColor: AppColors.errorLight,
        colorText: AppColors.error,
        snackPosition: SnackPosition.BOTTOM,
      );
      return null;
    }

    final ineligibleAppointments = invoiceAppointments
        .where((booking) => !_canIncludeInInvoice(booking))
        .toList();
    if (ineligibleAppointments.isNotEmpty) {
      Get.snackbar(
        'Invoice not ready',
        'All appointments must be Completed, Refunded, or No-show, and '
            'payment must be Paid or Refunded. '
            '${ineligibleAppointments.length} appointment(s) still need updating.',
        backgroundColor: AppColors.errorLight,
        colorText: AppColors.error,
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 6),
      );
      return null;
    }
    return invoiceAppointments;
  }

  Widget _buildPatientRating(BookingsModel appointment) {
    if (controller.isDoctor.value ||
        controller.isAdmin.value ||
        _normalizeStatus(appointment.bookingStatus) !=
            BookingStatus.completed.name) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: _buildRatingSection(appointment),
    );
  }

  Widget _buildRatingSection(BookingsModel appointment) {
    final existing = appointment.rating ?? 0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            existing > 0 ? 'Your rating' : 'Rate your session',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          SizedBox(height: 8),
          Row(
            children: List.generate(5, (index) {
              final star = index + 1;
              return IconButton(
                onPressed: existing > 0
                    ? null
                    : () => _submitRating(appointment, star),
                icon: Icon(
                  star <= existing ? Icons.star : Icons.star_border,
                  color: AppColors.ratingGold,
                ),
              );
            }),
          ),
          if (appointment.ratingComment?.isNotEmpty == true)
            Text(
              appointment.ratingComment!,
              style: TextStyle(color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }

  Future<void> _submitRating(BookingsModel appointment, int stars) async {
    final commentController = TextEditingController();
    late final String? comment;
    try {
      comment = await Get.dialog<String>(
        AlertDialog(
          title: Text('Thanks! Add a short note?'),
          content: TextField(
            controller: commentController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'How was your physio session?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Get.back(result: ''),
              child: Text('Skip'),
            ),
            ElevatedButton(
              onPressed: () => Get.back(result: commentController.text.trim()),
              child: Text('Submit'),
            ),
          ],
        ),
      );
    } finally {
      commentController.dispose();
    }
    if (comment == null) return;
    final saved = await controller.submitRating(appointment, stars, comment);
    if (saved && mounted) {
      setState(() {
        appointment.rating = stars;
        appointment.ratingComment = comment;
      });
    }
  }
}

class _ReschedulePick {
  const _ReschedulePick({required this.date, required this.slot});

  final DateTime date;
  final TimeSlotModel slot;
}
