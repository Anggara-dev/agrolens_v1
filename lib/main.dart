import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'firebase_options.dart';
import 'state.dart';
import 'screens/landing.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // firebase_options.dart baru dikonfigurasi untuk Android; versi web tetap memakai data lokal.
  if (!kIsWeb) await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark, systemNavigationBarColor: Colors.transparent));
  await app.load();
  startSensors();
  runApp(const AgroLensApp());
}

class AgroLensApp extends StatelessWidget {
  const AgroLensApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'AgroLens',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E6B34)),
          scaffoldBackgroundColor: const Color(0xFFE1EDCB),
        ),
        home: app.loggedIn ? const Shell() : const LandingPage(),
      );
}
