import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/bookings_model.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'admin_widgets.dart';

/// Everything the re-engagement lists need to know about one patient,
/// built from their bookings.
class AdminPatientActivity {
  AdminPatientActivity(this.userId);

  final int userId;
  String name = '';
  String mobileNumber = '';
  String lastDoctorName = '';
  String lastSessionName = '';

  int paidSessions = 0;
  int completedSessions = 0;
  double spend = 0;

  /// `yyyy-MM-dd` of the latest paid session on or before today.
  String lastSessionDay = '';

  /// A paid session today or later that is still open.
  bool hasUpcoming = false;

  /// Unpaid orders (created / pending / failed) in the abandoned window.
  int abandonedOrders = 0;
  String lastAbandonedDay = '';

  int get daysSinceLastSession {
    final parsed = DateTime.tryParse(lastSessionDay);
    if (parsed == null) return -1;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).difference(parsed).inDays;
  }
}

/// Admin "Patient Re-engagement": finds patients worth a follow-up call.
/// Physio plans often stop half-way; a timely call brings patients back and
/// is the cheapest growth channel. Reads bookings only, no schema changes.
class AdminPatientsScreen extends StatefulWidget {
  const AdminPatientsScreen({super.key, this.initialSegment = 'lapsed'});

  /// 'lapsed', 'onetime', 'abandoned' or 'top'.
  final String initialSegment;

  @override
  State<AdminPatientsScreen> createState() => _AdminPatientsScreenState();
}

class _AdminPatientsScreenState extends State<AdminPatientsScreen> {
  /// Look-back window for patient history.
  static const int _historyDays = 365;

  /// A patient is "lapsed" this many days after their last session.
  static const int _lapsedAfterDays = 14;

  /// Unpaid orders newer than this are treated as abandoned checkouts.
  static const int _abandonedWithinDays = 14;

  final AdminSupabaseController _admin = AdminSupabaseController.to;

  bool _loading = true;
  String? _error;
  String _segment = 'lapsed';
  List<AdminPatientActivity> _patients = [];

