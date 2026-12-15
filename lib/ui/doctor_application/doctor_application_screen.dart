import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../utils/database_schema.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'applicant_session.dart';
import 'doctor_application_api.dart';
import 'doctor_application_model.dart';

/// The doctor's application: a four-step form saved as a draft, then a
/// status page while the team reviews it. When the team asks for changes,
/// only the flagged fields open again, each with the team's note.
class DoctorApplicationScreen extends StatefulWidget {
  const DoctorApplicationScreen({super.key});

  @override
  State<DoctorApplicationScreen> createState() =>
      _DoctorApplicationScreenState();
}

class _DoctorApplicationScreenState extends State<DoctorApplicationScreen> {
  final DoctorApplicationApi _api = DoctorApplicationApi();

  final _name = TextEditingController();
  final _email = TextEditingController();
  final _qualification = TextEditingController();
  final _experience = TextEditingController();
  final _regNumber = TextEditingController();
  final _about = TextEditingController();
  final _price = TextEditingController();
  final _otherCity = TextEditingController();
  final _pincode = TextEditingController();
  final _newArea = TextEditingController();

  DoctorApplication? _app;

  /// True after a rejection when the doctor starts again (a new row is made
  /// on the first save).
  bool _startingOver = false;

  bool _loading = true;
  bool _saving = false;
  String? _uploading;
  String? _loadError;
  int _step = 0;

  List<Map<String, dynamic>> _sessionTypes = [];
  List<Map<String, dynamic>> _cities = [];
  List<Map<String, dynamic>> _areaRows = [];

