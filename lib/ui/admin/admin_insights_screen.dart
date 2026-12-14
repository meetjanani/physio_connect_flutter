import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/bookings_model.dart';
import '../../model/doctor_model.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import 'admin_controller.dart';
import 'admin_widgets.dart';

/// One labelled count / amount in a breakdown (city, area, slot...).
class _Bucket {
  _Bucket(this.label);

  final String label;
  int sessions = 0;
  double revenue = 0;
}

/// Per-doctor quality numbers for the scorecard.
class _DoctorScore {
  _DoctorScore(this.doctorUserId, this.name);

  final int doctorUserId;
  final String name;
  int paidSessions = 0;
  int completed = 0;
  int noShow = 0;
  int cancelled = 0;

  /// Paid sessions whose day has passed but are still open.
  int unclosed = 0;
  int ratingTotal = 0;
  int ratingCount = 0;
  double revenue = 0;
  final Map<int, int> sessionsByPatient = {};

  /// Paid sessions whose day has passed (the ones that should be closed).
  int get pastSessions => completed + noShow + cancelled + unclosed;

  double get completionRate =>
      pastSessions == 0 ? 0 : completed * 100 / pastSessions;

  double get averageRating => ratingCount == 0 ? 0 : ratingTotal / ratingCount;

  int get uniquePatients => sessionsByPatient.length;

  int get repeatPatients {
    int count = 0;
    for (final sessions in sessionsByPatient.values) {
      if (sessions >= 2) count++;
    }
    return count;
  }
}

/// Admin "Business Insights": trends, where demand comes from, what sells,
/// peak hours, and a quality scorecard per doctor. Uses the bookings already
/// loaded by [AdminController] for the selected From / To range, so it adds
/// no extra queries and no schema changes.
class AdminInsightsScreen extends StatelessWidget {
  const AdminInsightsScreen({super.key});

