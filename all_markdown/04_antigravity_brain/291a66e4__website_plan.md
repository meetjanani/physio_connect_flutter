# Implementation Plan: Flutter Website Support for PhysioConnect

## Goal Description
Expand **PhysioConnect** to fully support **Flutter Web** while preserving 100% of the live Android production application's behavior and stability. The implementation mirrors the proven web architecture developed in **GIFTCity Carpool** (`/Users/2000212305/AndroidProjects/FLUTTER/GIFTCityCarpool`), including:
1. **Conditional Razorpay Checkout**: Native SDK on Android; QR Code modal + UPI App Launch + Hosted Link + Backend Polling on Web.
2. **Web Push Notifications**: Firebase Service Worker (`firebase-messaging-sw.js`), foreground message stream, and web token synchronization.
3. **Web-Safe Firebase & App Check**: Platform-specific options initialization without breaking Android's `google-services.json` flow.
4. **Web-Safe Authentication**: Web OTP confirmation flow (`signInWithPhoneNumber`) alongside native `verifyPhoneNumber`.
5. **Cross-Platform PDF & Native Fallbacks**: Safe printing and file generation without unsupported `dart:io` operations on Web.
6. **Hosting & Production Deployment**: Firebase Hosting configuration with security headers, SPA fallbacks, and compliance policies.

---

## User Review Required

> [!IMPORTANT]
> **Android Zero-Impact Guarantee**: All changes use compile-time conditional imports (`if (dart.library.html) ... if (dart.library.io) ...`) and runtime platform guards (`kIsWeb`). The existing Android native build (`build.gradle.kts`, `google-services.json`, `MainActivity.kt`, and `razorpay_flutter` native channels) remains strictly untouched.

> [!NOTE]
> **Firebase Web Credentials**: The Firebase project `physio-connect-app` (Project Number `606815716910`) will be configured with a Web App config in `lib/config/firebase_config.dart`. If you have a Web Push Certificate (VAPID key) in Firebase Console under *Project Settings -> Cloud Messaging -> Web configuration*, we will plug that in for FCM browser push notifications.

---

## Reference Architecture Analysis (GIFTCity Carpool vs PhysioConnect)

| Dimension | GIFTCity Carpool (Reference) | PhysioConnect Current (Android Only) | Proposed PhysioConnect Web Architecture |
| :--- | :--- | :--- | :--- |
| **Payment Flow** | Split into `razorpay_checkout_io.dart` (SDK) and `razorpay_checkout_web.dart` (QR/UPI modal). Edge Function generates Order + Payment Link + UPI QR. | Directly instantiates `Razorpay` class from `razorpay_flutter`. Edge function `create-razorpay-order.ts` generates order only. | Adopt conditional import pattern. Enhance `create-razorpay-order.ts` to generate UPI QR code & payment link. Web users scan QR with PhonePe/GPay/Paytm or click UPI link; polling verifies payment status automatically. |
| **Push Notifications** | `firebase-messaging-sw.js` handles background push; `PushNotificationService` avoids background handlers and topic subscription on web. | `FirebaseMessaging.onBackgroundMessage` and `subscribeToTopic` called in `main.dart`; fails on web runtime. | Guard mobile-only handlers with `if (!kIsWeb)`. Add `web/firebase-messaging-sw.js` for background web notifications. |
| **Firebase Init** | `FirebaseConfig.webOptions` used when `kIsWeb == true`; default on Android. | `Firebase.initializeApp()` called with no arguments; throws runtime exception on web. | Add `FirebaseConfig.webOptions` for web; keep default zero-argument init for Android. |
| **Auth Flow** | `signInWithPhoneNumber` (web reCAPTCHA + `ConfirmationResult`) vs `verifyPhoneNumber` (mobile SMS). | `verifyPhoneNumber` called directly in `FirebaseAuthController`. | Add `requestPhoneOtp` and `verifyPhoneOtp` branching: Web uses `ConfirmationResult.confirm`, Android keeps existing callback flow. |
| **Splash Screen** | Native Flutter widget. | Uses `webview_flutter` to render `assets/splash.html`. `webview_flutter` does not display HTML assets on web out of the box. | Guard with platform check: Android continues using `WebViewWidget`; Web displays clean responsive Flutter branding or iframe embed. |
| **PDF Generation** | Direct bytes sharing via `Printing`. | `File('${output.path}/...pdf')` using `dart:io`. | Use `Printing.sharePdf` / `Printing.layoutPdf` when `kIsWeb == true` to allow instant download/print in browser. |
| **Geocoding** | Google Maps API / coordinates. | Uses `geocoding` (`placemarkFromCoordinates`) which crashes on web (`Unsupported operation: Platform._operatingSystem`). | Guard with `if (!kIsWeb)` and graceful fallback for address text on web. |
| **Hosting** | Firebase Hosting (`public: build/web`) with security headers & SPA rewrites. | Firebase Hosting currently points to `public` (marketing decks only). | Update `firebase.json` so `build/web` is served as the app root, while preserving deck rewrites (`/doctor`, `/patient`, `/hub`). |

