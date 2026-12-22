import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'core/theme/app_theme.dart';
import 'screens/devices/devices_screen.dart';
import 'firebase_options.dart';
import 'screens/auth/login_screen.dart';
import 'services/phone_registry.dart';
import 'widgets/logo.dart';
import 'widgets/motion.dart';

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
  bool _sawSplash = false, _signedOut = false;

  ThemeData _smooth(ThemeData t) => t.copyWith(
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: GlassPages(SmoothTransitions()),
          TargetPlatform.iOS: GlassPages(CupertinoPageTransitionsBuilder()),
        }),
      );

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
      listenable: Listenable.merge([ThemeController.color, ThemeController.mode, ThemeController.glass]),
      builder: (context, _) {
        final color = ThemeController.color.value;
        return MaterialApp(
          title: 'DeskView',
          theme: _smooth(themeFor(paletteFor(color, Brightness.light))),
          darkTheme: _smooth(themeFor(paletteFor(color, Brightness.dark))),
          themeMode: ThemeController.mode.value,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => OfflineGate(child: child!),
          home: StreamBuilder<User?>(
            stream: _auth,
            builder: (context, snapshot) {
              final Widget page;
              if (snapshot.connectionState == ConnectionState.waiting) {
                _sawSplash = true;
                page = const _Splash();
              } else if (snapshot.hasData) {
                // fly the logo only when starting up already signed in
                page = _sawSplash && !_signedOut
                    ? const LaunchFlight(child: DevicesScreen())
                    : const DevicesScreen();
              } else {
                _signedOut = true;
                page = const LoginScreen();
              }
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 450),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: child),
                ),
                child: page,
              );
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
    return const Scaffold(body: Center(child: DeskViewLogo(size: 84)));
  }
}
