import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../model/user_model_supabase.dart';

import 'doctor_application_model.dart';

/// Firebase Storage folder for application files. Private: the storage
/// rules in firebase/storage.rules.snippet let only the applicant (by
/// Firebase uid) and admins read it.
const String doctorApplicationStorageFolder = 'Doctor_Applications';

/// Largest file a doctor can upload (bytes).
const int maxApplicationFileBytes = 10 * 1024 * 1024;

/// An error the edge function sent back, ready to show.
class DoctorApplicationException implements Exception {
  DoctorApplicationException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Everything the admin review screen needs for one application.
class ApplicationDetail {
  ApplicationDetail({
    required this.application,
    required this.reviews,
    required this.users,
  });

  final DoctorApplication application;
  final List<Map<String, dynamic>> reviews;

  /// `users` rows already on the applicant's number (a patient account, for
  /// example). Approval reuses one instead of making a new user.
  final List<Map<String, dynamic>> users;
}

/// Calls the `doctor-application` edge function and uploads files.
///
/// The new tables have no row-level policies, so the app never reads them
/// directly: every call goes through the function, which checks the
/// caller's Firebase ID token (sent as `x-firebase-token`).
class DoctorApplicationApi {
  DoctorApplicationApi({
    SupabaseClient? client,
    FirebaseAuth? auth,
    FirebaseStorage? storage,
  }) : _clientOverride = client,
       _authOverride = auth,
       _storageOverride = storage;

  final SupabaseClient? _clientOverride;
  final FirebaseAuth? _authOverride;
  final FirebaseStorage? _storageOverride;

  SupabaseClient get _db => _clientOverride ?? Supabase.instance.client;
  FirebaseAuth get _auth => _authOverride ?? FirebaseAuth.instance;
  FirebaseStorage get _storage => _storageOverride ?? FirebaseStorage.instance;

  static const String _function = 'doctor-application';

