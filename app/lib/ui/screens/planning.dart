// Coming up, Insights, Goals, Planned and card details. Figures are worked out on the phone (Reports,
// lib/shared/planning.dart and cards.dart); goals and planned items are edited locally.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ids.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../data/ledger.dart';
import '../../shared/lineup.dart' show monthEndOf;
import '../../shared/money.dart';
import '../entry_row.dart';
import '../theme.dart';
import '../widgets.dart';

int _i(Object? v) => (v as num?)?.toInt() ?? 0;

Widget _loading(BuildContext context, String? error) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(child: Text(error ?? 'Loading…', style: TextStyle(color: context.tc.inkQuiet))),
    );

Scaffold _page(BuildContext context, String title, List<Widget> children, {List<Widget>? actions, Future<void> Function()? onRefresh}) {
  final c = context.tc;
  final list = ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [Text(title, style: serifStyle(36, color: c.ink)), const SizedBox(height: 8), ...children]);
  return Scaffold(
    appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0, actions: actions),
    body: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh, child: list),
  );
}

class ComingUpScreen extends ConsumerStatefulWidget {
  const ComingUpScreen({super.key});
  @override
  ConsumerState<ComingUpScreen> createState() => _ComingUpState();
}

class _ComingUpState extends ConsumerState<ComingUpScreen> {
  int days = 30;
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final reports = ref.watch(reportsProvider);
    final r = reports.get('coming-up', {'days': '$days'});
    final base = ref.watch(storeProvider).settings!.baseCurrency;
    final items = ((r?['items'] as List?) ?? const []).cast<Map>();
    final lowest = (r?['lowest'] as Map?)?.cast<String, dynamic>();
    final points = ((r?['points'] as List?) ?? const []).cast<Map>();
    return _page(context, 'Coming up', onRefresh: () => reports.refresh('coming-up', {'days': '$days'}), [
      Segmented<int>(options: const [(30, '30 days'), (60, '60 days'), (90, '90 days')], value: days, onChanged: (v) => setState(() => days = v)),
      const SizedBox(height: 14),
      if (r == null) _loading(context, reports.error),
      if (lowest != null)
        Text.rich(TextSpan(style: serifStyle(26, color: c.ink), children: [
          TextSpan(text: 'Lowest on ${shortDate(lowest['date'] as String)} at '),
          TextSpan(text: formatMoney(_i(lowest['balance']), base, minor: MinorMode.never), style: monoStyle(22)),
          const TextSpan(text: '.'),
        ])),
      if (points.length > 1) ...[
        const SizedBox(height: 14),
        SizedBox(height: 90, child: CustomPaint(size: Size.infinite, painter: _LinePainter([for (final p in points) _i(p['balance'])], c.accent))),
      ],
      const SizedBox(height: 18),
      const DoubleRule(),
      for (final it in items)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Row(children: [
            SizedBox(width: 64, child: Text(shortDate(it['date'] as String), style: monoStyle(12, color: c.inkQuiet))),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(it['name'] as String, style: const TextStyle(fontSize: 16)),
                Text((it['meta'] as String).toUpperCase(), style: labelStyle(c)),
              ]),
            ),
            Money(_i(it['amount']), base, signIn: true, minor: MinorMode.never, color: _i(it['amount']) > 0 ? c.accent : c.ink),
          ]),
        ),
    ]);
  }
}

class _LinePainter extends CustomPainter {
  final List<int> ys;
  final Color colour;
  _LinePainter(this.ys, this.colour);
  @override
  void paint(Canvas canvas, Size size) {
    final lo = ys.reduce((a, b) => a < b ? a : b).toDouble();
    final hi = ys.reduce((a, b) => a > b ? a : b).toDouble();
    final path = Path();
    for (var i = 0; i < ys.length; i++) {
      final x = size.width * i / (ys.length - 1);
      final y = size.height - 4 - (size.height - 8) * ((ys[i] - lo) / ((hi - lo) == 0 ? 1 : hi - lo));
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.ys != ys;
}

class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});
  @override
  ConsumerState<InsightsScreen> createState() => _InsightsState();
}

