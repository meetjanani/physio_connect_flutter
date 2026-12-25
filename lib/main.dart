import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:get/get.dart';
import 'package:physio_connect/base_code/base_binding.dart';
import 'package:physio_connect/config/app_env.dart';
import 'package:physio_connect/config/web_auth_emulator.dart';
import 'package:physio_connect/firebase_web_options.dart';
import 'package:physio_connect/route/route_module.dart';
import 'package:physio_connect/services/push/push_notification_service.dart';
import 'package:physio_connect/services/app_analytics.dart';
import 'package:physio_connect/services/appointment_reminder_service.dart';
import 'package:physio_connect/utils/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:io';

Future<void> main() async {
  // Website: real paths (/dashboard) instead of /#/dashboard. Firebase
  // Hosting rewrites every app path to index.html, so refresh and deep links
  // work. No-op on Android/iOS.
  usePathUrlStrategy();
  WidgetsFlutterBinding.ensureInitialized();
  // Only bypass TLS in debug — never in Play Store / release builds.
  // (dart:io HttpOverrides do not exist in the browser.)
  if (kDebugMode && !kIsWeb) {
    HttpOverrides.global = MyHttpOverrides();
  }

  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // Android/iOS read google-services.json / GoogleService-Info.plist;
  // the web build needs its options passed explicitly.
  if (AppEnv.isLocal) {
    presetWebAuthEmulator(
      AppEnv.firebaseEmulatorHost,
      AppEnv.firebaseAuthEmulatorPort,
    );
  }
  await Firebase.initializeApp(options: kIsWeb ? firebaseWebOptions : null);
  if (AppEnv.isLocal) {
    // The emulators don't check App Check tokens.
    await _useFirebaseEmulators();
  } else {
    await FirebaseAppCheck.instance.activate(
      providerWeb: ReCaptchaV3Provider(
        // '6LdG3acrAAAAALq9f54S9uWGrRZPyqVFVQCH0onf',
        '6LdG3acrAAAAAH_QL4vEhTZ_zqs2ZZ0vgqNlnLIx',
      ),
      // Debug provider only for local builds; Play Integrity for release.
      providerAndroid: kDebugMode
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
    );
  }
  if (kIsWeb) {
    // The browser restores the signed-in user asynchronously. Wait for it so
    // a refresh or deep link to a protected page doesn't bounce to login.
    try {
      await FirebaseAuth.instance
          .authStateChanges()
          .first
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }
  if (!kIsWeb) {
    // Background FCM handler and topic subscriptions are Android/iOS-only.
    // (The website's background pushes go to web/firebase-messaging-sw.js.)
    FirebaseMessaging.onBackgroundMessage(_firebaseBackgroundHandler);
    try {
      await PushNotificationService.instance.requestMobilePermission();
    } catch (_) {}
    // Location is NOT requested at launch. It is asked for only when the
    // patient taps "Use current location" on the home-visit address field
    // (Play "Minimum Scope Location" policy).
  }
  await Supabase.initialize(
    url: AppEnv.supabaseUrl,
    anonKey: AppEnv.supabaseAnonKey,
  );

  try {
    await AppAnalytics.instance.init();
  } catch (_) {}
  try {
    await AppointmentReminderService.instance.ensureInitialized();
  } catch (_) {}
  // After the reminder service: both share one local-notifications plugin and
  // the last initialize() decides what a notification tap does.
  try {
    await PushNotificationService.instance.init();
  } catch (_) {}

  //await FirebaseApi().initNotification();
  runApp(const MyApp());
}

/// Sends sign-in and file uploads to the emulators that
/// `scripts/local_dev.sh up` starts, never to the real Firebase project.
Future<void> _useFirebaseEmulators() async {
  // FlutterFire rewrites 127.0.0.1 to 10.0.2.2 on Android. Keep 127.0.0.1:
  // `scripts/local_dev.sh run` forwards it with `adb reverse`, which also
  // works for a phone on USB.
  await FirebaseAuth.instance.useAuthEmulator(
    AppEnv.firebaseEmulatorHost,
    AppEnv.firebaseAuthEmulatorPort,
    automaticHostMapping: false,
  );
  await FirebaseStorage.instance.useStorageEmulator(
    AppEnv.firebaseEmulatorHost,
    AppEnv.firebaseStorageEmulatorPort,
    automaticHostMapping: false,
  );
}

// Background FCM handler must be a top-level function.
@pragma('vm:entry-point')
Future<void> _firebaseBackgroundHandler(RemoteMessage message) async {
  if (kDebugMode) {
    print("Handling a background message: ${message.messageId}");
    print('Message data: ${message.data}');
    print('Message notification: ${message.notification?.title}');
    print('Message notification: ${message.notification?.body}');
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
  }

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) => SimpleBuilder(
    builder: (_) => GetMaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      enableLog: false,
      theme: AppTheme.lightTheme,
      // supportedLocales: flc.supportedLocales.map((e) => Locale(e)),
      // localizationsDelegates: const [
      //   flc.CountryLocalizations.delegate,
      // ],
      title: 'PhysioConnect',
      // Shared services (Supabase, auth, storage) for every page, so a page
      // opened directly from a website URL finds them too.
      initialBinding: AppBinding(),
      initialRoute: AppPage.splashScreen,
      getPages: AppPage.routes,
      unknownRoute: AppPage.unknownRoute,
    ),
  );
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key, required this.title});

  // This widget is the home page of your application. It is stateful, meaning
  // that it has a State object (defined below) that contains fields that affect
  // how it looks.

  // This class is the configuration for the state. It holds the values (in this
  // case the title) provided by the parent (in this case the App widget) and
  // used by the build method of the State. Fields in a Widget subclass are
  // always marked "final".

  final String title;

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  int _counter = 0;

  void _incrementCounter() {
    setState(() {
      // This call to setState tells the Flutter framework that something has
      // changed in this State, which causes it to rerun the build method below
      // so that the display can reflect the updated values. If we changed
      // _counter without calling setState(), then the build method would not be
      // called again, and so nothing would appear to happen.
      _counter++;
    });
  }

  @override
  Widget build(BuildContext context) {
    // This method is rerun every time setState is called, for instance as done
    // by the _incrementCounter method above.
    //
    // The Flutter framework has been optimized to make rerunning build methods
    // fast, so that you can just rebuild anything that needs updating rather
    // than having to individually change instances of widgets.
    return Scaffold(
      appBar: AppBar(
        // TRY THIS: Try changing the color here to a specific color (to
        // Colors.amber, perhaps?) and trigger a hot reload to see the AppBar
        // change color while the other colors stay the same.
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        // Here we take the value from the MyHomePage object that was created by
        // the App.build method, and use it to set our appbar title.
        title: Text(widget.title),
      ),
      body: Center(
        // Center is a layout widget. It takes a single child and positions it
        // in the middle of the parent.
        child: Column(
          // Column is also a layout widget. It takes a list of children and
          // arranges them vertically. By default, it sizes itself to fit its
          // children horizontally, and tries to be as tall as its parent.
          //
          // Column has various properties to control how it sizes itself and
          // how it positions its children. Here we use mainAxisAlignment to
          // center the children vertically; the main axis here is the vertical
          // axis because Columns are vertical (the cross axis would be
          // horizontal).
          //
          // TRY THIS: Invoke "debug painting" (choose the "Toggle Debug Paint"
          // action in the IDE, or press "p" in the console), to see the
          // wireframe for each widget.
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Text('You have pushed the button this many times:'),
            Text(
              '$_counter',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _incrementCounter,
        tooltip: 'Increment',
        child: const Icon(Icons.add),
      ), // This trailing comma makes auto-formatting nicer for build methods.
    );
  }
}

// WARNING: This bypasses security checks - never use in production
class MyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback =
          (X509Certificate cert, String host, int port) => true;
  }
}
