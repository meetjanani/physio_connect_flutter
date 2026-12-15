import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../model/doctor_model.dart';
import '../../../model/user_model.dart';
import '../../../model/user_model_supabase.dart';
import '../../../utils/constants.dart';
import '../../../utils/database_schema.dart';
import '../../doctor_application/doctor_application_model.dart';
import 'doctor_signup_csv.dart';

/// Firebase Storage folder that already holds doctor photos.
const String doctorPhotoStorageFolder = 'Doctor_Profile_Photos';

/// Largest photo we accept from the form (bytes).
const int maxDoctorPhotoBytes = 10 * 1024 * 1024;

/// One area from the form, matched against the `area` table.
class AreaPlan {
  AreaPlan({required this.name});

  /// Name as it will be saved (editable by the admin).
  String name;

  /// Admin can untick an answer that is not an area (e.g. "Railway station
  /// near", or a city typed into an area field).
  bool include = true;

  /// Existing `area.id` with the same name in the same city, if any.
  int? existingAreaId;

  /// `area.doctorId` of the existing row (`doctor.id`), if any.
  int? existingDoctorId;

  bool get exists => existingAreaId != null;
}

/// Everything the onboarding will write, worked out with reads only.
class OnboardingPlan {
  OnboardingPlan(this.row);

  final DoctorSignupRow row;

  /// Users whose `guestEmail` equals the signup email.
  List<UserModelSupabase> emailMatches = [];

  /// User the doctor profile is created for.
  UserModelSupabase? user;

  /// Doctor row already linked to [user], if any (then it is updated).
  DoctorModel? existingDoctor;

  /// `session_type.id` picked for each specialty (null = no match found).
  final Map<String, int?> specialtyMatches = {};

  /// Final session types for `doctor.sessionTypeId`.
  final Set<int> sessionTypeIds = {};

  String cityName = '';
  int? existingCityId;

  final List<AreaPlan> areas = [];

  /// Set `area.doctorId` to this doctor on areas that have no doctor yet.
  bool assignAreasToDoctor = true;

  /// Photo source: the Drive link from the form, or any direct image URL.
  String photoUrl = '';

  /// Doctor share in percent. 80 when the doctor agreed to the 20% fee.
  int percentageSplit = DEFAULT_DOCTOR_PERCENTAGE_SPLIT;

  bool doctorIsActive = true;

  /// New `users.mobileNumber` (E.164). Empty = keep the current number.
  String newMobileNumber = '';

  /// Set when the plan comes from an in-app application, not the CSV.
  DoctorApplication? application;

  /// For an application whose number has no user yet: the user [run]
  /// creates first (the doctor never made a platform account).
  NewApplicantUser? newUser;

  /// For an application: reads the photo the doctor uploaded (a private
  /// Firebase Storage file) instead of downloading [photoUrl].
  Future<Uint8List> Function()? photoLoader;
}

/// The `users` row made for an approved applicant.
class NewApplicantUser {
  NewApplicantUser({
    required this.name,
    required this.mobileNumber,
    required this.email,
  });

  final String name;

  /// E.164, e.g. +919876543210, as the login screen saves it.
  final String mobileNumber;
  final String email;
}

/// Outcome of one onboarding step, shown as a checklist line.
class OnboardingStepResult {
  OnboardingStepResult(
    this.title,
    this.ok,
    this.detail, {
    this.skipped = false,
  });

  final String title;
  final bool ok;
  final bool skipped;
  final String detail;
}

/// Reads and writes for the doctor onboarding flow.
///
/// Plain table queries only, like the rest of the admin panel: no RPC, no
/// schema change. [buildPlan] only reads; [run] writes and is safe to run
/// again for the same doctor (it finds what the last run created).
class DoctorOnboardingService {
  DoctorOnboardingService({
    SupabaseClient? client,
    FirebaseStorage? storage,
    http.Client? httpClient,
  }) : _clientOverride = client,
       _storageOverride = storage,
       _http = httpClient ?? http.Client();

