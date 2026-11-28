import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/doctor_model.dart';
import '../../model/user_model_supabase.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/constants.dart';
import '../../utils/database_schema.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'admin_widgets.dart';

/// Role values written to `users.userType` (role checks are
/// case-insensitive; 'Patient' matches what sign-up stores).
const List<String> adminUserTypes = ['Patient', 'Doctor', 'Admin'];

String _roleOf(UserModelSupabase user) {
  if (isAdminTypeUser(user)) return 'Admin';
  if (isDoctorTypeUser(user)) return 'Doctor';
  return 'Patient';
}

/// Admin user directory: search by name or mobile, open a user to change
/// the role or doctor link.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final TextEditingController _search = TextEditingController();
  List<UserModelSupabase> _users = [];
  bool _loading = true;
  String? _error;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _runSearch('');
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    final token = ++_token;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await AdminSupabaseController.to.searchUsers(
        query,
        limit: 100,
      );
      if (!mounted || token != _token) return;
      setState(() {
        _users = users;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() {
        _error = 'Could not search users: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openUser(UserModelSupabase user) async {
    final changed = await Get.to<bool>(() => AdminUserDetailScreen(user: user));
    if (changed == true) await _runSearch(_search.text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar('Users & Roles', isBackButtonVisible: true),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search by name or mobile number',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.arrow_forward),
                        onPressed: () => _runSearch(_search.text),
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: _runSearch,
                  ),
                ),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: PhysioProgressBar(card: false));
    }
    if (_error != null) {
      return adminEmptyMessage(_error!, icon: Icons.error_outline);
    }
    if (_users.isEmpty) {
      return adminEmptyMessage('No users found.');
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: _users.length,
      itemBuilder: (context, index) {
        final user = _users[index];
        final role = _roleOf(user);
        final name = (user.name ?? '').trim();
        Color roleColor = AppColors.wellnessGreenDark;
        if (role == 'Admin') roleColor = AppColors.therapyPurpleDark;
        if (role == 'Doctor') roleColor = AppColors.medicalBlueDark;
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: adminCardDecoration(),
          child: ListTile(
            onTap: () => _openUser(user),
            leading: CircleAvatar(
              backgroundColor: AppColors.medicalBlueLight,
              child: Text(
                name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.medicalBlueDark,
                ),
              ),
            ),
            title: Text(
              name.isEmpty ? 'User #${user.id}' : name,
              style: GoogleFonts.inter(
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            subtitle: Text('${user.mobileNumber ?? ''} · #${user.id}'),
            trailing: adminBadge(role, roleColor),
          ),
        );
      },
    );
  }
}

/// One user: booking counts, role and doctor link. Pops with `true` after a
/// save.
class AdminUserDetailScreen extends StatefulWidget {
  const AdminUserDetailScreen({super.key, required this.user});

  final UserModelSupabase user;

  @override
  State<AdminUserDetailScreen> createState() => _AdminUserDetailScreenState();
}

class _AdminUserDetailScreenState extends State<AdminUserDetailScreen> {
  final AdminSupabaseController _admin = AdminSupabaseController.to;

  bool _loading = true;
  bool _saving = false;
  int _patientBookings = 0;
  int _doctorBookings = 0;
  List<DoctorModel> _doctors = [];

  late String _role;
  int _doctorTableId = 0;

  /// Also point `doctor.userId` at this user (that is what bookings use).
  bool _updateDoctorRow = true;

  @override
  void initState() {
    super.initState();
    final type = (widget.user.userType ?? '').trim().toLowerCase();
    if (type == 'admin') {
      _role = 'Admin';
    } else if (type == 'doctor') {
      _role = 'Doctor';
    } else {
      _role = 'Patient';
    }
    _doctorTableId = widget.user.doctorId ?? 0;
    _load();
  }

