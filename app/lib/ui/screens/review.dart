// Daily review ("Anything to add from today?", opened by the evening nudge): a short checklist for today,
// each item answerable in one tap. Empty sections are skipped; answers are remembered on this phone for
// the day so a second visit only shows what is left.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/detections.dart';
import '../../data/feel.dart';
import '../../data/ledger.dart';
import '../../data/store.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../shared/owed.dart';
import '../entry_row.dart' show shortDate;
import '../income.dart';
import '../link.dart';
import '../theme.dart';
import '../widgets.dart';
import 'add_sheet.dart';
import 'confirm.dart' show acceptFound, acceptLinked, accountFor;
import 'entry_sheet.dart';
import 'lineup.dart' show renewLineup, stretchLineup;

class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});
  @override
  ConsumerState<ReviewScreen> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<ReviewScreen> {
  /// Answered today (`auto:ID`, `owed:ID`, `cash:ID`…), kept per device for the day.
  Set<String> _done = {};
  bool _loaded = false;
  bool _cheered = false;
  final String _today = localToday();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(dbProvider);
    final done = await db.getMeta('review.done.$_today');
    if (!mounted) return;
    setState(() {
      _done = done == null || done.isEmpty ? {} : done.split('\n').toSet();
      _loaded = true;
    });
  }

  Future<void> _answer(String key) async {
    setState(() => _done.add(key));
    await ref.read(dbProvider).setMeta('review.done.$_today', _done.join('\n'));
  }

  bool _hidden(String key) => _done.contains(key);

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = store.settings!.baseCurrency;
    final today = _today;
    final month = today.substring(0, 7);
    final day = int.parse(today.substring(8, 10));
    String m(int v, [String? cur]) => moneyText(ref, v, cur ?? base);

    // 1. Payments from messages to confirm.
    final pending = pendingDetections(store);
    // 2. Recorded automatically today.
    final auto = store.entries.where((e) => e.source == 'auto' && e.date == today && !_hidden('auto:${e.id}')).toList();
    // 3. Lineup items that ended and were not renewed (auto items renew themselves).
    final ended = store.lineup
        .where((i) => i.active && i.kind != 'auto' && i.endsOn.compareTo(today) <= 0 && !_hidden('lineup:${i.id}:${i.endsOn}'))
        .toList();
    // 4. Owed and fixed investments due by today this month and not yet paid.
    final owedDue = store.owed
        .where((o) => o.active && o.dueDay != null && o.dueDay! <= day && owedMustLeft(o, store.entries, month) > 0 && !_hidden('owed:${o.id}'))
        .toList();
    final invDue = store.investments
        .where((i) =>
            i.active && i.mode == 'fixed' && i.day != null && i.day! <= day && investmentMustLeft(i, store.entries, month) > 0 && !_hidden('inv:${i.id}'))
        .toList();
    // 5. Income expected by today and not in yet.
    final sourcesDue = store.sources.where((s) {
      final due = sourceDate(s, month);
      if (!s.recurring || s.direction != 'income' || due == null || due.compareTo(today) > 0) return false;
      return !store.entries.any((e) => e.sourceId == s.id && e.date.startsWith(month) && isMoneyIn(e));
    }).toList();
    final plannedDue = store.planned.where((p) {
      if (p.direction != 'income' || p.date.compareTo(today) > 0 || _hidden('planned:${p.id}:${p.date}')) return false;
      if (p.repeat == 'none') return !store.entries.any((e) => e.forKind == 'planned' && e.forId == p.id);
      return p.date.startsWith(month) && paidInMonth(store.entries, 'planned', p.id, month) == 0;
    }).toList();
    // 6. Cash check.
    final cash = store.accounts.where((a) => a.kind == 'cash' && !_hidden('cash:${a.id}')).toList();

    final sections = <Widget>[];
    void section(String title, List<Widget> items) {
      if (items.isEmpty) return;
      sections
        ..add(const SizedBox(height: 22))
        ..add(Text(title, style: serifStyle(24, color: c.ink)))
        ..add(const SizedBox(height: 6))
        ..add(const DoubleRule())
        ..addAll(items);
    }

    section('From your messages', [
      for (final d in pending)
        _Item(
          title: '${d.merchant ?? 'Unknown payee'} ${m(d.amount, d.currency)}',
          meta: '${shortDate(d.date)}${store.account(d.accountId) != null ? ' · ${store.account(d.accountId)!.name}' : ''}',
          actions: [
            ('Add it', () => acceptFound(context, ref, d), true),
            ('Link to…', () => acceptLinked(context, ref, d), false),
            ('Edit', () async {
              final account = await accountFor(context, store, d);
              if (account == null) return;
              await acceptDetection(store, d, extra: {'account_id': account});
              final id = store.detections.where((x) => x.id == d.id).firstOrNull?.entryId;
              final e = store.entry(id);
              if (e != null && context.mounted) await showEntrySheet(context, e);
            }, false),
            ('Already recorded', () => dismissDetection(store, d), false),
            ('Not mine', () => dismissDetection(store, d), false),
          ],
        ),
    ]);

    section('Recorded for you today', [
      for (final e in auto)
        _Item(
          title: '${e.merchant ?? e.note} ${m(e.amount, e.currency)}${store.account(e.accountId) != null ? ' on ${store.account(e.accountId)!.name}' : ''}',
          meta: 'Right?',
          actions: [
            ('Yes', () => _answer('auto:${e.id}'), true),
            ('Edit', () => showEntrySheet(context, e), false),
            ('Didn\'t happen', () async {
              await deleteEntry(store, e);
            }, false),
          ],
        ),
    ]);

    section('Ended, not renewed', [
      for (final i in ended)
        _Item(
          title: i.name,
          meta: i.endsOn == today ? 'Ends today' : 'Ended ${shortDate(i.endsOn)}',
          actions: [
            (i.kind == 'runs_out' ? 'Bought again' : 'Renewed', () => renewLineup(context, ref, i, ranOut: i.kind == 'runs_out'), true),
            ('+7 days', () => stretchLineup(store, i, 7), false),
            ('+15', () => stretchLineup(store, i, 15), false),
            ('+30', () => stretchLineup(store, i, 30), false),
            ('Let it lapse', () => store.write([('lineup_item', {'id': i.id, 'active': false})]), false),
          ],
        ),
    ]);

    section('Due this month', [
      for (final o in owedDue)
        _Item(
          title: '${o.name} ${m(owedMustLeft(o, store.entries, month), o.currency)}',
          meta: 'Due on the ${o.dueDay}',
          actions: [
            ('Paid', () => payTowards(context, ref, kind: 'owed', id: o.id), true),
            ('Not yet', () => _answer('owed:${o.id}'), false),
          ],
        ),
      for (final i in invDue)
        _Item(
          title: '${i.name} ${m(investmentMustLeft(i, store.entries, month), i.currency)}',
          meta: 'Goes in on the ${i.day}',
          actions: [
            ('Put in', () => payTowards(context, ref, kind: 'investment', id: i.id), true),
            ('Not yet', () => _answer('inv:${i.id}'), false),
          ],
        ),
    ]);

    section('Money expected in', [
      for (final s in sourcesDue)
        _Item(
          title: '${s.name}${s.expected != null ? ' ${m(s.expected!)}' : ''}',
          meta: sourceDate(s, month) == today ? 'Due today' : 'Was due ${shortDate(sourceDate(s, month)!)}',
          actions: [
            ('Arrived', () => incomeArrived(context, store, kind: 'source', id: s.id), true),
            ('New date', () => incomeNewDate(context, store, kind: 'source', id: s.id), false),
            ('Didn\'t happen', () => incomeSkip(store, kind: 'source', id: s.id), false),
          ],
        ),
      for (final p in plannedDue)
        _Item(
          title: '${p.name} ${m(p.amount, p.currency)}',
          meta: p.date == today ? 'Due today' : 'Was due ${shortDate(p.date)}',
          actions: [
            ('Arrived', () => incomeArrived(context, store, kind: 'planned', id: p.id), true),
            ('New date', () => incomeNewDate(context, store, kind: 'planned', id: p.id), false),
            ('Didn\'t happen', () => incomeSkip(store, kind: 'planned', id: p.id), false),
          ],
        ),
    ]);

    section('Cash check', [
      for (final a in cash)
        _Item(
          title: '${a.name} still ${m(balanceOf(a, store.entries, store.ious), a.currency)}?',
          meta: 'Count what is in your wallet.',
          actions: [
            ('Yes', () => _answer('cash:${a.id}'), true),
            ('Fix', () => _fixCash(store, a), false),
          ],
        ),
    ]);

    final allDone = _loaded && sections.isEmpty;
    if (allDone && !_cheered) {
      _cheered = true;
      Feel.open();
    }

    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Today, checked', style: serifStyle(34, color: c.ink)),
        const SizedBox(height: 6),
        Text(allDone ? 'Nothing left to look at.' : 'One tap each. Skip anything you\'re not sure of.', style: TextStyle(color: c.inkQuiet)),
        ...sections,
        const SizedBox(height: 26),
        Text('Anything else from today?', style: serifStyle(24, color: c.ink)),
        const SizedBox(height: 10),
        PrimaryButton('Add a line', onPressed: () => showAddSheet(context, typing: true)),
        if (allDone) ...[
          const SizedBox(height: 30),
          Center(child: Text('All done for today', style: serifStyle(26, color: c.accent, style: FontStyle.italic))),
        ],
      ]),
    );
  }

  /// Cash count differs: write the difference as an adjustment (spent and not written down, or found).
  Future<void> _fixCash(Store store, Account a) async {
    final now = balanceOf(a, store.entries, store.ious);
    final actual = await askAmount(context, 'How much cash is there?', a.currency, initial: now);
    if (actual == null) return;
    if (actual != now) {
      final diff = actual - now;
      await store.write([
        ('entry', newEntryFields(
          income: diff > 0, amount: diff.abs(), currency: a.currency, baseCurrency: store.settings!.baseCurrency, accountId: a.id,
          note: diff > 0 ? 'Cash found' : 'Cash spent, not written down', source: 'keypad',
        )..['one_off'] = diff > 0 ? true : null),
      ]);
      Feel.saved();
    }
    await _answer('cash:${a.id}');
  }
}

/// One checklist line: what it is, then its one-tap answers.
class _Item extends StatelessWidget {
  final String title;
  final String meta;
  final List<(String, Future<void> Function(), bool)> actions;
  const _Item({required this.title, required this.meta, required this.actions});

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: const TextStyle(fontSize: 16)),
        Text(meta, style: TextStyle(color: c.inkQuiet, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, onTap, main) in actions)
            PillChip(label, selected: main, fill: main ? c.accent : null, onTap: () {
              Feel.tap();
              onTap();
            }),
        ]),
      ]),
    );
  }
}