  final SupabaseClient? _clientOverride;
  final FirebaseStorage? _storageOverride;
  final http.Client _http;

  SupabaseClient get _db => _clientOverride ?? Supabase.instance.client;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// Users whose `guestEmail` is [email], ignoring case and spaces.
  ///
  /// `ilike` treats `_` and `%` as wildcards, so rows are filtered again
  /// here for an exact match.
  Future<List<UserModelSupabase>> findUsersByEmail(String email) async {
    final wanted = email.trim().toLowerCase();
    if (wanted.isEmpty) return [];
    final response = await _db
        .from(DatabaseSchema.usersTable)
        .select('*')
        .ilike(DatabaseSchema.usersGuestEmail, wanted)
        .limit(20);
    final List<UserModelSupabase> users = [];
    for (final row in response) {
      try {
        final user = UserModelSupabase.fromJson(row);
        if ((user.guestEmail ?? '').trim().toLowerCase() == wanted) {
          users.add(user);
        }
      } catch (_) {
        // Skip a malformed row.
      }
    }
    return users;
  }

  Future<DoctorModel?> findDoctorByUserId(int userId) async {
    if (userId <= 0) return null;
    final response = await _db
        .from(DatabaseSchema.doctorTable)
        .select('*')
        .eq(DatabaseSchema.doctorUserId, userId)
        .limit(1);
    if (response.isEmpty) return null;
    return DoctorModel.fromJson(response.first);
  }

  Future<List<Map<String, dynamic>>> _rows(String table) async {
    final response = await _db.from(table).select('*').order('id');
    return List<Map<String, dynamic>>.from(response);
  }

  /// Works out what [run] would do, without writing anything.
  Future<OnboardingPlan> buildPlan(DoctorSignupRow row) async {
    final plan = OnboardingPlan(row);

    plan.emailMatches = await findUsersByEmail(row.email);
    if (plan.emailMatches.length == 1) {
      plan.user = plan.emailMatches.first;
      plan.existingDoctor = await findDoctorByUserId(plan.user!.id);
    }

    final sessionTypes = await _rows(DatabaseSchema.sessionTypeTable);
    for (final specialty in row.specialties) {
      final id = matchSessionType(specialty, sessionTypes);
      plan.specialtyMatches[specialty] = id;
      if (id != null) plan.sessionTypeIds.add(id);
    }

    plan.cityName = row.city;
    final cities = await _rows(DatabaseSchema.cityStateTable);
    plan.existingCityId = matchCity(row.city, cities);

    final areaRows = await _rows(DatabaseSchema.areaTable);
    for (final name in row.areas) {
      final area = AreaPlan(name: name);
      // A city typed into an area field ("Gandhinagar" for a Gandhinagar
      // doctor) is not an area: leave it unticked for the admin to decide.
      if (matchKey(name) == matchKey(row.city) ||
          matchCity(name, cities) != null) {
        area.include = false;
      }
      _matchArea(area, plan.existingCityId, areaRows);
      plan.areas.add(area);
    }

    plan.photoUrl = row.profilePictureUrl;
    plan.percentageSplit = row.agreedToPlatformFee
        ? 80
        : DEFAULT_DOCTOR_PERCENTAGE_SPLIT;
    final existing = plan.existingDoctor;
    if (existing != null) {
      plan.doctorIsActive = existing.isActive != false;
      if (row.agreedToPlatformFee == false &&
          (existing.percentageSplit ?? 0) > 0) {
        plan.percentageSplit = existing.percentageSplit!;
      }
    }
    return plan;
  }

