import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/session.dart';
import '../theme.dart';
import '../settings_more.dart';
import '../widgets.dart';
import 'backup.dart';
import 'onboarding.dart' show monthNames;

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final session = ref.watch(sessionProvider);
    final s = store.settings!;
    void set(Map<String, dynamic> f) => store.write([('settings', {'id': 'main', ...f})]);

    Widget group(String title, List<Widget> rows) => Padding(
          padding: const EdgeInsets.only(top: 28),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: serifStyle(26, color: c.ink)),
            const SizedBox(height: 6),
            const DoubleRule(),
            ...rows,
          ]),
        );
    Widget row(String label, Widget trailing, {String? hint}) => Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: const TextStyle(fontSize: 15)),
                if (hint != null) Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
              ]),
            ),
            trailing,
          ]),
        );
    DropdownButton<T> dd<T>(T value, List<(T, String)> items, ValueChanged<T?> on) => DropdownButton<T>(
          value: value,
          underline: const SizedBox(),
          onChanged: on,
          items: [for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l))],
        );

    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, elevation: 0, scrolledUnderElevation: 0),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Settings', style: serifStyle(36, color: c.ink)),
        group('Quick add', [
          row('Default account',
              dd<String?>(s.defaultAccountId, [(null, 'Last used'), for (final a in store.accounts) (a.id, a.name)],
                  (v) => set({'default_account_id': v}))),
        ]),
        group('Money', [
          row('Base currency', Text(s.baseCurrency, style: monoStyle(15, color: c.inkQuiet)),
              hint: 'Old entries keep their own currency and rate.'),
          row('Digit grouping',
              Segmented<String>(
                options: const [('indian', '12,50,000'), ('international', '1,250,000')],
                value: s.grouping,
                onChanged: (v) => set({'grouping': v}),
              )),
          row('Your UPI id', TextButton(
            onPressed: () async {
              final ctl = TextEditingController(text: s.upiId);
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  title: const Text('Your UPI id'),
                  content: TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'name@okaxis')),
                  actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
                ),
              );
              if (ok == true) set({'upi_id': ctl.text.trim().isEmpty ? null : ctl.text.trim()});
            },
            child: Text(s.upiId ?? 'Add'),
          ), hint: 'Goes into "pay me" links you send friends.'),
          row('Financial year starts',
              dd<int>(s.fyStartMonth, [for (var i = 1; i <= 12; i++) (i, monthNames[i - 1])], (v) => set({'fy_start_month': v}))),
        ]),
        group('Sync with friends', [
          row('Your name', TextButton(
            onPressed: () async {
              final v = await _askText(context, 'Your name', session.myName ?? '', 'Asha', 'What friends see on bills you send.');
              if (v != null) await session.setPref('myName', v);
            },
            child: Text(session.myName ?? 'Add'),
          ), hint: 'On bills you send by tap, QR or link.'),
          if (session.private)
            row('Link address', TextButton(
              onPressed: () async {
                final v = await _askText(context, 'Link address', session.syncHost, defaultSyncHost,
                    'Links open this site’s page when the friend has no Tabula. The bill stays in the link; it is never sent to the site.');
                if (v != null) await session.setPref('syncHost', v);
              },
              child: Text(Uri.tryParse(session.syncHost)?.host ?? session.syncHost),
            ), hint: 'Where sync links point.')
          else
            row('Link address', Text(Uri.tryParse(ref.read(apiProvider).baseUrl ?? '')?.host ?? '—', style: TextStyle(color: c.inkQuiet)),
                hint: 'Your server; links open its page.'),
        ]),
        const ReadingSection(),
        const DeviceSection(),
        const AssistantSection(),
        group('What Tabula is for', [
          row('Mode',
              Segmented<String>(
                options: const [('full', 'Everything'), ('splits', 'Splits')],
                value: s.mode == 'splits' ? 'splits' : 'full',
                onChanged: (v) => set({'mode': v}),
              ),
              hint: s.mode == 'splits' ? 'Trips and splitting with friends only.' : 'Free to spend, Lineup, loans, savings, and splits.'),
        ]),
        group('Feedback', [
          row('Vibration', Switch(value: session.vibrate, onChanged: (v) => session.setPref('vibrate', v ? '1' : '0')),
              hint: 'A small tap on keys, sheets and saves.'),
          row('Sound', Switch(value: session.sound, onChanged: (v) => session.setPref('sound', v ? '1' : '0')),
              hint: 'A soft click when something is saved.'),
        ]),
        group('Look', [
          row('Theme',
              dd<ThemeChoice>(session.theme, const [
                (ThemeChoice.auto, 'Note · auto'),
                (ThemeChoice.note, 'Note'),
                (ThemeChoice.vault, 'Vault'),
                (ThemeChoice.passbook, 'Passbook'),
              ], (v) => session.setTheme(v ?? ThemeChoice.auto))),
        ]),
        group(session.private ? 'Your data' : 'Account', [
          row('Where your data lives',
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DataHomeScreen())),
                child: Text(session.private ? 'Just this phone' : 'Your server'),
              ),
              hint: session.private ? 'Move to a server any time.' : 'Move to just this phone any time.'),
          row('Backup',
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupScreen())),
                child: const Text('Back up now'),
              ),
              hint: lastBackupLine(session)),
          if (session.private && !session.appLock)
            row('App lock', Switch(value: false, onChanged: (_) async {
              final device = ref.read(deviceProvider);
              if (!await device.canLock()) {
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Set a screen lock on this phone first.')));
                return;
              }
              if (await device.unlock()) await session.setPref('appLock', '1');
            }), hint: 'Recommended: your money lives only on this phone.'),
          if (!session.private) ...[
          row('Signed in as', Text(session.email ?? '—', style: TextStyle(color: c.inkQuiet))),
          row(
            'Sync',
            TextButton(onPressed: store.sync, child: const Text('Sync now')),
            hint: store.syncError ??
                (store.lastSynced == null ? 'Not synced yet' : 'Last synced ${TimeOfDay.fromDateTime(store.lastSynced!).format(context)}'),
          ),
          row('Sign out', TextButton(
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  title: const Text('Sign out?'),
                  content: const Text('This phone’s copy is removed. Anything not yet synced is lost.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                    TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sign out')),
                  ],
                ),
              );
              if (ok == true && context.mounted) {
                Navigator.of(context).popUntil((r) => r.isFirst);
                await session.signOut();
              }
            },
            child: const Text('Sign out'),
          )),
          ],
        ]),
      ]),
    );
  }
}

Future<String?> _askText(BuildContext context, String title, String initial, String hint, String text) async {
  final ctl = TextEditingController(text: initial);
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(text),
        const SizedBox(height: 10),
        TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
      ],
    ),
  );
  return ok == true ? ctl.text.trim() : null;
}
