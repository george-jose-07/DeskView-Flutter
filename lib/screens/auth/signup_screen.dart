import '../../widgets/glass.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/desk_loader.dart';
import '../../widgets/logo.dart';

const _minPassword = 8;
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// 0 (empty) to 4 (strong). Shorter than the minimum never goes above 1.
int passwordScore(String password) {
  if (password.isEmpty) return 0;
  if (password.length < _minPassword) return 1;
  var score = 1;
  if (RegExp(r'[a-z]').hasMatch(password) && RegExp(r'[A-Z]').hasMatch(password)) score++;
  if (RegExp(r'\d').hasMatch(password)) score++;
  if (RegExp(r'[^A-Za-z0-9]').hasMatch(password)) score++;
  return score;
}

String passwordLabel(String password) {
  if (password.isEmpty) return 'Use at least $_minPassword characters';
  if (password.length < _minPassword) return 'Too short';
  return const ['', 'Weak', 'Fair', 'Good', 'Strong'][passwordScore(password)];
}

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key});

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _dobText = TextEditingController();

  DateTime? _dob;
  bool _hidePassword = true;
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {})); // keeps the strength meter live
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _dobText.dispose();
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');
  String _shown(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
  String _stored(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(now.year - 18, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Date of birth',
    );
    if (picked == null) return;
    setState(() {
      _dob = picked;
      _dobText.text = _shown(picked);
    });
    _form.currentState?.validate();
  }

  String _authMessage(FirebaseAuthException e) => switch (e.code) {
    'email-already-in-use' =>
      'An account with this email already exists. Try logging in instead.',
    'invalid-email' => "That email address isn't valid.",
    'weak-password' => 'Choose a stronger password.',
    'network-request-failed' => 'No internet connection.',
    'operation-not-allowed' => 'Creating accounts with email is turned off for this app.',
    'too-many-requests' => 'Too many attempts. Try again later.',
    _ => e.message ?? 'Could not create the account.',
  };

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_form.currentState?.validate() ?? false)) return;

    final name = _name.text.trim();
    final dob = _dob!;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = '';
    });

    try {
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      final user = cred.user!;

      // From here the account exists and the app is already signed in, so a
      // failure below must not look like a failed sign-up.
      var profileSaved = true;
      try {
        await user.updateDisplayName(name);
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'name': name,
          'email': user.email,
          'dob': _stored(dob),
          'created_at': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        profileSaved = false;
      }
      if (!profileSaved) {
        messenger.showSnackBar(const SnackBar(
          content: Text("Your account was created, but your profile couldn't be saved."),
        ));
      }

      // main.dart has already switched to the device list underneath this screen
      if (mounted) Navigator.of(context).pop();
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _authMessage(e));
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not create the account: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: GlassCard(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: _form,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const DeskViewLogo(size: 40),
                              const SizedBox(width: 12),
                              const Text(
                                'DeskView',
                                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          const Text(
                            'Create your account',
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Add your details to watch and control your laptop from your phone.',
                            style: TextStyle(fontSize: 13, color: p.muted),
                          ),
                          const SizedBox(height: 22),

                          // the fields rise in one after another
                          ...[
                            _field(
                              child: TextFormField(
                                controller: _name,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                decoration: const InputDecoration(
                                  labelText: 'Full name',
                                  suffixIcon: Icon(Icons.person_outline),
                                ),
                                validator: (v) {
                                  final t = (v ?? '').trim();
                                  if (t.length < 2) return 'Enter your full name';
                                  if (t.length > 60) return 'That name is too long';
                                  return null;
                                },
                              ),
                            ),
                            _field(
                              child: TextFormField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.email],
                                decoration: const InputDecoration(
                                  labelText: 'Email',
                                  suffixIcon: Icon(Icons.mail_outline),
                                ),
                                validator: (v) {
                                  final t = (v ?? '').trim();
                                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                                      ? null
                                      : 'Enter a valid email address';
                                },
                              ),
                            ),
                            _field(
                              bottom: 10,
                              child: TextFormField(
                                controller: _password,
                                obscureText: _hidePassword,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.newPassword],
                                decoration: InputDecoration(
                                  labelText: 'Password',
                                  suffixIcon: IconButton(
                                    tooltip: _hidePassword ? 'Show password' : 'Hide password',
                                    icon: Icon(_hidePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined),
                                    onPressed: () =>
                                        setState(() => _hidePassword = !_hidePassword),
                                  ),
                                ),
                                validator: (v) => (v ?? '').length < _minPassword
                                    ? 'Use at least $_minPassword characters'
                                    : null,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: _StrengthMeter(password: _password.text),
                            ),
                            _field(
                              child: TextFormField(
                                controller: _dobText,
                                readOnly: true,
                                onTap: _pickDob,
                                decoration: const InputDecoration(
                                  labelText: 'Date of birth',
                                  suffixIcon: Icon(Icons.calendar_month_outlined),
                                ),
                                validator: (_) =>
                                    _dob == null ? 'Choose your date of birth' : null,
                              ),
                            ),
                          ].animate(interval: 60.ms).fadeIn(duration: 300.ms).slideY(
                                begin: 0.08,
                                end: 0,
                                curve: Curves.easeOut,
                              ),

                          if (_error.isNotEmpty) ...[
                            Text(_error, style: TextStyle(color: p.bad))
                                .animate()
                                .fadeIn(duration: 250.ms),
                            const SizedBox(height: 12),
                          ],
                          FilledButton(
                            onPressed: _submit,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                            child: _busy
                                ? DeskLoader(size: 18, color: onPrimary)
                                : const Text('Create account'),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('Already have an account?',
                                  style: TextStyle(fontSize: 13, color: p.muted)),
                              TextButton(
                                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                                child: const Text('Log in'),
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
          ),
        ),
      ),
    );
  }

  Widget _field({required Widget child, double bottom = 14}) =>
      Padding(padding: EdgeInsets.only(bottom: bottom), child: child);
}

/// Four segments that fill and change color as the password gets stronger
class _StrengthMeter extends StatelessWidget {
  final String password;
  const _StrengthMeter({required this.password});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final score = passwordScore(password);
    final color = score <= 1 ? p.bad : (score == 2 ? p.warn : p.good);
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    height: 4,
                    margin: EdgeInsets.only(right: i == 3 ? 0 : 4),
                    decoration: BoxDecoration(
                      color: i < score ? color : p.line,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 250),
          style: TextStyle(fontSize: 12, color: password.isEmpty ? p.muted : color),
          child: Text(passwordLabel(password)),
        ),
      ],
    );
  }
}
