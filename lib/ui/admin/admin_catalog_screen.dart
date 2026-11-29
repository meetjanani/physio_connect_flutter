import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../custom_widget/physio_progress_bar.dart';
import '../../supabase/admin_supabase_controller.dart';
import '../../utils/common_appbar.dart';
import '../../utils/database_schema.dart';
import '../../utils/theme/app_colors.dart';
import '../../utils/theme/app_spacing.dart';
import '../../utils/view_extension.dart';
import 'admin_widgets.dart';

/// Kinds of form field used by the catalog editor.
enum _FieldKind { text, multiline, number, toggle, city, mode, doctor }

/// One editable column of a catalog table (existing columns only).
class _CatalogField {
  const _CatalogField(
    this.column,
    this.label,
    this.kind, {
    this.required = false,
  });

  final String column;
  final String label;
  final _FieldKind kind;
  final bool required;
}

/// One master table managed on this screen.
class _CatalogTable {
  const _CatalogTable({
    required this.key,
    required this.title,
    required this.table,
    required this.titleColumn,
    required this.orderColumn,
    required this.isActiveColumn,
    required this.fields,
  });

  final String key;
  final String title;
  final String table;
  final String titleColumn;
  final String orderColumn;
  final String isActiveColumn;
  final List<_CatalogField> fields;
}

const List<_CatalogTable> _catalogTables = [
  _CatalogTable(
    key: 'cities',
    title: 'Cities',
    table: DatabaseSchema.cityStateTable,
    titleColumn: DatabaseSchema.cityStateName,
    orderColumn: DatabaseSchema.cityStateName,
    isActiveColumn: DatabaseSchema.cityStateIsActive,
    fields: [
      _CatalogField(
        DatabaseSchema.cityStateName,
        'City / state name',
        _FieldKind.text,
        required: true,
      ),
      _CatalogField(
        DatabaseSchema.cityStateDescription,
        'Description',
        _FieldKind.multiline,
      ),
      _CatalogField(
        DatabaseSchema.cityStateIsActive,
        'Active',
        _FieldKind.toggle,
      ),
    ],
  ),
  _CatalogTable(
    key: 'areas',
    title: 'Areas',
    table: DatabaseSchema.areaTable,
    titleColumn: DatabaseSchema.areaName,
    orderColumn: DatabaseSchema.areaName,
    isActiveColumn: DatabaseSchema.areaIsActive,
    fields: [
      _CatalogField(
        DatabaseSchema.areaName,
        'Area name',
        _FieldKind.text,
        required: true,
      ),
      _CatalogField(
        DatabaseSchema.areaDescription,
        'Description',
        _FieldKind.multiline,
      ),
      _CatalogField(
        DatabaseSchema.areaCityStateId,
        'City',
        _FieldKind.city,
        required: true,
      ),
      // area.doctorId holds doctor.id. This is the link the patient booking
      // flow and the doctor profile page read.
      _CatalogField(
        DatabaseSchema.areaDoctorId,
        'Doctor serving this area',
        _FieldKind.doctor,
      ),
      _CatalogField(
        DatabaseSchema.areaOrderBy,
        'Sort order',
        _FieldKind.number,
      ),
      _CatalogField(DatabaseSchema.areaIsActive, 'Active', _FieldKind.toggle),
    ],
  ),
  _CatalogTable(
    key: 'sessions',
    title: 'Session Types',
    table: DatabaseSchema.sessionTypeTable,
    titleColumn: DatabaseSchema.sessionTypeName,
    orderColumn: DatabaseSchema.sessionTypeOrderBy,
    isActiveColumn: DatabaseSchema.sessionTypeIsActive,
    fields: [
      _CatalogField(
        DatabaseSchema.sessionTypeName,
        'Name',
        _FieldKind.text,
        required: true,
      ),
      _CatalogField(
        DatabaseSchema.sessionTypeDescription,
        'Description',
        _FieldKind.multiline,
      ),
      _CatalogField(
        DatabaseSchema.sessionTypeDurationMinutes,
        'Duration (e.g. 45 min)',
        _FieldKind.text,
        required: true,
      ),
      _CatalogField(
        DatabaseSchema.sessionTypePrice,
        'Price (₹)',
        _FieldKind.number,
        required: true,
      ),
      _CatalogField(DatabaseSchema.sessionTypeMode, 'Mode', _FieldKind.mode),
      _CatalogField(
        DatabaseSchema.sessionTypeOrderBy,
        'Sort order',
        _FieldKind.number,
      ),
      _CatalogField(
        DatabaseSchema.sessionTypeIsActive,
        'Active',
        _FieldKind.toggle,
      ),
    ],
  ),
  _CatalogTable(
    key: 'slots',
    title: 'Time Slots',
    table: DatabaseSchema.timeSlotTable,
    titleColumn: DatabaseSchema.timeSlotTime,
    orderColumn: DatabaseSchema.timeSlotOrderBy,
    isActiveColumn: DatabaseSchema.timeSlotIsActive,
    fields: [
      _CatalogField(
        DatabaseSchema.timeSlotTime,
        'Time (e.g. 10:00 AM)',
        _FieldKind.text,
        required: true,
      ),
      _CatalogField(
        DatabaseSchema.timeSlotOrderBy,
        'Sort order',
        _FieldKind.number,
      ),
      _CatalogField(
        DatabaseSchema.timeSlotIsActive,
        'Active',
        _FieldKind.toggle,
      ),
    ],
  ),
];

