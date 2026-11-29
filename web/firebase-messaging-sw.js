/* PhysioConnect web push service worker.
 *
 * Firebase Messaging registers this file itself (scope
 * /firebase-cloud-messaging-push-scope) the first time the website asks for a
 * push token. It receives pushes while the site is closed or in the
 * background, on:
 *   - Android: Chrome, Edge, Samsung Internet, Firefox, Opera (in a normal tab)
 *   - iPhone / iPad (iOS 16.4+): only when the site was added to the Home
 *     Screen and opened from there. Safari, Chrome and Edge on iOS all use
 *     WebKit, so they behave the same.
 *
 * Keep the SDK version in step with firebase_core_web's
 * supportedFirebaseJsSdkVersion (pubspec.lock -> firebase_core_web).
 */
importScripts('https://www.gstatic.com/firebasejs/12.19.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/12.19.0/firebase-messaging-compat.js');

var DEFAULT_LINK = '/booking-history';
var ICON = '/icons/Icon-192.png';

// Take over from an older copy of this worker straight away.
self.addEventListener('install', function () {
  self.skipWaiting();
});
self.addEventListener('activate', function (event) {
  event.waitUntil(self.clients.claim());
});

function openOrFocus(link) {
  var url = new URL(link || DEFAULT_LINK, self.location.origin).href;
  return self.clients
    .matchAll({ type: 'window', includeUncontrolled: true })
    .then(function (windows) {
      for (var i = 0; i < windows.length; i++) {
        var w = windows[i];
        if (new URL(w.url).origin === self.location.origin && 'focus' in w) {
          if ('navigate' in w && w.url !== url) {
            return w.navigate(url).then(function (c) { return (c || w).focus(); });
          }
          return w.focus();
        }
      }
      return self.clients.openWindow(url);
    });
}

// Clicks on notifications this site shows itself (foreground messages and
// data-only pushes below). Firebase handles clicks on its own notifications
// (they carry FCM_MSG and use webpush.fcm_options.link).
self.addEventListener('notificationclick', function (event) {
  var data = event.notification.data || {};
  if (!data.pcLink) return;
  event.notification.close();
  event.waitUntil(openOrFocus(data.pcLink));
});

firebase.initializeApp({
  apiKey: 'AIzaSyC54kHx3dq918OZF-6kM6ttv9VNSvS7Oms',
  appId: '1:606815716910:web:66457d0124c377312701bf',
  messagingSenderId: '606815716910',
  projectId: 'physio-connect-app',
  authDomain: 'physio-connect-app.firebaseapp.com',
  storageBucket: 'physio-connect-app.firebasestorage.app',
  measurementId: 'G-S1EG4MCT4J',
});

var messaging = firebase.messaging();

// Messages with a `notification` block are shown by Firebase automatically.
// Show data-only messages ourselves: iOS revokes push permission for sites
// that receive a push without showing a notification.
messaging.onBackgroundMessage(function (payload) {
  if (payload.notification) return;
  var data = payload.data || {};
  return self.registration.showNotification(data.title || 'PhysioConnect', {
    body: data.body || '',
    icon: ICON,
    badge: ICON,
    data: { pcLink: data.link || DEFAULT_LINK },
  });
});
