// lib/ui/booking/history/booking_history_screen.dart
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/ui/booking_history/session_booking_card.dart';
import 'package:physio_connect/utils/theme/app_colors.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../route/route_module.dart';
import '../../utils/common_appbar.dart';
import '../../utils/view_extension.dart';
import '../admin/admin_widgets.dart';
import 'booking_history_controller.dart';

class BookingHistoryScreen extends StatefulWidget {
  /// The optional arguments are used by the admin drill-down (one doctor,
  /// one date range). Patients and doctors use the plain constructor.
  const BookingHistoryScreen({
    super.key,
    this.initialDoctorUserId,
    this.initialFromDate,
    this.initialToDate,
    this.initialStatusSegment,
    this.customTitle,
  });

  /// Admin drill-down from `/admin-bookings?doctorUserId=..&from=..&to=..`.
  factory BookingHistoryScreen.fromAdminQuery(Map<String, String?> params) {
    final doctorUserId = int.tryParse(params['doctorUserId'] ?? '');
    final from = DateTime.tryParse(params['from'] ?? '');
    final to = DateTime.tryParse(params['to'] ?? '');
    final status = params['status'];
    final title = params['title'];
    return BookingHistoryScreen(
      initialDoctorUserId: (doctorUserId != null && doctorUserId > 0)
          ? doctorUserId
          : null,
      initialFromDate: from,
      initialToDate: to,
      initialStatusSegment: status,
      customTitle: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : null,
    );
  }

  /// `doctor.userId` (= `bookings.doctorId`).
  final int? initialDoctorUserId;
  final DateTime? initialFromDate;
  final DateTime? initialToDate;

  /// 'all', 'active', 'past' or 'cancelled'.
  final String? initialStatusSegment;
  final String? customTitle;

  bool get isDrillDown =>
      initialDoctorUserId != null ||
      initialFromDate != null ||
      initialToDate != null ||
      initialStatusSegment != null ||
      customTitle != null;

  @override
  State<BookingHistoryScreen> createState() => _BookingHistoryScreenState();
}

class _BookingHistoryScreenState extends State<BookingHistoryScreen> {
  late final BookingHistoryController controller;

  /// The admin Bookings tab and a doctor drill-down share one controller
  /// (cards and the detail page look it up untagged). A drill-down saves
  /// the tab's filters here and puts them back when it closes.
  bool _hadController = false;
  DateTime? _savedFromDate;
  DateTime? _savedToDate;
  int? _savedDoctorUserId;
  String _savedStatusSegment = 'all';

  static const List<String> _statusSegments = [
    'all',
    'active',
    'past',
    'cancelled',
  ];

  @override
  void initState() {
    super.initState();
    _hadController = Get.isRegistered<BookingHistoryController>();
    controller = _hadController
        ? Get.find<BookingHistoryController>()
        : Get.put(BookingHistoryController());
    if (widget.isDrillDown) {
      _applyDrillDownFilters();
    }
  }

