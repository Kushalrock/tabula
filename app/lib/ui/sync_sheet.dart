// "Sync with a friend nearby": one sheet, two ways (NFC tap, QR), both directions (Send / Receive), plus
// "Send link instead" through the share sheet. And the confirm sheet for anything received:
// "Add Goa dinner from Asha? You owe ₹2,759". Works in private and server mode; no internet needed for tap.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zxing/scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../data/feel.dart';
import '../shared/money.dart';
import '../shared/syncpayload.dart';
import 'theme.dart';
import 'widgets.dart';

enum _Way { nfc, qr }

/// Opens the sync sheet. With a payload it starts on Send; without, on Receive.
Future<void> showSyncSheet(BuildContext context, {Map<String, dynamic>? payload, String? title}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final session = container.read(sessionProvider);
  if (payload != null && session.myName == null && session.email == null) {
    // Private mode has no account name: ask once what friends should see.
    final name = await _askName(context);
    if (name == null || !context.mounted) return;
    await session.setPref('myName', name);
    (payload['from'] as Map)['name'] = name;
    for (final it in (payload['items'] as List).cast<Map>()) {
      for (final s in ((it['sh'] as List?) ?? const []).cast<Map>()) {
        if (s['f'] == 1) s['n'] = name;
      }
    }
  }
  if (payload != null) await container.read(billSyncProvider).markSent(payload);
  if (!context.mounted) return;
  final received = await showSheet<String>(context, (_) => _SyncSheet(payload: payload, title: title));
  final ctx = navigatorKey.currentContext;
  if (received != null && ctx != null && ctx.mounted) await receiveSync(ctx, received);
}

Future<String?> _askName(BuildContext context) async {
  final ctl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Your name'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('So friends know who sent it. Asked once.'),
        const SizedBox(height: 10),
        TextField(controller: ctl, autofocus: true, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(hintText: 'Asha')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
    ),
  );
  final v = ctl.text.trim();
  return ok == true && v.isNotEmpty ? v : null;
}

/// After a save: a quiet snack offering to send the change to the friend(s) it is shared with.
void offerSend(ScaffoldMessengerState messenger, String message, Map<String, dynamic>? payload, {String action = 'Send update', VoidCallback? undo}) {
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Row(children: [
        Expanded(child: Text(message)),
        if (payload != null)
          TextButton(
            onPressed: () {
              messenger.hideCurrentSnackBar();
              final ctx = navigatorKey.currentContext;
              if (ctx != null) showSyncSheet(ctx, payload: payload);
            },
            child: Text(action),
          ),
      ]),
      action: undo == null ? null : SnackBarAction(label: 'Undo', onPressed: undo),
    ));
}

class _SyncSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic>? payload;
  final String? title;
  const _SyncSheet({this.payload, this.title});
  @override
  ConsumerState<_SyncSheet> createState() => _SyncSheetState();
}