class _InsightsState extends ConsumerState<InsightsScreen> {
  bool year = false;
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final reports = ref.watch(reportsProvider);
    final today = localToday();
    final params = year ? {'from': fyStart(today, store.settings!.fyStartMonth), 'to': today} : <String, String>{};
    final from = params['from'] ?? '${today.substring(0, 7)}-01';
    final to = params['to'] ?? monthEndOf(today);
    void openCat(String? id) {
      Feel.open();
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => CategoryEntriesScreen(categoryId: id == null || id.isEmpty ? null : id, from: from, to: to)));
    }
    final r = reports.get('insights', params);
    final base = store.settings!.baseCurrency;
    String m(Object? v) => formatMoney(_i(v), base, minor: MinorMode.never);
    final free = (r?['free'] as Map?)?.cast<String, dynamic>();
    final report = (r?['report'] as Map?)?.cast<String, dynamic>();
    final cats = ((r?['categories'] as List?) ?? const []).cast<Map>();
    final above = ((r?['aboveUsual'] as List?) ?? const []).cast<Map>();
    return _page(context, 'Insights', onRefresh: () => reports.refresh('insights', params), [
      Segmented<bool>(options: const [(false, 'This month'), (true, 'This year')], value: year, onChanged: (v) => setState(() => year = v)),
      const SizedBox(height: 14),
      if (r == null) _loading(context, reports.error),
      if (free != null && !year) ...[
        Text.rich(TextSpan(style: serifStyle(28, color: c.ink), children: [
          TextSpan(text: m(free['free']), style: monoStyle(24, color: c.accent)),
          TextSpan(text: ' free to spend till ${shortDate(free['monthEnd'] as String)}.'),
        ])),
        const SizedBox(height: 12),
      ],
      if (report != null)
        Wrap(spacing: 18, runSpacing: 10, children: [
          for (final (l, k) in const [('In', 'in'), ('Gone', 'gone'), ('Debt down', 'debtDown'), ('Built', 'built'), ('Lent', 'lent')])
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Label(l), Money(_i(report[k]), base, size: 17, minor: MinorMode.never)]),
        ]),
      if (above.isNotEmpty) ...[
        const SizedBox(height: 22),
        const SectionHead('Running above usual'),
        for (final a in above)
          InkWell(
            onTap: () => openCat(a['id'] as String?),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Expanded(child: Text('${store.category(a['id'] as String?)?.name ?? 'Other'}: ${m(a['total'])} against ${m(a['usual'])}')),
                Icon(Icons.chevron_right, size: 18, color: c.inkQuiet),
              ]),
            ),
          ),
      ],
      if (r != null) ...[
        const SizedBox(height: 22),
        SectionHead('By category', link: 'spent ${m(r['spent'])}'),
        if (cats.isEmpty) Text('Nothing spent yet.', style: serifStyle(18, color: c.inkQuiet, style: FontStyle.italic)),
        for (final cat in cats)
          InkWell(
            onTap: () => openCat(cat['id'] as String?),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                Expanded(child: Text(store.category(cat['id'] as String?)?.name ?? 'Uncategorised')),
                if (_i(cat['usual']) > 0) Text('usual ${m(cat['usual'])}  ', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
                Money(_i(cat['total']), base, minor: MinorMode.never),
                Icon(Icons.chevron_right, size: 18, color: c.inkQuiet),
              ]),
            ),
          ),
      ],
    ]);
  }
}

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    return _page(context, 'Goals', actions: [TextButton(onPressed: () => _editGoal(context, ref, null), child: const Text('New goal'))], [
      if (store.goals.isEmpty) Text('Envelopes set money aside inside your accounts; wishes are things to save for.', style: TextStyle(color: c.inkQuiet)),
      Wrap(spacing: 12, runSpacing: 12, children: [
        for (final g in store.goals)
          GestureDetector(
            onTap: () => _addMoney(context, ref, g),
            onLongPress: () => _editGoal(context, ref, g),
            child: _Envelope(goal: g),
          ),
      ]),
      if (store.goals.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Tap to add money; hold to edit.', style: TextStyle(color: c.inkQuiet, fontSize: 12))),
    ]);
  }
}

