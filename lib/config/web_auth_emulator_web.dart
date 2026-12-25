import 'dart:js_interop';

import 'package:flutter/foundation.dart';

@JS('sessionStorage.setItem')
external void _setItem(String key, String value);

/// Makes Firebase Auth use the emulator from its very first request. Call it
/// before `Firebase.initializeApp`.
///
/// `useAuthEmulator` alone is too late on web: when the browser still has a
/// login from an earlier run, the plugin refreshes it while initializing, and
/// then ignores the failed switch and stays on the real Firebase project.
/// firebase_auth_web reads this key first, but only in debug on localhost, so
/// any other local run is refused.
void presetWebAuthEmulator(String host, int port) {
  if (!kDebugMode || Uri.base.host != 'localhost') {
    throw StateError(
      'Run the local website in debug mode on http://localhost '
      '(scripts/local_dev.sh run -d chrome).',
    );
  }
  _setItem('[DEFAULT]-firebaseEmulatorOrigin', 'http://$host:$port');
}
