/// Doctor applications: data shapes shared by the doctor's screens and the
/// admin review screens.
///
/// Pure Dart (no Flutter, Supabase or Firebase imports), so it can be unit
/// tested on its own. Rows come from the `doctor-application` edge function;
/// see supabase/migrations/20261215090000_doctor_applications.sql.
library;

import 'dart:typed_data';

/// Where an application stands.
enum ApplicationStatus {
  draft,
  submitted,
  changesRequested,
  resubmitted,
  approved,
  rejected;

  static ApplicationStatus parse(String? value) {
    switch (value) {
      case 'submitted':
        return ApplicationStatus.submitted;
      case 'changes_requested':
        return ApplicationStatus.changesRequested;
      case 'resubmitted':
        return ApplicationStatus.resubmitted;
      case 'approved':
        return ApplicationStatus.approved;
      case 'rejected':
        return ApplicationStatus.rejected;
      default:
        return ApplicationStatus.draft;
    }
  }

  String get dbValue {
    switch (this) {
      case ApplicationStatus.changesRequested:
        return 'changes_requested';
      default:
        return name;
    }
  }

  String get label {
    switch (this) {
      case ApplicationStatus.draft:
        return 'Draft';
      case ApplicationStatus.submitted:
        return 'Submitted';
      case ApplicationStatus.changesRequested:
        return 'Changes requested';
      case ApplicationStatus.resubmitted:
        return 'Resubmitted';
      case ApplicationStatus.approved:
        return 'Approved';
      case ApplicationStatus.rejected:
        return 'Rejected';
    }
  }

  /// The doctor can edit (some or all fields).
  bool get editableByDoctor =>
      this == ApplicationStatus.draft ||
      this == ApplicationStatus.changesRequested;

  /// Waiting for an admin.
  bool get waitingForAdmin =>
      this == ApplicationStatus.submitted ||
      this == ApplicationStatus.resubmitted;
}

/// An admin's mark on one field.
enum FieldMark {
  ok,
  needsChange,
  fixed;

  static FieldMark? parse(String? value) {
    switch (value) {
      case 'ok':
        return FieldMark.ok;
      case 'needs_change':
        return FieldMark.needsChange;
      case 'fixed':
        return FieldMark.fixed;
      default:
        return null;
    }
  }

  String get dbValue {
    switch (this) {
      case FieldMark.ok:
        return 'ok';
      case FieldMark.needsChange:
        return 'needs_change';
      case FieldMark.fixed:
        return 'fixed';
    }
  }

  String get label {
    switch (this) {
      case FieldMark.ok:
        return 'OK';
      case FieldMark.needsChange:
        return 'Needs change';
      case FieldMark.fixed:
        return 'Fixed by admin';
    }
  }
}

class FieldReview {
  const FieldReview(this.mark, [this.note = '']);

  final FieldMark mark;
  final String note;

  Map<String, dynamic> toJson() => {
    'mark': mark.dbValue,
    if (note.trim().isNotEmpty) 'note': note.trim(),
  };

  static Map<String, FieldReview> parseAll(Object? raw) {
    final Map<String, FieldReview> out = {};
    if (raw is! Map) return out;
    raw.forEach((key, value) {
      if (value is! Map) return;
      final mark = FieldMark.parse('${value['mark']}');
      if (mark == null) return;
      out['$key'] = FieldReview(mark, '${value['note'] ?? ''}');
    });
    return out;
  }
}

/// Review keys, in the order screens show them. Must match `FIELD_COLUMNS`
/// in supabase/functions/doctor-application/index.ts.
class ApplicationField {
  static const String name = 'name';
  static const String email = 'email';
  static const String qualification = 'qualification';
  static const String experience = 'experience';
  static const String regNumber = 'regNumber';
  static const String about = 'about';
  static const String sessionTypeIds = 'sessionTypeIds';
  static const String suggestedPrice = 'suggestedPrice';
  static const String city = 'city';
  static const String pincode = 'pincode';
  static const String areas = 'areas';
  static const String photo = 'photo';
  static const String bankDoc = 'bankDoc';
  static const String aadhaar = 'aadhaar';

  static const List<String> all = [
    name,
    email,
    photo,
    qualification,
    experience,
    regNumber,
    about,
    sessionTypeIds,
    suggestedPrice,
    city,
    pincode,
    areas,
    bankDoc,
    aadhaar,
  ];

