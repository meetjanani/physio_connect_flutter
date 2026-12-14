import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../ui/book_session/booking_controller.dart';
import '../utils/theme/app_colors.dart';
import '../utils/theme/app_spacing.dart';

/// Shared session + coverage summary used across the booking flow.
///
/// Compact by default (session, doctor · area, price, duration on one card);
/// tapping it reveals the full City › Area › Doctor trail.
class SessionTypeInfo extends StatefulWidget {
  const SessionTypeInfo({
    super.key,
    this.showCoverage = true,
    this.margin,
  });

  final bool showCoverage;
  final EdgeInsetsGeometry? margin;

  @override
  State<SessionTypeInfo> createState() => _SessionTypeInfoState();
}

class _SessionTypeInfoState extends State<SessionTypeInfo> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<BookingController>();

    return Obx(() {
      final session = controller.selectedSessionType.value;
      final city = controller.selectedCity.value?.cityStateName ?? 'City';
      final area = controller.selectedArea.value?.areaName ?? 'Area';
      final doctor = controller.selectedDoctor.value?.name ?? 'Doctor';
      final sessionName = session?.name ?? 'Selected Session';
      final duration = session?.duration ?? '—';
      final price = session?.price ?? 0;
      final showCoverage = widget.showCoverage;

      final card = Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.medicalBlueLight,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                  ),
                  child: const Icon(
                    Icons.spa_rounded,
                    color: AppColors.medicalBlueDark,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sessionName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (showCoverage) ...[
                        const SizedBox(height: 2),
                        Text(
                          '$doctor · $area',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '₹${price.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.wellnessGreenDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 12,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          duration,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                if (showCoverage) ...[
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ],
            ),
            if (showCoverage)
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: _expanded
                    ? Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: _CoverageTrail(
                          city: city,
                          area: area,
                          doctor: doctor,
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
          ],
        ),
      );

      return Container(
        margin: widget.margin,
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.border),
        ),
        child: Material(
          color: Colors.transparent,
          child: showCoverage
              ? InkWell(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: card,
                )
              : card,
        ),
      );
    });
  }
}

class _CoverageTrail extends StatelessWidget {
  const _CoverageTrail({
    required this.city,
    required this.area,
    required this.doctor,
  });

  final String city;
  final String area;
  final String doctor;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 4,
      children: [
        _TrailChip(label: city, icon: Icons.location_city_rounded),
        const _TrailSeparator(),
        _TrailChip(label: area, icon: Icons.map_outlined),
        const _TrailSeparator(),
        _TrailChip(label: doctor, icon: Icons.person_outline_rounded),
      ],
    );
  }
}

class _TrailChip extends StatelessWidget {
  const _TrailChip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final maxChipWidth = MediaQuery.sizeOf(context).width - 56;

    return Container(
      constraints: BoxConstraints(maxWidth: maxChipWidth),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.medicalBlueLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 12, color: AppColors.medicalBlueDark),
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              softWrap: true,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: AppColors.medicalBlueDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrailSeparator extends StatelessWidget {
  const _TrailSeparator();

  @override
  Widget build(BuildContext context) {
    return Icon(
      Icons.chevron_right_rounded,
      size: 14,
      color: AppColors.medicalBlue.withValues(alpha: 0.7),
    );
  }
}
