import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../route/route_module.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import 'admin_controller.dart';
import 'admin_widgets.dart';

/// Admin "Overview" tab: platform commission for a From / To range, KPIs,
/// payout settlement, ops alerts and CSV export.
class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final AdminController controller = AdminController.to;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar('Admin Overview'),
      body: SafeArea(
        child: Obx(() {
          if (!controller.roleChecked.value) {
            return const Center(child: PhysioProgressBar(card: false));
          }
          if (!controller.isAdmin.value) {
            return const AdminOnlyNotice();
          }
          return RefreshIndicator(
            onRefresh: () => controller.loadData(reloadDoctors: true),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                12,
                AppSpacing.md,
                AppSpacing.lg,
              ),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: _buildContent(),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildContent() {
    final summary = controller.platformSummary.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminDateRangeFilter(controller: controller),
        const SizedBox(height: AppSpacing.md),
        if (controller.errorMessage.value.isNotEmpty) ...[
          _buildErrorBanner(controller.errorMessage.value),
          const SizedBox(height: AppSpacing.md),
        ],
        if (controller.isLoading.value)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Center(
              child: PhysioProgressBar(
                card: false,
                message: 'Adding up the numbers…',
              ),
            ),
          )
        else if (summary != null) ...[
          adminSectionTitle(
            'Platform Commission',
            subtitle: 'Paid bookings only. Unpaid orders are never counted.',
          ),
          adminKpiGrid([
            AdminKpiTile(
              label: 'Platform Commission Earned',
              value: formatInr(summary.platformCommission),
              icon: Icons.account_balance_wallet,
              color: AppColors.medicalBlueDark,
              highlight: true,
              caption: '${summary.paidCount} paid sessions',
            ),
            AdminKpiTile(
              label: 'Gross Paid Revenue',
              value: formatInr(summary.grossRevenue),
              icon: Icons.payments_outlined,
              color: AppColors.wellnessGreen,
            ),
            AdminKpiTile(
              label: 'Doctor Share',
              value: formatInr(summary.doctorShare),
              icon: Icons.medical_services_outlined,
              color: AppColors.therapyPurple,
            ),
            AdminKpiTile(
              label: 'Refunded',
              value: formatInr(summary.refundedAmount),
              icon: Icons.currency_exchange,
              color: AppColors.warningDark,
              caption: '${summary.refundedCount} refunded bookings',
            ),
          ]),
          const SizedBox(height: AppSpacing.lg),
          adminSectionTitle(
            'Sessions',
            subtitle: '${summary.totalBookings} bookings in this range',
          ),
          adminKpiGrid([
            AdminKpiTile(
              label: 'Paid Sessions',
              value: summary.paidCount.toString(),
              icon: Icons.verified_outlined,
              color: AppColors.wellnessGreen,
            ),
            AdminKpiTile(
              label: 'Active / Upcoming',
              value: summary.paidActiveCount.toString(),
              icon: Icons.event_available,
              color: AppColors.medicalBlue,
            ),
            AdminKpiTile(
              label: 'Completed',
              value: summary.paidCompletedCount.toString(),
              icon: Icons.check_circle_outline,
              color: AppColors.therapyPurple,
            ),
            AdminKpiTile(
              label: 'Unpaid / Not Completed',
              value: summary.unpaidCount.toString(),
              icon: Icons.hourglass_empty,
              color: AppColors.textSecondary,
              caption: 'Orders created but not paid',
            ),
          ]),
          const SizedBox(height: AppSpacing.lg),
          _buildSettlementCard(summary),
          const SizedBox(height: AppSpacing.lg),
          _buildOpsAlertsCard(),
          const SizedBox(height: AppSpacing.lg),
          ElevatedButton.icon(
            onPressed: controller.bookings.isEmpty
                ? null
                : controller.exportBookingsCsv,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Export Bookings CSV'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.medicalBlue,
              foregroundColor: AppColors.textOnDark,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSettlementCard(AdminCommissionSummary summary) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          adminSectionTitle(
            'Doctor Payout Settlement',
            subtitle: 'Doctor share of paid bookings by Razorpay Route state',
          ),
          _buildSettlementRow(
            'Released to doctors',
            summary.releasedAmount,
            AppColors.wellnessGreen,
            Icons.check_circle,
          ),
          const Divider(height: 20),
          _buildSettlementRow(
            'On hold (awaiting release)',
            summary.onHoldAmount,
            AppColors.warning,
            Icons.lock_clock,
          ),
          const Divider(height: 20),
          _buildSettlementRow(
            'Not routed (settle manually)',
            summary.notRoutedAmount,
            AppColors.error,
            Icons.report_gmailerrorred,
          ),
        ],
      ),
    );
  }

  Widget _buildSettlementRow(
    String label,
    double amount,
    Color color,
    IconData icon,
  ) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(
                fontSize: 14,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
        Text(
          formatInr(amount),
          style: GoogleFonts.inter(
            textStyle: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOpsAlertsCard() {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          adminSectionTitle(
            'Ops Alerts',
            subtitle: 'Bookings in this range that may need attention',
          ),
          _buildAlertRow(
            count: controller.stuckPaymentCount.value,
            label: 'Unconfirmed payments',
            detail: 'Order created, payment not verified yet',
            icon: Icons.sync_problem,
            opsTab: 'payments',
          ),
          const Divider(height: 20),
          _buildAlertRow(
            count: controller.unclosedPastCount.value,
            label: 'Past sessions not closed',
            detail: 'Paid, date passed, still pending / confirmed',
            icon: Icons.event_note_outlined,
            opsTab: 'unclosed',
          ),
          const Divider(height: 20),
          _buildAlertRow(
            count: controller.heldReadyToReleaseCount.value,
            label: 'Payouts ready to release',
            detail: 'Completed sessions with funds still on hold',
            icon: Icons.lock_open,
            opsTab: 'payouts',
          ),
          const Divider(height: 20),
          _buildAlertRow(
            count: controller.missingMeetLinkCount.value,
            label: 'Online sessions without a Meet link',
            detail: 'Paid, upcoming, no Google Meet URL',
            icon: Icons.videocam_off_outlined,
            opsTab: 'meet',
          ),
        ],
      ),
    );
  }

  Widget _buildAlertRow({
    required int count,
    required String label,
    required String detail,
    required IconData icon,
    required String opsTab,
  }) {
    final color = count > 0 ? AppColors.warningDark : AppColors.wellnessGreen;
    return InkWell(
      onTap: () => Get.toNamed(AppPage.adminOpsFor(tab: opsTab)),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          adminBadge(count.toString(), color),
          const Icon(Icons.chevron_right, color: AppColors.textMuted, size: 20),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorLight,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppColors.errorDark),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                textStyle: const TextStyle(color: AppColors.errorDark),
              ),
            ),
          ),
          TextButton(
            onPressed: () => controller.loadData(reloadDoctors: true),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}
