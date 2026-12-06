// First screen: "How do you want to use Tabula?" With my own server (then the sign-in form) or Just this
// phone (private mode, straight into setup, or start from a backup file). Asked once per device.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/api.dart';
import '../../data/session.dart' show starterCategories;
import '../theme.dart';
import '../widgets.dart';
import 'backup.dart' show pickRecords;

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _server = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;
  /// The sign-in form; otherwise the choice. Straight to the form when this phone already knows a server.
  bool _form = false;
  bool _why = false;

  @override
  void initState() {
    super.initState();
    _server.text = ref.read(apiProvider).baseUrl ?? '';
    _form = _server.text.trim().isNotEmpty;
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider).signIn(_server.text, _email.text, _password.text);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Private mode. `restore`: start from a backup or export file instead of the guided setup.
  Future<void> _startPrivate({bool restore = false}) async {
    setState(() => _busy = true);
    try {
      final session = ref.read(sessionProvider);
      final store = ref.read(storeProvider);
      final device = ref.read(deviceProvider);
      // Read the file first: once private mode starts, this screen is replaced.
      final records = restore ? await pickRecords(context) : null;
      if (restore && records == null) return;
      await session.goPrivate(starter: !restore);
      if (records != null) await store.merge(records);
      // A file without categories: start them like a new user.
      if (store.categories.isEmpty) await store.write(starterCategories());
      await device.applyBackupReminder(session);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _form ? _signIn(context) : _choose(context);

  Widget _choose(BuildContext context) {
    final c = context.tc;
    Widget point(String t) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 16, child: Text('·', style: TextStyle(color: c.inkQuiet, fontSize: 15))),
            Expanded(child: Text(t, style: TextStyle(color: c.ink, fontSize: 14, height: 1.35))),
          ]),
        );
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 24), children: [
          Text('Tabula', style: serifStyle(40, color: c.accent)),
          const SizedBox(height: 8),
          Text('How do you want to use Tabula?', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 6),
          Text('You can switch later in Settings without losing anything.', style: TextStyle(color: c.inkQuiet, fontSize: 15)),
          const SizedBox(height: 24),
          _Card(
            title: 'With my own server',
            text: 'Phone and website stay in sync. Friends on the same server see shared bills. The server keeps backups.',
            onTap: _busy ? null : () => setState(() => _form = true),
          ),
          const SizedBox(height: 12),
          _Card(
            title: 'Just this phone',
            text: 'Private: no server, no account. Everything stays here, with encrypted backup files. No website or second device.',
            onTap: _busy ? null : _startPrivate,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _busy ? null : () => _startPrivate(restore: true),
              child: const Text('Just this phone, starting from a backup file'),
            ),
          ),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => setState(() => _why = !_why),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(children: [
                Text("What's the difference?", style: TextStyle(color: c.ink, fontSize: 15, fontWeight: FontWeight.w600)),
                Icon(_why ? Icons.expand_less : Icons.expand_more, color: c.inkQuiet),
              ]),
            ),
          ),
          if (_why) ...[
            Text('With my own server', style: TextStyle(color: c.ink, fontSize: 14, fontWeight: FontWeight.w600)),
            point('You (or a friend) run Tabula on a server. Your admin makes your account; there is no sign-up.'),
            point('Use it on this phone and on the website, and on a second phone.'),
            point('Friends with an account on the same server see what you split with them.'),
            point('The server reads payment SMS you allow and keeps nightly backups.'),
            const SizedBox(height: 12),
            Text('Just this phone', style: TextStyle(color: c.ink, fontSize: 14, fontWeight: FontWeight.w600)),
            point('Works with no internet and no account. Nothing leaves the phone.'),
            point('Backups are encrypted files you save where you like (Drive, Downloads). A reminder comes weekly.'),
            point('No website or second device. Bills still go to friends by link, QR or tap.'),
            point('Move to a server later in Settings; everything comes with you.'),
          ],
        ]),
      ),
    );
  }

  Widget _signIn(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 48, 20, 24), children: [
          Text('Tabula', style: serifStyle(40, color: c.accent)),
          const SizedBox(height: 8),
          Text('Sign in to your server', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 6),
          Text('Your server admin creates your account. Use the address, email and password they gave you.',
              style: TextStyle(color: c.inkQuiet, fontSize: 15)),
          const SizedBox(height: 28),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: c.isDark ? c.accent : const Color(0xFF8A2E2A))),
            const SizedBox(height: 12),
          ],
          const Label('Server'),
          const SizedBox(height: 6),
          TextField(
            controller: _server,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'https://tabula.example.com'),
          ),
          const SizedBox(height: 16),
          const Label('Email'),
          const SizedBox(height: 6),
          TextField(
            controller: _email,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
          ),
          const SizedBox(height: 16),
          const Label('Password'),
          const SizedBox(height: 6),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 28),
          PrimaryButton('Sign in', onPressed: _busy ? null : _submit),
          const SizedBox(height: 16),
          TextButton(
            onPressed: _busy ? null : () => setState(() => _form = false),
            child: const Text('No server? Go back and choose Just this phone'),
          ),
        ]),
      ),
    );
  }
}

/// One of the two ways to use Tabula: a big tappable card.
class _Card extends StatelessWidget {
  final String title, text;
  final VoidCallback? onTap;
  const _Card({required this.title, required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: c.ruleStrong)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: serifStyle(24, color: c.ink)),
                const SizedBox(height: 4),
                Text(text, style: TextStyle(color: c.inkQuiet, fontSize: 14, height: 1.35)),
              ]),
            ),
            Icon(Icons.chevron_right, color: c.inkQuiet),
          ]),
        ),
      ),
    );
  }
}
