import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../route/route_module.dart';
import '../../utils/common_appbar.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import 'admin_widgets.dart';

/// Admin "Manage" tab: entry points to the operational and master-data
/// screens.
class AdminManagementHubScreen extends StatelessWidget {
  const AdminManagementHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar('Manage'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    adminSectionTitle(
                      'Growth',
                      subtitle: 'Understand demand and win patients back',
                    ),
                    _buildEntry(
                      icon: Icons.insights_outlined,
                      color: AppColors.medicalBlue,
                      title: 'Business Insights',
                      subtitle:
                          'Trends, top cities & areas, peak slots, doctor scorecard',
                      route: AppPage.adminInsights,
                    ),
                    _buildEntry(
                      icon: Icons.campaign_outlined,
                      color: AppColors.wellnessGreenDark,
                      title: 'Patient Re-engagement',
                      subtitle:
                          'Lapsed, one-time and abandoned-checkout patients',
                      route: AppPage.adminPatients,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    adminSectionTitle(
                      'Operations',
                      subtitle: 'Payments, Meet links, payouts and reviews',
                    ),
                    _buildEntry(
                      icon: Icons.sync_problem,
                      color: AppColors.warningDark,
                      title: 'Ops Queue',
                      subtitle:
                          'Verify payments, Meet links, close past sessions, payouts',
                      route: AppPage.adminOps,
                    ),
                    _buildEntry(
                      icon: Icons.star_outline,
                      color: AppColors.ratingBronze,
                      title: 'Ratings & Reviews',
                      subtitle: 'Average rating per doctor and low ratings',
                      route: AppPage.adminOpsFor(tab: 'ratings'),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    adminSectionTitle(
                      'People',
                      subtitle: 'Doctors and app users',
                    ),
                    _buildEntry(
                      icon: Icons.medical_services_outlined,
                      color: AppColors.therapyPurpleDark,
                      title: 'Doctors',
                      subtitle:
                          'Create / edit doctors, split, payouts, slots, areas',
                      route: AppPage.adminDoctors,
                    ),
                    _buildEntry(
                      icon: Icons.assignment_ind_outlined,
                      color: AppColors.therapyPurpleDark,
                      title: 'Doctor Applications',
                      subtitle:
                          'Review in-app applications: approve, send back, reject',
                      route: AppPage.adminDoctorApplications,
                    ),
                    _buildEntry(
                      icon: Icons.how_to_reg_outlined,
                      color: AppColors.wellnessGreenDark,
                      title: 'Onboard Doctor from Signup',
                      subtitle:
                          'Google Form CSV: profile, city, areas, photo, login',
                      route: AppPage.adminDoctorOnboarding,
                    ),
                    _buildEntry(
                      icon: Icons.people_outline,
                      color: AppColors.medicalBlueDark,
                      title: 'Users & Roles',
                      subtitle: 'Search users, change role, link a doctor',
                      route: AppPage.adminUsers,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    adminSectionTitle(
                      'Master Catalog',
                      subtitle: 'Cities, areas, session types, time slots',
                    ),
                    _buildEntry(
                      icon: Icons.location_city_outlined,
                      color: AppColors.wellnessGreenDark,
                      title: 'Cities & Areas',
                      subtitle: 'city_state and area tables',
                      route: AppPage.adminCatalogFor(tab: 'cities'),
                    ),
                    _buildEntry(
                      icon: Icons.healing_outlined,
                      color: AppColors.wellnessGreenDark,
                      title: 'Session Types & Time Slots',
                      subtitle: 'session_type and time_slot tables',
                      route: AppPage.adminCatalogFor(tab: 'sessions'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntry({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required String route,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: adminCardDecoration(),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(icon, color: color),
        ),
        title: Text(
          title,
          style: GoogleFonts.inter(
            textStyle: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        subtitle: Text(
          subtitle,
          style: GoogleFonts.inter(
            textStyle: const TextStyle(
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
        ),
        trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
        onTap: () => Get.toNamed(route),
      ),
    );
  }
}
