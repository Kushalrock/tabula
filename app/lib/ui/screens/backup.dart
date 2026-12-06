// Settings → Backup (Back up now, Restore from file) and Settings → Where your data lives (switching between
// "Just this phone" and a server with a guided export → sign in / switch → import). File format and
// encryption: lib/data/backup.dart.

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../app.dart';
import '../../data/api.dart';
import '../../data/backup.dart';
import '../../data/session.dart';
import '../theme.dart';
import '../widgets.dart';

const _secure = FlutterSecureStorage();
const _passwordKey = 'backup.password';

void _say(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// Asks for a password. `confirm`: a new password, typed twice, with "Remember on this phone".
Future<({String password, bool remember})?> _askPassword(BuildContext context, {required bool confirm, String? title}) {
  final a = TextEditingController(), b = TextEditingController();
  var remember = true;
  String? error;
  return showDialog<({String password, bool remember})>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(title ?? (confirm ? 'Pick a backup password' : 'Backup password')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (confirm)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('The file is locked with it. Without it nobody, you included, can open the backup.'),
            ),
          TextField(controller: a, obscureText: true, autofocus: true, decoration: const InputDecoration(hintText: 'Password')),
          if (confirm) TextField(controller: b, obscureText: true, decoration: const InputDecoration(hintText: 'Again')),
          if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Color(0xFF8A2E2A)))),
          if (confirm)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: remember,
              onChanged: (v) => set(() => remember = v ?? true),
              title: const Text('Remember on this phone'),
              subtitle: const Text('Weekly backups then take one tap.'),
            ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              if (a.text.length < 8) return set(() => error = 'Use at least 8 characters.');
              if (confirm && a.text != b.text) return set(() => error = 'The two passwords are different.');
              Navigator.pop(d, (password: a.text, remember: remember));
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

/// Saves bytes where the user picks (Android document picker: Drive, Downloads…). False when cancelled.
Future<bool> _save(String name, Uint8List bytes) async {
  final uri = await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: 'application/json');
  return uri != null;
}

/// Encrypted backup of everything on this phone, saved where the user picks.
Future<bool> backUpNow(BuildContext context, WidgetRef ref) async {
  var password = await _secure.read(key: _passwordKey);
  if (password == null) {
    if (!context.mounted) return false;
    final p = await _askPassword(context, confirm: true);
    if (p == null) return false;
    password = p.password;
    if (p.remember) await _secure.write(key: _passwordKey, value: password);
  }
  final bytes = await encryptBackup(exportJson(ref.read(storeProvider)), password);
  if (!await _save(backupFileName(encrypted: true), bytes)) return false;
  final session = ref.read(sessionProvider);
  await session.setPref('lastBackup', DateTime.now().toUtc().toIso8601String());
  await ref.read(deviceProvider).applyBackupReminder(session);
  if (context.mounted) _say(context, 'Backup saved.');
  return true;
}

/// Picks a backup or export file and returns its records (asking for the password if it is locked).
/// Null when cancelled; shows the problem and returns null when the file can't be read.
Future<Map<String, List<Map<String, dynamic>>>?> pickRecords(BuildContext context) async {
  final files = await FilePicker.pickFiles();
  if (files.isEmpty) return null;
  try {
    var file = readFile(await files.first.readAsBytes());
    if (isEncrypted(file)) {
      final saved = await _secure.read(key: _passwordKey);
      Map<String, dynamic>? open;
      if (saved != null) {
        try {
          open = await decryptBackup(file, saved);
        } on BackupError {
          open = null;
        }
      }
      while (open == null) {
        if (!context.mounted) return null;
        final p = await _askPassword(context, confirm: false);
        if (p == null) return null;
        try {
          open = await decryptBackup(file, p.password);
        } on BackupError catch (e) {
          if (context.mounted) _say(context, e.message);
        }
      }
      file = open;
    }
    return recordsOf(file);
  } on BackupError catch (e) {
    if (context.mounted) _say(context, e.message);
    return null;
  }
}

int _count(Map<String, List<Map<String, dynamic>>> r) => r.values.fold(0, (a, l) => a + l.length);

/// Restore from file: merges by id, newer wins, never duplicates. True when something was merged.
Future<bool> restoreFromFile(BuildContext context, WidgetRef ref, {bool ask = true}) async {
  final records = await pickRecords(context);
  if (records == null || !context.mounted) return false;
  if (ask) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Restore this file?'),
        content: Text('${_count(records)} records. Where this phone has a newer copy it keeps it; nothing is duplicated.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Restore')),
        ],
      ),
    );
    if (ok != true) return false;
  }
  final r = await ref.read(storeProvider).merge(records);
  if (context.mounted) _say(context, 'Restored: ${r.added} new, ${r.updated} updated.');
  return r.added + r.updated > 0;
}

