// Settings groups for the phone: Reading your money (SMS, notifications), Swipe-in handle,
// Privacy (app lock, widget), Review nudge, Assistant.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../data/api.dart';
import '../data/assistant.dart';
import 'theme.dart';
import 'widgets.dart';

Widget _group(BuildContext context, String title, List<Widget> rows) {
  final c = context.tc;
  return Padding(
    padding: const EdgeInsets.only(top: 28),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: serifStyle(26, color: c.ink)),
      const SizedBox(height: 6),
      const DoubleRule(),
      ...rows,
    ]),
  );
}

Widget _row(BuildContext context, String label, Widget trailing, {String? hint}) {
  final c = context.tc;
  return Container(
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
}

class ReadingSection extends ConsumerStatefulWidget {
  const ReadingSection({super.key});
  @override
  ConsumerState<ReadingSection> createState() => _ReadingState();
}

class _ReadingState extends ConsumerState<ReadingSection> {
  bool sms = false, notes = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cap = ref.read(captureProvider);
    final s = await cap.smsOn, n = await cap.notificationsOn;
    if (mounted) {
      setState(() {
        sms = s;
        notes = n;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cap = ref.read(captureProvider);
    return _group(context, 'Reading your money', [
      _row(context, 'Bank and card SMS', Switch(value: sms, onChanged: (v) async {
        await cap.setSms(v);
        await _load();
        ref.read(storeProvider).sync();
      }), hint: 'Only messages that look like payments leave the phone.'),
      _row(context, 'App notifications', Switch(value: notes, onChanged: (v) async {
        await cap.setNotifications(v);
        await _load();
      }), hint: 'GPay, PhonePe, Paytm and bank apps. Android asks you to allow access.'),
    ]);
  }
}

class DeviceSection extends ConsumerWidget {
  const DeviceSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider);
    final device = ref.read(deviceProvider);
    final store = ref.read(storeProvider);
    final native = ref.read(nativeProvider);
    Future<void> setHandle(String v) async {
      if (v != 'off' && !await native.overlayStatus()) {
        await native.requestOverlay();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Allow "Display over other apps", then choose again.')));
        }
        return;
      }
      await s.setPref('handle', v);
      await device.applyHandle(s, store);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _group(context, 'Swipe-in handle', [
        _row(context, 'Show the handle', Segmented<String>(
          options: const [('always', 'Always'), ('trips', 'Trips'), ('off', 'Off')],
          value: s.handleMode,
          onChanged: setHandle,
        ), hint: 'A thin handle on the right edge opens quick add over any app.'),
      ]),
      _group(context, 'Review nudge', [
        _row(context, 'Remind me', Segmented<String>(
          options: const [('off', 'Off'), ('daily', 'Daily'), ('weekly', 'Weekly')],
          value: s.reviewMode,
          onChanged: (v) async {
            await s.setPref('review', v);
            await device.applyReview(s);
          },
        ), hint: '"Anything to add from today?"'),
        if (s.reviewMode != 'off')
          _row(context, 'At', TextButton(
            onPressed: () async {
              final p = s.reviewTime.split(':');
              final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
              if (t == null) return;
              await s.setPref('reviewTime', '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
              await device.applyReview(s);
            },
            child: Text(s.reviewTime),
          )),
        if (s.reviewMode == 'weekly')
          _row(context, 'On', DropdownButton<int>(
            value: s.reviewWeekday,
            underline: const SizedBox(),
            onChanged: (v) async {
              await s.setPref('reviewWeekday', '${v ?? 7}');
              await device.applyReview(s);
            },
            items: [for (final (i, d) in const [(1, 'Monday'), (2, 'Tuesday'), (3, 'Wednesday'), (4, 'Thursday'), (5, 'Friday'), (6, 'Saturday'), (7, 'Sunday')]) DropdownMenuItem(value: i, child: Text(d))],
          )),
      ]),
      _group(context, 'Privacy', [
        _row(context, 'App lock', Switch(value: s.appLock, onChanged: (v) async {
          if (v && !await device.canLock()) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Set a screen lock on this phone first.')));
            return;
          }
          if (v && !await device.unlock()) return;
          await s.setPref('appLock', v ? '1' : '0');
        }), hint: 'Fingerprint or the phone PIN.'),
        if (s.appLock)
          _row(context, 'Lock after', DropdownButton<int>(
            value: s.lockMinutes,
            underline: const SizedBox(),
            onChanged: (v) => s.setPref('lockMinutes', '${v ?? 1}'),
            items: const [DropdownMenuItem(value: 0, child: Text('Right away')), DropdownMenuItem(value: 1, child: Text('1 minute')), DropdownMenuItem(value: 5, child: Text('5 minutes')), DropdownMenuItem(value: 30, child: Text('30 minutes'))],
          )),
        _row(context, 'Hide amounts on widgets', Switch(value: s.hideWidgetAmounts, onChanged: (v) async {
          await s.setPref('hideWidget', v ? '1' : '0');
          await device.updateWidget(s, store);
        })),
        _row(context, 'Hide amounts', Switch(value: s.hideAmounts, onChanged: (_) => s.toggleHideAmounts())),
      ]),
    ]);
  }
}