const List<String> _sessionModes = ['Home Visit', 'Online'];

int _rowId(Map<String, dynamic> row) => int.tryParse('${row['id']}') ?? 0;

/// Admin master catalog: city_state, area, session_type and time_slot.
/// Inactive rows are listed too so they can be switched back on.
class AdminCatalogScreen extends StatefulWidget {
  const AdminCatalogScreen({super.key, this.initialTab = 'cities'});

  /// 'cities', 'areas', 'sessions' or 'slots'.
  final String initialTab;

  @override
  State<AdminCatalogScreen> createState() => _AdminCatalogScreenState();
}

class _AdminCatalogScreenState extends State<AdminCatalogScreen> {
  final AdminSupabaseController _admin = AdminSupabaseController.to;

  final Map<String, List<Map<String, dynamic>>> _rows = {};
  final Map<String, String> _errors = {};
  bool _loading = true;

  /// doctor.id -> name (inactive doctors marked), for area.doctorId.
  Map<int, String> _doctorNames = {};

  /// City id -> name, for the area list and the area editor.
  Map<int, String> get _cityNames {
    final Map<int, String> names = {};
    for (final row in _rows['cities'] ?? <Map<String, dynamic>>[]) {
      final id = _rowId(row);
      if (id > 0) names[id] = '${row[DatabaseSchema.cityStateName] ?? ''}';
    }
    return names;
  }

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    for (final table in _catalogTables) {
      await _loadTable(table, notify: false);
    }
    await _loadDoctorNames();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadDoctorNames() async {
    try {
      final doctors = await _admin.getAllDoctorsForAdmin();
      final Map<int, String> names = {};
      for (final doctor in doctors) {
        final id = doctor.id ?? 0;
        if (id <= 0) continue;
        final name = (doctor.name ?? '').trim();
        names[id] =
            '${name.isEmpty ? 'Doctor #$id' : name}'
            '${doctor.isActive == false ? ' (inactive)' : ''}';
      }
      _doctorNames = names;
    } catch (_) {
      showErrorSnackbar('Could not load doctors for the area editor.');
    }
  }

  Future<void> _loadTable(_CatalogTable table, {bool notify = true}) async {
    try {
      final rows = await _admin.getCatalogRows(
        table.table,
        orderColumn: table.orderColumn,
      );
      _rows[table.key] = rows;
      _errors.remove(table.key);
    } catch (e) {
      _errors[table.key] = 'Could not load ${table.title.toLowerCase()}: $e';
    }
    if (notify && mounted) setState(() {});
  }