  static const Map<String, String> labels = {
    name: 'Name',
    email: 'Email',
    photo: 'Profile photo',
    qualification: 'Education / qualification',
    experience: 'Years of experience',
    regNumber: 'Registration / licence number',
    about: 'About you',
    sessionTypeIds: 'Specialties',
    suggestedPrice: 'Suggested price per session',
    city: 'City',
    pincode: 'Pincode',
    areas: 'Areas you serve',
    bankDoc: 'Passbook front page or cancelled cheque',
    aadhaar: 'Aadhaar card (front and back)',
  };

  /// Text fields an admin can correct directly.
  static const Set<String> adminEditable = {
    name,
    email,
    qualification,
    experience,
    regNumber,
    about,
    pincode,
  };
}

/// One area the doctor picked (with [areaId]) or typed (without).
class ApplicationArea {
  const ApplicationArea({required this.name, this.areaId});

  final String name;
  final int? areaId;

  bool get isNew => areaId == null;

  Map<String, dynamic> toJson() => {
    if (areaId != null) 'areaId': areaId,
    'name': name,
  };

  static List<ApplicationArea> parseAll(Object? raw) {
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map(
          (a) => ApplicationArea(
            name: '${a['name'] ?? ''}'.trim(),
            areaId: int.tryParse('${a['areaId'] ?? ''}'),
          ),
        )
        .where((a) => a.name.isNotEmpty)
        .toList();
  }
}

/// One `doctor_application` row.
class DoctorApplication {
  DoctorApplication({
    required this.id,
    required this.status,
    this.round = 0,
    this.mobileNumber = '',
    this.name = '',
    this.email = '',
    this.qualification = '',
    this.experience = '',
    this.regNumber = '',
    this.about = '',
    this.sessionTypeIds = const [],
    this.suggestedPrice,
    this.cityStateId,
    this.cityName = '',
    this.pincode = '',
    this.areas = const [],
    this.photoPath = '',
    this.bankDocPath = '',
    this.aadhaarFrontPath = '',
    this.aadhaarBackPath = '',
    this.agreedPlatformFee = false,
    this.fieldReview = const {},
    this.overallNote = '',
    this.rejectReason = '',
    this.submittedAt,
    this.decidedAt,
    this.updatedAt,
    this.doctorId,
  });

  final int id;
  final ApplicationStatus status;
  final int round;
  final String mobileNumber;
  final String name;
  final String email;
  final String qualification;
  final String experience;
  final String regNumber;
  final String about;
  final List<int> sessionTypeIds;
  final int? suggestedPrice;
  final int? cityStateId;
  final String cityName;
  final String pincode;
  final List<ApplicationArea> areas;
  final String photoPath;
  final String bankDocPath;
  final String aadhaarFrontPath;
  final String aadhaarBackPath;
  final bool agreedPlatformFee;
  final Map<String, FieldReview> fieldReview;
  final String overallNote;
  final String rejectReason;
  final DateTime? submittedAt;
  final DateTime? decidedAt;
  final DateTime? updatedAt;
  final int? doctorId;

  static DateTime? _date(Object? value) =>
      value == null ? null : DateTime.tryParse('$value')?.toLocal();

  static String _text(Object? value) => value == null ? '' : '$value';

  factory DoctorApplication.fromJson(Map<String, dynamic> json) {
    final ids = json['sessionTypeIds'];
    return DoctorApplication(
      id: int.tryParse('${json['id']}') ?? 0,
      status: ApplicationStatus.parse(_text(json['status'])),
      round: int.tryParse('${json['round']}') ?? 0,
      mobileNumber: _text(json['mobileNumber']),
      name: _text(json['name']),
      email: _text(json['email']),
      qualification: _text(json['qualification']),
      experience: _text(json['experience']),
      regNumber: _text(json['regNumber']),
      about: _text(json['about']),
      sessionTypeIds: ids is List
          ? ids.map((e) => int.tryParse('$e')).whereType<int>().toList()
          : const [],
      suggestedPrice: int.tryParse('${json['suggestedPrice']}'),
      cityStateId: int.tryParse('${json['cityStateId']}'),
      cityName: _text(json['cityName']),
      pincode: _text(json['pincode']),
      areas: ApplicationArea.parseAll(json['areas']),
      photoPath: _text(json['photoPath']),
      bankDocPath: _text(json['bankDocPath']),
      aadhaarFrontPath: _text(json['aadhaarFrontPath']),
      aadhaarBackPath: _text(json['aadhaarBackPath']),
      agreedPlatformFee: json['agreedPlatformFee'] == true,
      fieldReview: FieldReview.parseAll(json['fieldReview']),
      overallNote: _text(json['overallNote']),
      rejectReason: _text(json['rejectReason']),
      submittedAt: _date(json['submittedAt']),
      decidedAt: _date(json['decidedAt']),
      updatedAt: _date(json['updatedAt']),
      doctorId: int.tryParse('${json['doctorId']}'),
    );
  }

