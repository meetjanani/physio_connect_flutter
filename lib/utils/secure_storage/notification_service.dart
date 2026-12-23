import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../config/app_env.dart';

/// Outcome of one FCM send.
enum PushSendResult {
  sent,

  /// The device token is no longer valid (app uninstalled, site data cleared,
  /// permission revoked). The caller should forget it.
  invalidToken,
  failed,
}

/// Sends push notifications through the FCM HTTP v1 API.
///
/// One message reaches every kind of device a user may have: the Android
/// app, Android browsers (Chrome / Edge / Samsung Internet / Firefox) and
/// iPhone Home Screen web apps (Safari / Chrome / Edge, iOS 16.4+).
class NotificationService {
  static const String _projectId = 'physio-connect-app';
  static const String _siteOrigin = 'https://physio-connect-app.web.app';

  /// Android channel for push alerts. Created by PushNotificationService.
  static const String androidChannelId = 'physio_connect_alerts';

  static String? notificationAccessToken;
  static DateTime? _tokenExpiry;

  Future<String> getAccessToken({bool forceRefresh = false}) async {
    // Reuse the OAuth token until 5 minutes before it expires (~1 hour).
    if (!forceRefresh &&
        notificationAccessToken != null &&
        _tokenExpiry != null &&
        _tokenExpiry!.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      return notificationAccessToken!;
    }

    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('getFcmToken')
          .call();
      final data = result.data;
      notificationAccessToken = data['token'];
      final expiresIn = (data['expiryTime'] as num?)?.toInt() ?? 3000;
      _tokenExpiry = DateTime.now().add(Duration(seconds: expiresIn));
      return notificationAccessToken!;
    } catch (e) {
      debugPrint('Error getting access token: $e');
      throw Exception('Failed to get FCM token: $e');
    }
  }

  Map<String, dynamic> _message(
    String deviceToken,
    String title,
    String body,
    String link,
  ) {
    final absoluteLink = link.startsWith('http') ? link : '$_siteOrigin$link';
    return {
      "message": {
        "token": deviceToken,
        "notification": {"title": title, "body": body},
        "data": {
          "screen": "booking",
          "title": title,
          "body": body,
          "link": link,
        },
        // Android app: deliver immediately, even in Doze, on a high-importance
        // channel so it shows as a heads-up alert.
        "android": {
          "priority": "HIGH",
          "ttl": "86400s",
          "notification": {
            "channel_id": androidChannelId,
            "icon": "ic_stat_notification",
            "color": "#0EA5E9",
            "sound": "default",
            "default_vibrate_timings": true,
            "notification_priority": "PRIORITY_HIGH",
          },
        },
        // iOS native (if ever shipped).
        "apns": {
          "headers": {"apns-priority": "10", "apns-push-type": "alert"},
          "payload": {
            "aps": {"sound": "default"},
          },
        },
        // Browsers (Android Chrome/Edge/Samsung, iPhone Home Screen app).
        "webpush": {
          "headers": {"Urgency": "high", "TTL": "86400"},
          "notification": {
            "icon": "$_siteOrigin/icons/Icon-192.png",
            "badge": "$_siteOrigin/icons/Icon-192.png",
          },
          "fcm_options": {"link": absoluteLink},
        },
      },
    };
  }

  Future<PushSendResult> sendPushNotification(
    String deviceToken,
    String title,
    String messageBody, {
    String link = '/booking-history',
  }) async {
    if (deviceToken.trim().isEmpty || deviceToken == 'null') {
      return PushSendResult.invalidToken;
    }
    if (AppEnv.isLocal) {
      // Sending goes through the real Firebase project; local runs only log.
      debugPrint('Local run, push not sent: $title / $messageBody ($link)');
      return PushSendResult.sent;
    }
    try {
      final url = Uri.parse(
        'https://fcm.googleapis.com/v1/projects/$_projectId/messages:send',
      );
      final payload = jsonEncode(
        _message(deviceToken, title, messageBody, link),
      );

      Future<http.Response> post(String accessToken) => http.post(
        url,
        headers: {
          "Content-Type": "application/json",
          "Authorization": "Bearer $accessToken",
        },
        body: payload,
      );

      var response = await post(await getAccessToken());
      if (response.statusCode == 401) {
        // Token revoked or clock skew: fetch a fresh one and retry once.
        response = await post(await getAccessToken(forceRefresh: true));
      }

      if (response.statusCode == 200) return PushSendResult.sent;

      debugPrint('FCM send failed: ${response.statusCode} ${response.body}');
      final body = response.body;
      if (response.statusCode == 404 ||
          body.contains('UNREGISTERED') ||
          (response.statusCode == 400 &&
              body.contains('registration token'))) {
        return PushSendResult.invalidToken;
      }
      return PushSendResult.failed;
    } catch (e) {
      debugPrint('Error sending push notification: $e');
      return PushSendResult.failed;
    }
  }
}