  Future<void> _edit(_CatalogTable table, Map<String, dynamic>? row) async {
    final values = await Get.dialog<Map<String, dynamic>>(
      _CatalogEditDialog(
        table: table,
        row: row,
        cityNames: _cityNames,
        doctorNames: _doctorNames,
      ),
    );
    if (values == null) return;
    try {
      final id = row == null ? 0 : _rowId(row);
      if (id > 0) {
        await _admin.updateCatalogRow(table.table, id, values);
      } else {
        await _admin.insertCatalogRow(table.table, values);
      }
      showSuccessSnackbar('${table.title}: saved.');
      await _loadTable(table);
    } catch (e) {
      showErrorSnackbar('Could not save: $e');
    }
  }

  Future<void> _toggleActive(
    _CatalogTable table,
    Map<String, dynamic> row,
  ) async {
    final id = _rowId(row);
    if (id <= 0) return;
    final active = row[table.isActiveColumn] != false;
    try {
      await _admin.updateCatalogRow(table.table, id, {
        table.isActiveColumn: !active,
      });
      await _loadTable(table);
    } catch (e) {
      showErrorSnackbar('Could not update: $e');
    }
  }

  Future<void> _delete(_CatalogTable table, Map<String, dynamic> row) async {
    final id = _rowId(row);
    if (id <= 0) return;
    final confirmed = await adminConfirm(
      title: 'Delete permanently?',
      message:
          'Delete "${row[table.titleColumn] ?? '#$id'}" from ${table.table}? '
          'This cannot be undone. Doctors or bookings may still refer to it; '
          'switching it off (inactive) is usually safer.',
      confirmLabel: 'Delete',
      confirmColor: AppColors.error,
    );
    if (!confirmed) return;
    try {
      await _admin.deleteCatalogRow(table.table, id);
      showSuccessSnackbar('Deleted.');
      await _loadTable(table);
    } catch (e) {
      showErrorSnackbar(
        'Could not delete (it is probably still in use). '
        'Mark it inactive instead.\n$e',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    int initialIndex = 0;
    for (int i = 0; i < _catalogTables.length; i++) {
      if (_catalogTables[i].key == widget.initialTab) initialIndex = i;
    }
    return DefaultTabController(
      length: _catalogTables.length,
      initialIndex: initialIndex,
      child: Scaffold(
        appBar: commonAppBar('Master Catalog', isBackButtonVisible: true),
        body: SafeArea(
          child: Column(
            children: [
              Material(
                color: AppColors.surface,
                child: TabBar(
                  isScrollable: true,
                  labelColor: AppColors.medicalBlueDark,
                  unselectedLabelColor: AppColors.textMuted,
                  indicatorColor: AppColors.medicalBlue,
                  tabs: [
                    for (final table in _catalogTables)
                      Tab(
                        text:
                            '${table.title} (${(_rows[table.key] ?? []).length})',
                      ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: PhysioProgressBar(card: false))
                    : TabBarView(
                        children: [
                          for (final table in _catalogTables)
                            _buildTableList(table),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTableList(_CatalogTable table) {
    final rows = _rows[table.key] ?? [];
    final error = _errors[table.key];
    final cityNames = _cityNames;
    return RefreshIndicator(
      onRefresh: () => _loadTable(table),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _edit(table, null),
                    icon: const Icon(Icons.add),
                    label: Text('Add ${table.title.toLowerCase()}'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.medicalBlueDark,
                      side: const BorderSide(color: AppColors.medicalBlue),
                      minimumSize: const Size(double.infinity, 46),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (error != null)
                    adminEmptyMessage(error, icon: Icons.error_outline),
                  if (error == null && rows.isEmpty)
                    adminEmptyMessage('Nothing here yet.'),
                  for (final row in rows) _buildRow(table, row, cityNames),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(
    _CatalogTable table,
    Map<String, dynamic> row,
    Map<int, String> cityNames,
  ) {
    final active = row[table.isActiveColumn] != false;
    final title = '${row[table.titleColumn] ?? ''}'.trim();
    final List<String> details = ['#${_rowId(row)}'];
    if (table.key == 'areas') {
      final cityId = int.tryParse('${row[DatabaseSchema.areaCityStateId]}');
      final cityName = cityId == null ? '' : (cityNames[cityId] ?? '');
      details.add(cityName.isEmpty ? 'City #${cityId ?? '-'}' : cityName);
      final doctorId = int.tryParse('${row[DatabaseSchema.areaDoctorId]}');
      if (doctorId == null || doctorId <= 0) {
        details.add('No doctor');
      } else {
        details.add(_doctorNames[doctorId] ?? 'Doctor #$doctorId');
      }
    }
    if (table.key == 'sessions') {
      details.add('₹${row[DatabaseSchema.sessionTypePrice] ?? '-'}');
      details.add('${row[DatabaseSchema.sessionTypeDurationMinutes] ?? ''}');
      details.add('${row[DatabaseSchema.sessionTypeMode] ?? 'Home Visit'}');
    }
    final order = row['orderBy'];
    if (order != null) details.add('order $order');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: adminCardDecoration(
        borderColor: active ? null : AppColors.borderDark,
      ),
      child: ListTile(
        onTap: () => _edit(table, row),
        title: Text(
          title.isEmpty ? '(no name)' : title,
          style: GoogleFonts.inter(
            textStyle: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: active ? AppColors.textPrimary : AppColors.textMuted,
            ),
          ),
        ),
        subtitle: Text(details.join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(
              value: active,
              activeThumbColor: AppColors.medicalBlue,
              onChanged: (_) => _toggleActive(table, row),
            ),
            PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') _edit(table, row);
                if (value == 'delete') _delete(table, row);
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Add / edit dialog. Pops with the column values to write, or null.
class _CatalogEditDialog extends StatefulWidget {
  const _CatalogEditDialog({
    required this.table,
    required this.row,
    required this.cityNames,
    required this.doctorNames,
  });

  final _CatalogTable table;
  final Map<String, dynamic>? row;
  final Map<int, String> cityNames;
  final Map<int, String> doctorNames;

  @override
  State<_CatalogEditDialog> createState() => _CatalogEditDialogState();
}

class _CatalogEditDialogState extends State<_CatalogEditDialog> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _text = {};
  final Map<String, bool> _toggles = {};
  final Map<String, dynamic> _picks = {};

  @override
  void initState() {
    super.initState();
    final row = widget.row;
    for (final field in widget.table.fields) {
      final value = row == null ? null : row[field.column];
      if (field.kind == _FieldKind.toggle) {
        _toggles[field.column] = value != false;
      } else if (field.kind == _FieldKind.city) {
        final id = int.tryParse('${value ?? ''}');
        _picks[field.column] = (id != null && widget.cityNames.containsKey(id))
            ? id
            : null;
      } else if (field.kind == _FieldKind.doctor) {
        // 0 = no doctor. An id missing from the list is kept as it is.
        final id = int.tryParse('${value ?? ''}');
        _picks[field.column] = (id != null && id > 0) ? id : 0;
      } else if (field.kind == _FieldKind.mode) {
        final mode = '${value ?? ''}'.trim();
        _picks[field.column] = mode.isEmpty ? _sessionModes.first : mode;
      } else {
        _text[field.column] = TextEditingController(
          text: value == null ? '' : '$value',
        );
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _text.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final Map<String, dynamic> values = {};
    for (final field in widget.table.fields) {
      switch (field.kind) {
        case _FieldKind.toggle:
          values[field.column] = _toggles[field.column] ?? true;
          break;
        case _FieldKind.city:
        case _FieldKind.mode:
          values[field.column] = _picks[field.column];
          break;
        case _FieldKind.doctor:
          final id = (_picks[field.column] as int?) ?? 0;
          values[field.column] = id > 0 ? id : null;
          break;
        case _FieldKind.number:
          final raw = _text[field.column]!.text.trim();
          values[field.column] = raw.isEmpty ? null : int.tryParse(raw);
          break;
        case _FieldKind.text:
        case _FieldKind.multiline:
          values[field.column] = _text[field.column]!.text.trim();
          break;
      }
    }
    Get.back(result: values);
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.row == null;
    return AlertDialog(
      title: Text('${isNew ? 'Add' : 'Edit'} ${widget.table.title}'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final field in widget.table.fields) _buildField(field),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Get.back(), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.medicalBlue,
            foregroundColor: AppColors.textOnDark,
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _buildField(_CatalogField field) {
    switch (field.kind) {
      case _FieldKind.toggle:
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(field.label),
          value: _toggles[field.column] ?? true,
          activeThumbColor: AppColors.medicalBlue,
          onChanged: (value) => setState(() => _toggles[field.column] = value),
        );
      case _FieldKind.city:
        final List<DropdownMenuItem<int>> items = [];
        widget.cityNames.forEach((id, name) {
          items.add(
            DropdownMenuItem<int>(
              value: id,
              child: Text(name.isEmpty ? 'City #$id' : name),
            ),
          );
        });
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<int>(
            initialValue: _picks[field.column] as int?,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: field.label,
              border: const OutlineInputBorder(),
            ),
            items: items,
            validator: field.required
                ? (value) => value == null ? 'Pick a city' : null
                : null,
            onChanged: (value) => setState(() => _picks[field.column] = value),
          ),
        );
      case _FieldKind.doctor:
        final selected = (_picks[field.column] as int?) ?? 0;
        final List<DropdownMenuItem<int>> doctorItems = [
          const DropdownMenuItem<int>(value: 0, child: Text('No doctor')),
        ];
        widget.doctorNames.forEach((id, name) {
          doctorItems.add(
            DropdownMenuItem<int>(
              value: id,
              child: Text(name, overflow: TextOverflow.ellipsis),
            ),
          );
        });
        if (selected > 0 && !widget.doctorNames.containsKey(selected)) {
          doctorItems.add(
            DropdownMenuItem<int>(
              value: selected,
              child: Text('Doctor #$selected (not found)'),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<int>(
            initialValue: selected,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: field.label,
              helperText: 'Patients booking in this area see this doctor.',
              border: const OutlineInputBorder(),
            ),
            items: doctorItems,
            onChanged: (value) =>
                setState(() => _picks[field.column] = value ?? 0),
          ),
        );
      case _FieldKind.mode:
        final current = '${_picks[field.column] ?? _sessionModes.first}';
        final List<String> modes = List<String>.of(_sessionModes);
        if (!modes.contains(current)) modes.add(current);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            initialValue: current,
            decoration: InputDecoration(
              labelText: field.label,
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final mode in modes)
                DropdownMenuItem<String>(value: mode, child: Text(mode)),
            ],
            onChanged: (value) => setState(() => _picks[field.column] = value),
          ),
        );
      case _FieldKind.number:
      case _FieldKind.text:
      case _FieldKind.multiline:
        final isNumber = field.kind == _FieldKind.number;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
            controller: _text[field.column],
            maxLines: field.kind == _FieldKind.multiline ? 3 : 1,
            keyboardType: isNumber ? TextInputType.number : null,
            decoration: InputDecoration(
              labelText: field.label,
              border: const OutlineInputBorder(),
            ),
            validator: (value) {
              final text = (value ?? '').trim();
              if (field.required && text.isEmpty) {
                return '${field.label} is required';
              }
              if (isNumber && text.isNotEmpty && int.tryParse(text) == null) {
                return 'Enter a whole number';
              }
              return null;
            },
          ),
        );
    }
  }
}