  /// Works out what [run] would do for an in-app application, without
  /// writing anything. [edits] are fields the admin corrected while
  /// reviewing (keys as in [ApplicationField]).
  ///
  /// [existingUsers] are `users` rows on the applicant's number (from the
  /// edge function). With exactly one, that user becomes the doctor;
  /// with none, [run] creates one.
  Future<OnboardingPlan> buildPlanFromApplication(
    DoctorApplication app, {
    Map<String, String> edits = const {},
    List<UserModelSupabase> existingUsers = const [],
  }) async {
    String value(String key, String original) => edits[key] ?? original;
    final row = DoctorSignupRow(
      email: value(ApplicationField.email, app.email).trim().toLowerCase(),
      rawName: value(ApplicationField.name, app.name),
      qualification: value(ApplicationField.qualification, app.qualification),
      rawExperience: value(ApplicationField.experience, app.experience),
      registrationNumber: value(ApplicationField.regNumber, app.regNumber),
      about: value(ApplicationField.about, app.about),
      specialties: const [],
      rawPrice: app.suggestedPrice == null ? '' : '${app.suggestedPrice}',
      city: titleCase(edits['cityName'] ?? app.cityName),
      pincode: value(ApplicationField.pincode, app.pincode),
      areas: app.areas.map((a) => a.name).toList(),
      profilePictureUrl: '',
      platformFeeAnswer: app.agreedPlatformFee ? 'Agree' : '',
      submittedAt: app.submittedAt?.toIso8601String() ?? '',
    );
    final plan = OnboardingPlan(row)..application = app;

    if (existingUsers.length == 1) {
      plan.user = existingUsers.first;
      plan.existingDoctor = await findDoctorByUserId(plan.user!.id);
    } else if (existingUsers.isEmpty) {
      plan.newUser = NewApplicantUser(
        name: row.name,
        mobileNumber:
            normalizeIndianMobile(app.mobileNumber) ?? app.mobileNumber,
        email: row.email,
      );
    }
    // More than one user on the number: the admin links one by hand.
    plan.emailMatches = existingUsers;

    plan.sessionTypeIds.addAll(app.sessionTypeIds);

    plan.cityName = row.city;
    final cities = await _rows(DatabaseSchema.cityStateTable);
    plan.existingCityId =
        app.cityStateId != null &&
            cities.any(
              (c) =>
                  int.tryParse('${c[DatabaseSchema.cityStateId]}') ==
                  app.cityStateId,
            ) &&
            !edits.containsKey('cityName')
        ? app.cityStateId
        : matchCity(row.city, cities);

    final areaRows = await _rows(DatabaseSchema.areaTable);
    for (final picked in app.areas) {
      final area = AreaPlan(name: titleCase(picked.name));
      _matchArea(area, plan.existingCityId, areaRows);
      plan.areas.add(area);
    }

    plan.percentageSplit = app.agreedPlatformFee
        ? 80
        : DEFAULT_DOCTOR_PERCENTAGE_SPLIT;
    final existing = plan.existingDoctor;
    if (existing != null &&
        !app.agreedPlatformFee &&
        (existing.percentageSplit ?? 0) > 0) {
      plan.percentageSplit = existing.percentageSplit!;
    }
    // Approved doctors go live straight away.
    plan.doctorIsActive = true;
    return plan;
  }

  /// Creates the `users` row for an applicant, or finds the one a previous
  /// run made. Same columns the in-app sign up saves.
  Future<UserModelSupabase> createApplicantUser(NewApplicantUser draft) async {
    final existing = await usersWithMobile(
      draft.mobileNumber,
      exceptUserId: -1,
    );
    if (existing.isNotEmpty) return existing.first;
    final inserted = await _db
        .from(DatabaseSchema.usersTable)
        .insert({
          ...UserModel(
            name: draft.name,
            mobileNumber: draft.mobileNumber,
            doctorName: '',
            doctorId: 0,
          ).toJson(),
          DatabaseSchema.usersGuestEmail: draft.email,
        })
        .select('*')
        .single();
    return UserModelSupabase.fromJson(inserted);
  }

  /// Re-matches [plan]'s areas after the admin changes the city or a name.
  Future<void> refreshAreaMatches(OnboardingPlan plan) async {
    final cities = await _rows(DatabaseSchema.cityStateTable);
    plan.existingCityId = matchCity(plan.cityName, cities);
    final areaRows = await _rows(DatabaseSchema.areaTable);
    for (final area in plan.areas) {
      area.existingAreaId = null;
      area.existingDoctorId = null;
      _matchArea(area, plan.existingCityId, areaRows);
    }
  }

