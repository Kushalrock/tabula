// Free to spend, where your money sits, and the month report. Numbers are worked out on the phone (Reports
// 'home', 'month', 'position'; lib/shared/free.dart, a copy of shared/src/free.ts).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../shared/lineup.dart' show addMonthsTo;
import '../../tokens.dart';
import '../entry_row.dart' show shortDate;
import '../theme.dart';
import '../widgets.dart';
import 'lineup.dart' show owedActions, updateWorth;
import 'onboarding.dart' show monthNames;

int asInt(Object? v) => (v as num?)?.toInt() ?? 0;
List<Map<String, dynamic>> asList(Object? v) => [for (final x in (v as List?) ?? const []) (x as Map).cast<String, dynamic>()];
Map<String, dynamic>? asMap(Object? v) => (v as Map?)?.cast<String, dynamic>();

/// The jars "You'll have" splits into, in order, with their colours.
List<(String key, String label, Color colour)> jarKinds(TabulaColors c) => [
      ('minimums', 'Minimums', c.inkQuiet),
      ('lineup', 'Lineup', TabulaInks.indigo),
      ('must', 'Must-pay', TabulaInks.oxblood),
      ('planned', 'Planned', TabulaInks.ochre),
      ('goals', 'Goals', TabulaInks.plum),
      ('free', 'Free', c.accent),
    ];

/// One bar of jars; Free shows only when above zero.
class JarBar extends StatelessWidget {
  final Map<String, dynamic> jars;
  final double height;
  const JarBar(this.jars, {super.key, this.height = 14});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final parts = [for (final (k, _, col) in jarKinds(c)) (asInt(jars[k]), col)].where((p) => p.$1 > 0).toList();
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: SizedBox(
        height: height,
        child: parts.isEmpty
            ? Container(color: c.surface2)
            : Row(children: [
                for (final (v, col) in parts) Expanded(flex: v.clamp(1, 1 << 30), child: Container(color: col, margin: const EdgeInsets.only(right: 1))),
              ]),
      ),
    );
  }
}

class JarLegend extends ConsumerWidget {
  final Map<String, dynamic> jars;
  final String currency;
  const JarLegend(this.jars, this.currency, {super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    return Wrap(spacing: 14, runSpacing: 6, children: [
      for (final (k, label, col) in jarKinds(c))
        if (asInt(jars[k]) != 0)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 9, height: 9, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text('$label ', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
            Text(moneyText(ref, asInt(jars[k]), currency), style: monoStyle(12, color: c.ink)),
          ]),
    ]);
  }
}

Scaffold _page(BuildContext context, String title, List<Widget> children, {Future<void> Function()? onRefresh}) {
  final c = context.tc;
  final list = ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [Text(title, style: serifStyle(36, color: c.ink)), const SizedBox(height: 8), ...children]);
  return Scaffold(
    appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0),
    body: onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh, child: list),
  );
}

Widget _waiting(BuildContext context, String? error) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(child: Text(error ?? 'Loading…', style: TextStyle(color: context.tc.inkQuiet))),
    );

// ---- Free to spend breakdown -----------------------------------------------------------------------

