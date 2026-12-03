import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'devices_screen.dart';
import 'firebase_options.dart';
import 'login_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  await ThemeController.load();
  runApp(const DeskViewApp());
}

class DeskViewApp extends StatefulWidget {
  const DeskViewApp({super.key});

  @override
  State<DeskViewApp> createState() => _DeskViewAppState();
}

class _DeskViewAppState extends State<DeskViewApp> {
  // created once, so changing the theme doesn't restart the sign-in check
  final _auth = FirebaseAuth.instance.authStateChanges();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: ThemeController.choice,
      builder: (context, choice, _) {
        final fixed = palettes[choice]; // null means "auto"
        return MaterialApp(
          title: 'DeskView',
          theme: themeFor(fixed ?? palettes["light"]!),
          darkTheme: themeFor(fixed ?? palettes["midnight"]!),
          themeMode: ThemeMode.system,
          home: StreamBuilder<User?>(
            stream: _auth,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              // Signed in: show the account's devices. Otherwise: the login screen.
              return snapshot.hasData ? const DevicesScreen() : const LoginScreen();
            },
          ),
        );
      },
    );
  }
}
