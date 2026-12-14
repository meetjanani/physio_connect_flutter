import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';

import '../../model/bookings_model.dart';
import '../../model/doctor_model.dart';
import '../../model/user_model_supabase.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/constants.dart';
import '../../utils/view_extension.dart';

/// State for the admin Overview (platform commission) and Commissions
/// (doctor-wise) tabs. Both tabs share the same From / To range.
class AdminController extends GetxController {
  static AdminController get to => Get.isRegistered<AdminController>()
      ? Get.find<AdminController>()
      : Get.put(AdminController());

  final AdminSupabaseController adminSupabase = AdminSupabaseController.to;

  final isLoading = false.obs;
  final isAdmin = false.obs;

  /// True once the signed-in user's role has been read from storage.
  final roleChecked = false.obs;
  final errorMessage = ''.obs;

  // Date filter (inclusive, by bookingDate). Default: this month so far.
  final fromDate = DateTime(DateTime.now().year, DateTime.now().month, 1).obs;
  final toDate = DateTime.now().obs;

  /// 'today', '7', '30', 'month', 'lifetime' or '' (custom range).
  final selectedQuickFilter = 'month'.obs;

  final RxList<BookingsModel> bookings = <BookingsModel>[].obs;
  final RxList<DoctorModel> doctors = <DoctorModel>[].obs;
  final platformSummary = Rxn<AdminCommissionSummary>();
  final RxList<AdminCommissionSummary> doctorSummaries =
      <AdminCommissionSummary>[].obs;

  // Ops alerts, computed from the loaded range.
  final stuckPaymentCount = 0.obs;
  final heldReadyToReleaseCount = 0.obs;
  final missingMeetLinkCount = 0.obs;

  /// Paid sessions whose day has passed but are still open (blocks payouts).
  final unclosedPastCount = 0.obs;

  bool _doctorsLoaded = false;
  int _loadToken = 0;

  @override
  void onInit() {
    super.onInit();
    _start();
  }

  Future<void> _start() async {
    final user = await UserModelSupabase.getFromSecureStorage();
    isAdmin.value = isAdminTypeUser(user);
    roleChecked.value = true;
    if (isAdmin.value) {
      await loadData();
    }
  }

  Future<void> loadData({bool reloadDoctors = false}) async {
    if (!isAdmin.value) return;
    final token = ++_loadToken;
    isLoading.value = true;
    errorMessage.value = '';
    try {
      if (!_doctorsLoaded || reloadDoctors) {
        final doctorList = await adminSupabase.getAllDoctorsForAdmin();
        doctors.assignAll(doctorList);
        _doctorsLoaded = true;
      }
      final bookingList = await adminSupabase.getBookingsForAdmin(
        from: fromDate.value,
        to: toDate.value,
      );
      if (token != _loadToken) return;
      bookings.assignAll(bookingList);
      platformSummary.value = adminSupabase.buildPlatformSummary(
        bookingList,
        doctors,
      );
      doctorSummaries.assignAll(
        adminSupabase.buildDoctorWiseSummaries(bookingList, doctors),
      );
      _computeOpsAlerts(bookingList);
    } catch (e) {
      if (token != _loadToken) return;
      errorMessage.value = 'Could not load admin data. Pull down to retry.';
      showErrorSnackbar('Could not load admin data: $e');
    } finally {
      if (token == _loadToken) isLoading.value = false;
    }
  }

  void _computeOpsAlerts(List<BookingsModel> list) {
    int stuck = 0;
    int held = 0;
    int missingMeet = 0;
    int unclosed = 0;
    for (final booking in list) {
      if (AdminSupabaseController.isUnclosedPastBooking(booking)) unclosed++;

      final payment = AdminSupabaseController.normalizeStatus(
        booking.paymentStatus,
      );
      final hasOrder = (booking.orderId ?? '').trim().isNotEmpty;
      final refunded = AdminSupabaseController.isRefunded(booking);
      final cancelled = AdminSupabaseController.isCancelledStatus(booking);

      if (hasOrder &&
          !refunded &&
          !cancelled &&
          (payment == 'created' || payment == 'pending')) {
        stuck++;
      }

      if (AdminSupabaseController.isPaid(booking) &&
          !refunded &&
          AdminSupabaseController.isCompletedStatus(booking) &&
          (booking.razorpayTransferId ?? '').trim().isNotEmpty &&
          AdminSupabaseController.normalizeStatus(booking.transferStatus) !=
              'released') {
        held++;
      }

      if (AdminSupabaseController.isPaid(booking) &&
          !refunded &&
          booking.isOnlineSession &&
          AdminSupabaseController.isActiveBooking(booking) &&
          (booking.meetingUrl ?? '').trim().isEmpty) {
        missingMeet++;
      }
    }
    stuckPaymentCount.value = stuck;
    heldReadyToReleaseCount.value = held;
    missingMeetLinkCount.value = missingMeet;
    unclosedPastCount.value = unclosed;
  }