  @override
  void initState() {
    super.initState();
    _segment = widget.initialSegment;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      final bookings = await _admin.getBookingsForAdmin(
        from: now.subtract(const Duration(days: _historyDays)),
        to: now.add(const Duration(days: 365)),
      );
      if (!mounted) return;
      setState(() {
        _patients = _buildActivity(bookings);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load patients. Pull down to retry.';
        _loading = false;
      });
    }
  }

  List<AdminPatientActivity> _buildActivity(List<BookingsModel> bookings) {
    final today = AdminSupabaseController.dbDate(DateTime.now());
    final abandonedFrom = AdminSupabaseController.dbDate(
      DateTime.now().subtract(const Duration(days: _abandonedWithinDays)),
    );
    final Map<int, AdminPatientActivity> byUser = {};
    // Rows come newest id first, so the first snapshot seen is the latest.
    for (final booking in bookings) {
      if (booking.userId <= 0) continue;
      final activity = byUser.putIfAbsent(
        booking.userId,
        () => AdminPatientActivity(booking.userId),
      );
      final patient = booking.safePatient();
      if (activity.name.isEmpty) activity.name = (patient.name ?? '').trim();
      if (activity.mobileNumber.isEmpty) {
        activity.mobileNumber = (patient.mobileNumber ?? '').trim();
      }

      final day = AdminSupabaseController.bookingDay(booking);
      final refunded = AdminSupabaseController.isRefunded(booking);
      final paid = AdminSupabaseController.isPaid(booking) && !refunded;
      if (paid) {
        if (AdminSupabaseController.isCancelledStatus(booking) &&
            AdminSupabaseController.normalizeStatus(booking.bookingStatus) !=
                'noshow') {
          continue;
        }
        activity.paidSessions++;
        activity.spend += booking.price;
        if (AdminSupabaseController.isCompletedStatus(booking)) {
          activity.completedSessions++;
        }
        if (AdminSupabaseController.isActiveBooking(booking) &&
            day.compareTo(today) >= 0) {
          activity.hasUpcoming = true;
        }
        if (day.isNotEmpty &&
            day.compareTo(today) <= 0 &&
            day.compareTo(activity.lastSessionDay) > 0) {
          activity.lastSessionDay = day;
          activity.lastDoctorName = (booking.safeDoctor().name ?? '').trim();
          activity.lastSessionName = booking.safeSessionType().name.trim();
        }
        continue;
      }

      final payment = AdminSupabaseController.normalizeStatus(
        booking.paymentStatus,
      );
      final createdAt = DateTime.tryParse(booking.createdAt.trim());
      final created = createdAt == null
          ? ''
          : AdminSupabaseController.dbDate(createdAt.toLocal());
      final unpaid =
          payment == 'created' || payment == 'pending' || payment == 'failed';
      final orderDay = created.isNotEmpty ? created : day;
      if (unpaid && !refunded && orderDay.compareTo(abandonedFrom) >= 0) {
        activity.abandonedOrders++;
        if (orderDay.compareTo(activity.lastAbandonedDay) > 0) {
          activity.lastAbandonedDay = orderDay;
        }
      }
    }
    return byUser.values.toList();
  }

  List<AdminPatientActivity> get _visible {
    final List<AdminPatientActivity> list = [];
    for (final patient in _patients) {
      switch (_segment) {
        case 'lapsed':
          if (patient.completedSessions > 0 &&
              !patient.hasUpcoming &&
              patient.daysSinceLastSession >= _lapsedAfterDays) {
            list.add(patient);
          }
          break;
        case 'onetime':
          if (patient.paidSessions == 1 &&
              !patient.hasUpcoming &&
              patient.daysSinceLastSession >= 3) {
            list.add(patient);
          }
          break;
        case 'abandoned':
          // Tried to book recently but never paid, and nothing booked since.
          if (patient.abandonedOrders > 0 &&
              !patient.hasUpcoming &&
              patient.lastAbandonedDay.compareTo(patient.lastSessionDay) > 0) {
            list.add(patient);
          }
          break;
        default:
          if (patient.paidSessions > 0) list.add(patient);
      }
    }
    if (_segment == 'abandoned') {
      list.sort((a, b) => b.lastAbandonedDay.compareTo(a.lastAbandonedDay));
    } else if (_segment == 'lapsed' || _segment == 'onetime') {
      // Most valuable first, then the most recently lost.
      list.sort((a, b) {
        final bySpend = b.spend.compareTo(a.spend);
        if (bySpend != 0) return bySpend;
        return a.daysSinceLastSession.compareTo(b.daysSinceLastSession);
      });
    } else {
      list.sort((a, b) => b.spend.compareTo(a.spend));
    }
    return list;
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  String _digits(String mobile) => mobile.replaceAll(RegExp(r'[^0-9]'), '');

  String _firstName(AdminPatientActivity patient) {
    final name = patient.name.trim();
    if (name.isEmpty) return 'there';
    return name.split(' ').first;
  }

  String _messageFor(AdminPatientActivity patient) {
    final first = _firstName(patient);
    switch (_segment) {
      case 'abandoned':
        return 'Hi $first, this is PhysioConnect. We noticed your booking was '
            'not completed. Can we help you confirm a session or answer any '
            'questions?';
      case 'onetime':
      case 'lapsed':
        final doctor = patient.lastDoctorName.isEmpty
            ? 'your physiotherapist'
            : patient.lastDoctorName;
        return 'Hi $first, this is PhysioConnect. How are you feeling since '
            'your last session with $doctor? Regular sessions help you '
            'recover faster. Shall we book your next one?';
      default:
        return 'Hi $first, thank you for choosing PhysioConnect! '
            'Let us know if we can help with your next session.';
    }
  }

  Future<void> _call(AdminPatientActivity patient) async {
    final digits = _digits(patient.mobileNumber);
    if (digits.isEmpty) {
      showErrorSnackbar('No mobile number for this patient.');
      return;
    }
    try {
      await launchUrl(Uri.parse('tel:+$digits'));
    } catch (e) {
      showErrorSnackbar('Could not start the call: $e');
    }
  }

  Future<void> _whatsApp(AdminPatientActivity patient) async {
    final digits = _digits(patient.mobileNumber);
    if (digits.isEmpty) {
      showErrorSnackbar('No mobile number for this patient.');
      return;
    }
    final uri = Uri.parse(
      'https://wa.me/$digits?text=${Uri.encodeComponent(_messageFor(patient))}',
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      showErrorSnackbar('Could not open WhatsApp: $e');
    }
  }

  Future<void> _exportCsv(List<AdminPatientActivity> list) async {
    if (list.isEmpty) {
      showErrorSnackbar('No patients in this list to export.');
      return;
    }
    final buffer = StringBuffer();
    buffer.writeln(
      'Patient,Mobile,User ID,Paid Sessions,Completed,Spend,'
      'Last Session,Days Since,Last Doctor,Upcoming,Abandoned Orders',
    );
    String cell(Object? value) {
      final text = (value ?? '').toString();
      if (text.contains(',') || text.contains('"') || text.contains('\n')) {
        return '"${text.replaceAll('"', '""')}"';
      }
      return text;
    }

    for (final p in list) {
      buffer.writeln(
        [
          p.name,
          p.mobileNumber,
          p.userId,
          p.paidSessions,
          p.completedSessions,
          p.spend.toStringAsFixed(2),
          p.lastSessionDay,
          p.daysSinceLastSession < 0 ? '' : p.daysSinceLastSession,
          p.lastDoctorName,
          p.hasUpcoming ? 'Yes' : 'No',
          p.abandonedOrders,
        ].map(cell).join(','),
      );
    }
    final csv = buffer.toString();
    final subject = 'PhysioConnect patients ($_segment)';
    try {
      final result = await SharePlus.instance.share(
        ShareParams(text: csv, subject: subject, title: subject),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      // Fall through to the clipboard.
    }
    await Clipboard.setData(ClipboardData(text: csv));
    showSuccessSnackbar('CSV copied to clipboard.');
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  String get _segmentHelp {
    switch (_segment) {
      case 'lapsed':
        return 'Completed at least one session, nothing booked, last session '
            '$_lapsedAfterDays+ days ago. Highest spend first.';
      case 'onetime':
        return 'Booked exactly one paid session and never came back.';
      case 'abandoned':
        return 'Started a booking in the last $_abandonedWithinDays days but '
            'never paid. Warm leads: call them today.';
      default:
        return 'Patients ranked by paid spend in the last 12 months.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _visible;
    return Scaffold(
      appBar: commonAppBar('Patient Re-engagement', isBackButtonVisible: true),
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
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _chip('lapsed', 'Lapsed'),
                          _chip('onetime', 'One-time'),
                          _chip('abandoned', 'Abandoned checkout'),
                          _chip('top', 'Top patients'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: adminSectionTitle(
                              _loading ? 'Loading…' : '${list.length} patients',
                              subtitle: _segmentHelp,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Export CSV',
                            onPressed: _loading ? null : () => _exportCsv(list),
                            icon: const Icon(
                              Icons.download_outlined,
                              color: AppColors.medicalBlueDark,
                            ),
                          ),
                        ],
                      ),
                      if (_error != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(10),
                          color: AppColors.errorLight,
                          child: Text(
                            _error!,
                            style: GoogleFonts.inter(
                              textStyle: const TextStyle(
                                color: AppColors.errorDark,
                              ),
                            ),
                          ),
                        ),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: PhysioProgressBar(
                            card: false,
                            message: 'Reading patient history…',
                          ),
                        )
                      else if (list.isEmpty)
                        adminEmptyMessage(
                          'Nobody in this list right now.',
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
      selected: _segment == value,
      onTap: () => setState(() => _segment = value),
    );
  }

  Widget _buildPatientCard(AdminPatientActivity patient) {
    final lastSeen = DateTime.tryParse(patient.lastSessionDay);
    final List<String> facts = [
      '${patient.paidSessions} paid · ${formatInr(patient.spend)}',
    ];
    if (lastSeen != null) {
      facts.add(
        'Last: ${DateFormat('dd MMM yyyy').format(lastSeen)} '
        '(${patient.daysSinceLastSession}d ago)',
      );
    }
    if (_segment == 'abandoned') {
      final abandoned = DateTime.tryParse(patient.lastAbandonedDay);
      facts.add(
        '${patient.abandonedOrders} unpaid order'
        '${patient.abandonedOrders == 1 ? '' : 's'}'
        '${abandoned == null ? '' : ' · ${DateFormat('dd MMM').format(abandoned)}'}',
      );
    }
    final detail = [
      if (patient.lastSessionName.isNotEmpty) patient.lastSessionName,
      if (patient.lastDoctorName.isNotEmpty) patient.lastDoctorName,
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  patient.name.isEmpty
                      ? 'Patient #${patient.userId}'
                      : patient.name,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              if (patient.hasUpcoming)
                adminBadge('Upcoming', AppColors.wellnessGreenDark),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            patient.mobileNumber.isEmpty ? 'No mobile' : patient.mobileNumber,
            style: GoogleFonts.inter(
              textStyle: const TextStyle(
                fontSize: 12,
                color: AppColors.textMuted,
              ),
            ),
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
          if (detail.isNotEmpty) ...[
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
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: () => _call(patient),
                icon: const Icon(Icons.call_outlined, size: 18),
                label: const Text('Call'),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: () => _whatsApp(patient),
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
    );
  }
}