Widget _sentence(BuildContext context, String title, String line) {
  final c = context.tc;
  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: serifStyle(36, color: c.ink)),
    const SizedBox(height: 6),
    Text(line, style: TextStyle(color: c.inkQuiet, fontSize: 15)),
    const SizedBox(height: 20),
  ]);
}

String lastBackupLine(Session s) {
  final at = DateTime.tryParse(s.lastBackup ?? '')?.toLocal();
  if (at == null) return 'No backup yet.';
  final days = DateTime.now().difference(at).inDays;
  return days == 0 ? 'Last backup today.' : 'Last backup $days ${days == 1 ? 'day' : 'days'} ago.';
}

class BackupScreen extends ConsumerStatefulWidget {
  /// Opened from the weekly reminder: start Back up now straight away.
  final bool start;
  const BackupScreen({super.key, this.start = false});
  @override
  ConsumerState<BackupScreen> createState() => _BackupState();
}

class _BackupState extends ConsumerState<BackupScreen> {
  bool _busy = false;
  bool _remembered = false;

  @override
  void initState() {
    super.initState();
    _secure.read(key: _passwordKey).then((v) {
      if (mounted) setState(() => _remembered = v != null);
    });
    if (widget.start) WidgetsBinding.instance.addPostFrameCallback((_) => _run(() => backUpNow(context, ref)));
  }

  Future<void> _run(Future<Object?> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } finally {
      final v = await _secure.read(key: _passwordKey);
      if (mounted) {
        setState(() {
          _busy = false;
          _remembered = v != null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, elevation: 0, scrolledUnderElevation: 0),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        _sentence(context, 'Backup', 'One file with everything, locked with a password you pick. ${lastBackupLine(session)}'),
        PrimaryButton(_busy ? 'Working…' : 'Back up now', onPressed: _busy ? null : () => _run(() => backUpNow(context, ref))),
        const SizedBox(height: 8),
        Text('Save it to Drive or Downloads.${session.private ? ' A reminder comes once a week.' : ''}',
            style: TextStyle(color: c.inkQuiet, fontSize: 13)),
        const SizedBox(height: 20),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _busy ? null : () => _run(() => restoreFromFile(context, ref)),
          child: const Text('Restore from file'),
        ),
        const SizedBox(height: 8),
        Text('Backups and exports both work. Newer copies win; nothing is duplicated.', style: TextStyle(color: c.inkQuiet, fontSize: 13)),
        if (_remembered) ...[
          const SizedBox(height: 20),
          TextButton(
            onPressed: () async {
              await _secure.delete(key: _passwordKey);
              setState(() => _remembered = false);
              if (context.mounted) _say(context, 'Forgotten. The next backup asks for a password.');
            },
            child: const Text('Forget the saved backup password'),
          ),
        ],
      ]),
    );
  }
}

// ---- Where your data lives -------------------------------------------------------------------

class DataHomeScreen extends ConsumerStatefulWidget {
  const DataHomeScreen({super.key});
  @override
  ConsumerState<DataHomeScreen> createState() => _DataHomeState();
}

class _DataHomeState extends ConsumerState<DataHomeScreen> {
  /// Which way we're moving, fixed when the screen opens.
  late final bool _toServer = ref.read(sessionProvider).private;
  int _step = 0;
  bool _busy = false;
  String? _error;
  Map<String, List<Map<String, dynamic>>>? _records;

  final _server = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _newPassword = TextEditingController();

  @override
  void initState() {
    super.initState();
    _server.text = ref.read(apiProvider).baseUrl ?? '';
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await job();
    } on ApiError catch (e) {
      _error = e.message;
    } on BackupError catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Step 1, both ways: everything on this phone as the export JSON, kept here and saved as a file.
  Future<void> _export() => _run(() async {
        final store = ref.read(storeProvider);
        if (!_toServer) await store.sync(); // push anything not yet on the server first; fine if offline
        final export = exportJson(store);
        final bytes = Uint8List.fromList(utf8.encode(jsonEncode(export)));
        if (!await _save(backupFileName(encrypted: false), bytes)) return;
        _records = recordsOf(export);
        setState(() => _step = 1);
      });

  Future<void> _signIn() => _run(() async {
        final session = ref.read(sessionProvider);
        await session.signIn(_server.text, _email.text, _password.text);
        await ref.read(deviceProvider).applyBackupReminder(session); // no weekly nudge with a server
        if (session.state == SessionState.signedIn) setState(() => _step = 2);
      });

  Future<void> _setPassword() => _run(() async {
        if (_newPassword.text.length < 12) throw BackupError('Use at least 12 characters.');
        await ref.read(sessionProvider).changePassword(_password.text, _newPassword.text);
        setState(() => _step = 2);
      });