class FreeScreen extends ConsumerWidget {
  const FreeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final reports = ref.watch(reportsProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = ref.watch(storeProvider).settings!.baseCurrency;
    final f = asMap(reports.get('home')?['free']);
    String m(int v) => moneyText(ref, v, base);
    Widget line(String sign, String label, int v, {List<Map<String, dynamic>> items = const [], bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              SizedBox(width: 22, child: Text(sign, style: monoStyle(16, color: c.inkQuiet))),
              Expanded(child: Text(label, style: strong ? serifStyle(22, color: c.ink) : const TextStyle(fontSize: 16))),
              Text(m(v), style: monoStyle(strong ? 20 : 16, color: strong ? c.accent : c.ink)),
            ]),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.only(left: 22, top: 4),
                child: Row(children: [
                  Expanded(
                    child: Text('${it['name']}${it['date'] != null ? ' · ${shortDate(it['date'] as String)}' : ''}',
                        style: TextStyle(color: c.inkQuiet, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  Text(m(asInt(it['amount'])), style: monoStyle(13, color: c.inkQuiet)),
                ]),
              ),
          ]),
        );
    if (f == null) return _page(context, 'Free to spend', [_waiting(context, reports.error)]);
    final free = asInt(f['free']);
    final late = asList(f['late']);
    final maybe = asList(f['maybe']);
    return _page(context, 'Free to spend', onRefresh: () => reports.refresh('home'), [
      Text('Till ${shortDate(f['monthEnd'] as String)}: what is in your accounts and still coming, less what already has a job.',
          style: TextStyle(color: c.inkQuiet)),
      if (asList(f['accounts']).isNotEmpty) ...[
        const SizedBox(height: 18),
        FreeByAccount(f, base),
        const SizedBox(height: 22),
        const SectionHead('The whole sum'),
      ],
      const SizedBox(height: 14),
      const DoubleRule(),
      line('', 'Money in accounts now', asInt(f['inAccounts'])),
      line('+', 'Income still coming', asInt(f['comingTotal']), items: asList(f['coming'])),
      line('−', 'Minimum balances', asInt(f['minimums'])),
      line('−', 'Lineup needed by month end', asInt(f['lineupTotal']), items: asList(f['lineup'])),
      line('−', 'Must pay this month', asInt(f['mustTotal']), items: asList(f['must'])),
      line('−', 'Planned', asInt(f['plannedTotal']), items: asList(f['planned'])),
      line('−', 'Kept in goals', asInt(f['goalsTotal'])),
      const SizedBox(height: 4),
      const DoubleRule(),
      line('=', 'Free to spend', free, strong: true),
      Text(
        free >= 0
            ? 'About ${m(asInt(f['perDay']))} a day for ${f['daysLeft']} days.'
            : 'Short by ${m(-free)}. What is already promised is more than you will have by month end.',
        style: TextStyle(color: c.inkQuiet),
      ),
      if (late.isNotEmpty || maybe.isNotEmpty) ...[
        const SizedBox(height: 24),
        const SectionHead('Not counted'),
        for (final l in late) _note(context, '${l['name']} was due ${shortDate(l['date'] as String)}', '+${m(asInt(l['amount']))} if it arrives'),
        for (final l in maybe) _note(context, '${l['name']}${l['date'] != null ? ' · ${shortDate(l['date'] as String)}' : ''}', '+${m(asInt(l['amount']))} maybe'),
      ],
    ]);
  }
}

