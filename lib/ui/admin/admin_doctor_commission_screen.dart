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

/// Admin "Commissions" tab: platform commission per doctor for a From / To
/// range. Rows are keyed by `doctor.userId` (= `bookings.doctorId`). Tapping
/// a doctor opens the shared bookings screen filtered to that doctor and
/// range.
class AdminDoctorCommissionScreen extends StatefulWidget {
  const AdminDoctorCommissionScreen({super.key});

  @override
  State<AdminDoctorCommissionScreen> createState() =>
      _AdminDoctorCommissionScreenState();
}

class _AdminDoctorCommissionScreenState
    extends State<AdminDoctorCommissionScreen> {
  final AdminController controller = AdminController.to;

  /// Hide doctors with no bookings in the range.
  bool _onlyWithBookings = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar('Doctor Commissions'),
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
    final List<AdminCommissionSummary> summaries = [];
    for (final summary in controller.doctorSummaries) {
      if (_onlyWithBookings && summary.totalBookings == 0) continue;
      summaries.add(summary);
    }
    final platform = controller.platformSummary.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminDateRangeFilter(controller: controller),
        const SizedBox(height: AppSpacing.md),
        if (controller.errorMessage.value.isNotEmpty) ...[
          Text(
            controller.errorMessage.value,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(color: AppColors.errorDark),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (controller.isLoading.value)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Center(
              child: PhysioProgressBar(
                card: false,
                message: 'Splitting the commissions…',
              ),
            ),
          )
        else ...[
          if (platform != null)
            adminKpiGrid([
              AdminKpiTile(
                label: 'Platform Commission',
                value: formatInr(platform.platformCommission),
                icon: Icons.account_balance_wallet,
                color: AppColors.medicalBlueDark,
                highlight: true,
              ),
              AdminKpiTile(
                label: 'Doctor Share',
                value: formatInr(platform.doctorShare),
                icon: Icons.medical_services_outlined,
                color: AppColors.therapyPurple,
              ),
            ]),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: adminSectionTitle(
                  'Doctors (${summaries.length})',
                  subtitle: 'Tap a doctor to see their bookings',
                ),
              ),
              Text(
                'With bookings',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              Switch(
                value: _onlyWithBookings,
                activeThumbColor: AppColors.medicalBlue,
                onChanged: (value) {
                  setState(() => _onlyWithBookings = value);
                },
              ),
            ],
          ),
          if (summaries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
              child: Text(
                'No doctors to show for this range.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(color: AppColors.textMuted),
                ),
              ),
            ),
          for (final summary in summaries) _buildDoctorCard(summary),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: controller.doctorSummaries.isEmpty
                ? null
                : controller.exportDoctorSummaryCsv,
            icon: const Icon(Icons.file_download_outlined),
            label: const Text('Export Doctor Summary CSV'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.medicalBlueDark,
              side: const BorderSide(color: AppColors.medicalBlue),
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

  Widget _buildDoctorCard(AdminCommissionSummary summary) {
    final canDrillDown = summary.doctorUserId > 0;
    final split = summary.doctorPercentageSplit;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: adminCardDecoration(
        borderColor: summary.isDoctorActive
            ? AppColors.medicalBlueLight
            : AppColors.border,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        onTap: canDrillDown ? () => _openDoctorBookings(summary) : null,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.medicalBlueLight,
                    child: Text(
                      summary.doctorName.isNotEmpty
                          ? summary.doctorName.substring(0, 1).toUpperCase()
                          : '?',
                      style: const TextStyle(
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
                        Text(
                          summary.doctorName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (summary.doctor == null)
                              adminBadge(
                                'Not in doctor table',
                                AppColors.errorDark,
                              )
                            else
                              adminBadge(
                                summary.isDoctorActive ? 'Active' : 'Inactive',
                                summary.isDoctorActive
                                    ? AppColors.wellnessGreenDark
                                    : AppColors.textSecondary,
                              ),
                            adminBadge(
                              summary.isRazorpayRouteActive
                                  ? 'Route active'
                                  : 'Route not onboarded',
                              summary.isRazorpayRouteActive
                                  ? AppColors.medicalBlueDark
                                  : AppColors.warningDark,
                            ),
                            adminBadge(
                              'Doctor $split% / Platform ${100 - split}%',
                              AppColors.therapyPurpleDark,
                            ),
                            if (!canDrillDown)
                              adminBadge('No linked user', AppColors.errorDark),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (canDrillDown && summary.paidCount > 0)
                    IconButton(
                      tooltip: 'Share payout statement',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => controller.shareDoctorStatement(summary),
                      icon: const Icon(
                        Icons.ios_share,
                        size: 20,
                        color: AppColors.medicalBlueDark,
                      ),
                    ),
                  if (canDrillDown)
                    const Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
              const Divider(height: 24),
              Row(
                children: [
                  _buildMetric(
                    'Platform',
                    formatInr(summary.platformCommission),
                    AppColors.medicalBlueDark,
                  ),
                  _buildMetric(
                    'Gross',
                    formatInr(summary.grossRevenue),
                    AppColors.textPrimary,
                  ),
                  _buildMetric(
                    'Doctor',
                    formatInr(summary.doctorShare),
                    AppColors.therapyPurpleDark,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _buildMetric(
                    'Paid',
                    '${summary.paidCount}',
                    AppColors.textPrimary,
                  ),
                  _buildMetric(
                    'Completed',
                    '${summary.paidCompletedCount}',
                    AppColors.textPrimary,
                  ),
                  _buildMetric(
                    'Active',
                    '${summary.paidActiveCount}',
                    AppColors.textPrimary,
                  ),
                  _buildMetric(
                    'Canc./Ref.',
                    '${summary.paidCancelledCount + summary.refundedCount}',
                    AppColors.textPrimary,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _buildMetric(
                    'Released',
                    formatInr(summary.releasedAmount),
                    AppColors.wellnessGreenDark,
                  ),
                  _buildMetric(
                    'On hold',
                    formatInr(summary.onHoldAmount),
                    AppColors.warningDark,
                  ),
                  _buildMetric(
                    'Not routed',
                    formatInr(summary.notRoutedAmount),
                    AppColors.errorDark,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetric(String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(
                fontSize: 11,
                color: AppColors.textMuted,
              ),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openDoctorBookings(AdminCommissionSummary summary) {
    Get.toNamed(
      AppPage.adminDoctorBookingsFor(
        doctorUserId: summary.doctorUserId,
        from: controller.fromDate.value,
        to: controller.toDate.value,
        title: summary.doctorName,
      ),
    );
  }
}
