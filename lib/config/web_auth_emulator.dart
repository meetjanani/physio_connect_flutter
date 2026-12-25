/// Website, local runs only. Real implementation on web, no-op elsewhere.
export 'web_auth_emulator_stub.dart'
    if (dart.library.js_interop) 'web_auth_emulator_web.dart';
