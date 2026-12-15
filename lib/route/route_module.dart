import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:physio_connect/route/route_guards.dart';
import 'package:physio_connect/ui/dashboard/dashboard_binding.dart';
import 'package:physio_connect/ui/dashboard/doctor_dashboard_screen.dart';
import 'package:physio_connect/ui/signUp/signup_binding.dart';

import '../ui/admin/admin_catalog_screen.dart';
import '../ui/admin/admin_dashboard_screen.dart';
import '../ui/admin/admin_doctor_commission_screen.dart';
import '../ui/admin/admin_doctors_screen.dart';
import '../ui/admin/doctor_onboarding/admin_doctor_onboarding_screen.dart';
import '../ui/admin/doctor_applications/admin_doctor_application_review_screen.dart';
import '../ui/admin/doctor_applications/admin_doctor_applications_screen.dart';
import '../ui/doctor_application/doctor_application_screen.dart';
import '../ui/doctor_application/doctor_apply_verify_screen.dart';
import '../ui/admin/admin_insights_screen.dart';
import '../ui/admin/admin_management_hub_screen.dart';
import '../ui/admin/admin_ops_screen.dart';
import '../ui/admin/admin_patients_screen.dart';
import '../ui/admin/admin_users_screen.dart';
import '../ui/book_session/booking_session_bindings.dart';
import '../ui/book_session/confirmation_screen.dart';
import '../ui/book_session/date_time_screen.dart';
import '../ui/book_session/payment_screen.dart';
import '../ui/book_session/select_doctor_screen.dart';
import '../ui/book_session/service_area_screen.dart';
import '../ui/book_session/service_city_screen.dart';
import '../ui/book_session/session_type_screen.dart';
import '../ui/booking_history/booking_detail_route.dart';
import '../ui/booking_history/booking_history_screen.dart';
import '../ui/dashboard/dashboard_bottom_navigation_screen.dart';
import '../ui/doctors/doctor_directory_bindings.dart';
import '../ui/doctors/doctor_list_screen.dart';
import '../ui/doctors/doctor_profile_screen.dart';
import '../ui/logIn/login_binding.dart';
import '../ui/logIn/login_screen.dart';
import '../ui/profile/profile_about_us_screen.dart';
import '../ui/signUp/signup_screen.dart';
import '../ui/splash_binding.dart';
import '../ui/splash_screen.dart';
import '../ui/generate_prescription/generate_prescription_screen.dart';
import '../ui/manage_time_slot/manage_time_slot_screen.dart';

class AppPage {
  AppPage._();

  static const splashScreen = '/splash';
  static const loginScreen = '/login';
  static const signUpScreen = '/register';

  // Doctor applications (no platform account yet)
  static const doctorApply = '/doctor-apply';
  static const doctorApplication = '/doctor-application';
  static const dashboardScreen = '/dashboard';
  static const doctorDashboardScreen = '/doctorDashboard';
  static const selectServiceCity = '/selectServiceCity';
  static const selectServiceArea = '/selectServiceArea';
  static const selectDoctor = '/selectDoctor';
  static const selectSessionType = '/selectSessionType';
  static const selectDateAndTime = '/selectDateAndTime';
  static const performPayment = '/performPayment';
  static const bookingConfirmation = '/bookingConfirmation';
  static const String bookingHistory = '/booking-history';
  static const String bookingDetail = '/booking-detail';
  static const String userProfile = '/user-profile';
  static const String doctors = '/doctors';
  static const String doctorProfile = '/doctor-profile';
  static const String generatePrescription = '/generate-prescription';
  static const String manageTimeSlot = '/manage-time-slot';

  // Admin
  static const String adminOverview = '/admin-overview';
  static const String adminCommissions = '/admin-commissions';
  static const String adminBookings = '/admin-bookings';
  static const String adminManage = '/admin-manage';
  static const String adminOps = '/admin-ops';
  static const String adminDoctors = '/admin-doctors';
  static const String adminDoctorOnboarding = '/admin-doctor-onboarding';
  static const String adminDoctorApplications = '/admin-doctor-applications';
  static const String adminDoctorApplicationReview =
      '/admin-doctor-application-review';
  static const String adminUsers = '/admin-users';
  static const String adminCatalog = '/admin-catalog';
  static const String adminInsights = '/admin-insights';
  static const String adminPatients = '/admin-patients';

  /// Ops queue on one tab: 'payments', 'meet', 'unclosed', 'payouts' or
  /// 'ratings'.
  static String adminOpsFor({required String tab}) => '$adminOps?tab=$tab';

  /// Catalog on one tab: 'cities', 'areas', 'sessions' or 'slots'.
  static String adminCatalogFor({required String tab}) =>
      '$adminCatalog?tab=$tab';

  /// Bookings of one doctor (`doctor.userId`) for a date range, e.g.
  /// `/admin-bookings?doctorUserId=8&from=2026-11-01&to=2026-11-28`.
  /// Refresh-safe on web: all filters are in the URL.
  static String adminDoctorBookingsFor({
    required int doctorUserId,
    required DateTime from,
    required DateTime to,
    String? title,
  }) {
    final query = <String, String>{
      'doctorUserId': doctorUserId.toString(),
      'from': DateFormat('yyyy-MM-dd').format(from),
      'to': DateFormat('yyyy-MM-dd').format(to),
    };
    if (title != null && title.trim().isNotEmpty) query['title'] = title.trim();
    return Uri(path: adminBookings, queryParameters: query).toString();
  }

  /// URL of one booking, e.g. `/booking-detail?id=42` (refresh-safe on web).
  static String bookingDetailFor(int bookingId) =>
      '$bookingDetail?id=$bookingId';

  /// URL of one doctor profile, e.g. `/doctor-profile?id=7`.
  static String doctorProfileFor(int doctorId) => '$doctorProfile?id=$doctorId';