/// Where Free to spend sits, account by account: each spendable account's free part (balance − minimum − what
/// is held for things paid from it), cards' bills, and lines that add back up to the big number:
/// accounts free − card bills + income still coming − holds not tied to an account − goals = Free to spend.
class FreeByAccount extends ConsumerWidget {
  final Map<String, dynamic> f;
  final String currency;
  const FreeByAccount(this.f, this.currency, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    String m(int v) => moneyText(ref, v, currency);
    final accounts = asList(f['accounts']);
    final spend = accounts.where((a) => a['kind'] != 'credit_card').toList();
    final cards = accounts.where((a) => a['kind'] == 'credit_card').toList();
    final accountsFree = spend.fold(0, (s, a) => s + asInt(a['free']));
    final cardsBill = cards.fold(0, (s, a) => s + asInt(a['free']));
    final tied = accounts.fold(0, (s, a) => s + asInt(a['held']));
    final unassigned = asInt(f['lineupTotal']) + asInt(f['mustTotal']) + asInt(f['plannedTotal']) - tied;
    final coming = asInt(f['comingTotal']), goals = asInt(f['goalsTotal']);
    Widget account(Map<String, dynamic> a, {required bool card}) {
      final free = asInt(a['free']), held = asInt(a['held']), min = asInt(a['min']), bal = asInt(a['balance']);
      final short = a['short'] == true;
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(a['name'] as String, style: const TextStyle(fontSize: 16))),
            Text(card ? '−${m(free)}' : m(free), style: monoStyle(16, color: free < 0 ? TabulaInks.oxblood : c.ink)),
          ]),
          const SizedBox(height: 2),
          Text(
            card
                ? 'owes ${m(bal < 0 ? -bal : 0)} now${held > 0 ? ' + ${m(held)} still to land before the bill' : ''}'
                : ['has ${m(bal)}', if (min > 0) 'minimum ${m(min)}', if (held > 0) '${m(held)} for what is paid from it'].join(' · '),
            style: TextStyle(color: c.inkQuiet, fontSize: 13),
          ),
          if (short)
            Text('Short by ${m(-free)} for its own charges. Move money in before they go out.',
                style: const TextStyle(color: TabulaInks.oxblood, fontSize: 13)),
        ]),
      );
    }

    Widget sum(String sign, String label, int v, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(width: 22, child: Text(sign, style: monoStyle(14, color: c.inkQuiet))),
            Expanded(child: Text(label, style: TextStyle(fontSize: strong ? 15 : 13, color: strong ? c.ink : c.inkQuiet))),
            Text(m(v), style: monoStyle(strong ? 15 : 13, color: strong ? c.accent : c.ink)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionHead('By account'),
      Text('What is free in each account after its minimum and what is paid from it.', style: TextStyle(color: c.inkQuiet, fontSize: 13)),
      for (final a in spend) account(a, card: false),
      for (final a in cards) account(a, card: true),
      const SizedBox(height: 8),
      sum('', 'Free in accounts', accountsFree),
      if (cards.isNotEmpty) sum('−', 'Card bills', cardsBill),
      if (coming != 0) sum('+', 'Income still coming', coming),
      if (unassigned != 0) sum('−', 'Held, not tied to an account', unassigned),
      if (goals != 0) sum('−', 'Kept in goals', goals),
      sum('=', 'Free to spend', asInt(f['free']), strong: true),
    ]);
  }
}

Widget _note(BuildContext context, String a, String b) {
  final c = context.tc;
  return Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
    child: Row(children: [
      Expanded(child: Text(a)),
      Text(b, style: monoStyle(14, color: c.inkQuiet)),
    ]),
  );
}

// ---- Where your money sits -------------------------------------------------------------------------

class WhereScreen extends ConsumerWidget {
  const WhereScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final reports = ref.watch(reportsProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = ref.watch(storeProvider).settings!.baseCurrency;
    final f = asMap(reports.get('home')?['free']);
    String m(int v) => moneyText(ref, v, base);
    if (f == null) return _page(context, 'Where it sits', [_waiting(context, reports.error)]);
    final jars = asMap(f['jars']) ?? const {};
    final have = asInt(f['inAccounts']) + asInt(f['comingTotal']);
    return _page(context, 'Where it sits', onRefresh: () => reports.refresh('home'), [
      Text.rich(TextSpan(style: serifStyle(24, color: c.ink), children: [
        const TextSpan(text: 'By month end you\'ll have '),
        TextSpan(text: m(have), style: monoStyle(21)),
        const TextSpan(text: '. Each part already has a job.'),
      ])),
      const SizedBox(height: 14),
      JarBar(jars, height: 18),
      const SizedBox(height: 10),
      JarLegend(jars, base),
      const SizedBox(height: 22),
      const SectionHead('By account'),
      for (final a in asList(f['accounts']))
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(a['name'] as String, style: const TextStyle(fontSize: 16))),
              Text(m(asInt(a['balance'])), style: monoStyle(16)),
            ]),
            const SizedBox(height: 2),
            Text(
              a['kind'] == 'credit_card'
                  ? 'Owes ${m(-asInt(a['balance']) < 0 ? 0 : -asInt(a['balance']))} now${asInt(a['held']) > 0 ? ' + ${m(asInt(a['held']))} still to land before the bill' : ''}'
                  : [
                      if (asInt(a['min']) > 0) 'minimum ${m(asInt(a['min']))}',
                      if (asInt(a['held']) > 0) '${m(asInt(a['held']))} for what is paid from it',
                      '${m(asInt(a['free']))} free',
                    ].join(' · '),
              style: TextStyle(color: a['short'] == true ? TabulaInks.oxblood : c.inkQuiet, fontSize: 13),
            ),
            if (a['short'] == true)
              Text('Short by ${m(-asInt(a['free']))} for its own charges. Move money in before they go out.',
                  style: const TextStyle(color: TabulaInks.oxblood, fontSize: 13)),
          ]),
        ),
    ]);
  }
}