  void _matchArea(
    AreaPlan area,
    int? cityId,
    List<Map<String, dynamic>> areaRows,
  ) {
    if (cityId == null) return; // A new city has no areas yet.
    final key = matchKey(area.name);
    for (final row in areaRows) {
      final rowCity = int.tryParse('${row[DatabaseSchema.areaCityStateId]}');
      if (rowCity != cityId) continue;
      if (matchKey('${row[DatabaseSchema.areaName] ?? ''}') != key) continue;
      area.existingAreaId = int.tryParse('${row[DatabaseSchema.areaId]}');
      area.existingDoctorId = int.tryParse(
        '${row[DatabaseSchema.areaDoctorId]}',
      );
      if ((area.existingDoctorId ?? 0) <= 0) area.existingDoctorId = null;
      return;
    }
  }

  /// `session_type.id` for a form specialty: same name first (ignoring case
  /// and punctuation), then a name that contains the other. Null when none.
  static int? matchSessionType(
    String specialty,
    List<Map<String, dynamic>> sessionTypes,
  ) {
    final key = matchKey(specialty);
    if (key.isEmpty) return null;
    int? contains;
    for (final row in sessionTypes) {
      final id = int.tryParse('${row[DatabaseSchema.sessionTypeId]}');
      if (id == null || id <= 0) continue;
      final nameKey = matchKey('${row[DatabaseSchema.sessionTypeName] ?? ''}');
      if (nameKey.isEmpty) continue;
      if (nameKey == key) return id;
      if (contains == null &&
          (nameKey.contains(key) || key.contains(nameKey))) {
        contains = id;
      }
    }
    return contains;
  }

  /// `city_state.id` for [city]. Matches "Ahmedabad", and also rows named
  /// "Gujarat — Ahmedabad" or "Ahmedabad, Gujarat". Null when none.
  static int? matchCity(String city, List<Map<String, dynamic>> cities) {
    final key = matchKey(city);
    if (key.isEmpty) return null;
    for (final row in cities) {
      final id = int.tryParse('${row[DatabaseSchema.cityStateId]}');
      if (id == null || id <= 0) continue;
      final name = '${row[DatabaseSchema.cityStateName] ?? ''}';
      if (matchKey(name) == key) return id;
      final parts = name.split(RegExp(r'[—–,|/-]'));
      if (parts.length > 1 && parts.any((part) => matchKey(part) == key)) {
        return id;
      }
    }
    return null;
  }