  final Set<int> _sessionTypeIds = {};
  int? _cityStateId;
  bool _otherCitySelected = false;
  final List<ApplicationArea> _areas = [];
  final Map<String, String> _paths = {
    'photoPath': '',
    'bankDocPath': '',
    'aadhaarFrontPath': '',
    'aadhaarBackPath': '',
  };
  bool _agreed = false;
  String? _photoUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _email,
      _qualification,
      _experience,
      _regNumber,
      _about,
      _price,
      _otherCity,
      _pincode,
      _newArea,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Loading and saving
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> _rows(String table, String order) async {
    final response = await Supabase.instance.client
        .from(table)
        .select('*')
        .order(order);
    return List<Map<String, dynamic>>.from(response);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        _api.mine(),
        _rows(DatabaseSchema.sessionTypeTable, DatabaseSchema.sessionTypeId),
        _rows(DatabaseSchema.cityStateTable, DatabaseSchema.cityStateName),
        _rows(DatabaseSchema.areaTable, DatabaseSchema.areaName),
      ]);
      _sessionTypes = (results[1] as List<Map<String, dynamic>>)
          .where((r) => r[DatabaseSchema.sessionTypeIsActive] != false)
          .toList();
      _cities = (results[2] as List<Map<String, dynamic>>)
          .where((r) => r[DatabaseSchema.cityStateIsActive] != false)
          .toList();
      _areaRows = (results[3] as List<Map<String, dynamic>>)
          .where((r) => r[DatabaseSchema.areaIsActive] != false)
          .toList();
      _fill(results[0] as DoctorApplication?);
    } on DoctorApplicationException catch (e) {
      _loadError = e.message;
    } catch (e) {
      _loadError = 'We couldn\'t load your application. Please try again.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fill(DoctorApplication? app) {
    _app = app;
    _startingOver = false;
    if (app == null) return;
    _name.text = app.name;
    _email.text = app.email;
    _qualification.text = app.qualification;
    _experience.text = app.experience;
    _regNumber.text = app.regNumber;
    _about.text = app.about;
    _price.text = app.suggestedPrice == null ? '' : '${app.suggestedPrice}';
    _pincode.text = app.pincode;
    _sessionTypeIds
      ..clear()
      ..addAll(app.sessionTypeIds);
    _cityStateId = app.cityStateId;
    _otherCitySelected = app.cityStateId == null && app.cityName.isNotEmpty;
    _otherCity.text = _otherCitySelected ? app.cityName : '';
    _areas
      ..clear()
      ..addAll(app.areas);
    _paths['photoPath'] = app.photoPath;
    _paths['bankDocPath'] = app.bankDocPath;
    _paths['aadhaarFrontPath'] = app.aadhaarFrontPath;
    _paths['aadhaarBackPath'] = app.aadhaarBackPath;
    _agreed = app.agreedPlatformFee;
    _loadPhotoUrl();
  }

  Future<void> _loadPhotoUrl() async {
    final path = _paths['photoPath'] ?? '';
    if (path.isEmpty) {
      setState(() => _photoUrl = null);
      return;
    }
    try {
      final url = await _api.fileUrl(path);
      if (mounted) setState(() => _photoUrl = url);
    } catch (_) {
      // The preview is a nicety; the file is still on the application.
    }
  }

  /// Showing the form (a new or reopened application).
  bool get _editing {
    final app = _app;
    return app == null || _startingOver || app.status.editableByDoctor;
  }

  /// Whether the doctor can change [field] now.
  bool _can(String field) {
    final app = _app;
    if (app == null || _startingOver) return true;
    return app.canEdit(field);
  }

  String get _cityName {
    if (_otherCitySelected) return titleCaseWords(_otherCity.text);
    final row = _cities.firstWhereOrNull(
      (c) => int.tryParse('${c[DatabaseSchema.cityStateId]}') == _cityStateId,
    );
    return row == null ? '' : '${row[DatabaseSchema.cityStateName] ?? ''}';
  }

  /// Values to save, limited to the fields the doctor may change.
  Map<String, dynamic> _changes() {
    final values = <String, dynamic>{};
    void put(String field, Map<String, dynamic> columns) {
      if (_can(field)) values.addAll(columns);
    }

    put(ApplicationField.name, {'name': _name.text.trim()});
    put(ApplicationField.email, {'email': _email.text.trim()});
    put(ApplicationField.qualification, {
      'qualification': _qualification.text.trim(),
    });
    put(ApplicationField.experience, {'experience': _experience.text.trim()});
    put(ApplicationField.regNumber, {'regNumber': _regNumber.text.trim()});
    put(ApplicationField.about, {'about': _about.text.trim()});
    put(ApplicationField.sessionTypeIds, {
      'sessionTypeIds': _sessionTypeIds.toList(),
    });
    put(ApplicationField.suggestedPrice, {
      'suggestedPrice': int.tryParse(_price.text.trim()),
    });
    put(ApplicationField.city, {
      'cityStateId': _otherCitySelected ? null : _cityStateId,
      'cityName': _cityName,
    });
    put(ApplicationField.pincode, {'pincode': _pincode.text.trim()});
    put(ApplicationField.areas, {
      'areas': _areas.map((a) => a.toJson()).toList(),
    });
    put(ApplicationField.photo, {'photoPath': _paths['photoPath']});
    put(ApplicationField.bankDoc, {'bankDocPath': _paths['bankDocPath']});
    put(ApplicationField.aadhaar, {
      'aadhaarFrontPath': _paths['aadhaarFrontPath'],
      'aadhaarBackPath': _paths['aadhaarBackPath'],
    });
    // The fee agreement is part of a first application only.
    if (_app == null ||
        _startingOver ||
        _app!.status == ApplicationStatus.draft) {
      values['agreedPlatformFee'] = _agreed;
    }
    return values;
  }

  Future<bool> _save({bool quiet = false}) async {
    if (_saving) return false;
    setState(() => _saving = true);
    try {
      final saved = await _api.save(_changes());
      if (!mounted) return true;
      setState(() {
        _app = saved;
        _startingOver = false;
      });
      if (!quiet) showSuccessSnackbar('Saved. You can finish later.');
      return true;
    } on DoctorApplicationException catch (e) {
      showErrorSnackbar(e.message);
      return false;
    } catch (_) {
      showErrorSnackbar('We couldn\'t save. Please try again.');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submit() async {
    if (!await _save(quiet: true)) return;
    final app = _app;
    if (app == null) return;
    final missing = app.missingRequired;
    if (missing.isNotEmpty) {
      showErrorSnackbar('Please fill in: ${missing.join(', ')}.');
      return;
    }
    final resubmitting = app.status == ApplicationStatus.changesRequested;
    final ok = await Get.dialog<bool>(
      AlertDialog(
        title: Text(
          resubmitting ? 'Send your changes?' : 'Submit application?',
        ),
        content: const Text(
          'Our team will check your details and documents. You can\'t change '
          'them while the review is on, and we\'ll email you the outcome.',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Not yet'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            child: Text(resubmitting ? 'Send changes' : 'Submit'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _saving = true);
    try {
      final submitted = await _api.submit();
      if (!mounted) return;
      setState(() => _app = submitted);
      showSuccessSnackbar('Sent. We\'ll email you once it\'s reviewed.');
    } on DoctorApplicationException catch (e) {
      showErrorSnackbar(e.message);
    } catch (_) {
      showErrorSnackbar('We couldn\'t send it. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickFile(String column, String field) async {
    if (_uploading != null) return;
    final PlatformFile? file;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: column == 'photoPath'
            ? ['jpg', 'jpeg', 'png', 'webp']
            : ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
        withData: true,
      );
      file = result?.files.firstOrNull;
    } catch (_) {
      showErrorSnackbar('We couldn\'t open your files. Please try again.');
      return;
    }
    if (file == null) return;
    final bytes = file.bytes;
    if (bytes == null) {
      showErrorSnackbar('We couldn\'t read that file. Please try another.');
      return;
    }
    setState(() => _uploading = column);
    try {
      final uploadField = switch (column) {
        'aadhaarFrontPath' => 'aadhaarFront',
        'aadhaarBackPath' => 'aadhaarBack',
        'bankDocPath' => 'bankDoc',
        _ => 'photo',
      };
      final path = await _api.uploadFile(
        field: uploadField,
        bytes: bytes,
        fileName: file.name,
      );
      _paths[column] = path;
      await _save(quiet: true);
      if (column == 'photoPath') await _loadPhotoUrl();
    } on DoctorApplicationException catch (e) {
      showErrorSnackbar(e.message);
    } catch (_) {
      showErrorSnackbar('The upload didn\'t finish. Please try again.');
    } finally {
      if (mounted) setState(() => _uploading = null);
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Your application'),
          actions: [
            TextButton(
              onPressed: () => ApplicantSession.end(),
              child: const Text('Sign out'),
            ),
          ],
        ),
        body: SafeArea(child: _body()),
      ),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadError != null) {
      return _centered([
        Text(_loadError!, textAlign: TextAlign.center),
        const SizedBox(height: AppSpacing.md),
        ElevatedButton(onPressed: _load, child: const Text('Try again')),
      ]);
    }
    final app = _app;
    if (_editing) return _form();
    switch (app!.status) {
      case ApplicationStatus.submitted:
      case ApplicationStatus.resubmitted:
        return _centered([
          const Icon(Icons.hourglass_top, size: 48, color: AppColors.info),
          const SizedBox(height: AppSpacing.md),
          Text('With our team', style: _title),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'We\'re checking your details and documents'
            '${app.submittedAt == null ? '' : ' (sent ${_date(app.submittedAt!)})'}. '
            'We\'ll email ${app.email.isEmpty ? 'you' : app.email} with the '
            'outcome. If we need changes, you\'ll see them here.',
            textAlign: TextAlign.center,
          ),
        ]);
      case ApplicationStatus.approved:
        return _centered([
          const Icon(Icons.verified, size: 48, color: AppColors.success),
          const SizedBox(height: AppSpacing.md),
          Text('You\'re approved', style: _title),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Welcome to PhysioConnect. Your profile is live. Sign in with '
            '${app.mobileNumber} to set your time slots and see bookings.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.md),
          ElevatedButton(
            onPressed: () => ApplicantSession.end(),
            child: const Text('Go to sign in'),
          ),
        ]);
      case ApplicationStatus.rejected:
        return _centered([
          const Icon(Icons.info_outline, size: 48, color: AppColors.error),
          const SizedBox(height: AppSpacing.md),
          Text('We couldn\'t approve this application', style: _title),
          const SizedBox(height: AppSpacing.sm),
          if (app.rejectReason.isNotEmpty)
            Text(app.rejectReason, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.md),
          Text(
            'You can apply again with updated details.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          ElevatedButton(
            onPressed: () => setState(() {
              _startingOver = true;
              _step = 0;
            }),
            child: const Text('Apply again'),
          ),
        ]);
      case ApplicationStatus.draft:
      case ApplicationStatus.changesRequested:
        return _form();
    }
  }

  Widget _centered(List<Widget> children) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }

  Widget _form() {
    final app = _app;
    final changes =
        !_startingOver && app?.status == ApplicationStatus.changesRequested;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (changes) _changesBanner(app!),
            Stepper(
              physics: const NeverScrollableScrollPhysics(),
              currentStep: _step,
              onStepTapped: (i) => setState(() => _step = i),
              onStepContinue: () async {
                await _save(quiet: true);
                if (!mounted) return;
                if (_step < 3) {
                  setState(() => _step++);
                } else {
                  await _submit();
                }
              },
              onStepCancel: _step == 0 ? null : () => setState(() => _step--),
              controlsBuilder: (context, details) => Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton(
                      onPressed: _saving || _uploading != null
                          ? null
                          : details.onStepContinue,
                      child: Text(
                        _step < 3
                            ? 'Continue'
                            : (changes ? 'Send changes' : 'Submit'),
                      ),
                    ),
                    OutlinedButton(
                      onPressed: _saving ? null : () => _save(),
                      child: const Text('Save draft'),
                    ),
                    if (details.onStepCancel != null)
                      TextButton(
                        onPressed: details.onStepCancel,
                        child: const Text('Back'),
                      ),
                  ],
                ),
              ),
              steps: [
                Step(
                  title: const Text('About you'),
                  isActive: _step >= 0,
                  content: _aboutStep(),
                ),
                Step(
                  title: const Text('Your practice'),
                  isActive: _step >= 1,
                  content: _practiceStep(),
                ),
                Step(
                  title: const Text('Where you work'),
                  isActive: _step >= 2,
                  content: _locationStep(),
                ),
                Step(
                  title: const Text('Documents and agreement'),
                  isActive: _step >= 3,
                  content: _documentsStep(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _changesBanner(DoctorApplication app) {
    final fields = app.fieldsNeedingChange
        .map((f) => ApplicationField.labels[f] ?? f)
        .join(', ');
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.warningLight,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Our team asked for a few changes',
            style: _title.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 4),
          if (app.overallNote.isNotEmpty) Text(app.overallNote),
          const SizedBox(height: 4),
          Text(
            'Please update: $fields. Everything else is locked as it was '
            'approved.',
            style: const TextStyle(color: AppColors.warningDark),
          ),
        ],
      ),
    );
  }

  /// The team's note on [field], shown under it while changes are asked.
  Widget _reviewNote(String field) {
    final review = _startingOver ? null : _app?.fieldReview[field];
    if (review == null || review.mark != FieldMark.needsChange) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.edit_note, size: 18, color: AppColors.warningDark),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              review.note.isEmpty ? 'Please update this.' : review.note,
              style: const TextStyle(color: AppColors.warningDark),
            ),
          ),
        ],
      ),
    );
  }

  Widget _text(
    String field,
    TextEditingController controller, {
    int maxLines = 1,
    String? hint,
    TextInputType? keyboardType,
    int? maxLength,
    List<TextInputFormatter>? formatters,
  }) {
    final enabled = _can(field);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: controller,
            enabled: enabled,
            maxLines: maxLines,
            maxLength: maxLength,
            keyboardType: keyboardType,
            inputFormatters: formatters,
            decoration: InputDecoration(
              labelText: ApplicationField.labels[field],
              hintText: hint,
              border: const OutlineInputBorder(),
              suffixIcon: enabled ? null : const Icon(Icons.lock_outline),
            ),
          ),
        ),
        _reviewNote(field),
      ],
    );
  }

  Widget _aboutStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _photoPicker(),
        const SizedBox(height: AppSpacing.md),
        _text(ApplicationField.name, _name, hint: 'As patients should see it'),
        _text(
          ApplicationField.email,
          _email,
          keyboardType: TextInputType.emailAddress,
          hint: 'We send the outcome here',
        ),
        _text(
          ApplicationField.qualification,
          _qualification,
          hint: 'e.g. BPT, MPT (Ortho)',
        ),
        _text(ApplicationField.experience, _experience, hint: 'e.g. 5 years'),
        _text(
          ApplicationField.regNumber,
          _regNumber,
          hint: 'Your council registration or licence number',
        ),
        _text(
          ApplicationField.about,
          _about,
          maxLines: 5,
          maxLength: 1500,
          hint: 'Your approach, conditions you treat, languages you speak',
        ),
      ],
    );
  }

  Widget _photoPicker() {
    final has = (_paths['photoPath'] ?? '').isNotEmpty;
    final enabled = _can(ApplicationField.photo);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: AppColors.medicalBlueLight,
              backgroundImage: _photoUrl == null
                  ? null
                  : NetworkImage(_photoUrl!),
              child: _photoUrl == null
                  ? const Icon(Icons.person, size: 40, color: AppColors.info)
                  : null,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ApplicationField.labels[ApplicationField.photo]!),
                  const Text(
                    'A clear, recent photo of your face. Patients see it.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: enabled && _uploading == null
                        ? () => _pickFile('photoPath', ApplicationField.photo)
                        : null,
                    icon: _uploading == 'photoPath'
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(enabled ? Icons.upload : Icons.lock_outline),
                    label: Text(has ? 'Change photo' : 'Upload photo'),
                  ),
                ],
              ),
            ),
          ],
        ),
        _reviewNote(ApplicationField.photo),
      ],
    );
  }

  Widget _practiceStep() {
    final enabledTypes = _can(ApplicationField.sessionTypeIds);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(ApplicationField.labels[ApplicationField.sessionTypeIds]!),
        const SizedBox(height: 4),
        const Text(
          'Pick every kind of session you offer.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _sessionTypes.map((type) {
            final id = int.tryParse('${type[DatabaseSchema.sessionTypeId]}');
            if (id == null) return const SizedBox.shrink();
            return FilterChip(
              label: Text('${type[DatabaseSchema.sessionTypeName] ?? ''}'),
              selected: _sessionTypeIds.contains(id),
              onSelected: enabledTypes
                  ? (on) => setState(() {
                      on ? _sessionTypeIds.add(id) : _sessionTypeIds.remove(id);
                    })
                  : null,
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        _reviewNote(ApplicationField.sessionTypeIds),
        const SizedBox(height: AppSpacing.md),
        _text(
          ApplicationField.suggestedPrice,
          _price,
          keyboardType: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly],
          hint: 'In rupees, e.g. 800',
        ),
      ],
    );
  }

  Widget _locationStep() {
    final cityEnabled = _can(ApplicationField.city);
    final areasEnabled = _can(ApplicationField.areas);
    final cityAreas = _otherCitySelected || _cityStateId == null
        ? <Map<String, dynamic>>[]
        : _areaRows
              .where(
                (a) =>
                    int.tryParse('${a[DatabaseSchema.areaCityStateId]}') ==
                    _cityStateId,
              )
              .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<int>(
          initialValue: _otherCitySelected
              ? -1
              : (_cities.any(
                      (c) =>
                          int.tryParse('${c[DatabaseSchema.cityStateId]}') ==
                          _cityStateId,
                    )
                    ? _cityStateId
                    : null),
          decoration: InputDecoration(
            labelText: ApplicationField.labels[ApplicationField.city],
            border: const OutlineInputBorder(),
          ),
          items: [
            ..._cities.map((c) {
              final id = int.tryParse('${c[DatabaseSchema.cityStateId]}') ?? 0;
              return DropdownMenuItem(
                value: id,
                child: Text('${c[DatabaseSchema.cityStateName] ?? ''}'),
              );
            }),
            const DropdownMenuItem(value: -1, child: Text('Another city')),
          ],
          onChanged: cityEnabled
              ? (value) => setState(() {
                  _otherCitySelected = value == -1;
                  _cityStateId = value == -1 ? null : value;
                  // Areas belong to a city, so start them again.
                  if (_can(ApplicationField.areas)) {
                    _areas.removeWhere((a) => !a.isNew);
                  }
                })
              : null,
        ),
        if (_otherCitySelected) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _otherCity,
            enabled: cityEnabled,
            decoration: const InputDecoration(
              labelText: 'Your city',
              border: OutlineInputBorder(),
            ),
          ),
        ],
        const SizedBox(height: 8),
        _reviewNote(ApplicationField.city),
        const SizedBox(height: 4),
        _text(
          ApplicationField.pincode,
          _pincode,
          keyboardType: TextInputType.number,
          maxLength: 6,
          formatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        Text(ApplicationField.labels[ApplicationField.areas]!),
        const SizedBox(height: 4),
        const Text(
          'Pick the areas where you can visit patients at home. Add any '
          'that aren\'t listed.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ...cityAreas.map((row) {
              final id = int.tryParse('${row[DatabaseSchema.areaId]}');
              final name = '${row[DatabaseSchema.areaName] ?? ''}';
              final picked = _areas.any((a) => a.areaId == id);
              return FilterChip(
                label: Text(name),
                selected: picked,
                onSelected: areasEnabled
                    ? (on) => setState(() {
                        if (on) {
                          _areas.add(ApplicationArea(name: name, areaId: id));
                        } else {
                          _areas.removeWhere((a) => a.areaId == id);
                        }
                      })
                    : null,
              );
            }),
            ..._areas
                .where((a) => a.isNew)
                .map(
                  (a) => InputChip(
                    label: Text('${a.name} (new)'),
                    onDeleted: areasEnabled
                        ? () => setState(() => _areas.remove(a))
                        : null,
                  ),
                ),
          ],
        ),
        if (areasEnabled) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newArea,
                  decoration: const InputDecoration(
                    labelText: 'Add an area that isn\'t listed',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _addArea(cityAreas),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _addArea(cityAreas),
                child: const Text('Add'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        _reviewNote(ApplicationField.areas),
      ],
    );
  }

  void _addArea(List<Map<String, dynamic>> cityAreas) {
    final typed = titleCaseWords(_newArea.text);
    if (typed.isEmpty) return;
    if (_areas.length >= 10) {
      showErrorSnackbar('You can add up to 10 areas.');
      return;
    }
    // The same name as a listed area picks that area instead.
    final match = cityAreas.firstWhereOrNull(
      (a) => nameKey('${a[DatabaseSchema.areaName]}') == nameKey(typed),
    );
    setState(() {
      if (match != null) {
        final id = int.tryParse('${match[DatabaseSchema.areaId]}');
        if (!_areas.any((a) => a.areaId == id)) {
          _areas.add(
            ApplicationArea(
              name: '${match[DatabaseSchema.areaName]}',
              areaId: id,
            ),
          );
        }
      } else if (!_areas.any((a) => nameKey(a.name) == nameKey(typed))) {
        _areas.add(ApplicationArea(name: typed));
      }
      _newArea.clear();
    });
  }

  Widget _documentsStep() {
    final firstTime =
        _app == null ||
        _startingOver ||
        _app!.status == ApplicationStatus.draft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Only our team can see these. We use them to verify you and to '
          'set up your payouts.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
        ),
        const SizedBox(height: 8),
        _fileRow(
          ApplicationField.bankDoc,
          'bankDocPath',
          ApplicationField.labels[ApplicationField.bankDoc]!,
        ),
        _reviewNote(ApplicationField.bankDoc),
        _fileRow(ApplicationField.aadhaar, 'aadhaarFrontPath', 'Aadhaar front'),
        _fileRow(ApplicationField.aadhaar, 'aadhaarBackPath', 'Aadhaar back'),
        _reviewNote(ApplicationField.aadhaar),
        const SizedBox(height: AppSpacing.md),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _agreed,
          onChanged: firstTime
              ? (value) => setState(() => _agreed = value ?? false)
              : null,
          title: const Text(
            'I agree that PhysioConnect keeps a 20% platform fee from each '
            'session I complete through the app.',
          ),
        ),
        if (!firstTime || _app != null) ...[
          const SizedBox(height: 8),
          Text(
            _app?.missingRequired.isEmpty == true
                ? 'Everything is filled in.'
                : 'Still needed: ${_app?.missingRequired.join(', ') ?? ''}',
            style: TextStyle(
              color: _app?.missingRequired.isEmpty == true
                  ? AppColors.successDark
                  : AppColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ],
      ],
    );
  }

  Widget _fileRow(String field, String column, String label) {
    final has = (_paths[column] ?? '').isNotEmpty;
    final enabled = _can(field);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        has ? Icons.check_circle : Icons.upload_file,
        color: has ? AppColors.success : AppColors.textMuted,
      ),
      title: Text(label),
      subtitle: Text(has ? 'Uploaded' : 'JPG, PNG or PDF, up to 10 MB'),
      trailing: _uploading == column
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton(
              onPressed: enabled && _uploading == null
                  ? () => _pickFile(column, field)
                  : null,
              child: Text(enabled ? (has ? 'Replace' : 'Upload') : 'Locked'),
            ),
    );
  }

  TextStyle get _title => Theme.of(
    context,
  ).textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w700);

  String _date(DateTime value) => DateFormat('d MMM yyyy').format(value);
}

/// "science city road " -> "Science City Road".
String titleCaseWords(String value) => value
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');
