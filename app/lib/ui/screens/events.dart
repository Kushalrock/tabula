// Trips as ticket stubs; trip mode; balances; "Not part of this trip?"; the trip receipt shared as an image.

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../app.dart';
import '../../data/ids.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../shared/money.dart';
import '../entry_row.dart';
import '../share_money.dart';
import '../sync_sheet.dart';
import '../theme.dart';
import '../widgets.dart';

const _colours = ['#2F3E6B', '#8A2E2A', '#1F3A2E', '#B7862E', '#5A3B66'];

class EventsScreen extends ConsumerWidget {
  const EventsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final active = store.settings?.activeEventId;
    return ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
      Row(children: [
        Expanded(child: Text('Events', style: serifStyle(36, color: c.ink))),
        TextButton(onPressed: () => editEvent(context, ref, null), child: const Text('New trip')),
      ]),
      const SizedBox(height: 12),
      if (store.events.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Text('Make a trip to split costs, keep a budget, and share a receipt at the end.', style: serifStyle(22, color: c.inkQuiet, style: FontStyle.italic)),
        ),
      for (final ev in store.events) _Ticket(ev: ev, active: ev.id == active),
    ]);
  }
}

class _Ticket extends ConsumerWidget {
  final Event ev;
  final bool active;
  const _Ticket({required this.ev, required this.active});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final total = store.entries.where((e) => !e.deleted && e.eventId == ev.id && (e.kind == 'expense' || e.kind == 'emi')).fold<int>(0, (a, e) => a + e.baseAmount);
    final ink = parseHex(ev.colour);
    final today = localToday();
    final day = ev.end != null && today.compareTo(ev.start) >= 0 && today.compareTo(ev.end!) <= 0
        ? DateTime.parse(today).difference(DateTime.parse(ev.start)).inDays + 1
        : null;
    return GestureDetector(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventScreen(eventId: ev.id))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        height: 96,
        decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(ev.name, style: serifStyle(28, color: Colors.white, height: 1)),
                const SizedBox(height: 6),
                Text(
                  [shortDate(ev.start), if (day != null) 'DAY $day', if (active) 'TRIP ON', if (ev.settled) 'SETTLED'].join(' · '),
                  style: labelStyle(c, color: Colors.white70),
                ),
              ]),
            ),
          ),
          // Perforated edge.
          Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (var i = 0; i < 7; i++) Container(width: 2, height: 5, color: Colors.white38),
          ]),
          SizedBox(
            width: 104,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(ev.currency, style: labelStyle(c, color: Colors.white70)),
              const SizedBox(height: 4),
              Money(total, store.settings!.baseCurrency, color: Colors.white, size: 15, minor: MinorMode.never),
              if (ev.budget != null) Text('of ${formatMoney(ev.budget!, ev.currency, minor: MinorMode.never)}', style: const TextStyle(color: Colors.white70, fontSize: 11)),
            ]),
          ),
        ]),
      ),
    );
  }
}

