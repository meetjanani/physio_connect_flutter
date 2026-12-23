import 'dart:async';
import 'dart:ui' show Color;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';

import '../../firebase_web_options.dart';
import '../../model/user_model_supabase.dart';
import '../../route/route_module.dart';
import '../../supabase/supabase_controller.dart';
import '../../utils/app_shared_preference.dart' as prefs;
import 'web_push_bridge.dart';

/// Where the website stands with push on this browser.
enum WebPushState {
  /// Not the website, or a browser with no Web Push (some in-app browsers).
  unsupported,

  /// iPhone/iPad in a normal Safari/Chrome/Edge tab. iOS only allows web push
  /// for sites added to the Home Screen (iOS 16.4+).
  needsInstall,

  /// Push works here; the user has not answered the permission prompt yet.
  needsPermission,

  /// The user blocked notifications for this site.
  denied,

  /// Permission granted.
  enabled,
}

/// Push notifications for every client:
///  * Android app — FCM, heads-up channel, foreground alerts via local
///    notifications.
///  * Website on Android browsers and on iPhone Home Screen web apps — FCM
///    web push through web/firebase-messaging-sw.js.
///
/// Call [init] once at startup, [registerForUser] once a user is signed in,
/// and [unregister] on logout.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  /// Android channel for push alerts. The `send-booking-push` edge function
  /// names the same channel.
  static const String androidChannelId = 'physio_connect_alerts';

  static const String _tapPayload = 'push';

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final Rx<WebPushState> webState = WebPushState.unsupported.obs;

  bool _initialized = false;
  bool _openBookingsWhenReady = false;
  int _userId = 0;
  String? _token;
  StreamSubscription<String>? _tokenRefreshSub;

  // ---------------------------------------------------------------------------
  // Startup
  // ---------------------------------------------------------------------------

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb) {
      refreshWebState();
    } else {
      await _initLocalNotifications();
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await FirebaseMessaging.instance
            .setForegroundNotificationPresentationOptions(
              alert: true,
              badge: true,
              sound: true,
            );
      }
    }

    FirebaseMessaging.onMessage.listen(_onForegroundMessage);
    FirebaseMessaging.onMessageOpenedApp.listen((_) => _openBookings());

    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _openBookingsWhenReady = true;
    } catch (_) {}
    if (!kIsWeb) {
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true &&
          launch?.notificationResponse?.payload == _tapPayload) {
        _openBookingsWhenReady = true;
      }
    }
  }

  /// Android/iOS app: ask for notification permission (Android 13+ shows the
  /// system prompt) and subscribe to the marketing topic.
  Future<void> requestMobilePermission() async {
    if (kIsWeb) return;
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    if (kDebugMode) {
      print('Push permission: ${settings.authorizationStatus}');
    }
    // Not awaited: this runs before runApp(), and when FCM registration fails
    // (e.g. Google Play services out of date) the future never completes,
    // which left the app stuck on the native splash (ANR).
    unawaited(
      messaging
          .subscribeToTopic('recommendation')
          .timeout(_fcmTimeout)
          .catchError((Object e) {
        debugPrint('Push: topic subscription failed: $e');
      }),
    );
  }

  /// Upper bound for FCM calls that can hang forever when registration fails.
  static const _fcmTimeout = Duration(seconds: 15);

  Future<void> _initLocalNotifications() async {
    const android = AndroidInitializationSettings('@drawable/ic_stat_notification');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _local.initialize(
      const InitializationSettings(android: android, iOS: ios),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload == _tapPayload) _openBookings();
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            androidChannelId,
            'Booking updates',
            description: 'Bookings, reminders and messages from your physio',
            importance: Importance.max,
          ),
        );
  }

  // ---------------------------------------------------------------------------
  // Incoming messages
  // ---------------------------------------------------------------------------

  Future<void> _onForegroundMessage(RemoteMessage message) async {
    final title =
        message.notification?.title ?? message.data['title'] ?? 'PhysioConnect';
    final body = message.notification?.body ?? message.data['body'] ?? '';
    final link = message.data['link']?.toString() ?? AppPage.bookingHistory;

    if (kIsWeb) {
      // Browsers don't show pushes while the site is in front; show it.
      final shown = await WebPushBridge.showNotification(title, body, link);
      if (!shown) {
        Get.snackbar(title, body, duration: const Duration(seconds: 5));
      }
      return;
    }
    if (defaultTargetPlatform == TargetPlatform.iOS) return; // shown by iOS
    await _local.show(
      DateTime.now().millisecondsSinceEpoch.remainder(1 << 31),
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannelId,
          'Booking updates',
          channelDescription:
              'Bookings, reminders and messages from your physio',
          importance: Importance.max,
          priority: Priority.high,
          icon: '@drawable/ic_stat_notification',
          color: Color(0xFF0EA5E9),
        ),
      ),
      payload: _tapPayload,
    );
  }

  void _openBookings() {
    if (_userId <= 0) {
      _openBookingsWhenReady = true;
      return;
    }
    _openBookingsWhenReady = false;
    if (Get.currentRoute != AppPage.bookingHistory) {
      Get.toNamed(AppPage.bookingHistory);
    }
  }

  // ---------------------------------------------------------------------------
  // Website permission
  // ---------------------------------------------------------------------------

  void refreshWebState() {
    if (!kIsWeb) return;
    final support = WebPushBridge.support();
    if (support == 'ios-needs-install') {
      webState.value = WebPushState.needsInstall;
      return;
    }
    if (support != 'supported') {
      webState.value = WebPushState.unsupported;
      return;
    }
    webState.value = switch (WebPushBridge.permission()) {
      'granted' => WebPushState.enabled,
      'denied' => WebPushState.denied,
      'default' => WebPushState.needsPermission,
      _ => WebPushState.unsupported,
    };
  }

  /// Website: call straight from a button's onPressed (no `await` before it).
  Future<void> enableWebPush() async {
    final result = await WebPushBridge.requestPermission();
    refreshWebState();
    if (result == 'granted' && _userId > 0) {
      await registerForUser(_userId);
    }
  }

  // ---------------------------------------------------------------------------
  // Token registration
  // ---------------------------------------------------------------------------

  String get _platform {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
  }

  Future<String?> _fetchToken() async {
    final messaging = FirebaseMessaging.instance;
    // getToken() can hang forever when FCM registration fails; callers (e.g.
    // DashboardController.onInit) await this before loading other data.
    if (!kIsWeb) return messaging.getToken().timeout(_fcmTimeout);

    if (!await messaging.isSupported()) return null;
    final vapidKey = firebaseWebVapidKey.isEmpty ? null : firebaseWebVapidKey;
    try {
      return await messaging.getToken(vapidKey: vapidKey).timeout(_fcmTimeout);
    } catch (e) {
      // First call can race the service worker activating (often on iOS).
      debugPrint('Push: web getToken failed, retrying: $e');
      await Future<void>.delayed(const Duration(seconds: 2));
      return messaging.getToken(vapidKey: vapidKey).timeout(_fcmTimeout);
    }
  }

  /// Registers this device for [userId]. Safe to call often: it only writes
  /// when there is a token. On the website it does nothing until the user has
  /// allowed notifications.
  Future<void> registerForUser(int userId) async {
    if (userId <= 0) return;
    _userId = userId;
    if (_openBookingsWhenReady) _openBookings();

    if (kIsWeb) {
      refreshWebState();
      if (webState.value != WebPushState.enabled) return;
    }

    try {
      final token = await _fetchToken();
      if (token == null || token.isEmpty) return;
      await _saveToken(token);
      _tokenRefreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen(
        _saveToken,
      );
    } catch (e) {
      debugPrint('Push: could not register device: $e');
    }
  }

  Future<void> _saveToken(String token) async {
    if (_userId <= 0) return;
    final previous = _token;
    _token = token;
    if (kDebugMode) print('Firebase Token=$token');
    await prefs.updateFirebaseToken(token);
    if (!Get.isRegistered<SupabaseController>()) return;
    final supabase = SupabaseController.to;
    await supabase.savePushToken(_userId, token, _platform);
    if (previous != null && previous != token) {
      await supabase.removePushToken(0, previous);
    }
  }

  /// Logout: stop this device receiving the signed-out user's notifications.
  Future<void> unregister() async {
    var userId = _userId;
    var token = _token;
    _userId = 0;
    _token = null;
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    try {
      if (userId <= 0 || token == null) {
        final stored = await UserModelSupabase.getFromSecureStorage();
        userId = userId > 0 ? userId : (stored?.id ?? 0);
        token ??= stored?.firebaseToken;
      }
      if (token != null &&
          token.isNotEmpty &&
          Get.isRegistered<SupabaseController>()) {
        await SupabaseController.to.removePushToken(userId, token);
      }
      await prefs.updateFirebaseToken('');
      // A fresh token is issued at the next sign-in.
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push: unregister failed: $e');
    }
  }
}