---

## Proposed Changes

```mermaid
flowchart TD
    subgraph Client Layer
        A[main.dart] -->|kIsWeb Check| B{Platform Router}
        B -->|Android| C[Native Android App]
        B -->|Web| D[Flutter Web SPA]
    end

    subgraph Payments Layer
        D -->|Web| E[razorpay_checkout_web.dart]
        C -->|Android| F[razorpay_checkout_io.dart]
        E -->|Scan QR / UPI Launch| G[Razorpay UPI / Link]
        F -->|Native SDK Dialog| H[Razorpay Mobile Gateway]
        E -->|Status Polling| I[verify-razorpay-payment]
        H -->|Signature Verification| I
    end

    subgraph Notifications Layer
        D -->|Service Worker| J[web/firebase-messaging-sw.js]
        C -->|FCM Mobile| K[Android Notification Channel]
    end
```

---

### Component 1: Platform & Configuration Setup

#### [NEW] `lib/config/firebase_config.dart`
Centralize Firebase configuration for Web and Android, matching the pattern from `GIFTCityCarpool`:
```dart
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class FirebaseConfig {
  static const String apiKey = 'AIzaSyB4HSvzNhyoo0S5WgeCvQgG0vt_BwVR_ls';
  static const String appId = '1:606815716910:web:physioconnectweb'; // Web App ID from Firebase Console
  static const String messagingSenderId = '606815716910';
  static const String projectId = 'physio-connect-app';
  static const String storageBucket = 'physio-connect-app.firebasestorage.app';
  static const String authDomain = 'physio-connect-app.firebaseapp.com';

  // Optional: Web VAPID key for FCM
  static const String webVapidKey = '';

  static FirebaseOptions get webOptions => const FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: messagingSenderId,
    projectId: projectId,
    storageBucket: storageBucket,
    authDomain: authDomain,
  );
}
```

#### [MODIFY] `lib/main.dart`
- Remove `import 'dart:io';` and `HttpOverrides` from top-level execution on Web.
- Initialize `Firebase.initializeApp` with `options: FirebaseConfig.webOptions` when `kIsWeb == true`, retaining default initialization for Android.
- Guard `FirebaseMessaging.onBackgroundMessage` and `subscribeToTopic` so they only execute on mobile (`if (!kIsWeb)`).
- Guard `FirebaseNotification().init()` (which uses Android local notifications) from running on Web.
- Guard `SystemChrome.setPreferredOrientations` to avoid no-op warnings on desktop browsers.

---

### Component 2: Razorpay Payments (Web QR & UPI Flow + Android Native)

To ensure `razorpay_flutter` (which relies on Android native method channels) never causes crashes on Web, we isolate the platform code using Dart conditional imports.

#### [NEW] `lib/services/payment/razorpay_checkout_result.dart`
Platform-agnostic response and failure models:
```dart
class RazorpayCheckoutSuccess {
  final String paymentId;
  final String orderId;
  final String? signature;

  const RazorpayCheckoutSuccess({
    required this.paymentId,
    required this.orderId,
    this.signature,
  });
}

class RazorpayCheckoutFailure implements Exception {
  final int? code;
  final String message;
  const RazorpayCheckoutFailure(this.code, this.message);
}
```

#### [NEW] `lib/services/payment/razorpay_checkout_stub.dart`
Fallback interface for conditional compilation:
```dart
import 'razorpay_checkout_result.dart';

Future<RazorpayCheckoutSuccess> openRazorpayPlatformCheckout({
  required String keyId,
  required String orderId,
  required int amountPaise,
  required String currency,
  required String name,
  required String description,
  String? contact,
  String? paymentLinkUrl,
  String? qrCodeUrl,
  Future<String?> Function()? onCheckStatus,
}) => throw UnsupportedError('Platform not supported');
```

