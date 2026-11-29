import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../model/doctor_model.dart';
import '../../model/user_model_supabase.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../supabase/supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/constants.dart';
import '../../utils/database_schema.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'admin_widgets.dart';

/// Parses a CSV id list ("1,2,5") into ids > 0.
Set<int> parseIdCsv(String? csv) {
  final Set<int> ids = {};
  for (final part in (csv ?? '').split(',')) {
    final id = int.tryParse(part.trim());
    if (id != null && id > 0) ids.add(id);
  }
  return ids;
}

/// Sorted CSV for the doctor row; '0' means "none configured" (the booking
/// flow then shows every active option, as before).
String idCsv(Set<int> ids) {
  if (ids.isEmpty) return '0';
  final list = ids.toList();
  list.sort();
  return list.join(',');
}

/// Admin list of every doctor (active and inactive).
class AdminDoctorsScreen extends StatefulWidget {
  const AdminDoctorsScreen({super.key});

  @override
  State<AdminDoctorsScreen> createState() => _AdminDoctorsScreenState();
}

class _AdminDoctorsScreenState extends State<AdminDoctorsScreen> {
  final AdminSupabaseController _admin = AdminSupabaseController.to;

  bool _loading = true;
  String? _error;
  List<DoctorModel> _doctors = [];

