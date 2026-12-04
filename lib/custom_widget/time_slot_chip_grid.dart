import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../model/time_slots_model.dart';
import '../utils/theme/app_colors.dart';
import '../utils/time_slot_day_parts.dart';

/// Shared timeslot grid: occupied slots are red and unselectable.
class TimeSlotChipGrid extends StatelessWidget {
  const TimeSlotChipGrid({
    super.key,
    required this.slots,
    required this.onSelect,
    this.selectedId,
    this.shrinkWrap = true,
    this.physics = const NeverScrollableScrollPhysics(),
    this.groupByTimeOfDay = false,
  });

  final List<TimeSlotModel> slots;
  final int? selectedId;
  final ValueChanged<TimeSlotModel> onSelect;
  final bool shrinkWrap;
  final ScrollPhysics? physics;

  /// Splits slots under Morning / Afternoon / Evening headings. Falls back to
  /// a single flat grid if any slot time can't be parsed or all slots fall in
  /// one part of the day.
  final bool groupByTimeOfDay;

  @override
  Widget build(BuildContext context) {
    if (groupByTimeOfDay) {
      final groups = groupSlotsByDayPart(slots);
      if (groups != null && groups.length > 1) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Row(
                  children: [
                    Icon(entry.key.icon, size: 16, color: AppColors.textSecondary),
                    const SizedBox(width: 6),
                    Text(
                      entry.key.label,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              _grid(entry.value, keySuffix: entry.key.name),
              const SizedBox(height: 8),
            ],
          ],
        );
      }
    }
    return _grid(slots);
  }

  Widget _grid(List<TimeSlotModel> items, {String keySuffix = ''}) {
    return GridView.count(
      key: ValueKey('slots_${keySuffix}_$selectedId'),
      shrinkWrap: shrinkWrap,
      physics: physics,
      crossAxisCount: 3,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      childAspectRatio: 2.35,
      children: items.map((slot) {
        final isBooked = slot.isBooked ?? false;
        final isSelected = selectedId != null && selectedId == slot.id;
        return _TimeSlotChip(
          slot: slot,
          isBooked: isBooked,
          isSelected: isSelected,
          onTap: isBooked ? null : () => onSelect(slot),
        );
      }).toList(),
    );
  }
}

class _TimeSlotChip extends StatelessWidget {
  const _TimeSlotChip({
    required this.slot,
    required this.isBooked,
    required this.isSelected,
    required this.onTap,
  });

  final TimeSlotModel slot;
  final bool isBooked;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color border;
    final Color text;

    if (isBooked) {
      bg = AppColors.errorLight;
      border = AppColors.error.withValues(alpha: 0.45);
      text = AppColors.errorDark;
    } else if (isSelected) {
      bg = AppColors.medicalBlue;
      border = AppColors.medicalBlueDark;
      text = AppColors.textOnDark;
    } else {
      bg = AppColors.surface;
      border = AppColors.border;
      text = AppColors.textPrimary;
    }

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: border, width: isSelected ? 1.5 : 1),
          boxShadow: [
            if (isSelected)
              BoxShadow(
                color: AppColors.medicalBlue.withValues(alpha: 0.25),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
          ],
        ),
        child: Text(
          slot.time,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            height: 1.2,
            color: text,
            decoration: isBooked ? TextDecoration.lineThrough : null,
            decorationColor: text,
          ),
        ),
      ),
    );
  }
}