  // ---------------------------------------------------------------------------
  // Date filters
  // ---------------------------------------------------------------------------

  void setFromDate(DateTime picked) {
    fromDate.value = picked;
    if (picked.isAfter(toDate.value)) toDate.value = picked;
    selectedQuickFilter.value = '';
    loadData();
  }

  void setToDate(DateTime picked) {
    toDate.value = picked;
    if (picked.isBefore(fromDate.value)) fromDate.value = picked;
    selectedQuickFilter.value = '';
    loadData();
  }

  void filterToday() {
    final now = DateTime.now();
    fromDate.value = DateTime(now.year, now.month, now.day);
    toDate.value = now;
    selectedQuickFilter.value = 'today';
    loadData();
  }

  void applyQuickFilter(int days) {
    final now = DateTime.now();
    toDate.value = now;
    fromDate.value = now.subtract(Duration(days: days));
    selectedQuickFilter.value = days.toString();
    loadData();
  }

  /// Whole platform history: [PLATFORM_LIFETIME_START_DATE] to today.
  void filterLifetime() {
    fromDate.value = PLATFORM_LIFETIME_START_DATE;
    toDate.value = DateTime.now();
    selectedQuickFilter.value = 'lifetime';
    loadData();
  }

  void filterCurrentMonth() {
    final now = DateTime.now();
    fromDate.value = DateTime(now.year, now.month, 1);
    toDate.value = now;
    selectedQuickFilter.value = 'month';
    loadData();
  }

  // ---------------------------------------------------------------------------
  // CSV export
  // ---------------------------------------------------------------------------

  String get _rangeLabel =>
      '${AdminSupabaseController.dbDate(fromDate.value)}_to_'
      '${AdminSupabaseController.dbDate(toDate.value)}';

  Future<void> exportBookingsCsv() async {
    final csv = adminSupabase.buildBookingsCsv(bookings, doctors);
    await _shareCsv(csv, 'PhysioConnect platform commission $_rangeLabel');
  }

  Future<void> exportDoctorSummaryCsv() async {
    final csv = adminSupabase.buildDoctorSummaryCsv(doctorSummaries);
    await _shareCsv(csv, 'PhysioConnect doctor commission $_rangeLabel');
  }

  /// Shares a plain-text payout statement for one doctor and the current
  /// range (WhatsApp / email), so the doctor can reconcile their payouts.
  Future<void> shareDoctorStatement(AdminCommissionSummary summary) async {
    final text = adminSupabase.buildDoctorStatementText(
      summary: summary,
      bookings: bookings,
      from: fromDate.value,
      to: toDate.value,
    );
    final subject =
        'PhysioConnect statement ${summary.doctorName} $_rangeLabel';
    try {
      final result = await SharePlus.instance.share(
        ShareParams(text: text, subject: subject, title: subject),
      );
      if (result.status != ShareResultStatus.unavailable) return;
    } catch (_) {
      // Fall through to the clipboard.
    }
    try {
      await Clipboard.setData(ClipboardData(text: text));
      showSuccessSnackbar('Statement copied to clipboard.');
    } catch (e) {
      showErrorSnackbar('Could not share the statement: $e');
    }
  }

  /// Shares the CSV text with the system share sheet. Where sharing is not
  /// available (some browsers), copies it to the clipboard instead.
  Future<void> _shareCsv(String csv, String subject) async {
    if (bookings.isEmpty) {
      showErrorSnackbar('No bookings in this date range to export.');
      return;
    }
    try {
      final result = await SharePlus.instance.share(
        ShareParams(text: csv, subject: subject, title: subject),
      );
      if (result.status == ShareResultStatus.unavailable) {
        await _copyCsv(csv);
      }
    } catch (_) {
      await _copyCsv(csv);
    }
  }

  Future<void> _copyCsv(String csv) async {
    try {
      await Clipboard.setData(ClipboardData(text: csv));
      showSuccessSnackbar(
        'CSV copied to clipboard. Paste it into a spreadsheet.',
      );
    } catch (e) {
      showErrorSnackbar('Could not export CSV: $e');
    }
  }
}