#### [NEW] `lib/services/payment/razorpay_checkout_io.dart`
Native Android checkout using existing `razorpay_flutter` SDK:
```dart
import 'dart:async';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import 'razorpay_checkout_result.dart';

Future<RazorpayCheckoutSuccess> openRazorpayPlatformCheckout({
  required String keyId,
  required String orderId,
  required int amountPaise,
  required String currency,
  required String name,
  required String description,
  String? contact,
  String? paymentLinkUrl,
  String? qrCodeUrl,
  Future<String?> Function()? onCheckStatus,
}) {
  final completer = Completer<RazorpayCheckoutSuccess>();
  final razorpay = Razorpay();

  razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (PaymentSuccessResponse res) {
    razorpay.clear();
    completer.complete(RazorpayCheckoutSuccess(
      paymentId: res.paymentId ?? '',
      orderId: res.orderId ?? orderId,
      signature: res.signature,
    ));
  });

  razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse res) {
    razorpay.clear();
    completer.completeError(RazorpayCheckoutFailure(res.code, res.message ?? 'Payment failed'));
  });

  razorpay.open({
    'key': keyId,
    'amount': amountPaise,
    'order_id': orderId,
    'currency': currency,
    'name': name,
    'description': description,
    'prefill': {'contact': contact ?? ''},
  });

  return completer.future;
}
```

#### [NEW] `lib/services/payment/razorpay_checkout_web.dart`
Web implementation replicating GIFTCity Carpool's QR & UPI dialog:
- Displays UPI QR Code (scan with PhonePe / GPay / Paytm / BHIM).
- Direct "Launch UPI / Pay via Link" button (`url_launcher`).
- Real-time periodic status polling (`onCheckStatus` every 2.5s) checking whether the booking has been marked `paid` in Supabase.
- "I Have Paid — Verify Now" action button.

#### [NEW] `lib/services/payment/razorpay_checkout_facade.dart`
Unified export leveraging conditional compilation:
```dart
import 'razorpay_checkout_result.dart';
import 'razorpay_checkout_stub.dart'
    if (dart.library.html) 'razorpay_checkout_web.dart'
    if (dart.library.io) 'razorpay_checkout_io.dart';

export 'razorpay_checkout_result.dart';

Future<RazorpayCheckoutSuccess> openRazorpayCheckout({
  required String keyId,
  required String orderId,
  required int amountPaise,
  required String currency,
  required String name,
  required String description,
  String? contact,
  String? paymentLinkUrl,
  String? qrCodeUrl,
  Future<String?> Function()? onCheckStatus,
}) => openRazorpayPlatformCheckout(
  keyId: keyId,
  orderId: orderId,
  amountPaise: amountPaise,
  currency: currency,
  name: name,
  description: description,
  contact: contact,
  paymentLinkUrl: paymentLinkUrl,
  qrCodeUrl: qrCodeUrl,
  onCheckStatus: onCheckStatus,
);
```

#### [MODIFY] `lib/services/booking_payment_flow.dart`
Update `BookingPaymentFlow` to call `openRazorpayCheckout` instead of calling `Razorpay().open()`, passing the polling callback for booking status on web.

#### [MODIFY] `supabase/functions/create-razorpay-order.ts`
Enhance the Edge Function to generate a Razorpay Payment Link and UPI QR Code when available (as done in `GIFTCityCarpool`), returning `payment_link_url` and `qr_code_url` in the JSON response alongside `orderId`.

---

### Component 3: Web Push Notifications & Service Worker

#### [NEW] `web/firebase-messaging-sw.js`
Service worker for browser push notifications:
```javascript
importScripts('https://www.gstatic.com/firebasejs/11.0.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.0.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyB4HSvzNhyoo0S5WgeCvQgG0vt_BwVR_ls',
  authDomain: 'physio-connect-app.firebaseapp.com',
  projectId: 'physio-connect-app',
  storageBucket: 'physio-connect-app.firebasestorage.app',
  messagingSenderId: '606815716910',
  appId: '1:606815716910:web:physioconnectweb',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const title = payload.notification?.title || payload.data?.title || 'PhysioConnect';
  const body = payload.notification?.body || payload.data?.body || '';
  const options = {
    body: body,
    data: payload.data || {},
    icon: '/icons/Icon-192.png',
    badge: '/icons/Icon-192.png',
  };
  return self.registration.showNotification(title, options);
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const targetUrl = event.notification.data?.click_action || '/';
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((windowClients) => {
      for (const client of windowClients) {
        if ('focus' in client) return client.focus();
      }
      if (clients.openWindow) return clients.openWindow(targetUrl);
    })
  );
});
```