  Future<void> _load() async {
    int patientCount = 0;
    int doctorCount = 0;
    List<DoctorModel> doctors = [];
    try {
      patientCount = await _admin.countBookingsFor(
        DatabaseSchema.bookingsUserId,
        widget.user.id,
      );
      doctorCount = await _admin.countBookingsFor(
        DatabaseSchema.bookingsDoctorId,
        widget.user.id,
      );
    } catch (_) {
      showErrorSnackbar('Could not count bookings for this user.');
    }
    try {
      doctors = await _admin.getAllDoctorsForAdmin();
    } catch (_) {
      showErrorSnackbar('Could not load doctors.');
    }
    if (!mounted) return;
    setState(() {
      _patientBookings = patientCount;
      _doctorBookings = doctorCount;
      _doctors = doctors;
      // The doctor row linked to this user wins over a stale users.doctorId.
      for (final doctor in doctors) {
        if ((doctor.userId ?? 0) == widget.user.id && (doctor.id ?? 0) > 0) {
          _doctorTableId = doctor.id!;
          break;
        }
      }
      _loading = false;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final previousRole = _roleOf(widget.user);
    if (_role == 'Admin' && previousRole != 'Admin') {
      final ok = await adminConfirm(
        title: 'Make this user an admin?',
        message:
            'Admins can see every booking and payout, and change doctors, '
            'users and the catalog.',
        confirmLabel: 'Make Admin',
        confirmColor: AppColors.therapyPurpleDark,
      );
      if (!ok) return;
    }
    if (_role == 'Doctor' && _doctorTableId <= 0) {
      showErrorSnackbar('Pick the doctor profile this user belongs to.');
      return;
    }
    setState(() => _saving = true);
    try {
      final doctorId = _role == 'Doctor' ? _doctorTableId : 0;
      await _admin.updateUserRole(
        userId: widget.user.id,
        userType: _role,
        doctorTableId: doctorId,
      );
      if (doctorId > 0 && _updateDoctorRow) {
        await _admin.saveDoctor(
          doctorTableId: doctorId,
          values: {DatabaseSchema.doctorUserId: widget.user.id},
        );
      }
      showSuccessSnackbar('User updated.');
      if (mounted) Get.back(result: true);
    } catch (e) {
      showErrorSnackbar('Could not update the user: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final name = (user.name ?? '').trim();
    final inAllowlist = ADMIN_MOBILE_LIST.contains(
      (user.mobileNumber ?? '').replaceAll(' ', '').trim(),
    );
    return Scaffold(
      appBar: commonAppBar('User', isBackButtonVisible: true),
      body: SafeArea(
        child: _loading
            ? const Center(child: PhysioProgressBar(card: false))
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            decoration: adminCardDecoration(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name.isEmpty ? 'User #${user.id}' : name,
                                  style: GoogleFonts.inter(
                                    textStyle: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text('Mobile: ${user.mobileNumber ?? '-'}'),
                                Text(
                                  'Email: ${(user.guestEmail ?? '').trim().isEmpty ? '-' : user.guestEmail}',
                                ),
                                Text('User ID: ${user.id}'),
                                Text('Stored role: ${user.userType ?? '-'}'),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          adminKpiGrid([
                            AdminKpiTile(
                              label: 'Bookings as patient',
                              value: '$_patientBookings',
                              icon: Icons.person_outline,
                            ),
                            AdminKpiTile(
                              label: 'Bookings as doctor',
                              value: '$_doctorBookings',
                              icon: Icons.medical_services_outlined,
                              color: AppColors.therapyPurple,
                            ),
                          ]),
                          const SizedBox(height: AppSpacing.lg),
                          adminSectionTitle('Role'),
                          if (inAllowlist)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                'This number is in the admin allowlist, so it '
                                'stays an admin whatever role is stored.',
                                style: GoogleFonts.inter(
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.warningDark,
                                  ),
                                ),
                              ),
                            ),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final role in adminUserTypes)
                                ChoiceChip(
                                  label: Text(role),
                                  selected: _role == role,
                                  selectedColor: AppColors.medicalBlueLight,
                                  onSelected: (_) =>
                                      setState(() => _role = role),
                                ),
                            ],
                          ),
                          if (_role == 'Doctor') ..._buildDoctorLink(),
                          const SizedBox(height: AppSpacing.lg),
                          ElevatedButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.save_outlined),
                            label: const Text('Save'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.medicalBlue,
                              foregroundColor: AppColors.textOnDark,
                              minimumSize: const Size(double.infinity, 50),
                            ),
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

  List<Widget> _buildDoctorLink() {
    final List<DropdownMenuItem<int>> items = [
      const DropdownMenuItem<int>(value: 0, child: Text('Choose a doctor')),
    ];
    bool listed = _doctorTableId == 0;
    final Set<int> seen = {};
    for (final doctor in _doctors) {
      final id = doctor.id ?? 0;
      if (id <= 0 || seen.contains(id)) continue;
      seen.add(id);
      if (id == _doctorTableId) listed = true;
      final linkedUserId = doctor.userId ?? 0;
      String note = '';
      if (linkedUserId > 0 && linkedUserId != widget.user.id) {
        note = ' (linked to user #$linkedUserId)';
      }
      items.add(
        DropdownMenuItem<int>(
          value: id,
          child: Text(
            '${(doctor.name ?? '').trim().isEmpty ? 'Doctor #$id' : doctor.name}$note',
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    if (!listed) {
      items.add(
        DropdownMenuItem<int>(
          value: _doctorTableId,
          child: Text('Doctor #$_doctorTableId (not found)'),
        ),
      );
    }
    return [
      const SizedBox(height: AppSpacing.md),
      DropdownButtonFormField<int>(
        initialValue: _doctorTableId,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Doctor profile (doctor.id)',
          border: OutlineInputBorder(),
        ),
        items: items,
        onChanged: (value) => setState(() => _doctorTableId = value ?? 0),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: const Text(
          'Also set that doctor\'s userId to this user (bookings and '
          'commissions use doctor.userId)',
        ),
        value: _updateDoctorRow,
        onChanged: (value) => setState(() => _updateDoctorRow = value ?? false),
      ),
    ];
  }
}
