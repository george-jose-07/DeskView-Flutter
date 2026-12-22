import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'core/theme/app_theme.dart';
import 'screens/devices/devices_screen.dart';
import 'firebase_options.dart';
import 'screens/auth/login_screen.dart';
import 'services/phone_registry.dart';
import 'widgets/ui.dart' show reduceMotion;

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
  StreamSubscription<User?>? _authSub;

  @override
  void initState() {
    super.initState();
    // Save this phone to Firebase whenever someone is signed in: right after
    // a login, and when the app starts with a saved login
    _authSub = _auth.listen((user) {
      if (user != null) registerThisPhone(user);
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([ThemeController.color, ThemeController.mode]),
      builder: (context, _) {
        final color = ThemeController.color.value;
        return MaterialApp(
          title: 'DeskView',
          theme: themeFor(paletteFor(color, Brightness.light)),
          darkTheme: themeFor(paletteFor(color, Brightness.dark)),
          themeMode: ThemeController.mode.value,
          home: StreamBuilder<User?>(
            stream: _auth,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const _Splash();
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

/// Shown for a moment while the app checks whether you are signed in
class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      Icons.desktop_windows_outlined,
      size: 44,
      color: context.palette.accent,
    );
    return Scaffold(
      body: Center(
        child: reduceMotion(context)
            ? icon
            : icon
                .animate(onPlay: (c) => c.repeat(reverse: true))
                .fade(begin: 0.35, end: 1, duration: 800.ms, curve: Curves.easeInOut),
      ),
    );
  }
}
