/// Non-web stand-in for [web_push_bridge_web.dart].
class WebPushBridge {
  WebPushBridge._();

  /// 'supported' | 'ios-needs-install' | 'unsupported'
  static String support() => 'unsupported';

  /// 'granted' | 'denied' | 'default' | 'unsupported'
  static String permission() => 'unsupported';

  static Future<String> requestPermission() async => 'unsupported';

  static Future<bool> showNotification(
    String title,
    String body,
    String link,
  ) async => false;
}
