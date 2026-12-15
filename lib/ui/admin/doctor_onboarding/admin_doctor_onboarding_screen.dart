import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../model/user_model_supabase.dart';
import '../../../supabase/admin_supabase_controller.dart';
import '../../../utils/common_appbar.dart';
import '../../../utils/database_schema.dart';
import '../../../utils/theme/app_colors.dart';
import '../../../utils/theme/app_spacing.dart';
import '../../../utils/view_extension.dart';
import '../admin_doctors_screen.dart';
import '../admin_widgets.dart';
import '../../doctor_application/doctor_application_api.dart';
import 'doctor_onboarding_service.dart';
import 'doctor_signup_csv.dart';

/// Admin: turns one answer of the "Doctor Profile Signup" Google Form into a
/// ready doctor profile.
///
/// 1. Paste the form's CSV export and pick the doctor by email.
/// 2. Review what will be found or created (reads only).
/// 3. Run: city, doctor row + session types, areas, photo, doctor role and
///    login mobile number, each reported as a checklist line.
///
/// Opened with an [ApplicationApproval] as the route argument, it approves
/// an in-app application instead: no CSV, the user is created when the
/// number has none, the photo comes from the doctor's upload, and the
/// application is marked approved once every step succeeds.
class AdminDoctorOnboardingScreen extends StatefulWidget {
  const AdminDoctorOnboardingScreen({super.key});

  @override
  State<AdminDoctorOnboardingScreen> createState() =>
      _AdminDoctorOnboardingScreenState();
}

