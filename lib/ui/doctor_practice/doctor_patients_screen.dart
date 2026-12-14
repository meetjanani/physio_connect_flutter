import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/bookings_model.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../admin/admin_widgets.dart';
import 'doctor_practice_data.dart';

/// One patient of the signed-in doctor, built from their shared bookings.
class DoctorPatientRecord {
  DoctorPatientRecord(this.userId);

  final int userId;
  String name = '';
  String mobileNumber = '';
  final List<BookingsModel> bookings = [];

  int sessions = 0;
  int completed = 0;
  int noShows = 0;
  String firstDay = '';
  String lastVisitDay = '';
  String nextDay = '';

  int get daysSinceLastVisit {
    final parsed = DateTime.tryParse(lastVisitDay);
    if (parsed == null) return -1;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).difference(parsed).inDays;
  }

  String get displayName => name.isEmpty ? 'Patient #$userId' : name;
}

/// Doctor "Patients" tab: everyone this doctor has treated in the last
/// year, with who is due a follow-up, who is new, and each patient's
/// session history (notes and prescriptions open from the booking detail).
class DoctorPatientsScreen extends StatefulWidget {
  const DoctorPatientsScreen({super.key});

  @override
  State<DoctorPatientsScreen> createState() => _DoctorPatientsScreenState();
}

class _DoctorPatientsScreenState extends State<DoctorPatientsScreen> {
  static const int _historyDays = 365;

  /// Completed patients with no upcoming session for this many days are
  /// due a follow-up (up to [_followUpMaxDays]).
  static const int _followUpAfterDays = 7;
  static const int _followUpMaxDays = 120;