Future<void> editEvent(BuildContext context, WidgetRef ref, Event? ev) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final name = TextEditingController(text: ev?.name);
  final budget = TextEditingController(text: ev?.budget != null ? (ev!.budget! / 100).toString() : '');
  var start = ev?.start ?? localToday();
  String? end = ev?.end;
  var currency = ev?.currency ?? base;
  final members = <String>{...?ev?.memberIds};
  var tripOn = ev == null;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final c = ctx.tc;
      Future<String?> pick(String initial) async {
        final d = await showDatePicker(context: ctx, initialDate: DateTime.parse(initial), firstDate: DateTime(2000), lastDate: DateTime(2100));
        return d == null ? null : ymd(d.year, d.month, d.day);
      }
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(ev == null ? 'New trip' : 'Edit trip', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(hintText: 'Goa')),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillChip('From ${shortDate(start)}', onTap: () async {
              final d = await pick(start);
              setS(() => start = d ?? start);
            }),
            PillChip(end == null ? 'Until…' : 'Until ${shortDate(end!)}', dashed: end == null, onTap: () async {
              final d = await pick(end ?? start);
              setS(() => end = d);
            }),
            DropdownButton<String>(
              value: currency,
              onChanged: (v) => setS(() => currency = v ?? base),
              items: [for (final cur in knownCurrencies) DropdownMenuItem(value: cur, child: Text(cur))],
            ),
          ]),
          const SizedBox(height: 10),
          TextField(controller: budget, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: 'Budget (optional)')),
          const SizedBox(height: 12),
          const Label("Who's coming"),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in store.people)
              PillChip(p.name, selected: members.contains(p.id), onTap: () => setS(() => members.contains(p.id) ? members.remove(p.id) : members.add(p.id))),
            if (store.people.isEmpty) Text('Add friends first (More › Friends).', style: TextStyle(color: c.inkQuiet)),
          ]),
          if (ev == null) SwitchListTile(contentPadding: EdgeInsets.zero, value: tripOn, onChanged: (v) => setS(() => tripOn = v), title: const Text('Turn trip mode on')),
          const SizedBox(height: 8),
          PrimaryButton('Save', onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final id = ev?.id ?? newId();
            await store.write([
              ('event', {
                'id': id, 'name': name.text.trim(), 'kind': ev?.kind ?? 'trip', 'start': start, 'end': end, 'currency': currency,
                'budget': parseAmount(budget.text, currency), 'member_ids': members.toList(), 'trip_rate': ev?.tripRate,
                'colour': ev?.colour ?? _colours[DateTime.now().millisecond % _colours.length], 'settled': ev?.settled ?? false, 'archived': false,
              }),
              if (tripOn && ev == null) ('settings', {'id': 'main', 'active_event_id': id}),
            ]);
            if (ctx.mounted) Navigator.pop(ctx);
          }),
        ]),
      );
    }),
  );
}

class EventScreen extends ConsumerWidget {
  final String eventId;
  const EventScreen({super.key, required this.eventId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final ev = store.event(eventId);
    if (ev == null) return const Scaffold();
    final r = ref.watch(reportsProvider).get('trip', {'id': eventId});
    final base = store.settings!.baseCurrency;
    final tripOn = store.settings?.activeEventId == ev.id;
    final entries = store.entries.where((e) => !e.deleted && e.eventId == ev.id).toList()..sort((a, b) => b.date.compareTo(a.date));
    final perPerson = ((r?['perPerson'] as List?) ?? const []).cast<Map>();
    final payments = ((r?['payments'] as List?) ?? const []).cast<Map>();
    final review = ((r?['review'] as List?) ?? const []).cast<Map>();
    String who(String id) => id == 'me' ? 'You' : (store.person(id)?.name ?? 'Someone');

    Future<void> settleAll() async {
      final messenger = ScaffoldMessenger.of(context);
      await store.write([
        for (final p in payments)
          if (p['from'] == 'me' || p['to'] == 'me')
            ('iou', {
              'id': newId(), 'person_id': p['from'] == 'me' ? p['to'] : p['from'], 'kind': p['from'] == 'me' ? 'settle_paid' : 'settle_received',
              'amount': p['amount'], 'currency': base, 'date': localToday(), 'note': '${ev.name} settle up', 'account_id': null, 'event_id': ev.id,
            }),
        ('event', {'id': ev.id, 'settled': true}),
        if (tripOn) ('settings', {'id': 'main', 'active_event_id': null}),
      ]);
      ref.read(reportsProvider).invalidate();
      offerSend(messenger, '${ev.name} settled.', ref.read(billSyncProvider).forTrip(ev.id), action: 'Send to the trip');
    }

    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0, actions: [
        TextButton(onPressed: () => editEvent(context, ref, ev), child: const Text('Edit')),
      ]),
      body: RefreshIndicator(
        onRefresh: () => ref.read(reportsProvider).refresh('trip', {'id': eventId}),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          Text(ev.name, style: serifStyle(38, color: c.ink)),
          const SizedBox(height: 8),
          if (r != null)
            Text.rich(TextSpan(style: serifStyle(24, color: c.ink), children: [
              const TextSpan(text: 'The trip cost '),
              TextSpan(text: formatMoney((r['total'] as num).toInt(), base, minor: MinorMode.never), style: monoStyle(21)),
              const TextSpan(text: '; your part '),
              TextSpan(text: formatMoney((r['mine'] as num).toInt(), base, minor: MinorMode.never), style: monoStyle(21)),
              const TextSpan(text: '.'),
            ])),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillChip(tripOn ? 'End trip mode' : 'Trip mode on', selected: tripOn, fill: parseHex(ev.colour), onTap: () async {
              await store.write([('settings', {'id': 'main', 'active_event_id': tripOn ? null : ev.id})]);
              if (context.mounted) ref.read(deviceProvider).applyHandle(ref.read(sessionProvider), store);
            }),
            PillChip('Trip receipt', onTap: r == null ? null : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TripReceiptScreen(eventId: ev.id)))),
            if (payments.isNotEmpty) PillChip('Share settle-up', onTap: () => shareSettleUp(context, ref, payments, title: ev.name)),
            PillChip('Sync trip', onTap: () {
              final payload = ref.read(billSyncProvider).forTrip(ev.id);
              showSyncSheet(context, payload: payload, title: payload == null ? null : '${ev.name} · everything split on this trip');
            }),
          ]),
          const SizedBox(height: 22),
          SectionHead('Balances', link: payments.isNotEmpty && !ev.settled ? 'Mark settled' : null, onLink: settleAll),
          for (final p in perPerson)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Expanded(child: Text(p['name'] as String)),
                Money((p['net'] as num).toInt(), base, signIn: true, color: (p['net'] as num) > 0 ? c.accent : c.ink),
              ]),
            ),
          for (final p in payments)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${who(p['from'] as String)} pay ${who(p['to'] as String) == 'You' ? 'you' : who(p['to'] as String)} ${formatMoney((p['amount'] as num).toInt(), base)}',
                  style: TextStyle(color: c.inkQuiet)),
            ),
          if (review.isNotEmpty) ...[
            const SizedBox(height: 22),
            const SectionHead('Not part of this trip?'),
            for (final e in review)
              Row(children: [
                Expanded(child: Text('${e['merchant'] ?? e['note']} · ${formatMoney((e['amount'] as num).toInt(), e['currency'] as String)}')),
                TextButton(onPressed: () => store.write([('entry', {'id': e['id'], 'event_id': null})]), child: const Text('Take out')),
              ]),
          ],
          const SizedBox(height: 22),
          SectionHead('Entries', link: '${entries.length}'),
          for (final e in entries) EntryRow(e, showDate: true),
        ]),
      ),
    );
  }
}