  Future<Map<String, dynamic>> _call(
    String action, [
    Map<String, dynamic> body = const {},
  ]) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw DoctorApplicationException(
        'Please verify your mobile number first.',
        status: 401,
      );
    }
    final token = await user.getIdToken();
    try {
      final response = await _db.functions.invoke(
        _function,
        body: {...body, 'action': action},
        headers: {'x-firebase-token': token ?? ''},
      );
      final data = response.data;
      if (data is Map) return Map<String, dynamic>.from(data);
      throw DoctorApplicationException('Unexpected reply from the server.');
    } on FunctionException catch (e) {
      final details = e.details;
      final message = details is Map && details['error'] != null
          ? '${details['error']}'
          : 'The server could not do this (${e.status}). Please try again.';
      throw DoctorApplicationException(message, status: e.status);
    }
  }

  static DoctorApplication? _application(Object? raw) => raw is Map
      ? DoctorApplication.fromJson(Map<String, dynamic>.from(raw))
      : null;

  // ---------------------------------------------------------------------------
  // Doctor
  // ---------------------------------------------------------------------------

  /// The caller's open application, else their latest one, else null.
  Future<DoctorApplication?> mine() async =>
      _application((await _call('mine'))['application']);

  /// Saves the given fields (keys are column names, e.g. `name`,
  /// `photoPath`). Starts a draft when there is none yet.
  Future<DoctorApplication> save(Map<String, dynamic> fields) async {
    final app = _application(
      (await _call('save', {'fields': fields}))['application'],
    );
    if (app == null) throw DoctorApplicationException('Nothing was saved.');
    return app;
  }

  Future<DoctorApplication> submit() async {
    final app = _application((await _call('submit'))['application']);
    if (app == null) throw DoctorApplicationException('Nothing was sent.');
    return app;
  }

  /// Uploads one file for [field] (`photo`, `bankDoc`, `aadhaarFront`,
  /// `aadhaarBack`) and returns its storage path. The path is saved on the
  /// application with [save].
  Future<String> uploadFile({
    required String field,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw DoctorApplicationException('Please verify your number first.');
    }
    if (bytes.length > maxApplicationFileBytes) {
      throw DoctorApplicationException('Files must be 10 MB or smaller.');
    }
    final type = fileTypeOf(bytes);
    if (type == null) {
      throw DoctorApplicationException(
        'Please pick a JPG, PNG or PDF file ($fileName is not one).',
      );
    }
    if (field == 'photo' && type.$1 == 'pdf') {
      throw DoctorApplicationException('The profile photo must be a picture.');
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path =
        '$doctorApplicationStorageFolder/${user.uid}/${field}_$stamp.${type.$1}';
    await _storage
        .ref(path)
        .putData(bytes, SettableMetadata(contentType: type.$2));
    return path;
  }

  /// A short-lived way to open a private file (works for the owner and for
  /// admins under the storage rules).
  Future<String> fileUrl(String path) => _storage.ref(path).getDownloadURL();

  Future<Uint8List> fileBytes(String path) async {
    final data = await _storage.ref(path).getData(maxApplicationFileBytes);
    if (data == null) throw DoctorApplicationException('The file is empty.');
    return data;
  }

  // ---------------------------------------------------------------------------
  // Admin
  // ---------------------------------------------------------------------------

  Future<List<DoctorApplication>> adminList(
    List<ApplicationStatus> statuses,
  ) async {
    final data = await _call('admin_list', {
      'statuses': statuses.map((s) => s.dbValue).toList(),
    });
    final list = data['applications'];
    if (list is! List) return [];
    return list
        .whereType<Map>()
        .map(
          (row) => DoctorApplication.fromJson(Map<String, dynamic>.from(row)),
        )
        .toList();
  }

  Future<ApplicationDetail> adminGet(int id) async {
    final data = await _call('admin_get', {'id': id});
    final app = _application(data['application']);
    if (app == null) throw DoctorApplicationException('Application not found.');
    List<Map<String, dynamic>> rows(Object? raw) => raw is List
        ? raw.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : [];
    return ApplicationDetail(
      application: app,
      reviews: rows(data['reviews']),
      users: rows(data['users']),
    );
  }

  /// Sends the application back (some fields marked Needs change) or
  /// rejects it. [adminEdits] are text fields the admin corrected.
  Future<DoctorApplication> adminReview({
    required int id,
    required bool reject,
    required Map<String, FieldReview> fieldReview,
    String overallNote = '',
    String rejectReason = '',
    Map<String, String> adminEdits = const {},
  }) async {
    final data = await _call('admin_review', {
      'id': id,
      'decision': reject ? 'rejected' : 'sent_back',
      'fieldReview': fieldReview.map((k, v) => MapEntry(k, v.toJson())),
      'overallNote': overallNote,
      'rejectReason': rejectReason,
      'adminEdits': adminEdits,
    });
    return _application(data['application'])!;
  }

  /// Marks the application approved once the doctor profile exists.
  Future<DoctorApplication> adminMarkApproved({
    required int id,
    required int doctorId,
    required int userId,
    Map<String, FieldReview> fieldReview = const {},
    Map<String, String> adminEdits = const {},
    String overallNote = '',
  }) async {
    final data = await _call('admin_mark_approved', {
      'id': id,
      'doctorId': doctorId,
      'userId': userId,
      'fieldReview': fieldReview.map((k, v) => MapEntry(k, v.toJson())),
      'adminEdits': adminEdits,
      'overallNote': overallNote,
    });
    return _application(data['application'])!;
  }
}

/// What the review screen hands to the onboarding screen to approve an
/// application: the onboarding run makes the profile, then the application
/// is marked approved with the same review.
class ApplicationApproval {
  ApplicationApproval({
    required this.application,
    required this.existingUsers,
    this.fieldReview = const {},
    this.adminEdits = const {},
    this.overallNote = '',
  });

  final DoctorApplication application;

  /// `users` rows already on the applicant's number.
  final List<UserModelSupabase> existingUsers;
  final Map<String, FieldReview> fieldReview;
  final Map<String, String> adminEdits;
  final String overallNote;
}