class _Envelope extends StatelessWidget {
  final Goal goal;
  const _Envelope({required this.goal});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final pct = goal.target == 0 ? 0.0 : (goal.saved / goal.target).clamp(0, 1).toDouble();
    final ink = parseHex(goal.colour);
    final w = (MediaQuery.of(context).size.width - 52) / 2;
    return SizedBox(
      width: w,
      height: 120,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Stack(children: [
          Container(color: c.surface2),
          Align(alignment: Alignment.bottomCenter, child: FractionallySizedBox(heightFactor: 0.25 + 0.75 * pct, widthFactor: 1, child: Container(color: ink))),
          CustomPaint(size: Size(w, 120), painter: _Flap(c.surface)),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Row(children: [
              Expanded(child: Text(goal.name, style: serifStyle(20, color: Colors.white), overflow: TextOverflow.ellipsis)),
              Text('${(pct * 100).round()}%', style: monoStyle(12, color: Colors.white)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Flap extends CustomPainter {
  final Color colour;
  _Flap(this.colour);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width / 2, size.height * 0.42)
      ..lineTo(size.width, 0)
      ..close();
    canvas.drawPath(p, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_Flap old) => old.colour != colour;
}

Future<void> _addMoney(BuildContext context, WidgetRef ref, Goal g) async {
  final ctl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text('Add to ${g.name}'),
      content: TextField(controller: ctl, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(hintText: 'Amount (−500 to take out)')),
      actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
    ),
  );
  if (ok != true) return;
  final neg = ctl.text.trim().startsWith('-') || ctl.text.trim().startsWith('−');
  final v = parseAmount(ctl.text.trim().replaceFirst(RegExp('^[-−]'), ''), g.currency);
  if (v == null) return;
  final saved = (g.saved + (neg ? -v : v)).clamp(0, 1 << 52);
  await ref.read(storeProvider).write([('goal', {'id': g.id, 'saved': saved})]);
}

Future<void> _editGoal(BuildContext context, WidgetRef ref, Goal? g) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final name = TextEditingController(text: g?.name);
  final target = TextEditingController(text: g == null ? '' : (g.target / 100).toString());
  var kind = g?.kind ?? 'envelope';
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(builder: (d, setS) => AlertDialog(
          title: Text(g == null ? 'New goal' : g.name),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Segmented<String>(options: const [('envelope', 'Envelope'), ('wish', 'Wish')], value: kind, onChanged: (v) => setS(() => kind = v)),
            const SizedBox(height: 10),
            TextField(controller: name, decoration: const InputDecoration(hintText: 'Name')),
            const SizedBox(height: 8),
            TextField(controller: target, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: 'Target')),
          ]),
          actions: [
            if (g != null) TextButton(onPressed: () async { await store.write([('goal', {'id': g.id, 'archived': true})]); if (d.mounted) Navigator.pop(d, false); }, child: const Text('Archive')),
            TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
          ],
        )),
  );
  final t = parseAmount(target.text, base);
  if (ok != true || name.text.trim().isEmpty || t == null) return;
  await store.write([
    ('goal', {
      'id': g?.id ?? newId(), 'kind': kind, 'name': name.text.trim(), 'target': t, 'currency': base, 'by_date': g?.byDate, 'saved': g?.saved ?? 0,
      'account_id': g?.accountId, 'colour': g?.colour ?? (kind == 'wish' ? '#B7862E' : '#1F3A2E'), 'archived': false,
    }),
  ]);
}

