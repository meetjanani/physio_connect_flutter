import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/bookings_model.dart';
import '../../services/push/web_push_banner.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/enum.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import '../admin/admin_widgets.dart';
import 'doctor_practice_data.dart';

/// Doctor "Today" tab: the day's agenda in time order with one-tap call,
/// directions / Meet and complete, past sessions still waiting to be closed
/// (they hold up the doctor's payout), and the next 7 days.
class DoctorTodayScreen extends StatefulWidget {
  const DoctorTodayScreen({super.key});

  @override
  State<DoctorTodayScreen> createState() => _DoctorTodayScreenState();
}

class _DoctorTodayScreenState extends State<DoctorTodayScreen> {
  /// How far back to look for sessions that were never closed.
  static const int _closeLookBackDays = 60;

  DoctorPracticeContext? _context;
  bool _loading = true;
  String? _error;
  List<BookingsModel> _today = [];
  List<BookingsModel> _needsClosing = [];
  List<BookingsModel> _nextDays = [];
  final Set<int> _busy = {};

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
      if (context == null) {
        throw Exception('Please sign in again.');
      }
      final now = DateTime.now();
      final bookings = await DoctorPracticeData.bookings(
        context,
        from: now.subtract(const Duration(days: _closeLookBackDays)),
        to: now.add(const Duration(days: 7)),
      );
      final today = AdminSupabaseController.dbDate(now);
      final List<BookingsModel> todayList = [];
      final List<BookingsModel> closing = [];
      final List<BookingsModel> next = [];
      for (final booking in bookings) {
        if (AdminSupabaseController.isUnclosedPastBooking(booking)) {
          closing.add(booking);
          continue;
        }
        if (!AdminSupabaseController.isPaid(booking) ||
            AdminSupabaseController.isRefunded(booking)) {
          continue;
        }
        final day = AdminSupabaseController.bookingDay(booking);
        if (day == today) {
          if (!_isCancelled(booking)) todayList.add(booking);
        } else if (day.compareTo(today) > 0 &&
            DoctorPracticeData.isUpcoming(booking)) {
          next.add(booking);
        }
      }
      todayList.sort(_byTime);
      closing.sort((a, b) {
        final byDay = AdminSupabaseController.bookingDay(
          a,
        ).compareTo(AdminSupabaseController.bookingDay(b));
        return byDay != 0 ? byDay : _byTime(a, b);
      });
      next.sort((a, b) {
        final byDay = AdminSupabaseController.bookingDay(
          a,
        ).compareTo(AdminSupabaseController.bookingDay(b));
        return byDay != 0 ? byDay : _byTime(a, b);
      });
      if (!mounted) return;
      setState(() {
        _context = context;
        _today = todayList;
        _needsClosing = closing;
        _nextDays = next;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load your schedule. Pull down to retry.';
        _loading = false;
      });
    }
  }

  static bool _isCancelled(BookingsModel booking) {
    final status = AdminSupabaseController.normalizeStatus(
      booking.bookingStatus,
    );
    return status == 'cancelled' || status == 'canceled';
  }

  /// Minutes after midnight for the slot time ("10:30 AM"), or a large
  /// number when it cannot be read so those sort last.
  static int _minutesOf(BookingsModel booking) {
    final text = booking.safeTimeslot().time.trim().toUpperCase();
    for (final pattern in ['h:mm a', 'hh:mm a', 'H:mm', 'h a']) {
      try {
        final parsed = DateFormat(pattern, 'en_US').parseLoose(text);
        return parsed.hour * 60 + parsed.minute;
      } catch (_) {}
    }
    return 24 * 60;
  }

  static int _byTime(BookingsModel a, BookingsModel b) =>
      _minutesOf(a).compareTo(_minutesOf(b));

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _setStatus(BookingsModel booking, String status) async {
    final context = _context;
    if (context == null || _busy.contains(booking.id)) return;
    final label = status == BookingStatus.noShow.name ? 'No-show' : 'Completed';
    final confirmed = await adminConfirm(
      title: 'Mark as $label?',
      message:
          '${_patientName(booking)} · ${adminBookingWhen(booking)}\n\n'
          'The patient is notified.'
          '${status == BookingStatus.completed.name ? ' Your payout for this session can then be released.' : ''}',
      confirmLabel: 'Mark $label',
      confirmColor: status == BookingStatus.noShow.name
          ? AppColors.warningDark
          : AppColors.wellnessGreen,
    );
    if (!confirmed) return;
    setState(() => _busy.add(booking.id));
    final ok = await DoctorPracticeData.updateStatus(context, booking, status);
    if (!mounted) return;
    setState(() {
      _busy.remove(booking.id);
      if (ok) _needsClosing.removeWhere((b) => b.id == booking.id);
    });
    if (ok) showSuccessSnackbar('Booking #${booking.id} marked $label.');
  }

  String _patientName(BookingsModel booking) {
    final name = (booking.safePatient().name ?? '').trim();
    return name.isEmpty ? 'Patient #${booking.userId}' : name;
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final doneToday = _today
        .where((b) => AdminSupabaseController.isCompletedStatus(b))
        .length;
    final name = _context?.displayName ?? '';
    return Scaffold(
      appBar: commonAppBar('Today'),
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
                      const WebPushBanner(),
                      Text(
                        name.isEmpty ? _greeting : '$_greeting, $name',
                        style: GoogleFonts.inter(
                          textStyle: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        DateFormat('EEEE, d MMMM').format(DateTime.now()),
                        style: GoogleFonts.inter(
                          textStyle: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      if (!_loading &&
                          _context != null &&
                          _context!.doctor == null) ...[
                        doctorNotLinkedNotice(),
                        const SizedBox(height: AppSpacing.md),
                      ],
                      if (_error != null) ...[
                        adminEmptyMessage(_error!, icon: Icons.cloud_off),
                      ] else if (_loading) ...[
                        const Padding(
                          padding: EdgeInsets.all(AppSpacing.xl),
                          child: PhysioProgressBar(
                            card: false,
                            message: 'Loading your day…',
                          ),
                        ),
                      ] else ...[
                        adminKpiGrid([
                          AdminKpiTile(
                            label: 'Sessions today',
                            value: '${_today.length}',
                            icon: Icons.today_outlined,
                            caption: '$doneToday completed',
                          ),
                          AdminKpiTile(
                            label: 'Next 7 days',
                            value: '${_nextDays.length}',
                            icon: Icons.date_range_outlined,
                            color: AppColors.therapyPurpleDark,
                          ),
                          AdminKpiTile(
                            label: 'Needs closing',
                            value: '${_needsClosing.length}',
                            icon: Icons.pending_actions_outlined,
                            color: _needsClosing.isEmpty
                                ? AppColors.wellnessGreenDark
                                : AppColors.warningDark,
                            caption: 'Past sessions still open',
                          ),
                        ]),
                        const SizedBox(height: AppSpacing.lg),
                        if (_needsClosing.isNotEmpty) ..._buildClosingSection(),
                        adminSectionTitle(
                          'Today\'s schedule',
                          subtitle: 'Paid sessions in time order',
                        ),
                        if (_today.isEmpty)
                          adminEmptyMessage(
                            'No sessions today. Enjoy the break!',
                            icon: Icons.free_breakfast_outlined,
                          )
                        else
                          for (final booking in _today)
                            _buildAgendaCard(booking),
                        const SizedBox(height: AppSpacing.lg),
                        ..._buildNextDays(),
                      ],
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

  List<Widget> _buildClosingSection() {
    return [
      adminSectionTitle(
        'Close past sessions',
        subtitle:
            'These sessions have passed but are still open. Your payout is '
            'released only after a session is marked completed.',
      ),
      for (final booking in _needsClosing)
        AdminBookingActionTile(
          booking: booking,
          subtitle:
              '${_patientName(booking)} · ${booking.safeSessionType().name}',
          actionLabel: 'Completed',
          actionIcon: Icons.check_circle_outline,
          secondaryLabel: 'No-show',
          busy: _busy.contains(booking.id),
          onAction: () => _setStatus(booking, BookingStatus.completed.name),
          onSecondary: () => _setStatus(booking, BookingStatus.noShow.name),
        ),
      const SizedBox(height: AppSpacing.lg),
    ];
  }

  Widget _buildAgendaCard(BookingsModel booking) {
    final patient = booking.safePatient();
    final online = booking.isOnlineSession;
    final open = DoctorPracticeData.isUpcoming(booking);
    final status = AdminSupabaseController.normalizeStatus(
      booking.bookingStatus,
    );
    final place = online
        ? 'Online session'
        : [
            AdminSupabaseController.areaNameOf(booking),
            (booking.address ?? '').trim(),
          ].where((part) => part.isNotEmpty).join(' · ');
    final busy = _busy.contains(booking.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: adminCardDecoration(
        borderColor: open ? AppColors.medicalBlueLight : null,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        onTap: () => openAdminBookingDetail(booking),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    booking.safeTimeslot().time.trim().isEmpty
                        ? '—'
                        : booking.safeTimeslot().time.trim(),
                    style: GoogleFonts.inter(
                      textStyle: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.medicalBlueDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  adminBadge(
                    online ? 'Online' : 'Home visit',
                    online
                        ? AppColors.therapyPurpleDark
                        : AppColors.wellnessGreenDark,
                  ),
                  const Spacer(),
                  adminBadge(
                    booking.bookingStatus,
                    status == 'completed'
                        ? AppColors.wellnessGreenDark
                        : status == 'noshow'
                        ? AppColors.warningDark
                        : AppColors.medicalBlueDark,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _patientName(booking),
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                booking.safeSessionType().name,
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              if (place.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  place,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        DoctorPracticeData.call(patient.mobileNumber ?? ''),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call'),
                  ),
                  if (online)
                    OutlinedButton.icon(
                      onPressed: () => DoctorPracticeData.openMeet(booking),
                      icon: const Icon(Icons.videocam_outlined, size: 18),
                      label: const Text('Join Meet'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () => DoctorPracticeData.directions(booking),
                      icon: const Icon(Icons.directions_outlined, size: 18),
                      label: const Text('Directions'),
                    ),
                  if (open)
                    ElevatedButton.icon(
                      onPressed: busy
                          ? null
                          : () => _setStatus(
                              booking,
                              BookingStatus.completed.name,
                            ),
                      icon: busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check, size: 18),
                      label: const Text('Complete'),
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

  List<Widget> _buildNextDays() {
    final List<Widget> rows = [
      adminSectionTitle('Next 7 days', subtitle: 'Upcoming paid sessions'),
    ];
    if (_nextDays.isEmpty) {
      rows.add(adminEmptyMessage('Nothing booked for the coming week yet.'));
      return rows;
    }
    String lastDay = '';
    for (final booking in _nextDays) {
      final day = AdminSupabaseController.bookingDay(booking);
      if (day != lastDay) {
        lastDay = day;
        final parsed = DateTime.tryParse(day);
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Text(
              parsed == null ? day : DateFormat('EEEE, d MMM').format(parsed),
              style: GoogleFonts.inter(
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        );
      }
      rows.add(
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: adminCardDecoration(),
          child: ListTile(
            dense: true,
            onTap: () => openAdminBookingDetail(booking),
            leading: Icon(
              booking.isOnlineSession
                  ? Icons.videocam_outlined
                  : Icons.home_outlined,
              color: AppColors.medicalBlueDark,
            ),
            title: Text(
              '${booking.safeTimeslot().time.trim()} · ${_patientName(booking)}',
            ),
            subtitle: Text(booking.safeSessionType().name),
            trailing: const Icon(
              Icons.chevron_right,
              color: AppColors.textMuted,
            ),
          ),
        ),
      );
    }
    return rows;
  }
}
