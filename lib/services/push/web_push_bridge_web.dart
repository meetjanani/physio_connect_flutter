import 'dart:js_interop';

/// Calls the helpers in web/push_bridge.js.
class WebPushBridge {
  WebPushBridge._();

  /// 'supported' | 'ios-needs-install' | 'unsupported'
  static String support() {
    try {
      return _pcPushSupport().toDart;
    } catch (_) {
      return 'unsupported';
    }
  }

  /// 'granted' | 'denied' | 'default' | 'unsupported'
  static String permission() {
    try {
      return _pcPushPermission().toDart;
    } catch (_) {
      return 'unsupported';
    }
  }

  /// Call directly from a tap handler, before any `await`: iOS Safari only
  /// shows the prompt while the tap is still being handled.
  static Future<String> requestPermission() async {
    try {
      final promise = _pcRequestPushPermission();
      return (await promise.toDart).toDart;
    } catch (_) {
      return permission();
    }
  }

  static Future<bool> showNotification(
    String title,
    String body,
    String link,
  ) async {
    try {
      final shown =
          await _pcShowNotification(title.toJS, body.toJS, link.toJS).toDart;
      return shown.toDart;
    } catch (_) {
      return false;
    }
  }
}

@JS('pcPushSupport')
external JSString _pcPushSupport();

@JS('pcPushPermission')
external JSString _pcPushPermission();

@JS('pcRequestPushPermission')
external JSPromise<JSString> _pcRequestPushPermission();

@JS('pcShowNotification')
external JSPromise<JSBoolean> _pcShowNotification(
  JSString title,
  JSString body,
  JSString link,
);
