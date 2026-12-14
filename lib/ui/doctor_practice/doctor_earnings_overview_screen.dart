import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/bookings_model.dart';
import '../../model/doctor_model.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import '../admin/admin_widgets.dart';
import 'doctor_practice_data.dart';

/// Doctor "Earnings" tab: what the doctor earned in a period, how much of
/// it is already paid out vs still on hold, every session's payout state, a
/// shareable statement, plus completion rate and patient reviews.
///
/// Uses the same money rules as the admin commission screens (paid,
/// non-refunded bookings only; stored `doctorAmount` or the split).
class DoctorEarningsOverviewScreen extends StatefulWidget {
  const DoctorEarningsOverviewScreen({super.key});

  @override
  State<DoctorEarningsOverviewScreen> createState() =>
      _DoctorEarningsOverviewScreenState();
}

class _DoctorEarningsOverviewScreenState
    extends State<DoctorEarningsOverviewScreen> {
  final AdminSupabaseController _money = AdminSupabaseController.to;

  DoctorPracticeContext? _context;
  bool _loading = true;
  String? _error;

  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  String _quick = 'month';

  List<BookingsModel> _bookings = [];
  AdminCommissionSummary? _summary;
  List<BookingsModel> _rated = [];
  bool _showAllSessions = false;

  @override
  void initState() {
    super.initState();
    _load(reloadReviews: true);
  }

  Future<void> _load({bool reloadReviews = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final context = _context ?? await DoctorPracticeData.loadContext();
      if (context == null) throw Exception('Please sign in again.');
      final bookings = await DoctorPracticeData.bookings(
        context,
        from: _from,
        to: _to,
      );
      List<BookingsModel> rated = _rated;
      if (reloadReviews) {
        try {
          rated = await DoctorPracticeData.ratedBookings(context);
        } catch (_) {
          rated = [];
        }
      }
      final List<DoctorModel> doctors = context.doctor == null
          ? []
          : [context.doctor!];
      final summaries = _money.buildDoctorWiseSummaries(bookings, doctors);
      AdminCommissionSummary? summary;
      for (final s in summaries) {
        if (s.doctorUserId == context.bookingDoctorId) {
          summary = s;
          break;
        }
      }
      if (summary == null && summaries.isNotEmpty) summary = summaries.first;
      if (!mounted) return;
      setState(() {
        _context = context;
        _bookings = bookings;
        _summary = summary;
        _rated = rated;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your earnings. Pull down to retry.';
        _loading = false;
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Date range
  // ---------------------------------------------------------------------------

  void _applyQuick(String key) {
    final now = DateTime.now();
    DateTime from;
    DateTime to = now;
    switch (key) {
      case 'lastMonth':
        from = DateTime(now.year, now.month - 1, 1);
        to = DateTime(now.year, now.month, 0);
        break;
      case '3months':
        from = DateTime(now.year, now.month - 2, 1);
        break;
      case 'year':
        from = DateTime(now.year, 1, 1);
        break;
      default:
        from = DateTime(now.year, now.month, 1);
    }
    setState(() {
      _from = from;
      _to = to;
      _quick = key;
    });
    _load();
  }

  Future<void> _pick(bool isFrom) async {
    final picked = await showAdminDatePicker(context, isFrom ? _from : _to);
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _from = picked;
        if (_from.isAfter(_to)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
      _quick = '';
    });
    _load();
  }

  // ---------------------------------------------------------------------------
  // Statement
  // ---------------------------------------------------------------------------

  Future<void> _shareStatement() async {
    final summary = _summary;
    if (summary == null || summary.paidCount == 0) {
      showErrorSnackbar('No paid sessions in this period.');
      return;
    }
    final text = _money.buildDoctorStatementText(
      summary: summary,
      bookings: _bookings,
      from: _from,
      to: _to,
    );
    final subject =
        'PhysioConnect statement '
        '${AdminSupabaseController.dbDate(_from)} to '
        '${AdminSupabaseController.dbDate(_to)}';
    try {
      final result = await SharePlus.instance.share(
        ShareParams(text: text, subject: subject, title: subject),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      // Fall through to the clipboard.
    }
    await Clipboard.setData(ClipboardData(text: text));
    showSuccessSnackbar('Statement copied to clipboard.');
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar('Earnings'),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(reloadReviews: true),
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
                      _buildRangeCard(),
                      const SizedBox(height: AppSpacing.md),
                      if (!_loading &&
                          _context != null &&
                          _context!.doctor == null) ...[
                        doctorNotLinkedNotice(),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (_error != null)
                        adminEmptyMessage(_error!, icon: Icons.cloud_off)
                      else if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: PhysioProgressBar(
                            card: false,
                            message: 'Adding up your earnings…',
                          ),
                        )
                      else
                        ..._buildBody(),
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

  Widget _buildRangeCard() {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: buildDatePickerButton(
                  label: 'From',
                  date: _from,
                  onTap: () => _pick(true),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: buildDatePickerButton(
                  label: 'To',
                  date: _to,
                  onTap: () => _pick(false),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _quickChip('month', 'This month'),
              _quickChip('lastMonth', 'Last month'),
              _quickChip('3months', 'Last 3 months'),
              _quickChip('year', 'This year'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickChip(String key, String label) {
    return adminFilterChip(
      label: label,
      selected: _quick == key,
      onTap: () => _applyQuick(key),
    );
  }

  List<Widget> _buildBody() {
    final summary = _summary;
    final split = summary?.doctorPercentageSplit ?? 85;
    final List<Widget> widgets = [
      Row(
        children: [
          Expanded(
            child: adminSectionTitle(
              'Your earnings',
              subtitle: 'Your share ($split%) of paid sessions by session date',
            ),
          ),
          TextButton.icon(
            onPressed: _shareStatement,
            icon: const Icon(Icons.ios_share, size: 18),
            label: const Text('Statement'),
          ),
        ],
      ),
      adminKpiGrid([
        AdminKpiTile(
          label: 'Your earnings',
          value: formatInr(summary?.doctorShare ?? 0),
          icon: Icons.account_balance_wallet_outlined,
          color: AppColors.wellnessGreen,
          highlight: true,
          caption: '${summary?.paidCount ?? 0} paid sessions',
        ),
        AdminKpiTile(
          label: 'Paid out',
          value: formatInr(summary?.releasedAmount ?? 0),
          icon: Icons.check_circle_outline,
          color: AppColors.wellnessGreenDark,
          caption: 'Released to your bank',
        ),
        AdminKpiTile(
          label: 'On hold',
          value: formatInr(summary?.onHoldAmount ?? 0),
          icon: Icons.lock_clock_outlined,
          color: AppColors.warningDark,
          caption: 'Released after completion',
        ),
        AdminKpiTile(
          label: 'Settled by admin',
          value: formatInr(summary?.notRoutedAmount ?? 0),
          icon: Icons.handshake_outlined,
          color: AppColors.medicalBlueDark,
          caption: 'Paid outside Razorpay Route',
        ),
      ]),
      const SizedBox(height: AppSpacing.lg),
      ..._buildPerformance(),
      const SizedBox(height: AppSpacing.lg),
      ..._buildSessions(),
      const SizedBox(height: AppSpacing.lg),
      ..._buildReviews(),
    ];
    return widgets;
  }

  List<Widget> _buildPerformance() {
    int completed = 0;
    int noShow = 0;
    int cancelled = 0;
    int unclosed = 0;
    final Set<int> patients = {};
    for (final booking in _bookings) {
      final refunded = AdminSupabaseController.isRefunded(booking);
      if (!AdminSupabaseController.isPaid(booking) && !refunded) continue;
      final status = AdminSupabaseController.normalizeStatus(
        booking.bookingStatus,
      );
      if (refunded || status == 'cancelled' || status == 'canceled') {
        cancelled++;
        continue;
      }
      patients.add(booking.userId);
      if (status == 'completed') {
        completed++;
      } else if (status == 'noshow') {
        noShow++;
      } else if (AdminSupabaseController.isUnclosedPastBooking(booking)) {
        unclosed++;
      }
    }
    final past = completed + noShow + cancelled + unclosed;
    final completion = past == 0 ? null : completed * 100 / past;
    int ratingTotal = 0;
    for (final booking in _rated) {
      ratingTotal += booking.rating ?? 0;
    }
    final average = _rated.isEmpty ? null : ratingTotal / _rated.length;

    return [
      adminSectionTitle(
        'Performance',
        subtitle: 'Completion = completed ÷ past paid sessions',
      ),
      adminKpiGrid([
        AdminKpiTile(
          label: 'Completion rate',
          value: completion == null ? '—' : '${completion.toStringAsFixed(0)}%',
          icon: Icons.task_alt,
          color: completion != null && completion < 80
              ? AppColors.warningDark
              : AppColors.wellnessGreenDark,
          caption: '$completed of $past past sessions',
        ),
        AdminKpiTile(
          label: 'Patients seen',
          value: '${patients.length}',
          icon: Icons.people_outline,
          color: AppColors.therapyPurpleDark,
        ),
        AdminKpiTile(
          label: 'No-show / cancelled',
          value: '$noShow / $cancelled',
          icon: Icons.event_busy_outlined,
          color: AppColors.warningDark,
        ),
        AdminKpiTile(
          label: 'Average rating',
          value: average == null ? '—' : average.toStringAsFixed(1),
          icon: Icons.star_outline,
          color: AppColors.ratingBronze,
          caption: '${_rated.length} reviews (all time)',
        ),
      ]),
      if (unclosed > 0) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.warningLight,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.warning),
          ),
          child: Text(
            '$unclosed past session${unclosed == 1 ? ' is' : 's are'} still '
            'open. Mark them completed on the Today tab so the payout can be '
            'released.',
            style: GoogleFonts.inter(
              textStyle: const TextStyle(
                fontSize: 13,
                color: AppColors.warningDark,
              ),
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildSessions() {
    final doctor = _context?.doctor;
    final List<BookingsModel> paid = [];
    for (final booking in _bookings) {
      if (AdminSupabaseController.isPaid(booking) &&
          !AdminSupabaseController.isRefunded(booking)) {
        paid.add(booking);
      }
    }
    paid.sort(
      (a, b) => AdminSupabaseController.bookingDay(
        b,
      ).compareTo(AdminSupabaseController.bookingDay(a)),
    );
    final shown = _showAllSessions ? paid : paid.take(15).toList();

    final List<Widget> rows = [
      adminSectionTitle(
        'Session payouts',
        subtitle: 'Your share and payout state for each paid session',
      ),
    ];
    if (paid.isEmpty) {
      rows.add(adminEmptyMessage('No paid sessions in this period.'));
      return rows;
    }
    for (final booking in shown) {
      final share = AdminSupabaseController.doctorShareFor(
        booking,
        doctor: doctor,
      );
      final released =
          AdminSupabaseController.normalizeStatus(booking.transferStatus) ==
          'released';
      final routed = (booking.razorpayTransferId ?? '').trim().isNotEmpty;
      final (label, color) = released
          ? ('Paid out', AppColors.wellnessGreenDark)
          : routed
          ? ('On hold', AppColors.warningDark)
          : ('By admin', AppColors.medicalBlueDark);
      final patient = (booking.safePatient().name ?? '').trim();
      rows.add(
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: adminCardDecoration(),
          child: ListTile(
            dense: true,
            onTap: () => openAdminBookingDetail(booking),
            title: Text(
              '${adminBookingWhen(booking)}'
              '${patient.isEmpty ? '' : ' · $patient'}',
            ),
            subtitle: Text(
              '${booking.safeSessionType().name} · ${booking.bookingStatus}',
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatInr(share),
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                adminBadge(label, color),
              ],
            ),
          ),
        ),
      );
    }
    if (paid.length > shown.length) {
      rows.add(
        TextButton(
          onPressed: () => setState(() => _showAllSessions = true),
          child: Text('Show all ${paid.length} sessions'),
        ),
      );
    }
    return rows;
  }

  List<Widget> _buildReviews() {
    final List<Widget> rows = [
      adminSectionTitle(
        'Patient reviews',
        subtitle: 'Latest ratings from your patients',
      ),
    ];
    if (_rated.isEmpty) {
      rows.add(
        adminEmptyMessage(
          'No reviews yet. Patients can rate a session once it is completed.',
          icon: Icons.star_outline,
        ),
      );
      return rows;
    }
    for (final booking in _rated.take(20)) {
      final rating = booking.rating ?? 0;
      final comment = (booking.ratingComment ?? '').trim();
      final patient = (booking.safePatient().name ?? '').trim();
      final day = DateTime.tryParse(
        AdminSupabaseController.bookingDay(booking),
      );
      rows.add(
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: adminCardDecoration(),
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
                  const Spacer(),
                  Text(
                    [
                      if (patient.isNotEmpty) patient,
                      if (day != null) DateFormat('dd MMM yyyy').format(day),
                    ].join(' · '),
                    style: GoogleFonts.inter(
                      textStyle: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
              if (comment.isNotEmpty) ...[
                const SizedBox(height: 6),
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
      );
    }
    return rows;
  }
}
