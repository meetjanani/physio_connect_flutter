import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/bookings_model.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../supabase/supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'admin_widgets.dart';

/// Admin action queue: unconfirmed payments, missing Meet links, held
/// payouts, and ratings. Every action calls an existing Edge Function
/// through [SupabaseController]; nothing here changes the schema.
class AdminOpsScreen extends StatefulWidget {
  const AdminOpsScreen({super.key, this.initialTab = 'payments'});

  /// 'payments', 'meet', 'payouts' or 'ratings'.
  final String initialTab;

  @override
  State<AdminOpsScreen> createState() => _AdminOpsScreenState();
}

class _AdminOpsScreenState extends State<AdminOpsScreen> {
  static const List<String> _tabs = ['payments', 'meet', 'payouts', 'ratings'];

  final AdminSupabaseController _admin = AdminSupabaseController.to;
  final SupabaseController _supabase = SupabaseController.to;

  bool _loading = true;
  String? _error;
  List<List<BookingsModel>> _stuckGroups = [];
  List<BookingsModel> _missingMeet = [];
  List<List<BookingsModel>> _heldGroups = [];
  List<BookingsModel> _rated = [];
  bool _lowRatingsOnly = false;

  /// Keys of rows whose action is running (order id, booking id, transfer).
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final List<String> failed = [];
    List<BookingsModel> stuck = [];
    List<BookingsModel> missingMeet = [];
    List<BookingsModel> held = [];
    List<BookingsModel> rated = [];
    try {
      stuck = await _admin.getStuckPaymentBookings();
    } catch (_) {
      failed.add('payments');
    }
    try {
      missingMeet = await _admin.getBookingsMissingMeetLink();
    } catch (_) {
      failed.add('Meet links');
    }
    try {
      held = await _admin.getHeldTransferBookings();
    } catch (_) {
      failed.add('payouts');
    }
    try {
      rated = await _admin.getRatedBookings();
    } catch (_) {
      failed.add('ratings');
    }
    if (!mounted) return;
    setState(() {
      // One Razorpay order may cover several sessions (bulk booking), and
      // the verify call needs them together, from the same patient.
      _stuckGroups = AdminSupabaseController.groupBookings(
        stuck,
        (b) => '${b.userId}|${b.orderId ?? ''}',
      );
      _missingMeet = missingMeet;
      // One Route transfer covers every session of a package.
      _heldGroups = AdminSupabaseController.groupBookings(
        held,
        (b) => '${b.doctorId}|${b.razorpayTransferId ?? ''}',
      );
      _rated = rated;
      _error = failed.isEmpty
          ? null
          : 'Could not load ${failed.join(', ')}. Pull down to retry.';
      _loading = false;
    });
  }

  void _setBusy(String key, bool busy) {
    if (!mounted) return;
    setState(() {
      if (busy) {
        _busy.add(key);
      } else {
        _busy.remove(key);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _verifyPayment(List<BookingsModel> group) async {
    final first = group.first;
    final orderId = (first.orderId ?? '').trim();
    final key = 'pay-${first.userId}-$orderId';
    if (_busy.contains(key) || orderId.isEmpty) return;
    _setBusy(key, true);
    try {
      final List<int> ids = [];
      for (final booking in group) {
        ids.add(booking.id);
      }
      final status = await _supabase.checkWebPaymentStatus(
        bookingIds: ids,
        userId: first.userId,
        razorpayOrderId: orderId,
      );
      if (status == 'SUCCESS') {
        showSuccessSnackbar('Payment confirmed by Razorpay and marked paid.');
        await _load();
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
      _setBusy(key, false);
    }
  }

  Future<void> _createMeetLink(BookingsModel booking) async {
    final key = 'meet-${booking.id}';
    if (_busy.contains(key)) return;
    if (booking.doctorId <= 0) {
      showErrorSnackbar('This booking has no doctor linked.');
      return;
    }
    _setBusy(key, true);
    try {
      // The Edge Function accepts the booking's doctor (or patient) id.
      final results = await _supabase.ensureGoogleMeetForBookings(
        bookingIds: [booking.id],
        userId: booking.doctorId,
      );
      String url = '';
      for (final row in results) {
        final value = row['meetingUrl']?.toString() ?? '';
        if (value.isNotEmpty) {
          url = value;
          break;
        }
      }
      if (url.isEmpty) {
        showErrorSnackbar(
          'Meet link not created. Google Calendar may not be connected; '
          'open the booking to paste a link instead.',
        );
        return;
      }
      showSuccessSnackbar('Meet link created for booking #${booking.id}.');
      if (!mounted) return;
      setState(() {
        _missingMeet.removeWhere((b) => b.id == booking.id);
      });
    } catch (e) {
      showErrorSnackbar('Could not create the Meet link: $e');
    } finally {
      _setBusy(key, false);
    }
  }

  Future<void> _releaseFunds(List<BookingsModel> group) async {
    final first = group.first;
    final transferId = (first.razorpayTransferId ?? '').trim();
    final key = 'release-${first.doctorId}-$transferId';
    if (_busy.contains(key) || transferId.isEmpty) return;
    double amount = 0;
    final List<int> ids = [];
    for (final booking in group) {
      ids.add(booking.id);
      amount += AdminSupabaseController.doctorShareFor(booking);
    }
    final doctorName = (first.safeDoctor().name ?? '').trim();
    final confirmed = await adminConfirm(
      title: 'Release Doctor Funds',
      message:
          'Release ${formatInr(amount)} to '
          '${doctorName.isEmpty ? 'the doctor' : doctorName} for '
          '${ids.length == 1 ? 'booking #${first.id}' : '${ids.length} sessions'}?\n\n'
          'This tells Razorpay to pay out the held transfer now and cannot '
          'be undone from the app.',
      confirmLabel: 'Release Funds',
      confirmColor: AppColors.wellnessGreen,
    );
    if (!confirmed) return;
    _setBusy(key, true);
    try {
      // Shows its own success / error snackbar.
      final released = await _supabase.releaseDoctorPayment(
        bookingIds: ids,
        doctorId: first.doctorId,
      );
      if (released) await _load();
    } catch (e) {
      showErrorSnackbar('Could not release funds: $e');
    } finally {
      _setBusy(key, false);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    int initialIndex = _tabs.indexOf(widget.initialTab);
    if (initialIndex < 0) initialIndex = 0;
    return DefaultTabController(
      length: _tabs.length,
      initialIndex: initialIndex,
      child: Scaffold(
        appBar: commonAppBar('Ops Queue', isBackButtonVisible: true),
        body: SafeArea(
          child: Column(
            children: [
              Material(
                color: AppColors.surface,
                child: TabBar(
                  isScrollable: true,
                  labelColor: AppColors.medicalBlueDark,
                  unselectedLabelColor: AppColors.textMuted,
                  indicatorColor: AppColors.medicalBlue,
                  tabs: [
                    Tab(text: 'Payments (${_stuckGroups.length})'),
                    Tab(text: 'Meet links (${_missingMeet.length})'),
                    Tab(text: 'Payouts (${_heldGroups.length})'),
                    Tab(text: 'Ratings (${_rated.length})'),
                  ],
                ),
              ),
              if (_error != null)
                Container(
                  width: double.infinity,
                  color: AppColors.errorLight,
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    _error!,
                    style: GoogleFonts.inter(
                      textStyle: const TextStyle(color: AppColors.errorDark),
                    ),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(
                        child: PhysioProgressBar(
                          card: false,
                          message: 'Checking the queue…',
                        ),
                      )
                    : TabBarView(
                        children: [
                          _buildList(_buildPaymentRows()),
                          _buildList(_buildMeetRows()),
                          _buildList(_buildPayoutRows()),
                          _buildList(_buildRatingRows()),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildList(List<Widget> children) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildPaymentRows() {
    final List<Widget> rows = [
      adminSectionTitle(
        'Unconfirmed payments',
        subtitle:
            'Order created, payment not verified (last 30 days). Verify asks '
            'Razorpay and marks the booking paid if money was captured.',
      ),
    ];
    if (_stuckGroups.isEmpty) {
      rows.add(adminEmptyMessage('No unconfirmed payments.'));
      return rows;
    }
    for (final group in _stuckGroups) {
      final first = group.first;
      final reason = (first.paymentFailureReason ?? '').trim();
      rows.add(
        AdminBookingActionTile(
          booking: first,
          bookingCount: group.length,
          subtitle:
              'Payment: ${first.paymentStatus} · Order ${first.orderId ?? ''}'
              '${reason.isEmpty ? '' : '\nLast error: $reason'}',
          actionLabel: 'Verify with Razorpay',
          actionIcon: Icons.verified_outlined,
          busy: _busy.contains('pay-${first.userId}-${first.orderId?.trim()}'),
          onAction: () => _verifyPayment(group),
        ),
      );
    }
    return rows;
  }

  List<Widget> _buildMeetRows() {
    final List<Widget> rows = [
      adminSectionTitle(
        'Online sessions without a Meet link',
        subtitle: 'Paid and upcoming. Generate creates a Google Meet link.',
      ),
    ];
    if (_missingMeet.isEmpty) {
      rows.add(adminEmptyMessage('Every upcoming online session has a link.'));
      return rows;
    }
    for (final booking in _missingMeet) {
      rows.add(
        AdminBookingActionTile(
          booking: booking,
          subtitle: '${booking.safeSessionType().name} · no Meet link',
          actionLabel: 'Generate Meet Link',
          actionIcon: Icons.videocam_outlined,
          busy: _busy.contains('meet-${booking.id}'),
          onAction: () => _createMeetLink(booking),
        ),
      );
    }
    return rows;
  }

  List<Widget> _buildPayoutRows() {
    final List<Widget> rows = [
      adminSectionTitle(
        'Payouts ready to release',
        subtitle: 'Completed and paid, Razorpay Route transfer still on hold.',
      ),
    ];
    if (_heldGroups.isEmpty) {
      rows.add(adminEmptyMessage('No held payouts.'));
      return rows;
    }
    for (final group in _heldGroups) {
      final first = group.first;
      double amount = 0;
      for (final booking in group) {
        amount += AdminSupabaseController.doctorShareFor(booking);
      }
      final transferId = (first.razorpayTransferId ?? '').trim();
      rows.add(
        AdminBookingActionTile(
          booking: first,
          bookingCount: group.length,
          subtitle:
              'Doctor share ${formatInr(amount)} · Transfer $transferId'
              ' (${first.transferStatus ?? 'on hold'})',
          actionLabel: 'Release Funds',
          actionIcon: Icons.account_balance,
          busy: _busy.contains('release-${first.doctorId}-$transferId'),
          onAction: () => _releaseFunds(group),
        ),
      );
    }
    return rows;
  }

  List<Widget> _buildRatingRows() {
    // Average per doctor (bookings.doctorId = doctor.userId).
    final Map<int, int> totals = {};
    final Map<int, int> counts = {};
    final Map<int, String> names = {};
    for (final booking in _rated) {
      final rating = booking.rating ?? 0;
      if (rating <= 0) continue;
      totals[booking.doctorId] = (totals[booking.doctorId] ?? 0) + rating;
      counts[booking.doctorId] = (counts[booking.doctorId] ?? 0) + 1;
      if (!names.containsKey(booking.doctorId)) {
        names[booking.doctorId] = (booking.safeDoctor().name ?? '').trim();
      }
    }
    final List<int> doctorIds = counts.keys.toList();
    doctorIds.sort((a, b) {
      final avgA = totals[a]! / counts[a]!;
      final avgB = totals[b]! / counts[b]!;
      return avgA.compareTo(avgB);
    });

    final List<Widget> rows = [
      adminSectionTitle(
        'Average rating per doctor',
        subtitle: 'Lowest first. Based on the latest ${_rated.length} reviews.',
      ),
    ];
    if (doctorIds.isEmpty) {
      rows.add(adminEmptyMessage('No ratings yet.', icon: Icons.star_outline));
      return rows;
    }
    for (final doctorId in doctorIds) {
      final average = totals[doctorId]! / counts[doctorId]!;
      final name = names[doctorId] ?? '';
      rows.add(
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: adminCardDecoration(
            borderColor: average < 4 ? AppColors.warning : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  name.isEmpty ? 'Doctor #$doctorId' : name,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              const Icon(Icons.star, color: AppColors.ratingGold, size: 18),
              const SizedBox(width: 4),
              Text(
                '${average.toStringAsFixed(1)}  (${counts[doctorId]})',
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: average < 4
                        ? AppColors.warningDark
                        : AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    rows.add(const SizedBox(height: AppSpacing.md));
    rows.add(
      Row(
        children: [
          Expanded(
            child: adminSectionTitle(
              'Reviews',
              subtitle: 'Ratings below 4 stars are highlighted',
            ),
          ),
          adminFilterChip(
            label: 'Below 4 only',
            selected: _lowRatingsOnly,
            onTap: () => setState(() => _lowRatingsOnly = !_lowRatingsOnly),
          ),
        ],
      ),
    );
    int shown = 0;
    for (final booking in _rated) {
      final rating = booking.rating ?? 0;
      final low = rating > 0 && rating < 4;
      if (_lowRatingsOnly && !low) continue;
      shown++;
      rows.add(_buildReviewRow(booking, rating, low));
    }
    if (shown == 0) {
      rows.add(adminEmptyMessage('No reviews below 4 stars.'));
    }
    return rows;
  }

  Widget _buildReviewRow(BookingsModel booking, int rating, bool low) {
    final comment = (booking.ratingComment ?? '').trim();
    final doctorName = (booking.safeDoctor().name ?? '').trim();
    final patientName = (booking.safePatient().name ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: low ? AppColors.warningLight : AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: low ? AppColors.warning : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        onTap: () => openAdminBookingDetail(booking),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  for (int i = 1; i <= 5; i++)
                    Icon(
                      i <= rating ? Icons.star : Icons.star_border,
                      size: 16,
                      color: AppColors.ratingGold,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      adminBookingWhen(booking),
                      textAlign: TextAlign.right,
                      style: GoogleFonts.inter(
                        textStyle: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${patientName.isEmpty ? 'Patient' : patientName} → '
                '${doctorName.isEmpty ? 'Doctor #${booking.doctorId}' : doctorName}',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (comment.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  comment,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
