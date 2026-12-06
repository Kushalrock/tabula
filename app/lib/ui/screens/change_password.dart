import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/api.dart';
import '../theme.dart';
import '../widgets.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});
  @override
  ConsumerState<ChangePasswordScreen> createState() => _State();
}

class _State extends ConsumerState<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  String? _error;

  Future<void> _submit() async {
    if (_next.text != _again.text) return setState(() => _error = 'The two new passwords are different.');
    if (_next.text.length < 12) return setState(() => _error = 'Use at least 12 characters.');
    try {
      await ref.read(sessionProvider).changePassword(_current.text, _next.text);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    Widget field(String label, TextEditingController ctl) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Label(label),
            const SizedBox(height: 6),
            TextField(controller: ctl, obscureText: true),
          ]),
        );
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 24), children: [
          Text('Choose your password', style: serifStyle(36, color: c.ink)),
          const SizedBox(height: 8),
          Text('Replace the starting password. At least 12 characters.', style: TextStyle(color: c.inkQuiet, fontSize: 15)),
          const SizedBox(height: 28),
          if (_error != null) ...[Text(_error!, style: const TextStyle(color: Color(0xFF8A2E2A))), const SizedBox(height: 12)],
          field('Starting password', _current),
          field('New password', _next),
          field('New password again', _again),
          const SizedBox(height: 12),
          PrimaryButton('Save password', onPressed: _submit),
          TextButton(onPressed: () => ref.read(sessionProvider).signOut(), child: const Text('Sign out')),
        ]),
      ),
    );
  }
}
