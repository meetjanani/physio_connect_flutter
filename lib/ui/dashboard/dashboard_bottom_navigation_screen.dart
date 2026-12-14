import 'package:flutter/material.dart';
import 'package:physio_connect/ui/dashboard/dashboard_controller.dart';
import 'package:physio_connect/ui/dashboard/dashboard_screen.dart';
import 'package:physio_connect/ui/help/help_support_screen.dart';
import 'package:physio_connect/utils/theme/app_colors.dart';
import '../../model/user_model_supabase.dart';
import '../../route/route_guards.dart';
import '../admin/admin_dashboard_screen.dart';
import '../admin/admin_doctor_commission_screen.dart';
import '../admin/admin_management_hub_screen.dart';
import '../doctor_practice/doctor_earnings_overview_screen.dart';
import '../doctor_practice/doctor_patients_screen.dart';
import '../doctor_practice/doctor_today_screen.dart';
import '../../utils/constants.dart';
import '../booking_history/booking_history_screen.dart';
import '../profile/profile_about_us_screen.dart';

class DashboardBottomNavigationScreen extends StatefulWidget {
  DashboardBottomNavigationScreen({super.key, required this.currentIndex});
  int currentIndex;

  @override
  State<DashboardBottomNavigationScreen> createState() =>
      _DashboardBottomNavigationScreenState();
}

class _DashboardBottomNavigationScreenState
    extends State<DashboardBottomNavigationScreen> {
  final DashboardController controller = DashboardController.to;

  List<Widget> _buildScreens = [];
  bool _isAdmin = false;
  bool _isDoctor = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    UserModelSupabase.getFromSecureStorage().then((value) {
      setState(() {
        controller.userModelSupabase = value;
        _isAdmin = isAdminTypeUser(value);
        _isDoctor = !_isAdmin && isDoctorTypeUser(value);
        AdminGuard.markAdminSession(_isAdmin);
        _initializeScreens();
        _ready = true;
      });
    });
  }

  // GeneratePrescriptionScreen // Make it on_Demand from doctor side, and only show if doctor is allowed to generate prescription.
  // DoctorEarningsScreen // Make it on_Demand from doctor side, and only show if doctor is allowed to generate prescription.
  void _initializeScreens() {
    if (_isAdmin) {
      _buildScreens = [
        const AdminDashboardScreen(),
        const AdminDoctorCommissionScreen(),
        BookingHistoryScreen(),
        const AdminManagementHubScreen(),
        ProfileAboutUsScreen(),
      ];
      return;
    }
    if (_isDoctor) {
      _buildScreens = [
        const DoctorTodayScreen(),
        BookingHistoryScreen(),
        const DoctorPatientsScreen(),
        const DoctorEarningsOverviewScreen(),
        ProfileAboutUsScreen(),
      ];
      return;
    }
    _buildScreens = [
      DashboardScreen(),
      BookingHistoryScreen(),
      ProfileAboutUsScreen(),
      HelpSupportScreen()
    ];
    // if (_isDoctor) {
    //   _buildScreens = [
    //     // const DoctorEarningsScreen(),
    //     GeneratePrescriptionScreen(),
    //   ];
    // }
  }

  void onTapped(int index) {
    setState(() {
      widget.currentIndex = index;
    });
  }

  List<BottomNavigationBarItem> _adminItems() {
    return const [
      BottomNavigationBarItem(
        icon: Icon(Icons.dashboard_outlined),
        activeIcon: Icon(Icons.dashboard),
        label: 'Overview',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.account_balance_wallet_outlined),
        activeIcon: Icon(Icons.account_balance_wallet),
        label: 'Commissions',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.history),
        activeIcon: Icon(Icons.history),
        label: 'Bookings',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.tune_outlined),
        activeIcon: Icon(Icons.tune),
        label: 'Manage',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.person_outline),
        activeIcon: Icon(Icons.person),
        label: 'Profile',
      ),
    ];
  }

  List<BottomNavigationBarItem> _doctorItems() {
    return const [
      BottomNavigationBarItem(
        icon: Icon(Icons.today_outlined),
        activeIcon: Icon(Icons.today),
        label: 'Today',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.history),
        activeIcon: Icon(Icons.history),
        label: 'Bookings',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.people_outline),
        activeIcon: Icon(Icons.people),
        label: 'Patients',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.account_balance_wallet_outlined),
        activeIcon: Icon(Icons.account_balance_wallet),
        label: 'Earnings',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.person_outline),
        activeIcon: Icon(Icons.person),
        label: 'Profile',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final items = _isAdmin
        ? _adminItems()
        : _isDoctor
        ? _doctorItems()
        : [
      BottomNavigationBarItem(
        icon: Icon(Icons.home_outlined),
        activeIcon: Icon(Icons.home),
        label: 'Home',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.history),
        activeIcon: Icon(Icons.history),
        label: 'Bookings',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.person_outline),
        activeIcon: Icon(Icons.person),
        label: 'Profile',
      ),
      BottomNavigationBarItem(
        icon: Icon(Icons.medical_information_outlined),
        activeIcon: Icon(Icons.medical_information),
        label: 'About Us',
      ),
    ];

    if (!_ready) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: _buildScreens[widget.currentIndex.clamp(0, _buildScreens.length - 1)],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: AppColors.shadowLight,
              blurRadius: 10,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
          child: BottomNavigationBar(
            items: items,
            currentIndex: widget.currentIndex.clamp(0, items.length - 1),
            onTap: onTapped,
            selectedItemColor: AppColors.wellnessGreen,
            unselectedItemColor: AppColors.textMuted,
            selectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
            unselectedLabelStyle: const TextStyle(fontSize: 12),
            showUnselectedLabels: true,
            backgroundColor: AppColors.surface,
            elevation: 0,
            type: BottomNavigationBarType.fixed,
          ),
        ),
      ),
    );
  }
}