// ---- Month report ----------------------------------------------------------------------------------

class MonthReportScreen extends ConsumerStatefulWidget {
  const MonthReportScreen({super.key});
  @override
  ConsumerState<MonthReportScreen> createState() => _MonthReportState();
}

class _MonthReportState extends ConsumerState<MonthReportScreen> {
  int _back = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final reports = ref.watch(reportsProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = ref.watch(storeProvider).settings!.baseCurrency;
    final now = DateTime.now();
    final month = addMonthsTo('${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-01', -_back).substring(0, 7);
    final r = reports.get('month', {'month': month});
    String m(int v) => moneyText(ref, v, base);
    final name = '${monthNames[int.parse(month.substring(5, 7)) - 1]} ${month.substring(0, 4)}';
    Widget line(String label, int v, String hint, {List<(String, int)> parts = const []}) => Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text(label, style: serifStyle(22, color: c.ink))),
              Text(m(v), style: monoStyle(18)),
            ]),
            Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
            for (final (l, x) in parts)
              if (x != 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 12),
                  child: Row(children: [
                    Expanded(child: Text(l, style: TextStyle(color: c.inkQuiet, fontSize: 13))),
                    Text(m(x), style: monoStyle(13, color: c.inkQuiet)),
                  ]),
                ),
          ]),
        );
    return _page(context, 'The month', onRefresh: () => reports.refresh('month', {'month': month}), [
      Row(children: [
        IconButton(tooltip: 'Month before', onPressed: () => setState(() => _back++), icon: Icon(Icons.chevron_left, color: c.ink)),
        Expanded(child: Center(child: Label(name))),
        IconButton(
          tooltip: 'Month after',
          onPressed: _back == 0 ? null : () => setState(() => _back--),
          icon: Icon(Icons.chevron_right, color: _back == 0 ? c.rule : c.ink),
        ),
      ]),
      const DoubleRule(),
      if (r == null) _waiting(context, reports.error),
      if (r != null) ...[
        line('In', asInt(r['in']), 'Money that came in.', parts: [('of it one-off', asInt(r['oneOff']))]),
        line('Gone', asInt(r['gone']), 'Spent and not coming back.', parts: [
          ('Everyday spending', asInt(r['goneDaily'])),
          ('Lineup\'s share of the month', asInt(r['goneLineup'])),
          ('Loan interest', asInt(r['interest'])),
          ('Written off', asInt(r['writtenOff'])),
        ]),
        line('Debt down', asInt(r['debtDown']), 'Loan payments, less interest.'),
        line('Built', asInt(r['built']), 'Put into investments and goals.'),
        line('Lent', asInt(r['lent']), 'Lent to friends, less what came back.'),
        line('Transfers', asInt(r['transfers']), 'Between your own accounts and card bills. Never spending.'),
      ],
    ]);
  }
}