/// Card: limit used, bill so far, statement and due dates, EMI plans.
class CardScreen extends ConsumerWidget {
  final Account card;
  const CardScreen({super.key, required this.card});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final reports = ref.watch(reportsProvider);
    final r = reports.get('card', {'id': card.id});
    final store = ref.watch(storeProvider);
    String m(Object? v) => formatMoney(_i(v), card.currency);
    final emis = ((r?['emis'] as List?) ?? const []).cast<Map>();
    final entries = store.entries.where((e) => !e.deleted && (e.accountId == card.id || e.toAccountId == card.id)).toList()..sort((a, b) => b.date.compareTo(a.date));
    return _page(context, card.name, onRefresh: () => reports.refresh('card', {'id': card.id}), [
      if (r == null) _loading(context, reports.error),
      if (r != null) ...[
        Text.rich(TextSpan(style: serifStyle(26, color: c.ink), children: [
          TextSpan(text: m(r['billSoFar']), style: monoStyle(22)),
          const TextSpan(text: ' on the bill so far'),
          TextSpan(text: r['dueDate'] != null ? ', due ${shortDate(r['dueDate'] as String)}.' : '.'),
        ])),
        const SizedBox(height: 10),
        if (r['limit'] != null) ...[
          LinearProgressIndicator(value: (_i(r['used']) / _i(r['limit'])).clamp(0, 1).toDouble(), color: const Color(0xFF8A2E2A), backgroundColor: c.surface2, minHeight: 8, borderRadius: BorderRadius.circular(99)),
          const SizedBox(height: 6),
          Text('${m(r['used'])} used of ${m(r['limit'])} · ${m(r['available'])} free', style: TextStyle(color: c.inkQuiet)),
        ],
        if (r['nextStatement'] != null) Text('Next statement ${shortDate(r['nextStatement'] as String)}', style: TextStyle(color: c.inkQuiet)),
        const SizedBox(height: 20),
        if (emis.isNotEmpty) const SectionHead('EMIs on this card'),
        for (final e in emis)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('${e['name']}: ${m(e['left'])} left${e['months_left'] != null ? ' · ${e['months_left']} months' : ''}${_i(e['must_amount']) > 0 ? ' · ${m(e['must_amount'])} a month' : ''}'),
          ),
      ],
      const SizedBox(height: 20),
      const SectionHead('Entries'),
      for (final e in entries.take(30)) EntryRow(e, showDate: true),
    ]);
  }
}

/// Planned money in and out: one-off or repeating. Income is counted in Free to spend only when sure.
class PlannedScreen extends ConsumerWidget {
  const PlannedScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    const repeats = {'none': 'Once', 'monthly': 'Monthly', 'quarterly': 'Quarterly', 'yearly': 'Yearly'};
    return _page(context, 'Planned', actions: [TextButton(onPressed: () => editPlanned(context, ref, null), child: const Text('New'))], [
      Text('Money you expect in or out: a bonus, a fee, a trip. Planned spending is kept aside; income counts only when you are sure of it.',
          style: TextStyle(color: c.inkQuiet)),
      const SizedBox(height: 12),
      const DoubleRule(),
      for (final p in store.allPlanned)
        InkWell(
          onTap: () => editPlanned(context, ref, p),
          child: Opacity(
            opacity: p.active ? 1 : 0.5,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(p.name, style: const TextStyle(fontSize: 16)),
                    Text(
                      [
                        p.direction == 'income' ? 'In' : 'Out',
                        repeats[p.repeat] ?? p.repeat,
                        shortDate(p.date),
                        if (p.direction == 'income') p.sure == false ? 'Maybe' : 'Sure',
                        if (!p.active) 'Stopped',
                      ].join(' · ').toUpperCase(),
                      style: labelStyle(c),
                    ),
                  ]),
                ),
                Money(p.direction == 'income' ? p.amount : p.amount, p.currency,
                    signIn: p.direction == 'income', color: p.direction == 'income' ? c.accent : c.ink, minor: MinorMode.never),
              ]),
            ),
          ),
        ),
    ]);
  }
}

