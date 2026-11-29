import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../utils/theme/app_colors.dart';
import 'push_notification_service.dart';

/// Website only: asks the user to turn on notifications, or explains how on
/// iPhone (Add to Home Screen first). Hidden in the Android app, once
/// notifications are on, and on browsers without Web Push.
class WebPushBanner extends StatefulWidget {
  const WebPushBanner({super.key});

  @override
  State<WebPushBanner> createState() => _WebPushBannerState();
}

class _WebPushBannerState extends State<WebPushBanner>
    with WidgetsBindingObserver {
  static bool _dismissed = false; // for this visit
  bool _busy = false;

  PushNotificationService get _push => PushNotificationService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _push.refreshWebState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The user may change the permission in browser settings and come back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _push.refreshWebState();
  }

  void _enable() {
    // Must reach the browser prompt synchronously from the tap (iOS Safari).
    final request = _push.enableWebPush();
    setState(() => _busy = true);
    request.whenComplete(() {
      if (mounted) setState(() => _busy = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || _dismissed) return const SizedBox.shrink();
    return Obx(() {
      final state = _push.webState.value;
      final (IconData icon, String title, String body, bool canEnable) =
          switch (state) {
            WebPushState.needsPermission => (
              Icons.notifications_active_outlined,
              'Get booking updates',
              'Turn on notifications to hear when a booking is confirmed, '
                  'rescheduled or about to start.',
              true,
            ),
            WebPushState.needsInstall => (
              Icons.ios_share,
              'Notifications on iPhone',
              'Tap the Share button, choose "Add to Home Screen", then open '
                  'PhysioConnect from your Home Screen and turn on '
                  'notifications. (Needs iOS 16.4 or later.)',
              false,
            ),
            WebPushState.denied => (
              Icons.notifications_off_outlined,
              'Notifications are blocked',
              'Allow notifications for this site in your browser\'s site '
                  'settings to get booking updates.',
              false,
            ),
            _ => (Icons.check, '', '', false),
          };
      if (title.isEmpty) return const SizedBox.shrink();

      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        decoration: BoxDecoration(
          color: AppColors.medicalBlueLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.medicalBlue.withValues(alpha: .3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, color: AppColors.medicalBlueDark),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      height: 1.35,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (canEnable) ...[
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _busy ? null : _enable,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.medicalBlue,
                        foregroundColor: AppColors.textOnDark,
                      ),
                      child: Text(_busy ? 'Waiting…' : 'Turn on notifications'),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              icon: const Icon(Icons.close, size: 18),
              color: AppColors.textSecondary,
              onPressed: () => setState(() => _dismissed = true),
            ),
          ],
        ),
      );
    });
  }
}
