import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/theme/app_theme.dart';
import '../../widgets/desk_loader.dart';
import '../../widgets/ui.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Name and date of birth live in Firestore at users/<uid> (saved at sign-up);
/// the email and password belong to Firebase Auth.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _dobText = TextEditingController();

  DateTime? _dob;
  bool _loading = true;
  bool _exists = false; // false for accounts made before profiles were saved
  bool _saving = false;
  String _loadError = '';

  bool _sendingReset = false;
  bool _cooling = false; // keeps the reset email from being sent over and over
  String _resetMessage = '';
  bool _resetFailed = false;
  Timer? _coolTimer;

  User? get _user => FirebaseAuth.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _coolTimer?.cancel();
    _name.dispose();
    _dobText.dispose();
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');
  String _shown(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';
  String _stored(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

  Future<void> _load() async {
    final user = _user;
    if (user == null) return;
    setState(() {
      _loading = true;
      _loadError = '';
    });
    try {
      final snap = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final data = snap.data();
      final dob = DateTime.tryParse((data?['dob'] ?? '').toString());
      if (!mounted) return;
      setState(() {
        _exists = snap.exists;
        _name.text = (data?['name'] ?? user.displayName ?? '').toString();
        _dob = dob;
        _dobText.text = dob == null ? '' : _shown(dob);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = "Could not load your details: $e";
        _loading = false;
      });
    }
  }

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

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_form.currentState?.validate() ?? false)) return;
    final user = _user;
    if (user == null) return;

    final name = _name.text.trim();
    final dob = _dob!;
    setState(() => _saving = true);
    try {
      final ref = FirebaseFirestore.instance.collection('users').doc(user.uid);
      if (_exists) {
        await ref.update({
          'name': name,
          'dob': _stored(dob),
          'updated_at': FieldValue.serverTimestamp(),
        });
      } else {
        // an older account with no saved profile yet: create it now
        await ref.set({
          'name': name,
          'email': user.email,
          'dob': _stored(dob),
          'created_at': FieldValue.serverTimestamp(),
        });
        _exists = true;
      }
      await user.updateDisplayName(name);
      _toast('Details saved');
    } on FirebaseException catch (e) {
      _toast("Could not save: ${e.message ?? e.code}");
    } catch (e) {
      _toast("Could not save: $e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _sendReset() async {
    final email = _user?.email;
    if (email == null || _sendingReset || _cooling) return;
    setState(() {
      _sendingReset = true;
      _resetMessage = '';
    });
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      if (!mounted) return;
      setState(() {
        _resetFailed = false;
        _resetMessage = "We sent a link to $email. Open it to choose a new password. "
            "If you can't find it, check your spam folder.";
        _cooling = true;
      });
      _coolTimer = Timer(const Duration(seconds: 30), () {
        if (mounted) setState(() => _cooling = false);
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _resetFailed = true;
        _resetMessage = e.code == 'network-request-failed'
            ? 'No internet connection.'
            : (e.message ?? 'Could not send the email.');
      });
    } finally {
      if (mounted) setState(() => _sendingReset = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final email = _user?.email ?? '';

    return Scaffold(
      appBar: AppBar(title: const Text('Account and profile')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Your details',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          if (_loading)
            const Panel(
              child: Column(
                children: [
                  Skeleton(width: double.infinity, height: 48, radius: 8),
                  SizedBox(height: 14),
                  Skeleton(width: double.infinity, height: 48, radius: 8),
                  SizedBox(height: 14),
                  Skeleton(width: double.infinity, height: 48, radius: 8),
                ],
              ),
            )
          else if (_loadError.isNotEmpty)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_loadError, style: TextStyle(color: p.bad)),
                  const SizedBox(height: 10),
                  OutlinedButton(onPressed: _load, child: const Text('Try again')),
                ],
              ),
            )
          else
            Panel(
              child: Form(
                key: _form,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: _name,
                      textCapitalization: TextCapitalization.words,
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
                    const SizedBox(height: 14),
                    TextFormField(
                      initialValue: email,
                      readOnly: true,
                      enabled: false,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        suffixIcon: Icon(Icons.mail_outline),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _dobText,
                      readOnly: true,
                      onTap: _pickDob,
                      decoration: const InputDecoration(
                        labelText: 'Date of birth',
                        suffixIcon: Icon(Icons.calendar_month_outlined),
                      ),
                      validator: (_) => _dob == null ? 'Choose your date of birth' : null,
                    ),
                    const SizedBox(height: 18),
                    FilledButton(
                      onPressed: _save,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: _saving
                          ? DeskLoader(size: 18, color: onPrimary)
                          : const Text('Save details'),
                    ),
                  ],
                ),
              ),
            ).animate().fadeIn(duration: 300.ms),
          const SizedBox(height: 24),
          const Text('Password',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  "To change your password, we'll email a link to $email. "
                  "Open it and choose a new one.",
                  style: TextStyle(fontSize: 13, color: p.muted),
                ),
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: _cooling ? null : _sendReset,
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: _sendingReset
                      ? const DeskLoader(size: 18)
                      : Text(_cooling ? 'Email sent' : 'Send password reset email'),
                ),
                if (_resetMessage.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    _resetMessage,
                    style: TextStyle(fontSize: 13, color: _resetFailed ? p.bad : p.good),
                  ).animate().fadeIn(duration: 250.ms),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
