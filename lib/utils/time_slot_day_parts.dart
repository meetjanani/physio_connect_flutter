import 'package:flutter/material.dart';

import '../model/time_slots_model.dart';

/// Morning / Afternoon / Evening buckets for time-slot lists.
enum DayPart {
  morning('Morning', Icons.wb_twilight),
  afternoon('Afternoon', Icons.wb_sunny_outlined),
  evening('Evening', Icons.nights_stay_outlined);

  const DayPart(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Parses "3:15 PM", "07:00 am", "19:30" → minutes since midnight.
int? minutesOfDay(String raw) {
  final match = RegExp(
    r'^\s*(\d{1,2})(?::(\d{2}))?\s*([AaPp])?\.?\s*[Mm]?\.?\s*$',
  ).firstMatch(raw);
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final minute = int.tryParse(match.group(2) ?? '0') ?? 0;
  final meridiem = match.group(3)?.toLowerCase();
  if (minute > 59) return null;
  if (meridiem != null) {
    if (hour < 1 || hour > 12) return null;
    if (meridiem == 'p' && hour != 12) hour += 12;
    if (meridiem == 'a' && hour == 12) hour = 0;
  } else if (hour > 23) {
    return null;
  }
  return hour * 60 + minute;
}

/// Returns null when any slot can't be parsed, so the caller keeps the
/// original flat layout rather than mis-grouping anything.
Map<DayPart, List<TimeSlotModel>>? groupSlotsByDayPart(List<TimeSlotModel> slots) {
  final groups = <DayPart, List<TimeSlotModel>>{};
  for (final slot in slots) {
    final minutes = minutesOfDay(slot.time);
    if (minutes == null) return null;
    final part = minutes < 12 * 60
        ? DayPart.morning
        : (minutes < 17 * 60 ? DayPart.afternoon : DayPart.evening);
    groups.putIfAbsent(part, () => []).add(slot);
  }
  // Keep Morning → Afternoon → Evening order regardless of input order.
  return {
    for (final part in DayPart.values)
      if (groups[part] != null) part: groups[part]!,
  };
}
