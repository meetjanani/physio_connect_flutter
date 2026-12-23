/// Which backend the app talks to.
///
/// Without any `--dart-define` this is Production, so release builds and
/// `scripts/deploy_all.sh` need no extra flags. `scripts/local_dev.sh run`
/// passes `secrets.local.json`, which points everything at this machine.
class AppEnv {
  AppEnv._();

  static const String name = String.fromEnvironment(
    'ENVIRONMENT',
    defaultValue: 'production',
  );

  /// True when running against the local Supabase and Firebase emulators.
  static const bool isLocal = name == 'local';

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://cjnxrkzrmeetzragwrlm.supabase.co',
  );

  /// Public client key (not a secret).
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNqbnhya3pybWVldHpyYWd3cmxtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NTUyNTc3NjAsImV4cCI6MjA3MDgzMzc2MH0.5lPvv9Hj60NMvPE6IrI6hw6ZhrzqjeV6KUp65tHDJmo',
  );

  /// Firebase emulators, used only when [isLocal].
  static const String firebaseEmulatorHost = String.fromEnvironment(
    'FIREBASE_EMULATOR_HOST',
    defaultValue: '127.0.0.1',
  );
  static const int firebaseAuthEmulatorPort = int.fromEnvironment(
    'FIREBASE_AUTH_EMULATOR_PORT',
    defaultValue: 9199,
  );
  static const int firebaseStorageEmulatorPort = int.fromEnvironment(
    'FIREBASE_STORAGE_EMULATOR_PORT',
    defaultValue: 9198,
  );
}