#### [MODIFY] `web/index.html`
- Register the service worker on load (`navigator.serviceWorker.register('/firebase-messaging-sw.js')`).
- Add Razorpay checkout script `<script src="https://checkout.razorpay.com/v1/checkout.js"></script>`.
- Add web compliance bar (About Us, Terms of Service, Privacy Policy, Refund Policy, Contact Us, "Secured by Razorpay").

---

### Component 4: Web Authentication & Native Fallbacks

#### [MODIFY] `lib/supabase/firebase_auth_controller.dart`
Add web support for phone OTP:
- On Web (`kIsWeb`), use `FirebaseAuth.instance.signInWithPhoneNumber(phone)` which manages the web reCAPTCHA container and returns a `ConfirmationResult`. Store `ConfirmationResult` in the controller.
- When verifying OTP on Web, call `confirmationResult.confirm(otp)`.
- On Android, keep existing `verifyPhoneNumber(verificationCompleted: ..., codeSent: ...)` flow intact.

#### [MODIFY] `lib/ui/splash_screen.dart`
- On Android: keep current `WebViewWidget` loading `assets/splash.html`.
- On Web: render clean Flutter branded widget animation with PhysioConnect logo and loader, avoiding missing webview platform errors.

#### [MODIFY] `lib/ui/book_session/date_time_screen.dart`
- Guard `placemarkFromCoordinates` with `if (!kIsWeb)` to prevent unsupported platform exceptions in the browser.

#### [MODIFY] `lib/services/prescription_service.dart`, `invoice_service.dart`, `letter_head_service.dart`
- Where `dart:io` `File` is created, guard with `if (!kIsWeb)`.
- For Web, use `Printing.sharePdf(bytes: pdfBytes, filename: ...)` or `Printing.layoutPdf` so web patients and doctors can view, download, or print invoices and prescriptions directly.

---

### Component 5: Firebase Hosting & Deployment

#### [MODIFY] `firebase.json`
Configure Firebase hosting to serve `build/web` with proper SPA routing, while maintaining the existing marketing deck rewrites:
```json
{
  "hosting": {
    "public": "build/web",
    "ignore": [
      "firebase.json",
      "**/.*",
      "**/node_modules/**"
    ],
    "headers": [
      {
        "source": "**/*.@(js|css)",
        "headers": [{ "key": "Cache-Control", "value": "max-age=31536000" }]
      },
      {
        "source": "@(main.dart.js|flutter_bootstrap.js|flutter.js|index.html)",
        "headers": [{ "key": "Cache-Control", "value": "no-cache, no-store, must-revalidate" }]
      }
    ],
    "rewrites": [
      { "source": "/doctor", "destination": "/physio_connect_doctor_onboarding_deck.html" },
      { "source": "/patient", "destination": "/physio_connect_patient_experience_deck.html" },
      { "source": "/hub", "destination": "/physio_connect_marketing_hub.html" },
      { "source": "**", "destination": "/index.html" }
    ]
  }
}
```

---

## Verification Plan

### Automated Tests
1. **Dart Code Analysis**:
   ```bash
   flutter analyze
   ```
   *Expected*: 0 errors.

2. **Web Release Build**:
   ```bash
   flutter build web --release --no-tree-shake-icons
   ```
   *Expected*: Successful build output in `build/web/`.

3. **Android Regression Build**:
   ```bash
   flutter build appbundle --debug
   ```
   *Expected*: Successful compilation verifying no native Android breakage.

### Manual Verification
1. **Web Browser Run**:
   - Run `flutter run -d chrome`.
   - Test Phone Login: reCAPTCHA renders, OTP received and verified via `ConfirmationResult`.
   - Test Booking Checkout: Web QR code & UPI deep link modal opens.
   - Test Invoice Download: PDF layout / download works in browser via `Printing`.
2. **Push Notifications**:
   - Accept browser notification permission. Verify FCM token registration in Supabase.
3. **Android App Regression**:
   - Launch app on Android device/emulator. Verify splash screen, native phone OTP, and native Razorpay checkout sheet still operate exactly as before.