  DoctorPracticeContext? _context;
  bool _loading = true;
  String? _error;
  String _filter = 'all';
  String _query = '';
  List<DoctorPatientRecord> _patients = [];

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
    try {
      final context = _context ?? await DoctorPracticeData.loadContext();
      if (context == null) throw Exception('Please sign in again.');
      final now = DateTime.now();
      final bookings = await DoctorPracticeData.bookings(
        context,
        from: now.subtract(const Duration(days: _historyDays)),
        to: now.add(const Duration(days: 180)),
      );
      if (!mounted) return;
      setState(() {
        _context = context;
        _patients = _group(bookings);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your patients. Pull down to retry.';
        _loading = false;
      });
    }
  }

  List<DoctorPatientRecord> _group(List<BookingsModel> bookings) {
    final today = AdminSupabaseController.dbDate(DateTime.now());
    final Map<int, DoctorPatientRecord> byUser = {};
    for (final booking in bookings) {
      if (booking.userId <= 0) continue;
      if (!AdminSupabaseController.isPaid(booking) ||
          AdminSupabaseController.isRefunded(booking)) {
        continue;
      }
      final status = AdminSupabaseController.normalizeStatus(
        booking.bookingStatus,
      );
      if (status == 'cancelled' || status == 'canceled') continue;

      final record = byUser.putIfAbsent(
        booking.userId,
        () => DoctorPatientRecord(booking.userId),
      );
      final patient = booking.safePatient();
      if (record.name.isEmpty) record.name = (patient.name ?? '').trim();
      if (record.mobileNumber.isEmpty) {
        record.mobileNumber = (patient.mobileNumber ?? '').trim();
      }
      record.bookings.add(booking);
      record.sessions++;
      final day = AdminSupabaseController.bookingDay(booking);
      if (status == 'completed') record.completed++;
      if (status == 'noshow') record.noShows++;
      if (day.isEmpty) continue;
      if (record.firstDay.isEmpty || day.compareTo(record.firstDay) < 0) {
        record.firstDay = day;
      }
      if (status == 'completed' && day.compareTo(record.lastVisitDay) > 0) {
        record.lastVisitDay = day;
      }
      if (DoctorPracticeData.isUpcoming(booking) &&
          day.compareTo(today) >= 0 &&
          (record.nextDay.isEmpty || day.compareTo(record.nextDay) < 0)) {
        record.nextDay = day;
      }
    }
    for (final record in byUser.values) {
      record.bookings.sort(
        (a, b) => AdminSupabaseController.bookingDay(
          b,
        ).compareTo(AdminSupabaseController.bookingDay(a)),
      );
    }
    return byUser.values.toList();
  }

  bool _isFollowUpDue(DoctorPatientRecord p) {
    final days = p.daysSinceLastVisit;
    return p.completed > 0 &&
        p.nextDay.isEmpty &&
        days >= _followUpAfterDays &&
        days <= _followUpMaxDays;
  }

  bool _isNew(DoctorPatientRecord p) {
    final first = DateTime.tryParse(p.firstDay);
    if (first == null) return false;
    return DateTime.now().difference(first).inDays <= 30;
  }

  List<DoctorPatientRecord> get _visible {
    final query = _query.trim().toLowerCase();
    final List<DoctorPatientRecord> list = [];
    for (final p in _patients) {
      if (query.isNotEmpty &&
          !p.name.toLowerCase().contains(query) &&
          !p.mobileNumber.contains(query)) {
        continue;
      }
      if (_filter == 'followup' && !_isFollowUpDue(p)) continue;
      if (_filter == 'upcoming' && p.nextDay.isEmpty) continue;
      if (_filter == 'new' && !_isNew(p)) continue;
      list.add(p);
    }
    if (_filter == 'upcoming') {
      list.sort((a, b) => a.nextDay.compareTo(b.nextDay));
    } else if (_filter == 'followup') {
      list.sort((a, b) => a.daysSinceLastVisit.compareTo(b.daysSinceLastVisit));
    } else {
      list.sort((a, b) {
        final aDay = a.nextDay.isNotEmpty ? a.nextDay : a.lastVisitDay;
        final bDay = b.nextDay.isNotEmpty ? b.nextDay : b.lastVisitDay;
        return bDay.compareTo(aDay);
      });
    }
    return list;
  }

  String _followUpMessage(DoctorPatientRecord p) {
    final first = p.name.trim().isEmpty ? 'there' : p.name.split(' ').first;
    final doctor = _context?.displayName ?? '';
    return 'Hi $first, this is ${doctor.isEmpty ? 'your physiotherapist' : 'Dr. $doctor'} '
        'from PhysioConnect. How are you feeling since our last session? '
        'Let me know if you would like to book your next session.';
  }

  String _fmt(String day, String pattern) {
    final parsed = DateTime.tryParse(day);
    return parsed == null ? '' : DateFormat(pattern).format(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;
    final followUps = _patients.where(_isFollowUpDue).length;
    return Scaffold(
      appBar: commonAppBar('My Patients'),
      body: SafeArea(
        child: RefreshIndicator(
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
                    children: [
                      TextField(
                        decoration: InputDecoration(
                          hintText: 'Search name or mobile',
                          prefixIcon: const Icon(Icons.search),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onChanged: (value) => setState(() => _query = value),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _chip('all', 'All (${_patients.length})'),
                          _chip('followup', 'Follow-up due ($followUps)'),
                          _chip('upcoming', 'Upcoming'),
                          _chip('new', 'New this month'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (_filter == 'followup')
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Completed a session $_followUpAfterDays+ days '
                            'ago and nothing booked since. A quick message '
                            'keeps their recovery on track.',
                            style: GoogleFonts.inter(
                              textStyle: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        ),
                      if (!_loading &&
                          _context != null &&
                          _context!.doctor == null) ...[
                        doctorNotLinkedNotice(),
                        const SizedBox(height: 12),
                      ],
                      if (_error != null)
                        adminEmptyMessage(_error!, icon: Icons.cloud_off)
                      else if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: PhysioProgressBar(
                            card: false,
                            message: 'Loading your patients…',
                          ),
                        )
                      else if (list.isEmpty)
                        adminEmptyMessage(
                          'No patients in this list.',
                          icon: Icons.people_outline,
                        )
                      else
                        for (final patient in list) _buildPatientCard(patient),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String value, String label) {
    return adminFilterChip(
      label: label,
      selected: _filter == value,
      onTap: () => setState(() => _filter = value),
    );
  }

  Widget _buildPatientCard(DoctorPatientRecord p) {
    final facts = <String>[
      '${p.sessions} session${p.sessions == 1 ? '' : 's'} · '
          '${p.completed} completed'
          '${p.noShows > 0 ? ' · ${p.noShows} no-show' : ''}',
      if (p.lastVisitDay.isNotEmpty)
        'Last visit: ${_fmt(p.lastVisitDay, 'dd MMM yyyy')} '
            '(${p.daysSinceLastVisit}d ago)',
      if (p.nextDay.isNotEmpty) 'Next: ${_fmt(p.nextDay, 'EEE, dd MMM')}',
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: adminCardDecoration(
        borderColor: _isFollowUpDue(p) ? AppColors.warning : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        onTap: () => _openHistory(p),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.displayName,
                      style: GoogleFonts.inter(
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  if (_isNew(p)) adminBadge('New', AppColors.medicalBlueDark),
                  if (_isFollowUpDue(p)) ...[
                    const SizedBox(width: 6),
                    adminBadge('Follow-up', AppColors.warningDark),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                facts.join('\n'),
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => _openHistory(p),
                    child: const Text('History'),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    onPressed: () => DoctorPracticeData.call(p.mobileNumber),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () => DoctorPracticeData.whatsApp(
                      p.mobileNumber,
                      _followUpMessage(p),
                    ),
                    icon: const Icon(Icons.chat_outlined, size: 18),
                    label: const Text('WhatsApp'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.wellnessGreen,
                      foregroundColor: AppColors.textOnDark,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Session timeline for one patient. Each row opens the booking detail,
  /// where notes, prescriptions and invoices already live.
  void _openHistory(DoctorPatientRecord p) {
    Get.bottomSheet(
      Container(
        constraints: BoxConstraints(maxHeight: Get.height * 0.8),
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            adminSectionTitle(
              p.displayName,
              subtitle:
                  '${p.sessions} sessions with you · tap one for notes, '
                  'prescription and invoice',
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final booking in p.bookings)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: () {
                        Get.back();
                        openAdminBookingDetail(booking);
                      },
                      leading: Icon(
                        (booking.doctorNotes ?? '').trim().isNotEmpty
                            ? Icons.description_outlined
                            : Icons.event_outlined,
                        color: AppColors.medicalBlueDark,
                      ),
                      title: Text(adminBookingWhen(booking)),
                      subtitle: Text(
                        '${booking.safeSessionType().name} · '
                        '${booking.bookingStatus}'
                        '${(booking.doctorNotes ?? '').trim().isNotEmpty ? ' · has notes' : ''}'
                        '${(booking.rating ?? 0) > 0 ? ' · ${booking.rating}★' : ''}',
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: AppColors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      isScrollControlled: true,
    );
  }
}
