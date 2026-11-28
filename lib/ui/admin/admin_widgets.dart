import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'admin_controller.dart';

/// Small building blocks shared by the admin Overview and Commissions tabs.

final NumberFormat _inrWhole = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);
final NumberFormat _inrDecimal = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 2,
);

/// ₹1,23,450 or ₹1,234.50 when there are paise.
String formatInr(double value) {
  if (value == value.roundToDouble()) return _inrWhole.format(value);
  return _inrDecimal.format(value);
}

BoxDecoration adminCardDecoration({Color? borderColor}) {
  return BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
    border: Border.all(color: borderColor ?? AppColors.border),
    boxShadow: const [
      BoxShadow(
        color: AppColors.shadowLight,
        blurRadius: 8,
        offset: Offset(0, 2),
      ),
    ],
  );
}

Widget adminSectionTitle(String title, {String? subtitle}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.inter(
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// From / To pickers plus quick filter chips, bound to [AdminController].
class AdminDateRangeFilter extends StatelessWidget {
  const AdminDateRangeFilter({super.key, required this.controller});

  final AdminController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Filter by Booking Date',
            style: GoogleFonts.inter(
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final fromButton = Obx(
                () => buildDatePickerButton(
                  label: 'From',
                  date: controller.fromDate.value,
                  onTap: () => _pickDate(context, true),
                ),
              );
              final toButton = Obx(
                () => buildDatePickerButton(
                  label: 'To',
                  date: controller.toDate.value,
                  onTap: () => _pickDate(context, false),
                ),
              );
              if (constraints.maxWidth < 340) {
                return Column(
                  children: [fromButton, const SizedBox(height: 8), toButton],
                );
              }
              return Row(
                children: [
                  Expanded(child: fromButton),
                  const SizedBox(width: 12),
                  Expanded(child: toButton),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Obx(
            () => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                adminFilterChip(
                  label: 'Today',
                  selected: controller.selectedQuickFilter.value == 'today',
                  onTap: controller.filterToday,
                ),
                adminFilterChip(
                  label: 'Last 7 days',
                  selected: controller.selectedQuickFilter.value == '7',
                  onTap: () => controller.applyQuickFilter(7),
                ),
                adminFilterChip(
                  label: 'Last 30 days',
                  selected: controller.selectedQuickFilter.value == '30',
                  onTap: () => controller.applyQuickFilter(30),
                ),
                adminFilterChip(
                  label: 'This month',
                  selected: controller.selectedQuickFilter.value == 'month',
                  onTap: controller.filterCurrentMonth,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate(BuildContext context, bool isFromDate) async {
    final picked = await showAdminDatePicker(
      context,
      isFromDate ? controller.fromDate.value : controller.toDate.value,
    );
    if (picked == null) return;
    if (isFromDate) {
      controller.setFromDate(picked);
    } else {
      controller.setToDate(picked);
    }
  }
}

Future<DateTime?> showAdminDatePicker(BuildContext context, DateTime initial) {
  return showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2020),
    lastDate: DateTime.now().add(const Duration(days: 365)),
    builder: (context, child) {
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(primary: AppColors.medicalBlue),
        ),
        child: child!,
      );
    },
  );
}

/// Same look as the quick filter chips on the bookings screen, with a
/// filled state for the selected one.
Widget adminFilterChip({
  required String label,
  required bool selected,
  required VoidCallback onTap,
}) {
  return InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(20),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: selected ? AppColors.medicalBlue : AppColors.medicalBlueLight,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.medicalBlue),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          textStyle: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: selected ? AppColors.textOnDark : AppColors.medicalBlueDark,
          ),
        ),
      ),
    ),
  );
}

/// One KPI tile: label, big value, optional caption.
class AdminKpiTile extends StatelessWidget {
  const AdminKpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.caption,
    this.color = AppColors.medicalBlue,
    this.highlight = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? caption;
  final Color color;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highlight ? color : AppColors.surface,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        border: Border.all(
          color: highlight ? color : color.withValues(alpha: 0.3),
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowLight,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: highlight ? AppColors.textOnDark : color,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    textStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: highlight
                          ? AppColors.textOnDark
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: highlight
                      ? AppColors.textOnDark
                      : AppColors.textPrimary,
                ),
              ),
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 4),
            Text(
              caption!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 11,
                  color: highlight
                      ? AppColors.textOnDark.withValues(alpha: 0.9)
                      : AppColors.textMuted,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lays [tiles] out in 2 columns on phones and 4 on wide screens.
Widget adminKpiGrid(List<Widget> tiles) {
  return LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 720 ? 4 : 2;
      const spacing = 12.0;
      final tileWidth =
          (constraints.maxWidth - spacing * (columns - 1)) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final tile in tiles) SizedBox(width: tileWidth, child: tile),
        ],
      );
    },
  );
}

/// Small rounded label, e.g. "Active" / "Inactive".
Widget adminBadge(String label, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Text(
      label,
      style: GoogleFonts.inter(
        textStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    ),
  );
}

/// Shown if a non-admin ever reaches an admin page.
class AdminOnlyNotice extends StatelessWidget {
  const AdminOnlyNotice({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text(
          'This page is only available to admins.',
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            textStyle: const TextStyle(
              fontSize: 16,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
