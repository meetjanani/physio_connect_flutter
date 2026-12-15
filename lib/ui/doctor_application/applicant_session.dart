import 'package:firebase_auth/firebase_auth.dart';
import 'package:get/get.dart';

import '../../route/route_module.dart';
import '../../utils/secure_storage/secure_storage_repository.dart';

/// A doctor who verified their number only to apply has a Firebase session
/// but no `users` row. This flag keeps them on the application screens
/// instead of the dashboard (splash and [AuthGuard] check it).
class ApplicantSession {
  ApplicantSession._();

  static const String _key = 'doctor_applicant_session';

  /// In-memory copy, so route guards can read it without waiting.
  static bool active = false;

  static SecureStorageRepository? get _storage =>
      Get.isRegistered<SecureStorageRepository>()
      ? SecureStorageRepository.to
      : null;

  static Future<void> start() async {
    active = true;
    await _storage?.write(_key, 'true');
  }

  /// Reads the saved flag (call once on app start).
  static Future<bool> load() async {
    active = (await _storage?.read(_key)) == 'true';
    return active;
  }

  /// Signs the applicant out of Firebase and forgets the flag.
  static Future<void> end({bool goToLogin = true}) async {
    active = false;
    await _storage?.delete(_key);
    await FirebaseAuth.instance.signOut();
    if (goToLogin) Get.offAllNamed(AppPage.loginScreen);
  }
}
