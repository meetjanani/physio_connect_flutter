import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../model/user_model_supabase.dart';
import '../../../route/route_module.dart';
import '../../../utils/common_appbar.dart';
import '../../../utils/database_schema.dart';
import '../../../utils/theme/app_colors.dart';
import '../../../utils/theme/app_spacing.dart';
import '../../../utils/view_extension.dart';
import '../../doctor_application/doctor_application_api.dart';
import '../../doctor_application/doctor_application_model.dart';
import '../admin_widgets.dart';

/// Admin: one application, field by field. Mark each field OK, Needs change
/// (with a note for the doctor) or fix a text field yourself, then send it
/// back, reject it, or approve it (which opens the onboarding screen).
class AdminDoctorApplicationReviewScreen extends StatefulWidget {
  const AdminDoctorApplicationReviewScreen({super.key});

  @override
  State<AdminDoctorApplicationReviewScreen> createState() =>
      _AdminDoctorApplicationReviewScreenState();
}

class _AdminDoctorApplicationReviewScreenState
    extends State<AdminDoctorApplicationReviewScreen> {
  final DoctorApplicationApi _api = DoctorApplicationApi();

  late final int _id;
  ApplicationDetail? _detail;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  final Map<String, FieldMark?> _marks = {};
  final Map<String, TextEditingController> _notes = {};
  final Map<String, TextEditingController> _edits = {};
  final TextEditingController _overallNote = TextEditingController();

  Map<int, String> _sessionTypeNames = {};
  List<String> _cityAreaNames = [];
  String? _photoUrl;

  DoctorApplication get _app => _detail!.application;

  bool get _waiting => _app.status.waitingForAdmin;

  @override
  void initState() {
    super.initState();
    _id = int.tryParse('${Get.arguments}') ?? 0;
    _load();
  }

  @override
  void dispose() {
    for (final c in [..._notes.values, ..._edits.values, _overallNote]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _api.adminGet(_id);
      final db = Supabase.instance.client;
      final types = await db
          .from(DatabaseSchema.sessionTypeTable)
          .select(
            '${DatabaseSchema.sessionTypeId}, ${DatabaseSchema.sessionTypeName}',
          );
      _sessionTypeNames = {
        for (final t in types)
          int.tryParse('${t[DatabaseSchema.sessionTypeId]}') ?? 0:
              '${t[DatabaseSchema.sessionTypeName] ?? ''}',
      };
      final cityId = detail.application.cityStateId;
      if (cityId != null) {
        final areas = await db
            .from(DatabaseSchema.areaTable)
            .select(DatabaseSchema.areaName)
            .eq(DatabaseSchema.areaCityStateId, cityId);
        _cityAreaNames = [
          for (final a in areas) '${a[DatabaseSchema.areaName] ?? ''}',
        ];
      }
      _detail = detail;
      _startMarks(detail.application);
      _loadPhoto();
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// A resubmission keeps the marks of fields that were fine last round, so
  /// only the changed fields need a fresh look.
  void _startMarks(DoctorApplication app) {
    _marks.clear();
    for (final field in ApplicationField.all) {
      final previous = app.fieldReview[field]?.mark;
      _marks[field] =
          app.status == ApplicationStatus.resubmitted &&
              previous != FieldMark.needsChange
          ? previous
          : null;
      _notes.putIfAbsent(field, TextEditingController.new);
    }
    _overallNote.text = '';
  }

  Future<void> _loadPhoto() async {
    final path = _app.photoPath;
    if (path.isEmpty) return;
    try {
      final url = await _api.fileUrl(path);
      if (mounted) setState(() => _photoUrl = url);
    } catch (_) {}
  }

  Future<void> _openFile(String path) async {
    if (path.isEmpty) return;
    try {
      final url = await _api.fileUrl(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      showErrorSnackbar('Could not open the file: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Decisions
  // ---------------------------------------------------------------------------

  Map<String, FieldReview> _review({bool unmarkedAsOk = false}) {
    final out = <String, FieldReview>{};
    for (final field in ApplicationField.all) {
      final mark = _marks[field] ?? (unmarkedAsOk ? FieldMark.ok : null);
      if (mark == null) continue;
      out[field] = FieldReview(mark, _notes[field]?.text ?? '');
    }
    return out;
  }

  Map<String, String> _adminEdits() => {
    for (final entry in _edits.entries)
      if (_marks[entry.key] == FieldMark.fixed)
        entry.key: entry.value.text.trim(),
  };

  List<String> get _needsChange => ApplicationField.all
      .where((f) => _marks[f] == FieldMark.needsChange)
      .toList();

  Future<void> _sendBack() async {
    final fields = _needsChange;
    if (fields.isEmpty) {
      showErrorSnackbar('Mark at least one field Needs change first.');
      return;
    }
    final missingNotes = fields
        .where((f) => (_notes[f]?.text.trim() ?? '').isEmpty)
        .map((f) => ApplicationField.labels[f])
        .toList();
    if (missingNotes.isNotEmpty) {
      showErrorSnackbar(
        'Add a note for the doctor on: ${missingNotes.join(', ')}.',
      );
      return;
    }
    final ok = await adminConfirm(
      title: 'Send back to ${_app.name}?',
      message:
          'The doctor can change only these fields: '
          '${fields.map((f) => ApplicationField.labels[f]).join(', ')}. '
          'They get an email with your notes.',
      confirmLabel: 'Send back',
      confirmColor: AppColors.warningDark,
    );
    if (!ok) return;
    await _decide(reject: false);
  }

  Future<void> _reject() async {
    final reason = TextEditingController();
    final ok = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Reject ${_app.name}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'The doctor sees this reason and gets it by email. They can '
              'apply again later.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reason,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Reason',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.errorDark,
              foregroundColor: AppColors.textOnDark,
            ),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    final text = reason.text.trim();
    reason.dispose();
    if (ok != true) return;
    if (text.isEmpty) {
      showErrorSnackbar('Please give a reason.');
      return;
    }
    await _decide(reject: true, rejectReason: text);
  }

  Future<void> _decide({required bool reject, String rejectReason = ''}) async {
    setState(() => _busy = true);
    try {
      await _api.adminReview(
        id: _app.id,
        reject: reject,
        fieldReview: _review(),
        overallNote: _overallNote.text.trim(),
        rejectReason: rejectReason,
        adminEdits: _adminEdits(),
      );
      showSuccessSnackbar(reject ? 'Rejected.' : 'Sent back to the doctor.');
      Get.back();
    } catch (e) {
      showErrorSnackbar('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _approve() async {
    if (_needsChange.isNotEmpty) {
      showErrorSnackbar(
        'Some fields are marked Needs change. Send it back, or mark them OK.',
      );
      return;
    }
    final unmarked = ApplicationField.all.where((f) => _marks[f] == null);
    if (unmarked.isNotEmpty) {
      final ok = await adminConfirm(
        title: 'Count the rest as OK?',
        message:
            '${unmarked.length} fields are not marked yet. They count as OK '
            'when you approve.',
        confirmLabel: 'Continue',
      );
      if (!ok) return;
    }
    final users = _detail!.users
        .map((row) {
          try {
            return UserModelSupabase.fromJson(row);
          } catch (_) {
            return null;
          }
        })
        .whereType<UserModelSupabase>()
        .toList();
    final edits = _adminEdits();
    await Get.toNamed(
      AppPage.adminDoctorOnboarding,
      arguments: ApplicationApproval(
        application: _app,
        existingUsers: users,
        fieldReview: _review(unmarkedAsOk: true),
        adminEdits: edits,
        overallNote: _overallNote.text.trim(),
      ),
    );
    await _load();
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: commonAppBar('Review Application', isBackButtonVisible: true),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null || _detail == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error ?? 'Not found'),
            const SizedBox(height: AppSpacing.md),
            ElevatedButton(onPressed: _load, child: const Text('Try again')),
          ],
        ),
      );
    }
    final app = _app;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(app),
                const SizedBox(height: AppSpacing.md),
                ...ApplicationField.all.map(_fieldCard),
                _card([
                  Text('Users on this number', style: _label),
                  if (_detail!.users.isEmpty)
                    _note('None. Approving creates a user for this number.')
                  else
                    ..._detail!.users.map(
                      (u) => _note(
                        '${u['name'] ?? ''} · ${u['mobileNumber'] ?? ''} · '
                        '${u['userType'] ?? ''} · user #${u['id']}',
                        color: AppColors.textPrimary,
                      ),
                    ),
                  if (_detail!.users.length > 1)
                    _note(
                      'More than one user has this number. You pick the '
                      'right one on the next screen.',
                      color: AppColors.warningDark,
                    ),
                ]),
                if (_detail!.reviews.isNotEmpty) _history(),
                if (_waiting) ..._actions(),
                const SizedBox(height: AppSpacing.lg),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _header(DoctorApplication app) {
    return _card([
      Row(
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: AppColors.medicalBlueLight,
            backgroundImage: _photoUrl == null
                ? null
                : NetworkImage(_photoUrl!),
            child: _photoUrl == null ? const Icon(Icons.person) : null,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(app.name.isEmpty ? '(no name)' : app.name, style: _label),
                _note('${app.mobileNumber} · ${app.email}'),
                _note(
                  '${app.status.label} · round ${app.round}'
                  '${app.submittedAt == null ? '' : ' · sent ${DateFormat('d MMM yyyy, h:mm a').format(app.submittedAt!)}'}',
                ),
              ],
            ),
          ),
        ],
      ),
      if (app.status == ApplicationStatus.resubmitted)
        _note(
          'Resubmitted. Fields that were fine last time keep their mark; '
          'check the ones the doctor changed.',
          color: AppColors.warningDark,
        ),
      if (app.rejectReason.isNotEmpty)
        _note('Rejected: ${app.rejectReason}', color: AppColors.errorDark),
      if (app.doctorId != null)
        _note('Doctor profile #${app.doctorId}', color: AppColors.successDark),
    ]);
  }

  Widget _fieldCard(String field) {
    final app = _app;
    final previous = app.fieldReview[field];
    final mark = _marks[field];
    final editable = ApplicationField.adminEditable.contains(field);
    return _card([
      Row(
        children: [
          Expanded(
            child: Text(ApplicationField.labels[field] ?? field, style: _label),
          ),
          if (previous?.mark == FieldMark.needsChange &&
              app.status == ApplicationStatus.resubmitted)
            adminBadge('Changed by doctor', AppColors.warningDark),
        ],
      ),
      const SizedBox(height: 4),
      _value(field),
      if (_waiting) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('OK'),
              selected: mark == FieldMark.ok,
              onSelected: (_) => setState(() => _marks[field] = FieldMark.ok),
            ),
            ChoiceChip(
              label: const Text('Needs change'),
              selected: mark == FieldMark.needsChange,
              onSelected: (_) =>
                  setState(() => _marks[field] = FieldMark.needsChange),
            ),
            if (editable)
              ChoiceChip(
                label: const Text('Fix it myself'),
                selected: mark == FieldMark.fixed,
                onSelected: (_) => setState(() {
                  _marks[field] = FieldMark.fixed;
                  _edits.putIfAbsent(
                    field,
                    () => TextEditingController(text: _rawText(field)),
                  );
                }),
              ),
          ],
        ),
        if (mark == FieldMark.needsChange)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: _notes[field],
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note for the doctor',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        if (mark == FieldMark.fixed && _edits[field] != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: _edits[field],
              maxLines: field == ApplicationField.about ? 4 : 1,
              decoration: const InputDecoration(
                labelText: 'Corrected value',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
      ] else if (previous != null)
        _note(
          '${previous.mark.label}${previous.note.isEmpty ? '' : ': ${previous.note}'}',
          color: previous.mark == FieldMark.needsChange
              ? AppColors.warningDark
              : AppColors.textMuted,
        ),
    ]);
  }

  String _rawText(String field) {
    final app = _app;
    switch (field) {
      case ApplicationField.name:
        return app.name;
      case ApplicationField.email:
        return app.email;
      case ApplicationField.qualification:
        return app.qualification;
      case ApplicationField.experience:
        return app.experience;
      case ApplicationField.regNumber:
        return app.regNumber;
      case ApplicationField.about:
        return app.about;
      case ApplicationField.pincode:
        return app.pincode;
    }
    return '';
  }

  Widget _value(String field) {
    final app = _app;
    switch (field) {
      case ApplicationField.photo:
        return _fileButtons([('Open photo', app.photoPath)]);
      case ApplicationField.bankDoc:
        return _fileButtons([('Open document', app.bankDocPath)]);
      case ApplicationField.aadhaar:
        return _fileButtons([
          ('Open front', app.aadhaarFrontPath),
          ('Open back', app.aadhaarBackPath),
        ]);
      case ApplicationField.sessionTypeIds:
        return _text(
          app.sessionTypeIds
              .map((id) => _sessionTypeNames[id] ?? '#$id')
              .join(', '),
        );
      case ApplicationField.suggestedPrice:
        return _text(
          app.suggestedPrice == null
              ? ''
              : '₹${app.suggestedPrice} per session (for the team only; '
                    'the session price comes from the session type)',
        );
      case ApplicationField.city:
        return _text(
          app.cityStateId != null
              ? '${app.cityName} (listed city)'
              : '${app.cityName} (new city: created on approval)',
        );
      case ApplicationField.areas:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: app.areas.isEmpty
              ? [_text('')]
              : app.areas.map((area) {
                  if (!area.isNew) return _text('${area.name} (listed)');
                  final close = closeExistingName(area.name, _cityAreaNames);
                  return _text(
                    close == null
                        ? '${area.name} (new area)'
                        : '${area.name} (new area; did they mean $close?)',
                    color: close == null
                        ? AppColors.textPrimary
                        : AppColors.warningDark,
                  );
                }).toList(),
        );
      default:
        return _text(_rawText(field));
    }
  }

  Widget _fileButtons(List<(String, String)> files) {
    return Wrap(
      spacing: 8,
      children: files.map((f) {
        final has = f.$2.isNotEmpty;
        return OutlinedButton.icon(
          onPressed: has ? () => _openFile(f.$2) : null,
          icon: Icon(has ? Icons.open_in_new : Icons.block, size: 18),
          label: Text(has ? f.$1 : 'Not uploaded'),
        );
      }).toList(),
    );
  }

  Widget _history() {
    return _card([
      Text('History', style: _label),
      ..._detail!.reviews.map((r) {
        final when = DateTime.tryParse('${r['createdAt']}')?.toLocal();
        final decision = switch ('${r['decision']}') {
          'sent_back' => 'Sent back',
          'rejected' => 'Rejected',
          'approved' => 'Approved',
          final other => other,
        };
        final note = '${r['overallNote'] ?? ''}'.trim();
        return _note(
          'Round ${r['round']}: $decision by ${r['reviewerMobile'] ?? '-'}'
          '${when == null ? '' : ' on ${DateFormat('d MMM yyyy').format(when)}'}'
          '${note.isEmpty ? '' : '. $note'}',
          color: AppColors.textPrimary,
        );
      }),
    ]);
  }

  List<Widget> _actions() {
    return [
      _card([
        TextField(
          controller: _overallNote,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Message to the doctor (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() {
              for (final f in ApplicationField.all) {
                _marks[f] ??= FieldMark.ok;
              }
            }),
            child: const Text('Mark unmarked fields OK'),
          ),
        ),
      ]),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ElevatedButton.icon(
            onPressed: _busy ? null : _approve,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.successDark,
              foregroundColor: AppColors.textOnDark,
            ),
            icon: const Icon(Icons.verified_outlined),
            label: const Text('Approve…'),
          ),
          ElevatedButton.icon(
            onPressed: _busy ? null : _sendBack,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.warningDark,
              foregroundColor: AppColors.textOnDark,
            ),
            icon: const Icon(Icons.undo),
            label: const Text('Send back'),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _reject,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.errorDark,
            ),
            icon: const Icon(Icons.block),
            label: const Text('Reject'),
          ),
        ],
      ),
    ];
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

  Widget _text(String value, {Color color = AppColors.textPrimary}) => Text(
    value.isEmpty ? '-' : value,
    style: TextStyle(color: color, fontSize: 14, height: 1.35),
  );

  Widget _note(String text, {Color color = AppColors.textSecondary}) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(text, style: TextStyle(fontSize: 12.5, color: color)),
  );

  TextStyle get _label => const TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );
}