class _SyncSheetState extends ConsumerState<_SyncSheet> with WidgetsBindingObserver {
  late bool _sending = widget.payload != null;
  _Way _way = _Way.nfc;
  String _nfc = 'none';
  bool _failedTap = false;
  bool _done = false;
  StreamSubscription<String?>? _reads;
  // QR scanning uses zxing-cpp (flutter_zxing, MIT): no Google ML Kit, no Play services, fine with GPL-3.0.
  late final ScannerController _scanner = ScannerController(formats: {BarcodeFormat.qrCode});
  String? _link;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final p = widget.payload;
    if (p != null) _link = ref.read(billSyncProvider).link(p);
    _reads = ref.read(nativeProvider).nfcReads.listen(_onRead);
    ref.read(nativeProvider).nfcStatus().then((s) {
      if (!mounted) return;
      setState(() {
        _nfc = s;
        // No NFC (or no card mode for sending): QR always works.
        if (s == 'none' || (s == 'readonly' && _sending)) _way = _Way.qr;
      });
      _arm();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // NFC stops when the app leaves the screen (MainActivity.onPause); start it again on return.
    if (s == AppLifecycleState.resumed) {
      ref.read(nativeProvider).nfcStatus().then((v) {
        if (mounted) setState(() => _nfc = v);
        _arm();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reads?.cancel();
    ref.read(nativeProvider).nfcStop();
    _scanner.dispose();
    super.dispose();
  }

  bool get _canSendNfc => _nfc == 'on';
  bool get _canReadNfc => _nfc == 'on' || _nfc == 'readonly';

  Future<void> _arm() async {
    final native = ref.read(nativeProvider);
    await native.nfcStop();
    if (!mounted || _way != _Way.nfc || _done) return;
    if (_sending && _canSendNfc && _link != null) await native.nfcSend(_link!);
    if (!_sending && _canReadNfc) await native.nfcReceive();
  }

  void _onRead(String? text) {
    if (!mounted || _sending || _done) return;
    if (text == null || payloadFromLink(text) == null && decodeSync(text) == null) {
      setState(() => _failedTap = true);
      return;
    }
    _finish(text);
  }

  void _finish(String text) {
    if (_done) return;
    _done = true;
    Feel.saved();
    Navigator.pop(context, text);
  }

  void _set({bool? sending, _Way? way}) {
    setState(() {
      _sending = sending ?? _sending;
      _way = way ?? _way;
      _failedTap = false;
    });
    Feel.tap();
    _arm();
  }

  Future<void> _shareLink() async {
    final p = widget.payload;
    if (p == null) return;
    Feel.open();
    await SharePlus.instance.share(ShareParams(text: ref.read(billSyncProvider).shareText(p)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final sync = ref.read(billSyncProvider);
    final p = widget.payload;
    final what = p == null ? null : (widget.title ?? sync.describeSend(p));
    // QR capacity (byte mode, low error correction) is about 2,900 characters.
    final qrTooBig = (_link?.length ?? 0) > 2800;

    Widget body;
    if (_way == _Way.nfc) {
      final off = _nfc == 'off';
      final cant = _sending ? !_canSendNfc : !_canReadNfc;
      body = Column(children: [
        const SizedBox(height: 18),
        Icon(Icons.contactless_outlined, size: 64, color: cant ? c.inkQuiet : c.accent),
        const SizedBox(height: 14),
        Text(
          off
              ? 'NFC is off on this phone.'
              : cant
                  ? (_sending ? 'This phone can\'t send by tap. Use QR.' : 'This phone has no NFC. Use QR.')
                  : _sending
                      ? 'Hold the backs of your phones together.'
                      : (_failedTap ? 'Didn\'t catch that. Hold them together a moment longer.' : 'Hold the backs of your phones together.'),
          textAlign: TextAlign.center,
          style: serifStyle(22, color: c.ink),
        ),
        const SizedBox(height: 6),
        if (!cant)
          Text(_sending ? 'On their phone: Sync with a friend nearby › Receive › Tap.' : 'On their phone: Send › Tap.',
              textAlign: TextAlign.center, style: TextStyle(color: c.inkQuiet)),
        if (off) ...[
          const SizedBox(height: 10),
          TextButton(onPressed: () => ref.read(nativeProvider).openNfcSettings(), child: const Text('Turn on NFC')),
        ],
        const SizedBox(height: 18),
      ]);
    } else if (_sending) {
      body = Column(children: [
        const SizedBox(height: 10),
        if (qrTooBig)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Text('Too much for one QR code. Tap phones or send the link.', textAlign: TextAlign.center, style: serifStyle(20, color: c.ink)),
          )
        else
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
            child: QrImageView(data: _link ?? '', size: 240, errorCorrectionLevel: QrErrorCorrectLevel.L, backgroundColor: Colors.white),
          ),
        const SizedBox(height: 10),
        Text('They scan it in Tabula (Receive › QR), or with any camera to see it.', textAlign: TextAlign.center, style: TextStyle(color: c.inkQuiet)),
        const SizedBox(height: 10),
      ]);
    } else {
      body = Column(children: [
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: 260,
            child: BarcodeScanner(
              controller: _scanner,
              template: const ScannerTemplate.minimal(),
              onDetect: (capture) {
                final v = capture.barcode.text;
                if (v.isNotEmpty && (payloadFromLink(v) != null || decodeSync(v) != null)) _finish(v);
              },
              errorBuilder: (ctx, err) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Camera not available. Allow camera for Tabula in Settings.', textAlign: TextAlign.center, style: TextStyle(color: c.inkQuiet)),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text('Point at the QR on their phone.', style: TextStyle(color: c.inkQuiet)),
        const SizedBox(height: 10),
      ]);
    }

    return SheetBody(children: [
      Text('Sync with a friend nearby', style: serifStyle(28, color: c.ink)),
      if (what != null) ...[
        const SizedBox(height: 2),
        Text(what, style: TextStyle(color: c.inkQuiet)),
      ],
      const SizedBox(height: 14),
      Wrap(spacing: 10, runSpacing: 10, children: [
        if (p != null) Segmented<bool>(options: const [(true, 'Send'), (false, 'Receive')], value: _sending, onChanged: (v) => _set(sending: v)),
        Segmented<_Way>(options: const [(_Way.nfc, 'Tap'), (_Way.qr, 'QR')], value: _way, onChanged: (v) => _set(way: v)),
      ]),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: KeyedSubtree(key: ValueKey('$_sending$_way'), child: body),
      ),
      if (p != null && _sending) OutlinedButton(
        onPressed: _shareLink,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: const StadiumBorder()),
        child: const Text('Send link instead'),
      ),
    ]);
  }
}

/// Anything received (a link opened, a tap, a scan): decode, ask once if unclear who I am, then confirm.
Future<void> receiveSync(BuildContext context, String text) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final sync = container.read(billSyncProvider);
  final session = container.read(sessionProvider);
  final messenger = ScaffoldMessenger.of(context);
  void say(String s) => messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(s)));
  final payload = decodeSync(text);
  if (payload == null) return say('That isn\'t a Tabula bill.');
  if (container.read(storeProvider).settings?.onboarded != true) return say('Finish setting up Tabula first, then open the link again.');
  var r = sync.preview(payload);
  final from = (payload['from'] as Map)['name'] as String? ?? 'A friend';
  if (r.needMe != null) {
    final who = await showSheet<String>(context, (ctx) {
      final c = ctx.tc;
      return SheetBody(children: [
        Text('Which one is you?', style: serifStyle(28, color: c.ink)),
        const SizedBox(height: 4),
        Text('On $from\'s bill. Asked once.', style: TextStyle(color: c.inkQuiet)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final n in r.needMe!) PillChip(n, onTap: () => Navigator.pop(ctx, n))]),
      ]);
    });
    if (who == null) return;
    if (session.myName == null) await session.setPref('myName', who);
    r = sync.preview(payload, meName: who);
  }
  final changing = r.items.where((i) => i.changes).toList();
  if (changing.isEmpty) {
    return say(r.items.any((i) => i.status == 'same' || i.status == 'older') ? 'Already up to date.' : 'Nothing here for you.');
  }
  if (!context.mounted) return;
  final ok = await showSheet<bool>(context, (ctx) {
    final c = ctx.tc;
    final net = syncNet(changing);
    final kind = payload['kind'] as String?;
    final allNew = changing.every((i) => i.status == 'new');
    final deleting = kind == 'delete';
    final one = changing.length == 1 ? changing.first : null;
    final what = one?.note ?? ((payload['items'] as List).cast<Map>().map((i) => i['tr']).whereType<String>().firstOrNull ?? '${changing.length} bills');
    final title = deleting
        ? '$from deleted $what. Remove it?'
        : kind == 'settle' && one != null
            ? '$from: $what. Add it?'
            : '${allNew ? 'Add' : 'Update'} $what from $from?';
    final lines = [
      for (final MapEntry(key: cur, value: v) in net.entries)
        if (v < 0) 'You owe ${formatMoney(-v, cur, minor: MinorMode.auto)}' else if (v > 0) '$from owes you ${formatMoney(v, cur, minor: MinorMode.auto)}',
    ];
    final multi = (payload['items'] as List).length > 1;
    return SheetBody(children: [
      Text(title, style: serifStyle(28, color: c.ink, height: 1.15)),
      const SizedBox(height: 6),
      Text(
        deleting ? 'It comes out of your balances.' : (lines.isEmpty ? 'Nothing owed either way.' : '${lines.join(' · ')}${multi ? ' on these' : ''}.'),
        style: monoStyle(16, color: c.ink),
      ),
      if (multi) ...[
        const SizedBox(height: 12),
        for (final i in changing.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Text(i.note, overflow: TextOverflow.ellipsis)),
              Text(formatMoney(i.amount, i.currency, minor: MinorMode.never), style: monoStyle(14, color: c.inkQuiet)),
            ]),
          ),
        if (changing.length > 6) Text('and ${changing.length - 6} more', style: TextStyle(color: c.inkQuiet)),
      ],
      const SizedBox(height: 18),
      PrimaryButton(deleting ? 'Remove' : (allNew ? 'Add' : 'Update'), onPressed: () => Navigator.pop(ctx, true)),
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
    ]);
  });
  if (ok != true) return;
  await sync.apply(r);
  container.read(reportsProvider).invalidate();
  Feel.saved();
  say(payload['kind'] == 'delete' ? 'Removed.' : 'Added. Balances updated.');
}