  /// Fields the doctor may change now. All of them in a draft; only those
  /// marked Needs change while changes are requested; none otherwise.
  bool canEdit(String field) {
    if (status == ApplicationStatus.draft) return true;
    if (status != ApplicationStatus.changesRequested) return false;
    return fieldReview[field]?.mark == FieldMark.needsChange;
  }

  /// Keys marked Needs change in the latest review.
  List<String> get fieldsNeedingChange => ApplicationField.all
      .where((f) => fieldReview[f]?.mark == FieldMark.needsChange)
      .toList();

  /// Missing answers, as labels. Mirrors `missingRequired` in the edge
  /// function so the doctor sees the list before tapping Submit.
  List<String> get missingRequired {
    final List<String> missing = [];
    void need(bool ok, String field) {
      if (!ok) missing.add(ApplicationField.labels[field] ?? field);
    }

    need(name.trim().isNotEmpty, ApplicationField.name);
    need(isValidEmail(email), ApplicationField.email);
    need(photoPath.isNotEmpty, ApplicationField.photo);
    need(qualification.trim().isNotEmpty, ApplicationField.qualification);
    need(experience.trim().isNotEmpty, ApplicationField.experience);
    need(regNumber.trim().isNotEmpty, ApplicationField.regNumber);
    need(about.trim().isNotEmpty, ApplicationField.about);
    need(sessionTypeIds.isNotEmpty, ApplicationField.sessionTypeIds);
    need((suggestedPrice ?? 0) > 0, ApplicationField.suggestedPrice);
    need(cityName.trim().isNotEmpty, ApplicationField.city);
    need(isValidPincode(pincode), ApplicationField.pincode);
    need(areas.isNotEmpty, ApplicationField.areas);
    need(bankDocPath.isNotEmpty, ApplicationField.bankDoc);
    need(
      aadhaarFrontPath.isNotEmpty && aadhaarBackPath.isNotEmpty,
      ApplicationField.aadhaar,
    );
    if (!agreedPlatformFee) missing.add('Agreement to the 20% platform fee');
    return missing;
  }
}

bool isValidEmail(String value) =>
    RegExp(r'^\S+@\S+\.\S+$').hasMatch(value.trim());

bool isValidPincode(String value) => RegExp(r'^\d{6}$').hasMatch(value.trim());

/// Lower case, letters and digits only ("Science City " == "science-city").
String nameKey(String? value) =>
    (value ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// Edit distance between two strings (insert, delete, replace = 1 each).
int editDistance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  List<int> previous = List<int>.generate(b.length + 1, (i) => i);
  for (int i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0);
    current[0] = i;
    for (int j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      current[j] = [
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
    }
    previous = current;
  }
  return previous[b.length];
}

/// The existing name closest to [typed], when it is close enough to be a
/// likely misspelling ("Naherunagar" -> "Nehrunagar"). Exact matches
/// (ignoring case and punctuation) return null, because they are not new.
String? closeExistingName(String typed, Iterable<String> existing) {
  final key = nameKey(typed);
  if (key.length < 3) return null;
  String? best;
  int bestDistance = 1 << 30;
  for (final name in existing) {
    final other = nameKey(name);
    if (other.isEmpty) continue;
    if (other == key) return null;
    final distance = editDistance(key, other);
    if (distance < bestDistance) {
      bestDistance = distance;
      best = name;
    }
  }
  // About one typo per five letters, at least 1 and at most 3.
  final allowed = (key.length / 5).ceil().clamp(1, 3);
  return bestDistance <= allowed ? best : null;
}

/// File extension and content type from the first bytes, or null when the
/// bytes are not a JPEG, PNG, WebP or PDF file.
(String, String)? fileTypeOf(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return ('jpg', 'image/jpeg');
  }
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return ('png', 'image/png');
  }
  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return ('webp', 'image/webp');
  }
  if (bytes.length >= 4 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == '%PDF') {
    return ('pdf', 'application/pdf');
  }
  return null;
}