class _AdminDoctorOnboardingScreenState
    extends State<AdminDoctorOnboardingScreen> {
  final DoctorOnboardingService _service = DoctorOnboardingService();

  final TextEditingController _csv = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _city = TextEditingController();
  final TextEditingController _photo = TextEditingController();
  final TextEditingController _split = TextEditingController();
  final TextEditingController _mobile = TextEditingController();
  final List<TextEditingController> _areaNames = [];

  List<DoctorSignupRow> _rows = [];
  OnboardingPlan? _plan;
  List<Map<String, dynamic>> _sessionTypes = [];
  List<OnboardingStepResult> _results = [];

  bool _loadingPlan = false;
  bool _running = false;

  /// Set when approving an in-app application.
  ApplicationApproval? _approval;
  final DoctorApplicationApi _applicationApi = DoctorApplicationApi();
  bool _approved = false;

  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    if (args is ApplicationApproval) {
      _approval = args;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadApplication(args),
      );
    }
  }

  Future<void> _loadApplication(ApplicationApproval approval) async {
    setState(() {
      _loadingPlan = true;
      _plan = null;
      _results = [];
    });
    try {
      final plan = await _service.buildPlanFromApplication(
        approval.application,
        edits: approval.adminEdits,
        existingUsers: approval.existingUsers,
      );
      final path = approval.application.photoPath;
      if (path.isNotEmpty) {
        plan.photoLoader = () => _applicationApi.fileBytes(path);
      }
      await _showPlan(plan);
    } catch (e) {
      showErrorSnackbar('Could not prepare this application: $e');
    } finally {
      if (mounted) setState(() => _loadingPlan = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_csv, _email, _city, _photo, _split, _mobile]) {
      c.dispose();
    }
    for (final c in _areaNames) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _readCsv() {
    try {
      final rows = DoctorSignupRow.parseExport(_csv.text);
      setState(() {
        _rows = rows;
        _plan = null;
        _results = [];
      });
      if (rows.isEmpty) showErrorSnackbar('No doctor rows found in the CSV.');
    } on FormatException catch (e) {
      showErrorSnackbar(e.message);
    } catch (e) {
      showErrorSnackbar('Could not read the CSV: $e');
    }
  }

  Future<void> _openByEmail() async {
    final email = _email.text.trim().toLowerCase();
    final row = _rows.firstWhereOrNull((r) => r.email == email);
    if (row == null) {
      showErrorSnackbar('No signup in this CSV uses $email.');
      return;
    }
    await _loadPlan(row);
  }

  Future<void> _loadPlan(DoctorSignupRow row) async {
    setState(() {
      _loadingPlan = true;
      _plan = null;
      _results = [];
      _email.text = row.email;
    });
    try {
      final plan = await _service.buildPlan(row);
      await _showPlan(plan);
    } catch (e) {
      showErrorSnackbar('Could not check this doctor: $e');
    } finally {
      if (mounted) setState(() => _loadingPlan = false);
    }
  }

  Future<void> _showPlan(OnboardingPlan plan) async {
    final sessionTypes = await AdminSupabaseController.to.getCatalogRows(
      DatabaseSchema.sessionTypeTable,
      orderColumn: DatabaseSchema.sessionTypeOrderBy,
    );
    for (final c in _areaNames) {
      c.dispose();
    }
    _areaNames
      ..clear()
      ..addAll(plan.areas.map((a) => TextEditingController(text: a.name)));
    _city.text = plan.cityName;
    _photo.text = plan.photoUrl;
    _split.text = '${plan.percentageSplit}';
    _mobile.text = '';
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _sessionTypes = sessionTypes;
    });
  }

  Future<void> _pickUserManually() async {
    final plan = _plan;
    if (plan == null) return;
    final picked = await Get.dialog<UserModelSupabase>(
      const AdminUserPickerDialog(),
    );
    if (picked == null) return;
    plan.user = picked;
    plan.newUser = null;
    plan.existingDoctor = await _service.findDoctorByUserId(picked.id);
    if (mounted) setState(() {});
  }

  Future<void> _recheckAreas() async {
    final plan = _plan;
    if (plan == null) return;
    _applyEdits(plan);
    try {
      await _service.refreshAreaMatches(plan);
    } catch (e) {
      showErrorSnackbar('Could not check the areas: $e');
    }
    if (mounted) setState(() {});
  }

  /// Copies the editable fields into [plan]. Returns an error, or null.
  String? _applyEdits(OnboardingPlan plan) {
    plan.cityName = titleCase(_city.text);
    for (int i = 0; i < plan.areas.length && i < _areaNames.length; i++) {
      plan.areas[i].name = titleCase(_areaNames[i].text);
    }
    if (plan.application == null) plan.photoUrl = _photo.text.trim();
    final split = int.tryParse(_split.text.trim());
    if (split == null || split < 0 || split > 100) {
      return 'Doctor split must be a number from 0 to 100.';
    }
    plan.percentageSplit = split;
    if (_mobile.text.trim().isEmpty) {
      plan.newMobileNumber = '';
    } else {
      final mobile = DoctorOnboardingService.normalizeIndianMobile(
        _mobile.text,
      );
      if (mobile == null) {
        return 'Enter the new login number as 10 digits, e.g. 9876543210.';
      }
      plan.newMobileNumber = mobile;
    }
    if (plan.cityName.isEmpty) return 'Enter the city.';
    if (plan.user == null && plan.newUser == null) {
      return 'Link a registered user first. The doctor must sign up in the '
          'app before a profile can be made.';
    }
    return null;
  }

  Future<void> _run() async {
    final plan = _plan;
    if (plan == null || _running) return;
    final error = _applyEdits(plan);
    if (error != null) {
      showErrorSnackbar(error);
      return;
    }
    // Area names or the city may have changed since the last check.
    try {
      await _service.refreshAreaMatches(plan);
    } catch (_) {}

    final user = plan.user;
    final newUser = plan.newUser;
    final included = plan.areas.where((a) => a.include).toList();
    final newAreas = included.where((a) => !a.exists).map((a) => a.name);
    final lines = <String>[
      if (user == null && newUser != null)
        '• Create the user ${newUser.name} with login number '
            '${newUser.mobileNumber}',
      '• ${plan.existingDoctor == null ? 'Create' : 'Update'} the doctor '
          'profile for ${plan.row.name}'
          '${user == null ? '' : ' (user #${user.id})'}',
      '• ${plan.sessionTypeIds.length} session types, doctor split '
          '${plan.percentageSplit}%',
      if (plan.existingCityId == null) '• Create the city ${plan.cityName}',
      if (newAreas.isNotEmpty) '• Create areas: ${newAreas.join(', ')}',
      if (plan.assignAreasToDoctor && included.isNotEmpty)
        '• Assign this doctor to areas that have no doctor',
      if (plan.photoUrl.isNotEmpty || plan.photoLoader != null)
        '• Copy the profile picture to $doctorPhotoStorageFolder/',
      '• Set the user role to Doctor',
      if (plan.newMobileNumber.isNotEmpty)
        '• Change the login number from ${user?.mobileNumber ?? '-'} to '
            '${plan.newMobileNumber}. The doctor signs in with the new '
            'number from now on; the old number stops reaching this '
            'account.',
    ];
    if (plan.application != null) {
      lines.add(
        '• Mark the application approved and email the doctor. The profile '
        '${plan.doctorIsActive ? 'is live for patients straight away' : 'stays hidden (Active is off)'}.',
      );
    }
    final ok = await adminConfirm(
      title: plan.application != null
          ? 'Approve ${plan.row.name}?'
          : 'Onboard ${plan.row.name}?',
      message: 'This writes to the live database:\n\n${lines.join('\n')}',
      confirmLabel: plan.application != null
          ? 'Approve and onboard'
          : 'Onboard doctor',
    );
    if (!ok) return;

    setState(() {
      _running = true;
      _results = [];
    });
    try {
      await _service.run(
        plan,
        onStep: (result) {
          if (mounted) setState(() => _results = [..._results, result]);
        },
      );
      var failed = _results.where((r) => !r.ok).length;
      if (failed == 0 && plan.application != null) {
        failed += await _markApproved(plan) ? 0 : 1;
      }
      if (failed == 0) {
        showSuccessSnackbar(
          plan.application != null
              ? '${plan.row.name} is approved and live.'
              : '${plan.row.name} is onboarded.',
        );
      } else {
        showErrorSnackbar(
          '$failed step${failed == 1 ? '' : 's'} did not finish. Fix and run '
          'again; finished steps are not repeated.',
        );
      }
    } catch (e) {
      showErrorSnackbar('Onboarding stopped: $e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  /// Last step for an application: record the approval. Returns success.
  Future<bool> _markApproved(OnboardingPlan plan) async {
    final approval = _approval;
    final doctorId = plan.existingDoctor?.id;
    final userId = plan.user?.id;
    if (approval == null || doctorId == null || userId == null) return false;
    OnboardingStepResult result;
    try {
      await _applicationApi.adminMarkApproved(
        id: approval.application.id,
        doctorId: doctorId,
        userId: userId,
        fieldReview: approval.fieldReview,
        adminEdits: approval.adminEdits,
        overallNote: approval.overallNote,
      );
      _approved = true;
      result = OnboardingStepResult(
        'Application',
        true,
        'Marked approved; the doctor was emailed',
      );
    } catch (e) {
      result = OnboardingStepResult(
        'Application',
        false,
        'The profile is made, but the application could not be marked '
            'approved: $e. Run again to retry.',
      );
    }
    if (mounted) setState(() => _results = [..._results, result]);
    return result.ok;
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar(
        _approval != null ? 'Approve Doctor' : 'Onboard Doctor',
        isBackButtonVisible: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_approval == null) ..._buildCsvSection(),
                    if (_loadingPlan)
                      const Padding(
                        padding: EdgeInsets.all(AppSpacing.lg),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    if (_plan != null) ..._buildPlanSection(_plan!),
                    if (_results.isNotEmpty) ..._buildResults(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: adminCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _note(String text, {Color color = AppColors.textSecondary}) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Text(
        text,
        style: GoogleFonts.inter(
          textStyle: TextStyle(fontSize: 12.5, color: color, height: 1.35),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int maxLines = 1,
    String? hint,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  List<Widget> _buildCsvSection() {
    return [
      adminSectionTitle(
        '1. Signup responses',
        subtitle:
            'Google Form > Responses > Download responses (.csv). Open the '
            'file, copy everything and paste it here.',
      ),
      _card([
        _field(
          _csv,
          'CSV export',
          maxLines: 6,
          hint: '"Timestamp","Username","Name",...',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: ElevatedButton.icon(
            onPressed: _readCsv,
            icon: const Icon(Icons.table_view_outlined),
            label: const Text('Read CSV'),
          ),
        ),
        if (_rows.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _email,
                  decoration: const InputDecoration(
                    labelText: 'Doctor email (Username column)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _openByEmail(),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _loadingPlan ? null : _openByEmail,
                child: const Text('Check'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _note('${_rows.length} signups in this file. Tap one to check it.'),
          ..._rows.map(
            (row) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(row.name.isEmpty ? row.email : row.name),
              subtitle: Text('${row.email} · ${row.city}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _loadingPlan ? null : () => _loadPlan(row),
            ),
          ),
        ],
      ]),
    ];
  }

  List<Widget> _buildPlanSection(OnboardingPlan plan) {
    final row = plan.row;
    final user = plan.user;
    final prices = row.suggestedPrices;
    return [
      adminSectionTitle(
        '2. Review ${row.name}',
        subtitle: 'Nothing is saved until you tap Onboard doctor.',
      ),

      // Registered user.
      _card([
        Text('Registered user', style: _labelStyle),
        if (user == null && plan.newUser != null) ...[
          _note(
            'No user has ${plan.newUser!.mobileNumber} yet. A user is '
            'created for ${plan.newUser!.name} with this number, so the '
            'doctor signs in with it.',
            color: AppColors.textPrimary,
          ),
        ] else if (user != null) ...[
          _note(
            '${user.name ?? ''} · ${user.mobileNumber ?? '-'} · '
            '${user.userType ?? ''} · user #${user.id}',
            color: AppColors.textPrimary,
          ),
          if (plan.existingDoctor != null)
            _note(
              'Already has doctor profile #${plan.existingDoctor!.id}. It '
              'will be updated, keeping its time slots and Razorpay details.',
              color: AppColors.warningDark,
            ),
        ] else if (plan.emailMatches.length > 1) ...[
          _note(
            plan.application != null
                ? '${plan.emailMatches.length} users have this number. Pick one:'
                : '${plan.emailMatches.length} users have this email. Pick one:',
            color: AppColors.warningDark,
          ),
          ...plan.emailMatches.map(
            (u) => ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(u.name ?? 'User #${u.id}'),
              subtitle: Text('${u.mobileNumber ?? ''} · #${u.id}'),
              onTap: () async {
                plan.user = u;
                plan.existingDoctor = await _service.findDoctorByUserId(u.id);
                if (mounted) setState(() {});
              },
            ),
          ),
        ] else
          _note(
            'No user has ${row.email} as their email. The doctor has to sign '
            'up in the app (and add this email in Profile), or link the '
            'right user yourself.',
            color: AppColors.errorDark,
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _pickUserManually,
            icon: const Icon(Icons.person_search_outlined),
            label: Text(user == null ? 'Link a user' : 'Change user'),
          ),
        ),
      ]),

      // Profile values from the form.
      _card([
        Text('Doctor profile', style: _labelStyle),
        _kv('Name', row.name),
        _kv('Degree', row.qualification),
        _kv('Experience', '${row.experience}  (form: "${row.rawExperience}")'),
        _kv(
          'Registration no.',
          row.hasRegistrationNumber
              ? row.registrationNumber
              : 'none yet (form: "${row.registrationNumber}")',
        ),
        _kv('About', row.about, maxLines: 3),
        _kv(
          'Suggested price',
          prices.isEmpty
              ? row.rawPrice
              : '₹${prices.join(' – ₹')}  (not saved: session price comes '
                    'from the session type)',
        ),
        const SizedBox(height: 8),
        _field(
          _split,
          'Doctor share % (${row.agreedToPlatformFee ? 'agreed to the 20% fee' : 'did not agree to the 20% fee'})',
          keyboardType: TextInputType.number,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Active (visible to patients)'),
          value: plan.doctorIsActive,
          onChanged: (value) => setState(() => plan.doctorIsActive = value),
        ),
      ]),

      // Session types.
      _card([
        Text('Session types (from Specialties)', style: _labelStyle),
        ...plan.specialtyMatches.entries
            .where((e) => e.value == null)
            .map(
              (e) => _note(
                'No session type matches "${e.key}". Tick one below if it '
                'should count.',
                color: AppColors.warningDark,
              ),
            ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _sessionTypes.map((type) {
            final id = int.tryParse('${type[DatabaseSchema.sessionTypeId]}');
            if (id == null) return const SizedBox.shrink();
            final active = type[DatabaseSchema.sessionTypeIsActive] != false;
            return FilterChip(
              label: Text(
                '${type[DatabaseSchema.sessionTypeName] ?? '#$id'}'
                '${active ? '' : ' (inactive)'}',
              ),
              selected: plan.sessionTypeIds.contains(id),
              onSelected: (selected) => setState(() {
                if (selected) {
                  plan.sessionTypeIds.add(id);
                } else {
                  plan.sessionTypeIds.remove(id);
                }
              }),
            );
          }).toList(),
        ),
      ]),

      // City and areas.
      _card([
        Text('City and areas', style: _labelStyle),
        const SizedBox(height: 8),
        _field(_city, 'City'),
        _note(
          plan.existingCityId != null
              ? 'Found city #${plan.existingCityId}.'
              : 'Not found: it will be created.',
          color: plan.existingCityId != null
              ? AppColors.wellnessGreenDark
              : AppColors.warningDark,
        ),
        const SizedBox(height: 8),
        for (int i = 0; i < plan.areas.length; i++) _areaRow(plan, i),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _recheckAreas,
            icon: const Icon(Icons.refresh),
            label: const Text('Check city and areas again'),
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Assign this doctor to the areas'),
          subtitle: const Text(
            'Sets area.doctorId on new areas and on areas with no doctor. '
            'Areas that already have a doctor are left alone.',
          ),
          value: plan.assignAreasToDoctor,
          onChanged: (value) =>
              setState(() => plan.assignAreasToDoctor = value),
        ),
      ]),

      // Photo and login.
      if (plan.application != null)
        _card([
          Text('Profile picture and login', style: _labelStyle),
          _note(
            plan.photoLoader != null
                ? 'The photo the doctor uploaded is copied to '
                      '$doctorPhotoStorageFolder/ and set on the profile.'
                : 'The application has no photo.',
          ),
          _note(
            'The doctor signs in with ${plan.newUser?.mobileNumber ?? user?.mobileNumber ?? 'their number'}, '
            'the number they verified when applying.',
          ),
        ])
      else
        _card([
          Text('Profile picture', style: _labelStyle),
          const SizedBox(height: 8),
          _field(
            _photo,
            'Photo link (Drive link from the form, or any image URL)',
          ),
          _note(
            'The Drive file must be shared as "Anyone with the link", or paste '
            'a direct image link instead. It is copied to Firebase Storage '
            '($doctorPhotoStorageFolder/) and set as the profile picture.',
          ),
          const SizedBox(height: 12),
          Text('Login mobile number', style: _labelStyle),
          const SizedBox(height: 8),
          _field(
            _mobile,
            'New login number (leave empty to keep ${user?.mobileNumber ?? 'the current one'})',
            keyboardType: TextInputType.phone,
            hint: '9876543210',
          ),
          _note(
            'Doctors sign in with this number and an SMS code. The number must '
            'not belong to another user. A Firebase test number also needs to '
            'be added in the Firebase Console (Authentication > Sign-in '
            'method > Phone).',
          ),
        ]),

      ElevatedButton.icon(
        onPressed: _running || _approved ? null : _run,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.medicalBlue,
          foregroundColor: AppColors.textOnDark,
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
        icon: _running
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.textOnDark,
                ),
              )
            : const Icon(Icons.how_to_reg_outlined),
        label: Text(
          _approved
              ? 'Approved'
              : _running
              ? 'Onboarding…'
              : plan.application != null
              ? 'Approve and onboard'
              : 'Onboard doctor',
        ),
      ),
      const SizedBox(height: AppSpacing.md),
    ];
  }

  Widget _areaRow(OnboardingPlan plan, int index) {
    final area = plan.areas[index];
    String status;
    Color color;
    if (!area.exists) {
      status = 'New area';
      color = AppColors.warningDark;
    } else if (area.existingDoctorId == null) {
      status = 'Found #${area.existingAreaId}, no doctor yet';
      color = AppColors.wellnessGreenDark;
    } else if (area.existingDoctorId == plan.existingDoctor?.id) {
      status = 'Found #${area.existingAreaId}, already this doctor';
      color = AppColors.wellnessGreenDark;
    } else {
      status =
          'Found #${area.existingAreaId}, served by doctor '
          '#${area.existingDoctorId} (left as is)';
      color = AppColors.errorDark;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Checkbox(
          value: area.include,
          onChanged: (value) => setState(() => area.include = value ?? false),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(_areaNames[index], 'Area ${index + 1}'),
              Transform.translate(
                offset: const Offset(0, -8),
                child: _note(area.include ? status : 'Skipped', color: color),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kv(String key, String value, {int maxLines = 2}) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              key,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              maxLines: maxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildResults() {
    return [
      adminSectionTitle('3. Result'),
      _card(
        _results.map((r) {
          final icon = r.skipped
              ? Icons.remove_circle_outline
              : r.ok
              ? Icons.check_circle
              : Icons.error;
          final color = r.skipped
              ? AppColors.textMuted
              : r.ok
              ? AppColors.wellnessGreenDark
              : AppColors.errorDark;
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: color),
            title: Text(r.title),
            subtitle: Text(r.detail),
          );
        }).toList(),
      ),
    ];
  }

  TextStyle get _labelStyle => GoogleFonts.inter(
    textStyle: const TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary,
    ),
  );
}