/// The printed-receipt look, rendered on the device and shared as an image.
class TripReceiptScreen extends ConsumerStatefulWidget {
  final String eventId;
  const TripReceiptScreen({super.key, required this.eventId});
  @override
  ConsumerState<TripReceiptScreen> createState() => _TripReceiptState();
}

class _TripReceiptState extends ConsumerState<TripReceiptScreen> {
  final _key = GlobalKey();
  bool everyLine = false, leaveOut = false, hideAccounts = false, finePrint = true;

  Future<void> _share() async {
    final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final ev = ref.read(storeProvider).event(widget.eventId);
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes!.buffer.asUint8List(), mimeType: 'image/png', name: '${ev?.name ?? 'trip'}-receipt.png')],
      text: '${ev?.name ?? 'Trip'} receipt',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final ev = store.event(widget.eventId)!;
    final r = ref.watch(reportsProvider).get('trip', {'id': widget.eventId, if (leaveOut) 'leaveOutPersonal': '1'});
    final base = store.settings!.baseCurrency;
    const ink = Color(0xFF1C1A16);
    final mono = monoStyle(12, color: ink);
    String m(num v) => formatMoney(v.toInt(), base, minor: MinorMode.never);
    final lines = <(String, num)>[];
    if (r != null) {
      if (everyLine) {
        for (final e in store.entries.where((e) => !e.deleted && e.eventId == ev.id && (e.kind == 'expense' || e.kind == 'emi') && !(leaveOut && e.justMe == true)).toList()
          ..sort((a, b) => a.date.compareTo(b.date))) {
          final acc = hideAccounts ? '' : ' · ${store.account(e.accountId)?.name ?? ''}';
          lines.add(('${shortDate(e.date)} ${e.merchant ?? e.note}$acc', e.baseAmount));
        }
      } else {
        for (final d in (r['byDay'] as List).cast<Map>()) {
          lines.add(('${shortDate(d['date'] as String)} · ${d['count']} items', d['total'] as num));
        }
      }
    }
    final fp = (r?['finePrint'] as Map?)?.cast<String, dynamic>();
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0, actions: [TextButton(onPressed: r == null ? null : _share, child: const Text('Share'))]),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          Segmented<bool>(options: const [(false, 'By day'), (true, 'Every line')], value: everyLine, onChanged: (v) => setState(() => everyLine = v)),
          PillChip('Leave out my personal', selected: leaveOut, onTap: () => setState(() => leaveOut = !leaveOut)),
          PillChip('Hide my accounts', selected: hideAccounts, onTap: () => setState(() => hideAccounts = !hideAccounts)),
          PillChip('Fine print', selected: finePrint, onTap: () => setState(() => finePrint = !finePrint)),
        ]),
        const SizedBox(height: 20),
        if (r == null) const Center(child: CircularProgressIndicator()),
        if (r != null)
          RepaintBoundary(
            key: _key,
            child: Container(
              color: const Color(0xFFFBF7EE),
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
              child: Stack(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(ev.name, textAlign: TextAlign.center, style: serifStyle(30, color: ink)),
                  Text('${shortDate(ev.start)}${ev.end != null ? ' – ${shortDate(ev.end!)}' : ''}', textAlign: TextAlign.center, style: mono),
                  const _Dash(),
                  for (final (l, v) in lines) Row(children: [Expanded(child: Text(l, style: mono, overflow: TextOverflow.ellipsis)), Text(m(v), style: mono)]),
                  const _Dash(),
                  Row(children: [Expanded(child: Text('TOTAL', style: mono.copyWith(fontWeight: FontWeight.w600))), Text(m(r['total'] as num), style: mono.copyWith(fontWeight: FontWeight.w600))]),
                  for (final p in (r['perPerson'] as List).cast<Map>()) Row(children: [Expanded(child: Text(p['name'] as String, style: mono)), Text(m(p['owed'] as num), style: mono)]),
                  if (finePrint && fp != null) ...[
                    const _Dash(),
                    if (fp['priciestDay'] != null) Text('Priciest day: ${shortDate((fp['priciestDay'] as Map)['date'] as String)}, ${m((fp['priciestDay'] as Map)['total'] as num)}', style: mono.copyWith(fontSize: 10)),
                    Text('Dinners out: ${fp['dinners']}', style: mono.copyWith(fontSize: 10)),
                    if (fp['cheapestTreat'] != null) Text('Cheapest treat: ${(fp['cheapestTreat'] as Map)['merchant'] ?? (fp['cheapestTreat'] as Map)['note']}', style: mono.copyWith(fontSize: 10)),
                    Text('Per person per day: ${m(fp['perPersonPerDay'] as num)}', style: mono.copyWith(fontSize: 10)),
                  ],
                ]),
                if (ev.settled)
                  Positioned(
                    right: 0,
                    top: 46,
                    child: Transform.rotate(
                      angle: -11 * 3.14159 / 180,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(border: Border.all(color: const Color(0xFF8A2E2A), width: 3), borderRadius: BorderRadius.circular(999)),
                        child: Column(children: [
                          Text('TABULA', style: labelStyle(c, color: const Color(0xFF8A2E2A)).copyWith(fontSize: 9)),
                          Text('Settled', style: serifStyle(22, color: const Color(0xFF8A2E2A))),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        if (r != null) CustomPaint(size: const Size(double.infinity, 10), painter: _Zigzag()),
      ]),
    );
  }
}

class _Dash extends StatelessWidget {
  const _Dash();
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: LayoutBuilder(builder: (_, box) => Row(children: [
              for (var i = 0; i < box.maxWidth ~/ 6; i++) Container(width: 3, height: 1, margin: const EdgeInsets.only(right: 3), color: const Color(0xFFCFC4AE)),
            ])),
      );
}

class _Zigzag extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()..moveTo(0, 0);
    for (double x = 0; x < size.width; x += 10) {
      p.lineTo(x + 5, size.height);
      p.lineTo(x + 10, 0);
    }
    p.close();
    canvas.drawPath(p, Paint()..color = const Color(0xFFFBF7EE));
  }

  @override
  bool shouldRepaint(_Zigzag old) => false;
}