  static const List<String> _weekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  @override
  Widget build(BuildContext context) {
    final controller = AdminController.to;
    return Scaffold(
      appBar: commonAppBar('Business Insights', isBackButtonVisible: true),
      body: SafeArea(
        child: Obx(() {
          if (controller.roleChecked.value && !controller.isAdmin.value) {
            return const AdminOnlyNotice();
          }
          return RefreshIndicator(
            onRefresh: () => controller.loadData(reloadDoctors: true),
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
                        AdminDateRangeFilter(controller: controller),
                        const SizedBox(height: AppSpacing.md),
                        if (controller.isLoading.value &&
                            controller.bookings.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(AppSpacing.xl),
                            child: PhysioProgressBar(
                              card: false,
                              message: 'Crunching the numbers…',
                            ),
                          )
                        else
                          ..._buildSections(
                            controller.bookings.toList(),
                            controller.doctors.toList(),
                            controller.fromDate.value,
                            controller.toDate.value,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  List<Widget> _buildSections(
    List<BookingsModel> bookings,
    List<DoctorModel> doctors,
    DateTime from,
    DateTime to,
  ) {
    final List<BookingsModel> paid = [];
    int cancelledOrRefunded = 0;
    int ratingTotal = 0;
    int ratingCount = 0;
    for (final booking in bookings) {
      final refunded = AdminSupabaseController.isRefunded(booking);
      final status = AdminSupabaseController.normalizeStatus(
        booking.bookingStatus,
      );
      // A paid no-show still counts as a paid session (the money is kept).
      final cancelled = status == 'cancelled' || status == 'canceled';
      if (refunded || (cancelled && AdminSupabaseController.isPaid(booking))) {
        cancelledOrRefunded++;
      } else if (AdminSupabaseController.isPaid(booking)) {
        paid.add(booking);
      }
      final rating = booking.rating ?? 0;
      if (rating > 0) {
        ratingTotal += rating;
        ratingCount++;
      }
    }

    if (paid.isEmpty) {
      return [
        adminEmptyMessage(
          'No paid bookings in this date range yet.\n'
          'Try "Last 30 days" or "Lifetime".',
          icon: Icons.insights_outlined,
        ),
      ];
    }

    // --- Headline KPIs -------------------------------------------------------
    double revenue = 0;
    int online = 0;
    final Map<int, int> sessionsByPatient = {};
    for (final booking in paid) {
      revenue += booking.price;
      if (booking.isOnlineSession) online++;
      sessionsByPatient[booking.userId] =
          (sessionsByPatient[booking.userId] ?? 0) + 1;
    }
    int repeatPatients = 0;
    for (final count in sessionsByPatient.values) {
      if (count >= 2) repeatPatients++;
    }
    final paidAttempts = paid.length + cancelledOrRefunded;
    final cancelRate = paidAttempts == 0
        ? 0
        : cancelledOrRefunded * 100 / paidAttempts;
    final repeatRate = sessionsByPatient.isEmpty
        ? 0
        : repeatPatients * 100 / sessionsByPatient.length;

    final List<Widget> sections = [
      adminSectionTitle(
        'Headline numbers',
        subtitle: 'Paid, non-refunded sessions in this range',
      ),
      adminKpiGrid([
        AdminKpiTile(
          label: 'Avg session value',
          value: formatInr(revenue / paid.length),
          icon: Icons.receipt_long_outlined,
          caption: '${paid.length} paid sessions',
        ),
        AdminKpiTile(
          label: 'Unique patients',
          value: '${sessionsByPatient.length}',
          icon: Icons.people_outline,
          color: AppColors.therapyPurpleDark,
          caption:
              '${(paid.length / sessionsByPatient.length).toStringAsFixed(1)} sessions each',
        ),
        AdminKpiTile(
          label: 'Repeat patients',
          value: '${repeatRate.toStringAsFixed(0)}%',
          icon: Icons.repeat,
          color: AppColors.wellnessGreenDark,
          caption: '$repeatPatients booked 2+ sessions',
        ),
        AdminKpiTile(
          label: 'Cancelled / refunded',
          value: '${cancelRate.toStringAsFixed(0)}%',
          icon: Icons.event_busy_outlined,
          color: cancelRate > 15 ? AppColors.errorDark : AppColors.warningDark,
          caption: '$cancelledOrRefunded of $paidAttempts paid bookings',
        ),
        AdminKpiTile(
          label: 'Online share',
          value: '${(online * 100 / paid.length).toStringAsFixed(0)}%',
          icon: Icons.videocam_outlined,
          color: AppColors.medicalBlueDark,
          caption: '$online online · ${paid.length - online} home visit',
        ),
        AdminKpiTile(
          label: 'Average rating',
          value: ratingCount == 0
              ? '—'
              : (ratingTotal / ratingCount).toStringAsFixed(1),
          icon: Icons.star_outline,
          color: AppColors.ratingBronze,
          caption: '$ratingCount ratings',
        ),
      ]),
      const SizedBox(height: AppSpacing.lg),
    ];

    // --- Revenue trend -------------------------------------------------------
    final days = to.difference(from).inDays;
    final byMonth = days > 45;
    final Map<String, _Bucket> trend = {};
    final List<String> trendOrder = [];
    if (byMonth) {
      DateTime cursor = DateTime(from.year, from.month);
      while (!cursor.isAfter(DateTime(to.year, to.month))) {
        final key = DateFormat('yyyy-MM').format(cursor);
        trend[key] = _Bucket(DateFormat('MMM yy').format(cursor));
        trendOrder.add(key);
        cursor = DateTime(cursor.year, cursor.month + 1);
      }
    } else {
      DateTime cursor = DateTime(from.year, from.month, from.day);
      final end = DateTime(to.year, to.month, to.day);
      while (!cursor.isAfter(end)) {
        final key = AdminSupabaseController.dbDate(cursor);
        trend[key] = _Bucket(DateFormat('dd MMM').format(cursor));
        trendOrder.add(key);
        cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
      }
    }
    for (final booking in paid) {
      final day = AdminSupabaseController.bookingDay(booking);
      if (day.isEmpty) continue;
      final key = byMonth ? day.substring(0, 7) : day;
      final bucket = trend[key];
      if (bucket == null) continue;
      bucket.sessions++;
      bucket.revenue += booking.price;
    }
    final List<_Bucket> trendBuckets = [];
    for (final key in trendOrder) {
      trendBuckets.add(trend[key]!);
    }
    sections.add(
      _buildBreakdownCard(
        title: byMonth ? 'Revenue by month' : 'Revenue by day',
        subtitle: 'Gross paid revenue by session date',
        buckets: trendBuckets,
        byRevenue: true,
        color: AppColors.wellnessGreen,
        sort: false,
      ),
    );

    // --- Where demand comes from -------------------------------------------
    sections.add(
      _buildBreakdownCard(
        title: 'Top cities',
        subtitle: 'Where paid sessions come from',
        buckets: _group(paid, (b) {
          if (b.isOnlineSession) return 'Online';
          final city = AdminSupabaseController.cityNameOf(b);
          return city.isEmpty ? 'Unknown' : city;
        }),
        color: AppColors.medicalBlue,
      ),
    );
    sections.add(
      _buildBreakdownCard(
        title: 'Top areas',
        subtitle: 'Home visits only. Add doctors where demand is high.',
        buckets: _group(paid.where((b) => !b.isOnlineSession).toList(), (b) {
          final area = AdminSupabaseController.areaNameOf(b);
          return area.isEmpty ? 'Unknown' : area;
        }),
        color: AppColors.medicalBlueDark,
        limit: 8,
      ),
    );

    // --- What sells and when ------------------------------------------------
    sections.add(
      _buildBreakdownCard(
        title: 'Session types',
        subtitle: 'Paid sessions per session type',
        buckets: _group(paid, (b) {
          final name = b.safeSessionType().name.trim();
          return name.isEmpty ? 'Session #${b.sessionTypeId}' : name;
        }),
        color: AppColors.therapyPurpleDark,
      ),
    );
    sections.add(
      _buildBreakdownCard(
        title: 'Peak time slots',
        subtitle: 'Busiest slots first. Open more capacity here.',
        buckets: _group(paid, (b) {
          final time = b.safeTimeslot().time.trim();
          return time.isEmpty ? 'Unknown' : time;
        }),
        color: AppColors.warningDark,
        limit: 8,
      ),
    );
    final Map<String, _Bucket> weekdayMap = {};
    final List<_Bucket> weekdayBuckets = [];
    for (final name in _weekdays) {
      final bucket = _Bucket(name);
      weekdayMap[name] = bucket;
      weekdayBuckets.add(bucket);
    }
    for (final booking in paid) {
      final parsed = DateTime.tryParse(
        AdminSupabaseController.bookingDay(booking),
      );
      if (parsed == null) continue;
      final bucket = weekdayMap[_weekdays[parsed.weekday - 1]]!;
      bucket.sessions++;
      bucket.revenue += booking.price;
    }
    sections.add(
      _buildBreakdownCard(
        title: 'Busiest weekdays',
        subtitle: 'Paid sessions per day of the week',
        buckets: weekdayBuckets,
        color: AppColors.ratingBronze,
        sort: false,
      ),
    );

    // --- Doctor scorecard ---------------------------------------------------
    sections.add(const SizedBox(height: AppSpacing.sm));
    sections.addAll(_buildScorecard(bookings, doctors));
    return sections;
  }

  List<_Bucket> _group(
    List<BookingsModel> bookings,
    String Function(BookingsModel booking) keyOf,
  ) {
    final Map<String, _Bucket> map = {};
    for (final booking in bookings) {
      final key = keyOf(booking);
      final bucket = map.putIfAbsent(key, () => _Bucket(key));
      bucket.sessions++;
      bucket.revenue += booking.price;
    }
    return map.values.toList();
  }

  Widget _buildBreakdownCard({
    required String title,
    required String subtitle,
    required List<_Bucket> buckets,
    required Color color,
    bool byRevenue = false,
    bool sort = true,
    int? limit,
  }) {
    List<_Bucket> rows = List<_Bucket>.from(buckets);
    if (sort) {
      rows.sort((a, b) {
        final primary = byRevenue
            ? b.revenue.compareTo(a.revenue)
            : b.sessions.compareTo(a.sessions);
        if (primary != 0) return primary;
        return a.label.compareTo(b.label);
      });
    }
    int hidden = 0;
    if (limit != null && rows.length > limit) {
      hidden = rows.length - limit;
      rows = rows.sublist(0, limit);
    }
    double max = 0;
    for (final row in rows) {
      final value = byRevenue ? row.revenue : row.sessions.toDouble();
      if (value > max) max = value;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          adminSectionTitle(title, subtitle: subtitle),
          if (rows.isEmpty)
            Text(
              'No data in this range.',
              style: GoogleFonts.inter(
                textStyle: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          for (final row in rows)
            _buildBarRow(
              label: row.label,
              fraction: max <= 0
                  ? 0
                  : (byRevenue ? row.revenue : row.sessions) / max,
              value: byRevenue
                  ? formatInr(row.revenue)
                  : '${row.sessions} · ${formatInr(row.revenue)}',
              color: color,
            ),
          if (hidden > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '+ $hidden more',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBarRow({
    required String label,
    required double fraction,
    required String value,
    required Color color,
  }) {
    final textStyle = GoogleFonts.inter(
      textStyle: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth * fraction.clamp(0.0, 1.0);
                return Stack(
                  children: [
                    Container(
                      height: 14,
                      decoration: BoxDecoration(
                        color: AppColors.border.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    Container(
                      height: 14,
                      width: fraction > 0 && width < 3 ? 3 : width,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 104,
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildScorecard(
    List<BookingsModel> bookings,
    List<DoctorModel> doctors,
  ) {
    final byUserId = AdminSupabaseController.doctorsByUserId(doctors);
    final Map<int, _DoctorScore> scores = {};
    for (final booking in bookings) {
      final refunded = AdminSupabaseController.isRefunded(booking);
      final paid = AdminSupabaseController.isPaid(booking);
      if (!paid && !refunded) continue;
      String name = (byUserId[booking.doctorId]?.name ?? '').trim();
      if (name.isEmpty) name = (booking.safeDoctor().name ?? '').trim();
      if (name.isEmpty) name = 'Doctor #${booking.doctorId}';
      final score = scores.putIfAbsent(
        booking.doctorId,
        () => _DoctorScore(booking.doctorId, name),
      );
      final rating = booking.rating ?? 0;
      if (rating > 0) {
        score.ratingTotal += rating;
        score.ratingCount++;
      }
      final status = AdminSupabaseController.normalizeStatus(
        booking.bookingStatus,
      );
      if (refunded || status == 'cancelled' || status == 'canceled') {
        score.cancelled++;
        continue;
      }
      score.paidSessions++;
      score.revenue += booking.price;
      score.sessionsByPatient[booking.userId] =
          (score.sessionsByPatient[booking.userId] ?? 0) + 1;
      if (status == 'completed') {
        score.completed++;
      } else if (status == 'noshow') {
        score.noShow++;
      } else if (AdminSupabaseController.isUnclosedPastBooking(booking)) {
        score.unclosed++;
      }
    }

    final list = scores.values.toList();
    list.sort((a, b) => b.revenue.compareTo(a.revenue));

    final List<Widget> rows = [
      adminSectionTitle(
        'Doctor scorecard',
        subtitle:
            'Completion = completed ÷ past paid sessions. Orange flags: '
            'completion under 80%, rating under 4, or sessions left open.',
      ),
    ];
    if (list.isEmpty) {
      rows.add(adminEmptyMessage('No paid sessions to score yet.'));
      return rows;
    }
    for (final score in list) {
      rows.add(_buildScoreCard(score));
    }
    return rows;
  }

  Widget _buildScoreCard(_DoctorScore score) {
    final lowCompletion = score.pastSessions > 0 && score.completionRate < 80;
    final lowRating = score.ratingCount > 0 && score.averageRating < 4;
    final flagged = lowCompletion || lowRating || score.unclosed > 0;
    final repeatRate = score.uniquePatients == 0
        ? 0
        : score.repeatPatients * 100 / score.uniquePatients;

    Widget metric(String label, String value, {bool warn = false}) {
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
            Text(
              value,
              style: GoogleFonts.inter(
                textStyle: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: warn ? AppColors.warningDark : AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: adminCardDecoration(
        borderColor: flagged ? AppColors.warning : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  score.name,
                  style: GoogleFonts.inter(
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              Text(
                formatInr(score.revenue),
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: AppColors.wellnessGreenDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              metric('Sessions', '${score.paidSessions}'),
              metric(
                'Completion',
                score.pastSessions == 0
                    ? '—'
                    : '${score.completionRate.toStringAsFixed(0)}%',
                warn: lowCompletion,
              ),
              metric(
                'Rating',
                score.ratingCount == 0
                    ? '—'
                    : '${score.averageRating.toStringAsFixed(1)} '
                          '(${score.ratingCount})',
                warn: lowRating,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              metric(
                'Patients',
                '${score.uniquePatients} · '
                    '${repeatRate.toStringAsFixed(0)}% repeat',
              ),
              metric(
                'No-show / cancel',
                '${score.noShow} / ${score.cancelled}',
                warn:
                    score.noShow + score.cancelled > 0 &&
                    (score.noShow + score.cancelled) * 5 >
                        score.paidSessions + score.cancelled,
              ),
              metric(
                'Left open',
                '${score.unclosed}',
                warn: score.unclosed > 0,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