Future<void> editPlanned(BuildContext context, WidgetRef ref, Planned? p) async {
  final store = ref.read(storeProvider);
  final cur = p?.currency ?? store.settings!.baseCurrency;
  final name = TextEditingController(text: p?.name);
  final amount = TextEditingController(text: p == null ? '' : amountInput(p.amount, cur));
  var direction = p?.direction ?? 'expense';
  var date = p?.date ?? localToday();
  var repeat = p?.repeat ?? 'none';
  var accountId = p?.accountId;
  var sure = p?.sure ?? true;
  await showSheet<void>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        return SheetBody(children: [
          Text(p == null ? 'Planned' : p.name, style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          Segmented<String>(options: const [('expense', 'Money out'), ('income', 'Money in')], value: direction, onChanged: (v) => setS(() => direction = v)),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', hintText: 'Bonus, car insurance')),
          const SizedBox(height: 8),
          AmountField(amount, 'Amount'),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillChip(shortDate(date), onTap: () async {
              final d = await showDatePicker(context: ctx, initialDate: DateTime.parse(date), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setS(() => date = ymd(d.year, d.month, d.day));
            }),
            for (final (k, l) in const [('none', 'Once'), ('monthly', 'Monthly'), ('quarterly', 'Quarterly'), ('yearly', 'Yearly')])
              PillChip(l, selected: repeat == k, fill: c.accent, onTap: () => setS(() => repeat = k)),
          ]),
          if (direction == 'income') ...[
            const SizedBox(height: 12),
            Segmented<bool>(options: const [(true, 'Sure'), (false, 'Maybe')], value: sure, onChanged: (v) => setS(() => sure = v)),
            const SizedBox(height: 4),
            Text(sure ? 'Counted in Free to spend.' : 'Shown as "maybe", never counted.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          Label(direction == 'income' ? 'Comes into' : 'Paid from'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, allowNone: true, onChanged: (v) => setS(() => accountId = v)),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: () async {
            final v = parseAmount(amount.text, cur);
            if (name.text.trim().isEmpty || v == null) return;
            await store.write([
              ('planned', {
                'id': p?.id ?? newId(), 'name': name.text.trim(), 'direction': direction, 'amount': v, 'currency': cur, 'date': date,
                'repeat': repeat, 'account_id': accountId, 'category_id': p?.categoryId, 'source_id': p?.sourceId, 'active': p?.active ?? true,
                'sure': direction == 'income' ? sure : null,
              }),
            ]);
            Feel.saved();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          if (p != null)
            TextButton(
              onPressed: () async {
                await store.write([('planned', {'id': p.id, 'active': !p.active})]);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(p.active ? 'Stop it' : 'Start again', style: TextStyle(color: c.inkQuiet)),
            ),
          if (p != null)
            TextButton(
              onPressed: () async {
                await store.remove('planned', p.id);
                Feel.removed();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text('Delete', style: TextStyle(color: c.inkQuiet)),
            ),
        ]);
      }));
}

/// One category's spending in a period (from Insights): the entries, my share each, and the total.
class CategoryEntriesScreen extends ConsumerWidget {
  final String? categoryId;
  final String from, to;
  const CategoryEntriesScreen({super.key, required this.categoryId, required this.from, required this.to});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final base = store.settings!.baseCurrency;
    final byEntry = <String, List<Share>>{};
    for (final s in store.shares) {
      (byEntry[s.entryId] ??= []).add(s);
    }
    final list = sortedEntries(store.entries.where((e) =>
        e.categoryId == categoryId && isSpending(e) && !isTowardsFuture(e) && e.date.compareTo(from) >= 0 && e.date.compareTo(to) <= 0));
    final total = list.fold<int>(0, (a, e) => a + myBaseAmount(e, byEntry));
    return _page(context, store.category(categoryId)?.name ?? 'Uncategorised', [
      Text.rich(TextSpan(style: serifStyle(24, color: c.ink), children: [
        TextSpan(text: formatMoney(total, base, minor: MinorMode.never), style: monoStyle(21)),
        TextSpan(text: ' from ${shortDate(from)} to ${shortDate(to)}, ${list.length} ${list.length == 1 ? 'entry' : 'entries'}.'),
      ])),
      const SizedBox(height: 12),
      const DoubleRule(),
      for (final e in list) EntryRow(e, showDate: true),
    ]);
  }
}
