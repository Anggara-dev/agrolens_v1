import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'cloud.dart';
import 'data.dart';
import 'firebase_options.dart';
import 'l10n.dart';
import 'nlp/nlp_chat_service.dart';
import 'push_service.dart';
import 'state.dart';
import 'system_notifications.dart';
import 'screens/landing.dart';
import 'screens/notifications.dart' show openNotifAction;
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // firebase_options.dart baru dikonfigurasi untuk Android; versi web tetap memakai data lokal.
  if (useFirebase) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    FirebaseDatabase.instance.setPersistenceEnabled(true); // cache offline (NFR-08)
    sensorService = FirebaseSensorService();
  }
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark, systemNavigationBarColor: Colors.transparent));
  // Notifikasi di status bar HP: disiapkan sebelum app.load agar pengingat bisa langsung dijadwalkan.
  systemNotifier.onOpen = _openFromNotification;
  pushService.onOpen = _openFromNotification;
  await systemNotifier.init();
  await app.load();
  chatService = NlpChatService(); // Ask AgroLens: NLP on-device (lib/nlp/)
  if (useFirebase) {
    await pushService.init();
    app.beforeLogout = pushService.unregister;
    // Data perangkat hanya bisa dibaca pengguna yang masuk: berlangganan ulang tiap status login berubah.
    fbAuth.authStateChanges().listen((u) {
      if (u != null) {
        startSensors();
        unawaited(pushService.register(u.uid));
      }
    });
  } else {
    startSensors();
  }
  runApp(const AgroLensApp());
}

/// Navigator utama, dipakai untuk membuka halaman saat notifikasi di status bar diketuk.
final navKey = GlobalKey<NavigatorState>();

void _openFromNotification(String action) {
  final nav = navKey.currentState;
  if (nav == null || !app.loggedIn) return;
  openNotifAction(nav, action, fromSystem: true);
}

/// Aplikasi dibuka dengan mengetuk notifikasi (lokal atau FCM) saat belum berjalan.
void openLaunchNotification() {
  final a = systemNotifier.launchAction ?? pushService.launchAction;
  systemNotifier.launchAction = null;
  pushService.launchAction = null;
  if (a != null) _openFromNotification(a);
}

class AgroLensApp extends StatefulWidget {
  const AgroLensApp({super.key});
  @override
  State<AgroLensApp> createState() => _AgroLensAppState();
}

class _AgroLensAppState extends State<AgroLensApp> {
  @override
  void initState() {
    super.initState();
    appLang.addListener(_onLang);
    WidgetsBinding.instance.addPostFrameCallback((_) => openLaunchNotification());
  }

  @override
  void dispose() {
    appLang.removeListener(_onLang);
    super.dispose();
  }

  /// Bahasa diganti: bangun ulang seluruh pohon widget (termasuk halaman yang sedang terbuka)
  /// tanpa membuang state/navigasi, sehingga semua teks `tr()` langsung berganti tanpa restart.
  void _onLang() {
    if (!mounted) return;
    setState(() {});
    _rebuildAll(context);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'AgroLens',
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        locale: Locale(langCode),
        supportedLocales: const [Locale('id'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B34)),
          scaffoldBackgroundColor: const Color(0xFFE1EDCB),
        ),
        home: app.loggedIn ? const Shell() : const LandingPage(),
      );
}

/// Menandai semua elemen di bawah [context] untuk dibangun ulang (state widget tetap).
void _rebuildAll(BuildContext context) {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  (context as Element).visitChildren(mark);
}