  /// `+919876543210` for "9876543210", "+91 98765 43210" or
  /// "919876543210". Null when it is not a valid Indian mobile number.
  static String? normalizeIndianMobile(String value) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 12 && digits.startsWith('91')) {
      digits = digits.substring(2);
    } else if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (digits.length != 10) return null;
    return '+91$digits';
  }

  /// Other users already using [mobile] (login is by mobile number, so it
  /// must belong to one user only). Both stored formats are checked.
  Future<List<UserModelSupabase>> usersWithMobile(
    String mobile, {
    required int exceptUserId,
  }) async {
    final tenDigits = mobile.replaceFirst('+91', '');
    final response = await _db
        .from(DatabaseSchema.usersTable)
        .select('*')
        .inFilter(DatabaseSchema.userMobileNumber, [mobile, tenDigits])
        .limit(5);
    final List<UserModelSupabase> users = [];
    for (final row in response) {
      try {
        final user = UserModelSupabase.fromJson(row);
        if (user.id != exceptUserId) users.add(user);
      } catch (_) {}
    }
    return users;
  }

  // ---------------------------------------------------------------------------
  // Photo
  // ---------------------------------------------------------------------------

  /// Direct download address for a Drive link, or [url] itself when it is
  /// not a Drive link.
  static String photoDownloadUrl(String url) {
    final id = driveFileId(url);
    if (id == null) return url.trim();
    return 'https://drive.google.com/uc?export=download&id=$id';
  }

  /// File extension and content type from the first bytes, or null when the
  /// bytes are not a JPEG, PNG or WebP picture (Drive returns an HTML
  /// sign-in page when the file is not shared).
  static (String, String)? imageTypeOf(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return ('jpg', 'image/jpeg');
    }
    if (bytes.length >= 8 &&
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
    return null;
  }

  Future<Uint8List> downloadPhoto(String url) async {
    final downloadUrl = photoDownloadUrl(url);
    final uri = Uri.tryParse(downloadUrl);
    if (uri == null || !uri.hasScheme || !uri.scheme.startsWith('http')) {
      throw const FormatException('The photo link is not a web address.');
    }
    final response = await _http.get(uri);
    if (response.statusCode != 200) {
      throw StateError(
        'Downloading the photo failed (HTTP ${response.statusCode}).',
      );
    }
    final bytes = response.bodyBytes;
    if (bytes.length > maxDoctorPhotoBytes) {
      throw StateError('The photo is larger than 10 MB.');
    }
    if (imageTypeOf(bytes) == null) {
      throw StateError(
        'The link did not return a picture. If it is a Google Drive file, '
        'share it as "Anyone with the link", or paste a direct image link.',
      );
    }
    return bytes;
  }

  /// Uploads [bytes] to `Doctor_Profile_Photos/` and returns its download
  /// URL.
  Future<String> uploadPhoto({
    required Uint8List bytes,
    required int userId,
  }) async {
    final type = imageTypeOf(bytes);
    if (type == null) throw StateError('Not a JPEG, PNG or WebP picture.');
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final ref = _storage.ref(
      '$doctorPhotoStorageFolder/doctor_${userId}_$stamp.${type.$1}',
    );
    await ref.putData(bytes, SettableMetadata(contentType: type.$2));
    return ref.getDownloadURL();
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Runs every step for [plan] in order and reports each one. Stops at the
  /// first step the later ones depend on (user, city, doctor row).
  Future<List<OnboardingStepResult>> run(
    OnboardingPlan plan, {
    void Function(OnboardingStepResult result)? onStep,
  }) async {
    final List<OnboardingStepResult> results = [];
    void add(OnboardingStepResult result) {
      results.add(result);
      onStep?.call(result);
    }

    final row = plan.row;

    // 1. Registered user (made now for an applicant who has none).
    if (plan.user == null && plan.newUser != null) {
      try {
        plan.user = await createApplicantUser(plan.newUser!);
        plan.newUser = null;
        add(
          OnboardingStepResult(
            'Create the user',
            true,
            '${plan.user!.name ?? ''} · ${plan.user!.mobileNumber ?? ''} · '
                'user #${plan.user!.id}',
          ),
        );
      } catch (e) {
        add(
          OnboardingStepResult(
            'Create the user',
            false,
            'Could not create the user: $e',
          ),
        );
        return results;
      }
    }
    final user = plan.user;
    if (user == null || user.id <= 0) {
      add(
        OnboardingStepResult(
          'Find the registered user',
          false,
          'No user is linked. The doctor has to sign up in the app first.',
        ),
      );
      return results;
    }
    add(
      OnboardingStepResult(
        'Find the registered user',
        true,
        '${user.name ?? ''} · ${user.mobileNumber ?? ''} · user #${user.id}',
      ),
    );

    // 2. City.
    int cityId;
    try {
      if (plan.existingCityId != null) {
        cityId = plan.existingCityId!;
        add(
          OnboardingStepResult(
            'City',
            true,
            '${plan.cityName} already exists (#$cityId)',
          ),
        );
      } else {
        final inserted = await _db
            .from(DatabaseSchema.cityStateTable)
            .insert({
              DatabaseSchema.cityStateName: plan.cityName,
              DatabaseSchema.cityStateDescription: '',
              DatabaseSchema.cityStateIsActive: true,
            })
            .select(DatabaseSchema.cityStateId)
            .single();
        cityId = int.parse('${inserted[DatabaseSchema.cityStateId]}');
        plan.existingCityId = cityId;
        add(
          OnboardingStepResult(
            'City',
            true,
            'Created ${plan.cityName} (#$cityId)',
          ),
        );
      }
    } catch (e) {
      add(OnboardingStepResult('City', false, 'Could not save the city: $e'));
      return results;
    }

    // 3. Doctor row + session types.
    int doctorTableId;
    try {
      final values = <String, dynamic>{
        DatabaseSchema.doctorName: row.name,
        DatabaseSchema.doctorDegree: row.qualification,
        DatabaseSchema.doctorExperience: row.experience,
        DatabaseSchema.doctorDrRegNumber: row.hasRegistrationNumber
            ? row.registrationNumber
            : '',
        DatabaseSchema.doctorBiodata: row.about,
        DatabaseSchema.doctorPercentageSplit: plan.percentageSplit,
        DatabaseSchema.doctorIsActive: plan.doctorIsActive,
        DatabaseSchema.doctorUserId: user.id,
        DatabaseSchema.doctorSessionTypeId: _idCsv(plan.sessionTypeIds),
      };
      final existing = plan.existingDoctor ?? await findDoctorByUserId(user.id);
      if (existing?.id != null && existing!.id! > 0) {
        // "Not got yet" in the form must not wipe a number saved earlier.
        if (!row.hasRegistrationNumber) {
          values.remove(DatabaseSchema.doctorDrRegNumber);
        }
        await _db
            .from(DatabaseSchema.doctorTable)
            .update(values)
            .eq(DatabaseSchema.doctorId, existing.id!);
        doctorTableId = existing.id!;
        add(
          OnboardingStepResult(
            'Doctor profile',
            true,
            'Updated doctor #$doctorTableId, ${plan.sessionTypeIds.length} '
                'session types',
          ),
        );
      } else {
        // Same defaults the Add Doctor screen saves for a new doctor.
        values[DatabaseSchema.doctorTimeSlotId] = '0';
        values[DatabaseSchema.doctorRazorpayAccountId] = '';
        values[DatabaseSchema.doctorRazorpayAccountStatus] = '';
        final inserted = await _db
            .from(DatabaseSchema.doctorTable)
            .insert(values)
            .select(DatabaseSchema.doctorId)
            .single();
        doctorTableId = int.parse('${inserted[DatabaseSchema.doctorId]}');
        add(
          OnboardingStepResult(
            'Doctor profile',
            true,
            'Created doctor #$doctorTableId, ${plan.sessionTypeIds.length} '
                'session types',
          ),
        );
      }
      plan.existingDoctor = await findDoctorByUserId(user.id);
    } catch (e) {
      add(
        OnboardingStepResult(
          'Doctor profile',
          false,
          'Could not save the doctor: $e',
        ),
      );
      return results;
    }

    // 4. Areas.
    final List<String> created = [];
    final List<String> linked = [];
    final List<String> taken = [];
    final List<String> failed = [];
    for (final area in plan.areas.where((a) => a.include)) {
      try {
        if (area.exists) {
          final otherDoctor =
              area.existingDoctorId != null &&
              area.existingDoctorId != doctorTableId;
          if (otherDoctor) {
            taken.add('${area.name} (doctor #${area.existingDoctorId})');
          } else if (plan.assignAreasToDoctor &&
              area.existingDoctorId == null) {
            await _db
                .from(DatabaseSchema.areaTable)
                .update({DatabaseSchema.areaDoctorId: doctorTableId})
                .eq(DatabaseSchema.areaId, area.existingAreaId!);
            area.existingDoctorId = doctorTableId;
            linked.add(area.name);
          } else {
            linked.add(area.name);
          }
        } else {
          final inserted = await _db
              .from(DatabaseSchema.areaTable)
              .insert({
                DatabaseSchema.areaName: area.name,
                DatabaseSchema.areaDescription: '',
                DatabaseSchema.areaCityStateId: cityId,
                DatabaseSchema.areaIsActive: true,
                if (plan.assignAreasToDoctor)
                  DatabaseSchema.areaDoctorId: doctorTableId,
              })
              .select(DatabaseSchema.areaId)
              .single();
          area.existingAreaId = int.tryParse(
            '${inserted[DatabaseSchema.areaId]}',
          );
          if (plan.assignAreasToDoctor) area.existingDoctorId = doctorTableId;
          created.add(area.name);
        }
      } catch (e) {
        failed.add('${area.name}: $e');
      }
    }
    final areaParts = <String>[
      if (created.isNotEmpty) 'created ${created.join(', ')}',
      if (linked.isNotEmpty) 'found ${linked.join(', ')}',
      if (taken.isNotEmpty) 'left with their doctor: ${taken.join(', ')}',
      if (failed.isNotEmpty) 'failed: ${failed.join('; ')}',
    ];
    add(
      OnboardingStepResult(
        'Areas',
        failed.isEmpty,
        areaParts.isEmpty ? 'No areas selected' : areaParts.join(' · '),
        skipped: areaParts.isEmpty,
      ),
    );

    // 5. Profile picture.
    if (plan.photoLoader == null && plan.photoUrl.trim().isEmpty) {
      add(
        OnboardingStepResult(
          'Profile picture',
          true,
          'No photo link',
          skipped: true,
        ),
      );
    } else {
      try {
        final bytes = plan.photoLoader != null
            ? await plan.photoLoader!()
            : await downloadPhoto(plan.photoUrl);
        if (imageTypeOf(bytes) == null) {
          throw StateError('The uploaded photo is not a JPEG, PNG or WebP.');
        }
        final url = await uploadPhoto(bytes: bytes, userId: user.id);
        await _db
            .from(DatabaseSchema.doctorTable)
            .update({DatabaseSchema.doctorProfilePhotoUrl: url})
            .eq(DatabaseSchema.doctorId, doctorTableId);
        add(
          OnboardingStepResult(
            'Profile picture',
            true,
            'Uploaded to Firebase Storage and set on the doctor profile',
          ),
        );
      } catch (e) {
        add(OnboardingStepResult('Profile picture', false, '$e'));
      }
    }

    // 6. User role + link to the doctor row.
    try {
      await _db
          .from(DatabaseSchema.usersTable)
          .update({
            DatabaseSchema.usersUserType: 'Doctor',
            DatabaseSchema.usersDoctorId: doctorTableId,
          })
          .eq(DatabaseSchema.usersId, user.id);
      add(
        OnboardingStepResult(
          'Doctor role',
          true,
          'User #${user.id} is now a Doctor linked to doctor #$doctorTableId',
        ),
      );
    } catch (e) {
      add(OnboardingStepResult('Doctor role', false, 'Could not update: $e'));
      return results;
    }

    // 7. Mobile number (login).
    final newMobile = plan.newMobileNumber.trim();
    if (newMobile.isEmpty) {
      add(
        OnboardingStepResult(
          'Login mobile number',
          true,
          'Kept ${user.mobileNumber ?? ''}',
          skipped: true,
        ),
      );
    } else {
      try {
        final clash = await usersWithMobile(newMobile, exceptUserId: user.id);
        if (clash.isNotEmpty) {
          throw StateError(
            '$newMobile already belongs to user #${clash.first.id}',
          );
        }
        final oldMobile = user.mobileNumber ?? '';
        await _db
            .from(DatabaseSchema.usersTable)
            .update({DatabaseSchema.userMobileNumber: newMobile})
            .eq(DatabaseSchema.usersId, user.id);
        user.mobileNumber = newMobile;
        add(
          OnboardingStepResult(
            'Login mobile number',
            true,
            'Changed from $oldMobile to $newMobile',
          ),
        );
      } catch (e) {
        add(OnboardingStepResult('Login mobile number', false, '$e'));
      }
    }
    return results;
  }

  static String _idCsv(Set<int> ids) {
    if (ids.isEmpty) return '0';
    final list = ids.toList()..sort();
    return list.join(',');
  }
}