class AssistantSection extends ConsumerStatefulWidget {
  const AssistantSection({super.key});
  @override
  ConsumerState<AssistantSection> createState() => _AssistantState();
}

class _AssistantState extends ConsumerState<AssistantSection> {
  bool? hasKey;

  @override
  void initState() {
    super.initState();
    if (ref.read(storeProvider).localOnly) {
      LocalAssistant.hasKey().then((v) {
        if (mounted) setState(() => hasKey = v);
      });
      return;
    }
    ref.read(apiProvider).call('/assistant').then((r) {
      if (mounted) setState(() => hasKey = r['has_key'] == true);
    }).catchError((_) {});
  }

  /// Model: a few presets, the current custom one, or "Type any model name".
  Future<void> _pickModel(BuildContext context, String? current, void Function(Map<String, dynamic>) set) async {
    const custom = '__custom__';
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final (id, label) in assistantModelPresets)
            ListTile(
              title: Text(label),
              subtitle: Text(id),
              trailing: (current ?? defaultAssistantModel) == id ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, id),
            ),
          if (current != null && current.isNotEmpty && !assistantModelPresets.any((p) => p.$1 == current))
            ListTile(title: Text(current), subtitle: const Text('Your model'), trailing: const Icon(Icons.check), onTap: () => Navigator.pop(ctx, current)),
          ListTile(title: const Text('Type any model name'), subtitle: const Text('Any OpenRouter model id'), onTap: () => Navigator.pop(ctx, custom)),
        ]),
      ),
    );
    if (picked == null || !context.mounted) return;
    if (picked != custom) return set({'assistant_model': picked});
    final ctl = TextEditingController(text: current ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Model name'),
        content: TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'provider/model, e.g. $defaultAssistantModel')),
        actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
      ),
    );
    if (ok == true) set({'assistant_model': ctl.text.trim().isEmpty ? null : ctl.text.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeProvider);
    final s = store.settings!;
    void set(Map<String, dynamic> f) => store.write([('settings', {'id': 'main', ...f})]);
    return _group(context, 'Assistant', [
      _row(context, 'On', Switch(value: s.assistantOn == true, onChanged: (v) => set({'assistant_on': v})), hint: 'Off removes every AI feature.'),
      if (s.assistantOn == true) ...[
        _row(context, 'OpenRouter key', TextButton(
          onPressed: () async {
            final ctl = TextEditingController();
            final ok = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: const Text('OpenRouter key'),
                content: TextField(controller: ctl, obscureText: true, decoration: const InputDecoration(hintText: 'sk-or-… (empty removes it)')),
                actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
              ),
            );
            if (ok != true) return;
            if (store.localOnly) {
              await LocalAssistant.setKey(ctl.text);
              final v = await LocalAssistant.hasKey();
              if (mounted) setState(() => hasKey = v);
              return;
            }
            try {
              final r = await ref.read(apiProvider).call('/assistant/key', method: 'PUT', body: {'key': ctl.text.trim()});
              setState(() => hasKey = r['has_key'] == true);
            } on ApiError catch (e) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
            }
          },
          child: Text(hasKey == true ? 'Saved · change' : 'Add'),
        ), hint: store.localOnly ? 'Kept only on this phone, never synced.' : 'Stored encrypted on the server, never on the phone.'),
        _row(context, 'Model', TextButton(
          onPressed: () => _pickModel(context, s.assistantModel, set),
          child: Text(_modelLabel(s.assistantModel)),
        ), hint: 'Presets or any OpenRouter model name.'),
        _row(context, 'What it may see', DropdownButton<String>(
          value: s.assistantScope ?? 'totals',
          underline: const SizedBox(),
          onChanged: (v) => set({'assistant_scope': v}),
          items: const [DropdownMenuItem(value: 'totals', child: Text('Totals')), DropdownMenuItem(value: 'merchants', child: Text('+ merchants')), DropdownMenuItem(value: 'everything', child: Text('Everything'))],
        )),
        _row(context, 'Chat bubble', Switch(value: s.assistantBubble != false, onChanged: (v) => set({'assistant_bubble': v}))),
      ],
    ]);
  }
}

