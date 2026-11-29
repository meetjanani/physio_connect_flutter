/* Small browser helpers the Flutter web build calls for push notifications
 * (see lib/services/push/web_push_bridge_web.dart).
 *
 * Why not do this all in Dart: iOS Safari only shows the permission prompt
 * when Notification.requestPermission() runs synchronously inside the tap,
 * and it only exposes the Push API when the site runs from the Home Screen.
 */
(function () {
  var FCM_SCOPE = '/firebase-cloud-messaging-push-scope';

  function isIOS() {
    return /iPad|iPhone|iPod/.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }

  function isStandalone() {
    return (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) ||
      window.navigator.standalone === true;
  }

  function hasPush() {
    return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  }

  /** 'supported' | 'ios-needs-install' | 'unsupported' */
  window.pcPushSupport = function () {
    if (hasPush()) return 'supported';
    if (isIOS() && !isStandalone()) return 'ios-needs-install';
    return 'unsupported';
  };

  /** 'granted' | 'denied' | 'default' | 'unsupported' */
  window.pcPushPermission = function () {
    if (!hasPush()) return 'unsupported';
    return Notification.permission;
  };

  /** Must be called straight from a tap. Resolves to the new permission. */
  window.pcRequestPushPermission = function () {
    if (!hasPush()) return Promise.resolve('unsupported');
    if (Notification.permission !== 'default') {
      return Promise.resolve(Notification.permission);
    }
    return new Promise(function (resolve) {
      var done = false;
      function finish(result) {
        if (done) return;
        done = true;
        resolve(result || Notification.permission);
      }
      try {
        // Older Safari uses the callback, newer browsers return a promise.
        var p = Notification.requestPermission(finish);
        if (p && typeof p.then === 'function') {
          p.then(finish, function () { finish(Notification.permission); });
        }
      } catch (e) {
        finish(Notification.permission);
      }
    });
  };

  /** Shows a notification while the site is open. Resolves true if shown. */
  window.pcShowNotification = function (title, body, link) {
    if (!hasPush() || Notification.permission !== 'granted') {
      return Promise.resolve(false);
    }
    return navigator.serviceWorker.getRegistration(FCM_SCOPE)
      .then(function (reg) {
        if (!reg) return false;
        return reg.showNotification(title || 'PhysioConnect', {
          body: body || '',
          icon: '/icons/Icon-192.png',
          badge: '/icons/Icon-192.png',
          data: { pcLink: link || '/booking-history' },
        }).then(function () { return true; });
      })
      .catch(function () { return false; });
  };
})();