  /// Shown for any URL that is not a known page; the splash screen then
  /// sends the visitor to the dashboard or the login page.
  static final unknownRoute = GetPage(
    name: '/not-found',
    page: () => const SplashScreen(),
    binding: SplashBinding(),
  );

  static final routes = [
    GetPage(
      name: AppPage.splashScreen,
      page: () => const SplashScreen(),
      binding: SplashBinding(),
    ),

    //Auth
    GetPage(
      name: AppPage.loginScreen,
      page: () => const LoginScreen(),
      binding: LoginBinding(),
    ),
    GetPage(
      name: AppPage.signUpScreen,
      page: () => SignupScreen(),
      binding: SignUpBinding(),
    ),
    GetPage(
      name: AppPage.dashboardScreen,
      page: () => DashboardBottomNavigationScreen(currentIndex: 0),
      binding: DashboardBinding(),
      middlewares: [AuthGuard()],
    ),
    GetPage(
      name: AppPage.doctorDashboardScreen,
      page: () => DoctorDashboardScreen(),
      binding: DashboardBinding(),
      middlewares: [AuthGuard()],
    ),

    GetPage(
      name: AppPage.selectServiceCity,
      page: () => const ServiceCityScreen(),
      binding: BookingSessionBindings(),
      middlewares: [AuthGuard()],
    ),
    GetPage(
      name: AppPage.selectServiceArea,
      page: () => const ServiceAreaScreen(),
      binding: BookingSessionBindings(),
      middlewares: [AuthGuard(), BookingStepGuard((c) => c.selectedCity.value != null)],
    ),
    GetPage(
      name: AppPage.selectDoctor,
      page: () => const SelectDoctorScreen(),
      binding: BookingSessionBindings(),
      middlewares: [AuthGuard(), BookingStepGuard((c) => c.selectedArea.value != null)],
    ),
    GetPage(
      name: AppPage.selectSessionType,
      page: () => SessionTypeScreen(),
      binding: BookingSessionBindings(),
      middlewares: [AuthGuard(), BookingStepGuard((c) => c.selectedDoctor.value != null)],
    ),
    GetPage(
      name: AppPage.selectDateAndTime,
      page: () => DateTimeScreen(),
      binding: BookingSessionBindings(),
      middlewares: [AuthGuard(), BookingStepGuard((c) => c.selectedSessionType.value != null)],
    ),
    GetPage(
      name: AppPage.performPayment,
      page: () => PaymentScreen(),
      binding: BookingSessionBindings(),
      middlewares: [AuthGuard(), BookingStepGuard(
          (c) =>
              c.selectedSessionType.value != null &&
              c.appointmentDates.isNotEmpty,
        )],
    ),
    GetPage(
      name: AppPage.bookingConfirmation,
      page: () => ConfirmationScreen(),
      middlewares: [AuthGuard(), BookingStepGuard((c) => c.bookingsModel.value != null)],
    ),
    GetPage(
      name: AppPage.bookingHistory, page: () => BookingHistoryScreen(),
      middlewares: [AuthGuard()],
    ),
    GetPage(
      name: AppPage.bookingDetail,
      page: () => const BookingDetailRoute(),
      middlewares: [AuthGuard(), RequiresQueryGuard('id')],
    ),
    GetPage(
      name: AppPage.generatePrescription,
      page: () => const GeneratePrescriptionScreen(),
      middlewares: [AuthGuard()],
    ),
    GetPage(
      name: AppPage.manageTimeSlot,
      page: () => const ManageTimeSlotScreen(),
      middlewares: [AuthGuard()],
    ),
    GetPage(
      name: AppPage.userProfile, page: () => ProfileAboutUsScreen(),
      middlewares: [AuthGuard()],
    ),

    // Admin
    GetPage(
      name: AppPage.adminOverview,
      page: () => const AdminDashboardScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminCommissions,
      page: () => const AdminDoctorCommissionScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminBookings,
      page: () => BookingHistoryScreen.fromAdminQuery(Get.parameters),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminManage,
      page: () => const AdminManagementHubScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminOps,
      page: () => AdminOpsScreen(
        initialTab: Get.parameters['tab'] ?? 'payments',
      ),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminDoctors,
      page: () => const AdminDoctorsScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminDoctorOnboarding,
      page: () => const AdminDoctorOnboardingScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminDoctorApplications,
      page: () => const AdminDoctorApplicationsScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminDoctorApplicationReview,
      page: () => const AdminDoctorApplicationReviewScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.doctorApply,
      page: () => const DoctorApplyVerifyScreen(),
    ),
    GetPage(
      name: AppPage.doctorApplication,
      page: () => const DoctorApplicationScreen(),
      middlewares: [ApplicantGuard()],
    ),
    GetPage(
      name: AppPage.adminUsers,
      page: () => const AdminUsersScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminCatalog,
      page: () => AdminCatalogScreen(
        initialTab: Get.parameters['tab'] ?? 'cities',
      ),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminInsights,
      page: () => const AdminInsightsScreen(),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.adminPatients,
      page: () => AdminPatientsScreen(
        initialSegment: Get.parameters['segment'] ?? 'lapsed',
      ),
      middlewares: [AuthGuard(), AdminGuard()],
    ),
    GetPage(
      name: AppPage.doctors,
      page: () => const DoctorListScreen(),
      binding: DoctorDirectoryBindings(),
    ),
    GetPage(
      name: AppPage.doctorProfile,
      page: () => const DoctorProfileScreen(),
      binding: DoctorDirectoryBindings(),
      middlewares: [RequiresQueryGuard('id', fallback: AppPage.doctors)],
    ),
  ];
}
// General Physiotherapy