/// The ⓘ next to Free to spend: the formula in plain words.
Future<void> showFreeInfo(BuildContext context) => showSheet<void>(context, (ctx) {
      final c = ctx.tc;
      Widget line(String a, String b) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 22, child: Text(a, style: monoStyle(16, color: c.accent))),
              Expanded(child: Text(b, style: const TextStyle(fontSize: 15))),
            ]),
          );
      return SheetBody(children: [
        Text('What is free to spend?', style: serifStyle(28, color: c.ink)),
        const SizedBox(height: 8),
        Text('The money you can spend on anything between now and month end, after everything that already has a job.',
            style: TextStyle(color: c.inkQuiet)),
        const SizedBox(height: 10),
        line('', 'What is in your bank, cash and wallets now, less what cards owe'),
        line('+', 'Income still coming this month that you are sure of'),
        line('−', 'Minimum balances you must keep'),
        line('−', 'Lineup: the share of each subscription, plan or bill used up by month end'),
        line('−', 'EMIs and fixed investments still to pay this month'),
        line('−', 'Planned spending and this month\'s plans'),
        line('−', 'Money kept in goals'),
        const SizedBox(height: 6),
        Text('Late or "maybe" income is never counted. Spending you have written down is already out of your balances.',
            style: TextStyle(color: c.inkQuiet, fontSize: 13)),
      ]);
    });

// ---- Where you stand -------------------------------------------------------------------------------

/// A quiet, estimated net position (Reports 'position', lib/shared/position.dart). Only as fresh as its oldest part, which is
/// named; tapping a fund updates its worth, tapping a loan opens pay / edit to refresh what is left.
class StandScreen extends ConsumerWidget {
  const StandScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final reports = ref.watch(reportsProvider);
    final store = ref.watch(storeProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = store.settings!.baseCurrency;
    final r = reports.get('position');
    String m(int v) => moneyText(ref, v, base);
    if (r == null) return _page(context, 'Where you stand', [_waiting(context, reports.error)]);
    final have = asList(r['have']), owe = asList(r['owe']);
    final asOf = r['asOf'] as String?;
    final oldest = [...have, ...owe].where((l) => l['asOf'] == asOf).firstOrNull;
    String kindWord(Object? k) => switch (k) {
          'investment' => 'value',
          'owed' => 'amount left',
          'friend' => 'balance',
          _ => 'balance',
        };
    Future<void> tap(Map<String, dynamic> l) async {
      final id = l['id'] as String;
      if (l['kind'] == 'investment') {
        final i = store.investment(id);
        if (i != null) await updateWorth(context, ref, i);
      } else if (l['kind'] == 'owed') {
        final o = store.owedItem(id);
        if (o != null) await owedActions(context, ref, o);
      } else {
        return;
      }
      await reports.refresh('position');
    }

    Widget line(Map<String, dynamic> l) {
      final tappable = l['kind'] == 'investment' || l['kind'] == 'owed';
      return InkWell(
        onTap: tappable ? () => tap(l) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l['name'] as String, style: const TextStyle(fontSize: 15)),
                if (l['asOf'] != null) Text('updated ${shortDate(l['asOf'] as String)}', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
              ]),
            ),
            Text(m(asInt(l['amount']).abs()), style: monoStyle(15)),
            if (tappable) Icon(Icons.chevron_right, size: 18, color: c.inkQuiet),
          ]),
        ),
      );
    }

    return _page(context, 'Where you stand', onRefresh: () => reports.refresh('position'), [
      Text(m(asInt(r['net'])), style: monoStyle(40, color: c.ink)),
      if (asOf != null) Text('Estimated · as of ${shortDate(asOf)}', style: TextStyle(color: c.inkQuiet)),
      if (oldest != null && asOf != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${oldest['name']} ${kindWord(oldest['kind'])} last updated ${shortDate(asOf)}', style: TextStyle(color: c.inkQuiet, fontSize: 13)),
        ),
      const SizedBox(height: 22),
      SectionHead('You have', link: m(asInt(r['haveTotal']))),
      if (have.isEmpty) Text('Nothing yet.', style: TextStyle(color: c.inkQuiet)),
      for (final l in have) line(l),
      const SizedBox(height: 22),
      SectionHead('You owe', link: m(asInt(r['oweTotal']).abs())),
      if (owe.isEmpty) Text('Nothing owed.', style: TextStyle(color: c.inkQuiet)),
      for (final l in owe) line(l),
    ]);
  }
}