  /// Booking-flow areas (area.doctorId) per doctor.id.
  Map<int, AdminAreaCount> _areaCounts = {};
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final doctors = await _admin.getAllDoctorsForAdmin();
      Map<int, AdminAreaCount> counts = {};
      try {
        counts = await _admin.getBookingFlowAreaCounts();
      } catch (_) {
        // Counts are informational only.
      }
      if (!mounted) return;
      setState(() {
        _doctors = doctors;
        _areaCounts = counts;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load doctors: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openEditor(DoctorModel? doctor) async {
    final saved = await Get.to<bool>(
      () => AdminDoctorEditScreen(doctor: doctor),
    );
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final List<DoctorModel> visible = [];
    for (final doctor in _doctors) {
      final name = (doctor.name ?? '').toLowerCase();
      if (_query.isEmpty || name.contains(_query)) visible.add(doctor);
    }
    return Scaffold(
      appBar: commonAppBar('Doctors', isBackButtonVisible: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(null),
        backgroundColor: AppColors.medicalBlue,
        foregroundColor: AppColors.textOnDark,
        icon: const Icon(Icons.add),
        label: const Text('Add Doctor'),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: PhysioProgressBar(
                  card: false,
                  message: 'Gathering the team…',
                ),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _searchController,
                              decoration: const InputDecoration(
                                prefixIcon: Icon(Icons.search),
                                hintText: 'Search doctors by name',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onChanged: (value) => setState(() {
                                _query = value.trim().toLowerCase();
                              }),
                            ),
                            const SizedBox(height: 12),
                            if (_error != null)
                              adminEmptyMessage(
                                _error!,
                                icon: Icons.error_outline,
                              ),
                            if (_error == null && visible.isEmpty)
                              adminEmptyMessage('No doctors found.'),
                            for (final doctor in visible)
                              _buildDoctorTile(doctor),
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

  Widget _buildDoctorTile(DoctorModel doctor) {
    final active = doctor.isActive != false;
    final split = doctor.percentageSplit ?? DEFAULT_DOCTOR_PERCENTAGE_SPLIT;
    final routeActive =
        (doctor.razorpayAccountStatus ?? '').trim().toLowerCase() == 'active';
    final userId = doctor.userId ?? 0;
    final slotCount = parseIdCsv(doctor.timeSlotId).length;
    final sessionCount = parseIdCsv(doctor.sessionTypeId).length;
    final areaCount = _areaCounts[doctor.id ?? 0];
    final activeAreas = areaCount?.active ?? 0;
    final inactiveAreas = areaCount?.inactive ?? 0;
    String areaText = '$activeAreas ${activeAreas == 1 ? 'area' : 'areas'}';
    if (inactiveAreas > 0) areaText += ' (+$inactiveAreas inactive)';
    final name = (doctor.name ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: adminCardDecoration(
        borderColor: active ? AppColors.medicalBlueLight : AppColors.border,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
        onTap: () => _openEditor(doctor),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name.isEmpty ? 'Doctor #${doctor.id}' : name,
                      style: GoogleFonts.inter(
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                  const Icon(Icons.edit_outlined, color: AppColors.textMuted),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  adminBadge(
                    active ? 'Active' : 'Inactive',
                    active
                        ? AppColors.wellnessGreenDark
                        : AppColors.textSecondary,
                  ),
                  adminBadge(
                    routeActive ? 'Route active' : 'Route not onboarded',
                    routeActive
                        ? AppColors.medicalBlueDark
                        : AppColors.warningDark,
                  ),
                  adminBadge(
                    'Doctor $split% / Platform ${100 - split}%',
                    AppColors.therapyPurpleDark,
                  ),
                  adminBadge(
                    userId > 0 ? 'User #$userId' : 'No linked user',
                    userId > 0 ? AppColors.textSecondary : AppColors.errorDark,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '$areaText · '
                '${slotCount == 0 ? 'all' : slotCount} slots · '
                '${sessionCount == 0 ? 'all' : sessionCount} session types',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One selectable option (session type, time slot, area).
class _Option {
  _Option(this.id, this.label, {this.active = true});
  final int id;
  final String label;
  final bool active;
}

/// Create (when [doctor] is null) or edit a doctor row, plus its
/// `doctor_service_areas` links. Pops with `true` after a save.
class AdminDoctorEditScreen extends StatefulWidget {
  const AdminDoctorEditScreen({super.key, this.doctor});

  final DoctorModel? doctor;

  @override
  State<AdminDoctorEditScreen> createState() => _AdminDoctorEditScreenState();
}

class _AdminDoctorEditScreenState extends State<AdminDoctorEditScreen> {
  final AdminSupabaseController _admin = AdminSupabaseController.to;
  final SupabaseController _supabase = SupabaseController.to;
  final _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _degree = TextEditingController();
  final _experience = TextEditingController();
  final _regNumber = TextEditingController();
  final _biodata = TextEditingController();
  final _photoUrl = TextEditingController();
  final _split = TextEditingController();
  final _razorpayAccountId = TextEditingController();

  bool _isActive = true;
  String _razorpayStatus = '';
  int _userId = 0;
  UserModelSupabase? _linkedUser;
  bool _markUserAsDoctor = true;

  final Set<int> _sessionTypeIds = {};
  final Set<int> _timeSlotIds = {};
  final Set<int> _areaIds = {};

  List<_Option> _sessionTypes = [];
  List<_Option> _timeSlots = [];
  List<_Option> _areas = [];

  /// Areas whose `area.doctorId` is this doctor (what patients see).
  List<String> _bookingFlowAreas = [];

  bool _loading = true;
  bool _saving = false;

  bool get _isNew => (widget.doctor?.id ?? 0) <= 0;

  @override
  void initState() {
    super.initState();
    final doctor = widget.doctor;
    _name.text = doctor?.name ?? '';
    _degree.text = doctor?.degree ?? '';
    _experience.text = doctor?.experience ?? '';
    _regNumber.text = doctor?.drRegNumber ?? '';
    _biodata.text = doctor?.biodata ?? '';
    _photoUrl.text = doctor?.profilePhotoUrl ?? '';
    _split.text =
        '${doctor?.percentageSplit ?? DEFAULT_DOCTOR_PERCENTAGE_SPLIT}';
    _razorpayAccountId.text = doctor?.razorpayAccountId ?? '';
    _isActive = doctor?.isActive != false;
    final status = (doctor?.razorpayAccountStatus ?? '').trim().toLowerCase();
    _razorpayStatus = (status == 'active' || status == 'pending') ? status : '';
    _userId = doctor?.userId ?? 0;
    _sessionTypeIds.addAll(parseIdCsv(doctor?.sessionTypeId));
    _timeSlotIds.addAll(parseIdCsv(doctor?.timeSlotId));
    _loadOptions();
  }

  @override
  void dispose() {
    _name.dispose();
    _degree.dispose();
    _experience.dispose();
    _regNumber.dispose();
    _biodata.dispose();
    _photoUrl.dispose();
    _split.dispose();
    _razorpayAccountId.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final List<_Option> sessionTypes = [];
    final List<_Option> timeSlots = [];
    final List<_Option> areas = [];
    final List<String> bookingFlowAreas = [];
    final Set<int> linkedAreas = {};
    final int doctorTableId = widget.doctor?.id ?? 0;
    UserModelSupabase? linkedUser;

    try {
      final list = await _supabase.getSessionTypeMaster();
      for (final item in list) {
        final mode = (item.mode ?? '').trim();
        sessionTypes.add(
          _Option(item.id, mode.isEmpty ? item.name : '${item.name} ($mode)'),
        );
      }
    } catch (_) {
      showErrorSnackbar('Could not load session types.');
    }
    try {
      final list = await _supabase.getActiveTimeSlots();
      for (final item in list) {
        timeSlots.add(_Option(item.id, item.time));
      }
    } catch (_) {
      showErrorSnackbar('Could not load time slots.');
    }
    try {
      // Raw rows: legacy areas may have a null description.
      final rows = await _admin.getCatalogRows(
        DatabaseSchema.areaTable,
        orderColumn: DatabaseSchema.areaName,
      );
      for (final row in rows) {
        final id = int.tryParse('${row[DatabaseSchema.areaId]}') ?? 0;
        if (id <= 0) continue;
        final areaActive = row[DatabaseSchema.areaIsActive] != false;
        final areaLabel = '${row[DatabaseSchema.areaName] ?? 'Area #$id'}';
        areas.add(_Option(id, areaLabel, active: areaActive));
        final areaDoctorId = int.tryParse(
          '${row[DatabaseSchema.areaDoctorId]}',
        );
        if (doctorTableId > 0 && areaDoctorId == doctorTableId) {
          bookingFlowAreas.add(
            areaActive ? areaLabel : '$areaLabel (inactive)',
          );
        }
      }
    } catch (_) {
      showErrorSnackbar('Could not load service areas.');
    }
    if (doctorTableId > 0) {
      try {
        final links = await _admin.getDoctorServiceAreaLinks(doctorTableId);
        for (final link in links) {
          if (link[DatabaseSchema.doctorServiceAreasIsActive] != true) continue;
          final areaId = int.tryParse(
            '${link[DatabaseSchema.doctorServiceAreasServiceAreaId]}',
          );
          if (areaId != null && areaId > 0) linkedAreas.add(areaId);
        }
      } catch (_) {
        showErrorSnackbar('Could not load this doctor\'s service areas.');
      }
    }
    if (_userId > 0) {
      try {
        linkedUser = await _admin.getUserByIdForAdmin(_userId);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _sessionTypes = sessionTypes;
      _timeSlots = timeSlots;
      _areas = areas;
      _bookingFlowAreas = bookingFlowAreas;
      _areaIds.addAll(linkedAreas);
      _linkedUser = linkedUser;
      _loading = false;
    });
  }

  Future<void> _pickUser() async {
    final picked = await Get.dialog<UserModelSupabase>(
      const AdminUserPickerDialog(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _userId = picked.id;
      _linkedUser = picked;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final split = int.tryParse(_split.text.trim());
    if (split == null || split < 0 || split > 100) {
      showErrorSnackbar('Doctor split must be a number from 0 to 100.');
      return;
    }
    setState(() => _saving = true);
    try {
      final Map<String, dynamic> values = {
        DatabaseSchema.doctorName: _name.text.trim(),
        DatabaseSchema.doctorDegree: _degree.text.trim(),
        DatabaseSchema.doctorExperience: _experience.text.trim(),
        DatabaseSchema.doctorDrRegNumber: _regNumber.text.trim(),
        DatabaseSchema.doctorBiodata: _biodata.text.trim(),
        DatabaseSchema.doctorProfilePhotoUrl: _photoUrl.text.trim().isEmpty
            ? null
            : _photoUrl.text.trim(),
        DatabaseSchema.doctorPercentageSplit: split,
        DatabaseSchema.doctorIsActive: _isActive,
        DatabaseSchema.doctorUserId: _userId > 0 ? _userId : null,
        DatabaseSchema.doctorRazorpayAccountId: _razorpayAccountId.text.trim(),
        DatabaseSchema.doctorRazorpayAccountStatus: _razorpayStatus,
        DatabaseSchema.doctorSessionTypeId: idCsv(_sessionTypeIds),
        DatabaseSchema.doctorTimeSlotId: idCsv(_timeSlotIds),
      };
      final doctorTableId = await _admin.saveDoctor(
        doctorTableId: widget.doctor?.id,
        values: values,
      );
      if (doctorTableId <= 0) {
        throw StateError('The doctor was saved but no id came back.');
      }
      await _admin.setDoctorServiceAreas(doctorTableId, _areaIds);
      if (_userId > 0 && _markUserAsDoctor) {
        await _admin.updateUserRole(
          userId: _userId,
          userType: 'Doctor',
          doctorTableId: doctorTableId,
        );
      }
      showSuccessSnackbar(_isNew ? 'Doctor created.' : 'Doctor updated.');
      if (mounted) Get.back(result: true);
    } catch (e) {
      showErrorSnackbar('Could not save the doctor: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar(
        _isNew ? 'Add Doctor' : 'Edit Doctor',
        isBackButtonVisible: true,
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: PhysioProgressBar(card: false))
            : Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 720),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: _buildFormFields(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> _buildFormFields() {
    final user = _linkedUser;
    return [
      adminSectionTitle('Profile'),
      _textField(_name, 'Name', required: true),
      _textField(_degree, 'Degree'),
      _textField(_experience, 'Experience'),
      _textField(_regNumber, 'Registration number'),
      _textField(_biodata, 'Bio', maxLines: 4),
      _textField(_photoUrl, 'Profile photo URL'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Active (visible to patients)'),
        value: _isActive,
        activeThumbColor: AppColors.medicalBlue,
        onChanged: (value) => setState(() => _isActive = value),
      ),
      const SizedBox(height: AppSpacing.md),
      adminSectionTitle(
        'Payout',
        subtitle: 'Doctor share in percent; the platform keeps the rest.',
      ),
      _textField(
        _split,
        'Doctor split % (e.g. 85)',
        keyboardType: TextInputType.number,
      ),
      _textField(_razorpayAccountId, 'Razorpay Route account ID (acc_...)'),
      DropdownButtonFormField<String>(
        initialValue: _razorpayStatus,
        decoration: const InputDecoration(
          labelText: 'Razorpay Route status',
          border: OutlineInputBorder(),
        ),
        items: const [
          DropdownMenuItem(value: '', child: Text('Not onboarded')),
          DropdownMenuItem(value: 'pending', child: Text('Pending')),
          DropdownMenuItem(value: 'active', child: Text('Active')),
        ],
        onChanged: (value) => setState(() => _razorpayStatus = value ?? ''),
      ),
      const SizedBox(height: AppSpacing.lg),
      adminSectionTitle(
        'Linked app user',
        subtitle:
            'Bookings store this user id (doctor.userId). Needed for the '
            'doctor to log in, see bookings and receive commissions.',
      ),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: adminCardDecoration(),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _userId <= 0
                    ? 'No user linked'
                    : '${(user?.name ?? '').trim().isEmpty ? 'User' : user!.name} '
                          '· ${user?.mobileNumber ?? ''} · #$_userId',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            if (_userId > 0)
              IconButton(
                tooltip: 'Unlink',
                icon: const Icon(Icons.link_off, color: AppColors.error),
                onPressed: () => setState(() {
                  _userId = 0;
                  _linkedUser = null;
                }),
              ),
            TextButton(onPressed: _pickUser, child: const Text('Pick user')),
          ],
        ),
      ),
      if (_userId > 0)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'Also set this user\'s role to Doctor and link it to this doctor',
          ),
          value: _markUserAsDoctor,
          onChanged: (value) =>
              setState(() => _markUserAsDoctor = value ?? false),
        ),
      const SizedBox(height: AppSpacing.lg),
      _buildChipSection(
        title: 'Session types',
        subtitle: 'None selected = every active session type is offered.',
        options: _sessionTypes,
        selected: _sessionTypeIds,
      ),
      _buildChipSection(
        title: 'Time slots',
        subtitle: 'None selected = every active slot is offered.',
        options: _timeSlots,
        selected: _timeSlotIds,
      ),
      adminSectionTitle(
        'Areas in the booking flow (${_bookingFlowAreas.length})',
        subtitle:
            'Areas whose doctor is set to this doctor (area.doctorId). '
            'Patients booking in these areas see this doctor. Change them in '
            'Manage → Cities & Areas → Areas.',
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: _isNew
            ? Text(
                'Save the doctor first, then assign areas to it.',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(color: AppColors.textMuted),
                ),
              )
            : _bookingFlowAreas.isEmpty
            ? Text(
                'No area is assigned to this doctor yet.',
                style: GoogleFonts.inter(
                  textStyle: const TextStyle(color: AppColors.warningDark),
                ),
              )
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final label in _bookingFlowAreas)
                    adminBadge(label, AppColors.wellnessGreenDark),
                ],
              ),
      ),
      _buildChipSection(
        title: 'Service areas (doctor_service_areas)',
        subtitle:
            'Saved as doctor_service_areas links (doctor.id ↔ area). The '
            'current booking flow does not read these yet; use the booking '
            'flow areas above for what patients see.',
        options: _areas,
        selected: _areaIds,
      ),
      const SizedBox(height: AppSpacing.md),
      ElevatedButton.icon(
        onPressed: _saving ? null : _save,
        icon: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.save_outlined),
        label: Text(_isNew ? 'Create Doctor' : 'Save Changes'),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.medicalBlue,
          foregroundColor: AppColors.textOnDark,
          minimumSize: const Size(double.infinity, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.xl),
    ];
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    bool required = false,
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        validator: required
            ? (value) =>
                  (value ?? '').trim().isEmpty ? '$label is required' : null
            : null,
      ),
    );
  }

  Widget _buildChipSection({
    required String title,
    required String subtitle,
    required List<_Option> options,
    required Set<int> selected,
  }) {
    final Set<int> knownIds = {};
    for (final option in options) {
      knownIds.add(option.id);
    }
    int unknownCount = 0;
    for (final id in selected) {
      if (!knownIds.contains(id)) unknownCount++;
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          adminSectionTitle('$title (${selected.length})', subtitle: subtitle),
          if (options.isEmpty)
            Text(
              'Nothing to choose from.',
              style: GoogleFonts.inter(
                textStyle: const TextStyle(color: AppColors.textMuted),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                FilterChip(
                  label: Text(
                    option.active ? option.label : '${option.label} (inactive)',
                  ),
                  selected: selected.contains(option.id),
                  selectedColor: AppColors.medicalBlueLight,
                  checkmarkColor: AppColors.medicalBlueDark,
                  onSelected: (value) => setState(() {
                    if (value) {
                      selected.add(option.id);
                    } else {
                      selected.remove(option.id);
                    }
                  }),
                ),
            ],
          ),
          if (unknownCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '$unknownCount selected id(s) are inactive or missing and are '
                'kept as they are.',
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
}

/// Search dialog that returns the picked user.
class AdminUserPickerDialog extends StatefulWidget {
  const AdminUserPickerDialog({super.key});

  @override
  State<AdminUserPickerDialog> createState() => _AdminUserPickerDialogState();
}

class _AdminUserPickerDialogState extends State<AdminUserPickerDialog> {
  final TextEditingController _search = TextEditingController();
  List<UserModelSupabase> _results = [];
  bool _loading = false;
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
    setState(() => _loading = true);
    try {
      final users = await AdminSupabaseController.to.searchUsers(query);
      if (!mounted || token != _token) return;
      setState(() {
        _results = users;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || token != _token) return;
      setState(() => _loading = false);
      showErrorSnackbar('Could not search users: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pick a user'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Name or mobile number',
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
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _results.isEmpty
                  ? const Center(child: Text('No users found.'))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final user = _results[index];
                        return ListTile(
                          dense: true,
                          title: Text(
                            (user.name ?? '').trim().isEmpty
                                ? 'User #${user.id}'
                                : user.name!,
                          ),
                          subtitle: Text(
                            '${user.mobileNumber ?? ''} · ${user.userType ?? ''} · #${user.id}',
                          ),
                          onTap: () => Get.back(result: user),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Get.back(), child: const Text('Cancel')),
      ],
    );
  }
}
