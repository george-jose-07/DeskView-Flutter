import '../../widgets/glass.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../../core/theme/app_theme.dart';
import '../../widgets/desk_loader.dart';
import '../../widgets/logo.dart';
import 'signup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  String errorMessage = "";
  bool isLoading = false;

  Future<void> login() async {
    if (isLoading) return;
    setState(() {
      isLoading = true;
      errorMessage = "";
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: emailController.text.trim(),
        password: passwordController.text.trim(),
      );
      // main.dart switches to the device list as soon as sign-in succeeds
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => errorMessage = e.message ?? "Login failed");
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  void _openSignUp() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SignUpScreen()));
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: GlassCard(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: const DeskViewLogo(size: 84)
                          .animate()
                          .fadeIn(duration: 400.ms)
                          .scaleXY(begin: 0.8, end: 1, curve: Curves.easeOutBack),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      "DeskView",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Your laptop, from your phone",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: p.muted),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: emailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: "Email",
                        suffixIcon: Icon(Icons.mail_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passwordController,
                      decoration: const InputDecoration(
                        labelText: "Password",
                        suffixIcon: Icon(Icons.lock_outline),
                      ),
                      obscureText: true,
                    ),
                    const SizedBox(height: 20),
                    if (errorMessage.isNotEmpty) ...[
                      Text(errorMessage, style: TextStyle(color: p.bad)),
                      const SizedBox(height: 12),
                    ],
                    FilledButton(
                      onPressed: login,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                      child: isLoading
                          ? DeskLoader(
                              size: 18,
                              color: Theme.of(context).colorScheme.onPrimary,
                            )
                          : const Text("Log in"),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text("New to DeskView?",
                            style: TextStyle(fontSize: 13, color: p.muted)),
                        TextButton(
                          onPressed: isLoading ? null : _openSignUp,
                          child: const Text("Create an account"),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