  Future<void> _goPrivate() => _run(() async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('Switch to just this phone?'),
            content: const Text('This phone forgets the account and its copy. Nothing on the server changes. Next, you import the export.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Switch')),
            ],
          ),
        );
        if (ok != true) return;
        final session = ref.read(sessionProvider);
        await session.goPrivate();
        await ref.read(deviceProvider).applyBackupReminder(session);
        setState(() => _step = 2);
      });

  Future<void> _import() => _run(() async {
        final records = _records ?? (mounted ? await pickRecords(context) : null);
        if (records == null) return;
        if (_toServer) {
          // Upload in slices; the server merges by id (newer wins), so a retry never duplicates.
          final api = ref.read(apiProvider);
          final flat = [for (final MapEntry(:key, :value) in records.entries) for (final r in value) (key, r)];
          for (var i = 0; i < flat.length; i += 2000) {
            final slice = <String, List<Map<String, dynamic>>>{};
            for (final (e, r) in flat.sublist(i, (i + 2000).clamp(0, flat.length))) {
              (slice[e] ??= []).add(r);
            }
            await api.call('/import', body: {'app': backupApp, 'v': backupVersion, 'entities': slice});
          }
          await ref.read(storeProvider).sync();
        } else {
          await ref.read(storeProvider).merge(records);
        }
        setState(() => _step = 3);
      });

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final session = ref.watch(sessionProvider);
    Widget step(int n, String title, String hint, Widget action) {
      final done = _step > n, now = _step == n;
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${n + 1}. $title${done ? '  ✓' : ''}', style: TextStyle(fontSize: 17, color: now || done ? c.ink : c.inkQuiet)),
          const SizedBox(height: 4),
          Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 13)),
          if (now) ...[const SizedBox(height: 12), action],
        ]),
      );
    }

    Widget field(String label, TextEditingController ctl, {bool secret = false, TextInputType? type}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Label(label),
            const SizedBox(height: 6),
            TextField(controller: ctl, obscureText: secret, autocorrect: false, keyboardType: type),
          ]),
        );

    final steps = _toServer
        ? [
            step(0, 'Export everything', 'Saves one file with every record (not locked; delete it once you are done).',
                PrimaryButton(_busy ? 'Working…' : 'Export everything', onPressed: _busy ? null : _export)),
            step(1, 'Sign in', 'Your server address, email and password.', Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (session.state == SessionState.mustChangePassword) ...[
                field('New password (12+ characters)', _newPassword, secret: true),
                PrimaryButton(_busy ? 'Working…' : 'Save password', onPressed: _busy ? null : _setPassword),
              ] else ...[
                field('Server', _server, type: TextInputType.url),
                field('Email', _email, type: TextInputType.emailAddress),
                field('Password', _password, secret: true),
                PrimaryButton(_busy ? 'Working…' : 'Sign in', onPressed: _busy ? null : _signIn),
              ],
            ])),
            step(2, 'Import', 'Uploads the file to your server. Importing twice never duplicates.',
                PrimaryButton(_busy ? 'Working…' : (_records == null ? 'Pick the file and import' : 'Import'), onPressed: _busy ? null : _import)),
          ]
        : [
            step(0, 'Export everything', 'Syncs once more, then saves one file with every record (not locked).',
                PrimaryButton(_busy ? 'Working…' : 'Export everything', onPressed: _busy ? null : _export)),
            step(1, 'Switch to just this phone', 'Forgets the account on this phone. Nothing on the server changes.',
                PrimaryButton(_busy ? 'Working…' : 'Switch', onPressed: _busy ? null : _goPrivate)),
            step(2, 'Import', 'Puts the export into this phone. Importing twice never duplicates.',
                PrimaryButton(_busy ? 'Working…' : (_records == null ? 'Pick the file and import' : 'Import'), onPressed: _busy ? null : _import)),
          ];

    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, elevation: 0, scrolledUnderElevation: 0),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        _sentence(
          context,
          'Where your data lives',
          _toServer
              ? 'Now: just this phone. Moving to your server takes three steps.'
              : 'Now: your server${session.email == null ? '' : ' (${session.email})'}. Moving to just this phone takes three steps.',
        ),
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: c.isDark ? c.accent : const Color(0xFF8A2E2A))),
          const SizedBox(height: 8),
        ],
        const DoubleRule(),
        ...steps,
        if (_step == 3) ...[
          const SizedBox(height: 20),
          Text(_toServer ? 'Done. This phone now syncs with your server.' : 'Done. Everything now lives on this phone only.',
              style: serifStyle(22, color: c.ink)),
          const SizedBox(height: 12),
          PrimaryButton('Finish', onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst)),
        ],
        if (!_toServer) ...[
          const SizedBox(height: 20),
          Text('Without a server there is no website, no second device and no automatic friend mirroring.',
              style: TextStyle(color: c.inkQuiet, fontSize: 13)),
        ],
      ]),
    );
  }
}
