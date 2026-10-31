import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'cloud.dart';
import 'data.dart';
import 'firebase_options.dart';
import 'nlp/nlp_chat_service.dart';
import 'state.dart';
import 'screens/landing.dart';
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
  await app.load();
  chatService = NlpChatService(); // Ask AgroLens: NLP on-device (lib/nlp/)
  if (useFirebase) {
    // Data perangkat hanya bisa dibaca pengguna yang masuk: berlangganan ulang tiap status login berubah.
    fbAuth.authStateChanges().listen((u) {
      if (u != null) startSensors();
    });
  } else {
    startSensors();
  }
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