  void _applyDrillDownFilters() {
    _savedFromDate = controller.fromDate.value;
    _savedToDate = controller.toDate.value;
    _savedDoctorUserId = controller.selectedDoctorUserId.value;
    _savedStatusSegment = controller.statusSegment.value;

    final from = widget.initialFromDate;
    final to = widget.initialToDate;
    if (from != null) controller.fromDate.value = from;
    if (to != null) controller.toDate.value = to;
    if (controller.fromDate.value.isAfter(controller.toDate.value)) {
      controller.toDate.value = controller.fromDate.value;
    }
    controller.selectedDoctorUserId.value = widget.initialDoctorUserId;
    final segment = widget.initialStatusSegment;
    controller.statusSegment.value =
        (segment != null && _statusSegments.contains(segment))
        ? segment
        : 'all';
    // After the first frame (no state changes during build). Until the
    // controller has read the user this is a no-op, and onInit then loads
    // with these filters.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) controller.getFilteredBookings();
    });
  }

  @override
  void dispose() {
    if (widget.isDrillDown && _hadController) {
      final savedFrom = _savedFromDate;
      final savedTo = _savedToDate;
      final savedDoctor = _savedDoctorUserId;
      final savedSegment = _savedStatusSegment;
      // After this frame, so no listener of the closing page is notified.
      Future.microtask(() {
        if (!Get.isRegistered<BookingHistoryController>()) return;
        final shared = Get.find<BookingHistoryController>();
        if (savedFrom != null) shared.fromDate.value = savedFrom;
        if (savedTo != null) shared.toDate.value = savedTo;
        shared.selectedDoctorUserId.value = savedDoctor;
        shared.statusSegment.value = savedSegment;
        shared.getFilteredBookings();
      });
    }
    super.dispose();
  }

  String _title() {
    if (controller.isAdmin.value) {
      final custom = widget.customTitle;
      if (custom != null && custom.isNotEmpty) return '$custom · Bookings';
      return 'All Bookings';
    }
    return controller.isDoctor.value ? "Doctor Dashboard" : "My Bookings";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Obx(
          () => commonAppBar(_title(), isBackButtonVisible: widget.isDrillDown),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                _buildDateFilter(context),
                Expanded(
                  child: Obx(
                    () => controller.isLoading.value
                        ? const Center(
                            child: PhysioProgressBar(
                              card: false,
                              message: 'Fetching your bookings…',
                            ),
                          )
                        : (controller.displayBookings.isEmpty
                              ? _buildEmptyState()
                              : _buildAppointmentsList()),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Patients and doctors see a one-line date-range summary by default; the
  /// full filter opens on tap. Admins keep it open (they use it constantly).
  bool? _filterExpandedOverride;

  bool get _filterExpanded =>
      _filterExpandedOverride ?? controller.isAdmin.value;

  Widget _buildFilterHeader() {
    final range =
        '${DateFormat('d MMM').format(controller.fromDate.value)} – '
        '${DateFormat('d MMM yyyy').format(controller.toDate.value)}';
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _filterExpandedOverride = !_filterExpanded),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            const Icon(
              Icons.date_range_rounded,
              size: 20,
              color: AppColors.medicalBlueDark,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Filter by Date',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                  Text(
                    range,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              _filterExpanded ? 'Done' : 'Change',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.medicalBlueDark,
              ),
            ),
            AnimatedRotation(
              turns: _filterExpanded ? 0.5 : 0,
              duration: const Duration(milliseconds: 180),
              child: const Icon(
                Icons.expand_more_rounded,
                color: AppColors.medicalBlueDark,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateFilter(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: AppColors.shadowLight,
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Obx(
        () => AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterHeader(),
          if (_filterExpanded) ...[
          SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final fromDate = Obx(
                () => buildDatePickerButton(
                  label: 'From',
                  date: controller.fromDate.value,
                  onTap: () => _selectDate(context, true),
                ),
              );
              final toDate = Obx(
                () => buildDatePickerButton(
                  label: 'To',
                  date: controller.toDate.value,
                  onTap: () => _selectDate(context, false),
                ),
              );
              if (constraints.maxWidth < 270) {
                return Column(
                  children: [fromDate, const SizedBox(height: 8), toDate],
                );
              }
              return Row(
                children: [
                  Expanded(child: fromDate),
                  const SizedBox(width: 12),
                  Expanded(child: toDate),
                ],
              );
            },
          ),
          SizedBox(height: 12),
          Obx(
            () => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (controller.isAdmin.value)
                  _buildQuickFilterChip(
                    'Today',
                    () => controller.filterToday(),
                  ),
                _buildQuickFilterChip(
                  'Last 7 days',
                  () => controller.applyQuickFilter(7),
                ),
                _buildQuickFilterChip(
                  'Last 30 days',
                  () => controller.applyQuickFilter(30),
                ),
                _buildQuickFilterChip(
                  'This month',
                  () => controller.filterCurrentMonth(),
                ),
                if (controller.isAdmin.value)
                  _buildQuickFilterChip(
                    'Lifetime',
                    () => controller.filterLifetime(),
                  ),
              ],
            ),
          ),
          Obx(
            () => controller.isAdmin.value
                ? _buildAdminFilters()
                : const SizedBox.shrink(),
          ),
          const SizedBox(height: 4),
          ],
        ],
      ),
        ),
      ),
    );
  }

  /// Admin only: doctor picker and Active / Past / Cancelled segments.
  Widget _buildAdminFilters() {
    final selected = controller.selectedDoctorUserId.value ?? 0;
    final List<DropdownMenuItem<int>> items = [
      const DropdownMenuItem<int>(value: 0, child: Text('All doctors')),
    ];
    bool selectedListed = selected == 0;
    // Dropdown values must be unique.
    final Set<int> listedUserIds = {};
    for (final doctor in controller.allDoctors) {
      final userId = doctor.userId ?? 0;
      if (userId <= 0 || listedUserIds.contains(userId)) continue;
      listedUserIds.add(userId);
      if (userId == selected) selectedListed = true;
      final name = (doctor.name ?? '').trim();
      final inactive = doctor.isActive == false ? ' (inactive)' : '';
      items.add(
        DropdownMenuItem<int>(
          value: userId,
          child: Text(
            '${name.isEmpty ? 'Doctor #$userId' : name}$inactive',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    if (!selectedListed) {
      // Doctor list still loading, or a doctor id from a link.
      items.add(
        DropdownMenuItem<int>(
          value: selected,
          child: Text(widget.customTitle ?? 'Doctor #$selected'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text(
          'Doctor',
          style: GoogleFonts.inter(
            textStyle: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            border: Border.all(
              color: AppColors.textMuted.withValues(alpha: 0.3),
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: DropdownButton<int>(
            value: selected,
            items: items,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            onChanged: (value) => controller.selectDoctorForAdmin(value),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildSegmentChip('all', 'All'),
            _buildSegmentChip('active', 'Active / Ongoing'),
            _buildSegmentChip('past', 'Past'),
            _buildSegmentChip('cancelled', 'Cancelled / Refunded'),
          ],
        ),
      ],
    );
  }

  Widget _buildSegmentChip(String segment, String label) {
    return adminFilterChip(
      label: label,
      selected: controller.statusSegment.value == segment,
      onTap: () => controller.selectStatusSegment(segment),
    );
  }

  Widget _buildQuickFilterChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.medicalBlueLight,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.medicalBlue),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            textStyle: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: AppColors.medicalBlueDark,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _selectDate(BuildContext context, bool isFromDate) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isFromDate
          ? controller.fromDate.value
          : controller.toDate.value,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(Duration(days: 365)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.light(primary: AppColors.medicalBlue),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      if (isFromDate) {
        controller.fromDate.value = picked;
        if (picked.isAfter(controller.toDate.value)) {
          controller.toDate.value = picked;
        }
      } else {
        controller.toDate.value = picked;
        if (picked.isBefore(controller.fromDate.value)) {
          controller.fromDate.value = picked;
        }
      }
      controller.getFilteredBookings();
    }
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.event_busy, size: 64, color: AppColors.medicalBlueLight),
          const SizedBox(height: 16),
          Text(
            'No appointments found',
            style: GoogleFonts.inter(
              textStyle: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            controller.isAdmin.value
                ? 'Try another date range, doctor or status'
                : 'Try adjusting your filter or book a new appointment',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              textStyle: TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
          ),
          if (!controller.isAdmin.value) const SizedBox(height: 24),
          if (!controller.isAdmin.value)
            ElevatedButton.icon(
              onPressed: () => Get.toNamed(AppPage.selectServiceCity),
              icon: Icon(Icons.add),
              label: Text('Book Appointment'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.medicalBlue,
                foregroundColor: AppColors.textOnDark,
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAppointmentsList() {
    final bookings = controller.displayBookings;
    final showCount = controller.isAdmin.value;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: bookings.length + (showCount ? 1 : 0),
      itemBuilder: (context, index) {
        if (showCount) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Showing ${bookings.length} of '
                '${controller.upComingBookings.length} bookings',
                style: GoogleFonts.inter(
                  textStyle: TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            );
          }
          return SessionBookingCard(
            bookings[index - 1],
            key: ValueKey('booking-${bookings[index - 1].id}'),
          );
        }
        final appointment = bookings[index];
        return SessionBookingCard(appointment);
      },
    );
  }
}