String _modelLabel(String? id) {
  final m = (id == null || id.isEmpty) ? defaultAssistantModel : id;
  for (final (pid, label) in assistantModelPresets) {
    if (pid == m) return label;
  }
  return m.length > 24 ? '${m.substring(0, 24)}…' : m;
}

/// A small chat sheet with the assistant (through the server, or straight to OpenRouter in private mode).
Future<void> showAssistant(BuildContext context, WidgetRef ref) async {
  final msgs = <Map<String, String>>[];
  final ctl = TextEditingController();
  var busy = false;
  // This chat's level; starts at the saved one.
  var level = ref.read(storeProvider).settings?.assistantScope ?? 'totals';
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final c = ctx.tc;
      Future<void> send() async {
        if (ctl.text.trim().isEmpty || busy) return;
        msgs.add({'role': 'user', 'content': ctl.text.trim()});
        ctl.clear();
        setS(() => busy = true);
        try {
          final store = ref.read(storeProvider);
          if (store.localOnly) {
            msgs.add({'role': 'assistant', 'content': await LocalAssistant.chat(store, msgs, scope: level)});
          } else {
            final r = await ref.read(apiProvider).call('/assistant/chat', body: {'messages': msgs, 'scope': level});
            msgs.add({'role': 'assistant', 'content': r['reply'] as String? ?? ''});
          }
        } on ApiError catch (e) {
          msgs.add({'role': 'assistant', 'content': e.message});
        }
        setS(() => busy = false);
      }

      return Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + MediaQuery.of(ctx).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.7,
          child: Column(children: [
            Row(children: [
              Text('This chat sees ', style: TextStyle(color: c.inkQuiet)),
              const SizedBox(width: 6),
              Expanded(
                child: Segmented<String>(
                  options: const [('totals', 'Totals'), ('merchants', '+ Merchants'), ('everything', 'Everything')],
                  value: level,
                  onChanged: (v) => setS(() => level = v),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(children: [
                if (msgs.isEmpty) Text('Ask about your month, what is free to spend, or for a reminder to a late client.', style: TextStyle(color: c.inkQuiet)),
                for (final m in msgs)
                  Align(
                    alignment: m['role'] == 'user' ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: m['role'] == 'user' ? c.surface2 : c.surface, borderRadius: BorderRadius.circular(12)),
                      child: Text(m['content']!),
                    ),
                  ),
                if (busy) Text('…', style: TextStyle(color: c.inkQuiet)),
              ]),
            ),
            Row(children: [
              Expanded(child: TextField(controller: ctl, onSubmitted: (_) => send(), decoration: const InputDecoration(hintText: 'Ask'))),
              IconButton(onPressed: send, icon: Icon(Icons.send, color: c.accent)),
            ]),
          ]),
        ),
      );
    }),
  );
}
