// Home: free to spend till month end, the month in five words, where the money sits, what needs a look,
// the next 7 days, accounts and recent entries. Planning numbers are worked out on the phone (Reports 'home',
// lib/shared/free.dart and planning.dart), so this works offline.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/detections.dart';
import '../../data/feel.dart';
import '../../data/ledger.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../shared/lineup.dart' show addMonthsTo;
import '../../shared/money.dart';
import '../../tokens.dart';
import '../entry_row.dart';
import '../income.dart';
import '../link.dart' show linkName;
import '../theme.dart';
import '../widgets.dart';
import 'add_sheet.dart';
import 'confirm.dart';
import 'lineup.dart';
import 'money.dart';
import 'onboarding.dart' show monthNames;
import 'planning.dart' show CardScreen;

class HomeScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenLedger;
  const HomeScreen({super.key, required this.onOpenLedger});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  void _open(Widget page) {
    Feel.open();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final session = ref.watch(sessionProvider);
    final reports = ref.watch(reportsProvider);
    final settings = store.settings!;
    final base = settings.baseCurrency;
    final today = localToday();
    final m = int.parse(today.substring(5, 7));
    final r = reports.get('home');
    final f = asMap(r?['free']);
    final report = asMap(r?['report']);
    final coming = asList(asMap(r?['comingUp'])?['items']);
    final recent = sortedEntries(store.entries).take(5).toList();
    String fm(int v, {bool signIn = false}) => moneyText(ref, v, base, signIn: signIn);

    return RefreshIndicator(
      onRefresh: () async {
        await store.sync();
        await reports.refresh('home');
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Row(children: [
          Expanded(child: Label('${monthNames[m - 1]} · day ${int.parse(today.substring(8, 10))}')),
          IconButton(
            tooltip: session.hideAmounts ? 'Show amounts' : 'Hide amounts',
            onPressed: () {
              Feel.tap();
              session.toggleHideAmounts();
            },
            icon: Icon(session.hideAmounts ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: c.ink),
          ),
        ]),
        if (f == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
                reports.error == null ? 'Working out what is free to spend…' : 'Free to spend could not be worked out. ${reports.error}',
                style: serifStyle(22, color: c.inkQuiet, style: FontStyle.italic)),
          )
        else ...[
          // 1. Free to spend.
          InkWell(
            onTap: () => _open(const FreeScreen()),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Label('Free to spend till ${shortDate(f['monthEnd'] as String)}')),
                  InkWell(
                    onTap: () => showFreeInfo(context),
                    customBorder: const CircleBorder(),
                    child: Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.info_outline, size: 18, color: c.inkQuiet)),
                  ),
                ]),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  // Counts to the new value when it changes (not on first show).
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: asInt(f['free']).toDouble()),
                    duration: MediaQuery.of(context).disableAnimations ? Duration.zero : const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => Text(fm(v.round()), style: monoStyle(52, color: c.ink)),
                  ),
                ),
                if (f['availableNow'] != null)
                  Text.rich(TextSpan(style: TextStyle(color: c.inkQuiet, fontSize: 13), children: [
                    const TextSpan(text: 'Available now '),
                    TextSpan(text: fm(asInt(f['availableNow'])), style: monoStyle(13, color: c.ink)),
                    const TextSpan(text: ' · in your accounts today · '),
                    // The whole block opens the breakdown, which starts with Free to spend by account.
                    TextSpan(text: 'by account ›', style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)),
                    if (asList(f['coming']).isNotEmpty) TextSpan(text: '\n${_comingBasis(asList(f['coming']), fm)}'),
                  ])),
                const SizedBox(height: 2),
                Text(
                  asInt(f['free']) >= 0
                      ? 'about ${fm(asInt(f['perDay']))} a day for ${f['daysLeft']} ${f['daysLeft'] == 1 ? 'day' : 'days'}'
                      : 'short this month: tap to see why',
                  style: serifStyle(20, color: c.inkQuiet, style: FontStyle.italic),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          // 2. The month.
          if (report != null)
            InkWell(
              onTap: () => _open(const MonthReportScreen()),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: c.rule))),
                // Three to a row, label above value, so long amounts never run into each other.
                child: LayoutBuilder(builder: (context, box) {
                  final w = (box.maxWidth - 24) / 3;
                  return Wrap(spacing: 12, runSpacing: 12, children: [
                    for (final (label, key) in const [('In', 'in'), ('Gone', 'gone'), ('Debt down', 'debtDown'), ('Built', 'built'), ('Lent', 'lent')])
                      SizedBox(
                        width: w,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(label.toUpperCase(), style: labelStyle(c).copyWith(fontSize: 10, letterSpacing: 1.2), maxLines: 1),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(fm(asInt(report[key]), signIn: key == 'in'), style: monoStyle(16, color: key == 'in' ? c.accent : c.ink)),
                          ),
                        ]),
                      ),
                  ]);
                }),
              ),
            ),
          const SizedBox(height: 18),
          // 3. Where it sits.
          InkWell(
            onTap: () => _open(const WhereScreen()),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text.rich(TextSpan(style: TextStyle(color: c.inkQuiet, fontSize: 14), children: [
                  const TextSpan(text: 'Where your '),
                  TextSpan(text: fm(asInt(f['inAccounts']) + asInt(f['comingTotal'])), style: monoStyle(14, color: c.ink)),
                  const TextSpan(text: ' sits'),
                ])),
                const SizedBox(height: 8),
                JarBar(asMap(f['jars']) ?? const {}),
                const SizedBox(height: 8),
                JarLegend(asMap(f['jars']) ?? const {}, base),
              ]),
            ),
          ),
        ],
        const SizedBox(height: 14),
        // 4. Warnings, only when needed.
        _Warnings(free: f, open: _open),
        // 5. Next 7 days.
        if (coming.isNotEmpty) ...[
          const SectionHead('Next 7 days'),
          for (final it in coming.take(8))
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
              child: Row(children: [
                SizedBox(width: 60, child: Text(shortDate(it['date'] as String), style: monoStyle(12, color: c.inkQuiet))),
                Expanded(child: Text(it['name'] as String, style: const TextStyle(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(fm(asInt(it['amount']), signIn: true), style: monoStyle(14, color: asInt(it['amount']) > 0 ? c.accent : c.ink)),
              ]),
            ),
          const SizedBox(height: 26),
        ],
        // 6. Accounts.
        if (store.accounts.isNotEmpty) ...[
          SectionHead('Accounts', link: '${store.accounts.length}'),
          const SizedBox(height: 6),
          _Wallet(accounts: store.accounts, entries: store.entries, ious: store.ious),
          const SizedBox(height: 22),
        ],
        // 7. Recent.
        SectionHead('Recent', link: 'Ledger', onLink: widget.onOpenLedger),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('Tap + to write down your first entry, like “450 lunch cash”.', style: serifStyle(20, color: c.inkQuiet, style: FontStyle.italic)),
          ),
        for (final e in recent) EntryRow(e),
      ]),
    );
  }
}

/// "after ₹75,000 Salary on 7 Dec": what the month-end figure counts on still arriving.
String _comingBasis(List<Map<String, dynamic>> coming, String Function(int, {bool signIn}) fm) {
  if (coming.length == 1) {
    final l = coming.first;
    return 'Free to spend counts on ${fm(asInt(l['amount']))} ${l['name']}${l['date'] != null ? ' on ${shortDate(l['date'] as String)}' : ''}';
  }
  final sum = coming.fold<int>(0, (s, l) => s + asInt(l['amount']));
  return 'Free to spend counts on ${fm(sum)} still coming this month';
}

/// Late income, accounts short for their own charges, maybe-income, being short this month, messages to
/// confirm, and "Plan this month" once money came in.
class _Warnings extends ConsumerWidget {
  final Map<String, dynamic>? free;
  final void Function(Widget) open;
  const _Warnings({required this.free, required this.open});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final base = store.settings!.baseCurrency;
    final today = localToday();
    String fm(int v) => moneyText(ref, v, base);
    final f = free;
    final rows = <Widget>[];
    void add(IconData icon, String text, VoidCallback? onTap, {bool strong = false, List<(String, VoidCallback)> actions = const []}) =>
        rows.add(InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(icon, size: 20, color: strong ? TabulaInks.oxblood : c.accent),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: const TextStyle(fontSize: 15))),
                if (onTap != null) Icon(Icons.chevron_right, size: 18, color: c.inkQuiet),
              ]),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(left: 32),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final (i, (label, act)) in actions.indexed)
                      PillChip(label, selected: i == 0, fill: c.accent, onTap: () {
                        Feel.tap();
                        act();
                      }),
                  ]),
                ),
              ],
            ]),
          ),
        ));
    if (f != null) {
      final views = asList(f['accounts']);
      for (final l in asList(f['late'])) {
        final kind = l['kind'] as String? ?? 'source', id = l['id'] as String;
        add(Icons.schedule, '${l['name']} is late · +${fm(asInt(l['amount']))} if it arrives', null, actions: [
          ('Arrived', () => incomeArrived(context, store, kind: kind, id: id)),
          ('New date', () => incomeNewDate(context, store, kind: kind, id: id)),
          ('Didn\'t happen', () => incomeSkip(store, kind: kind, id: id)),
        ]);
      }
      for (final w in asList(f['warnings']).where((w) => w['kind'] == 'short')) {
        final acc = views.where((a) => a['id'] == w['ref']).firstOrNull;
        final need = asInt(w['amount']);
        final items = ((w['items'] as List?) ?? const []).cast<String>();
        final date = w['date'] as String?;
        // Another everyday account with enough free money can cover it in one tap.
        final donors = views
            .where((a) => a['id'] != w['ref'] && a['kind'] != 'credit_card' && asInt(a['free']) >= need)
            .toList()
          ..sort((a, b) => asInt(b['free']).compareTo(asInt(a['free'])));
        final donor = donors.firstOrNull;
        add(
          Icons.account_balance_outlined,
          '${acc?['name'] ?? 'An account'} needs ${fm(need)} more${date != null ? ' by ${shortDate(date)}' : ''}${items.isEmpty ? '' : ' for ${items.join(', ')}'}',
          () => open(const WhereScreen()),
          strong: true,
          actions: [
            if (donor != null)
              ('Move from ${donor['name']}', () => showAddSheet(context, amount: need, transferFrom: donor['id'] as String, transferTo: w['ref'] as String)),
          ],
        );
      }
      for (final w in asList(f['warnings']).where((w) => w['kind'] == 'below_min')) {
        // Usually a transfer in that isn't recorded yet (money moved from HDFC for the loan).
        final acc = views.where((a) => a['id'] == w['ref']).firstOrNull;
        final need = asInt(w['amount']);
        final donor = (views.where((a) => a['id'] != w['ref'] && a['kind'] != 'credit_card' && asInt(a['free']) >= need).toList()
              ..sort((a, b) => asInt(b['free']).compareTo(asInt(a['free']))))
            .firstOrNull;
        add(
          Icons.account_balance_outlined,
          '${acc?['name'] ?? 'An account'} is ${fm(need)} below its minimum. Did money move in?',
          () => open(const WhereScreen()),
          strong: true,
          actions: [
            if (donor != null)
              ('Record move from ${donor['name']}', () => showAddSheet(context, amount: need, transferFrom: donor['id'] as String, transferTo: w['ref'] as String)),
          ],
        );
      }
      final maybe = asList(f['maybe']);
      if (maybe.isNotEmpty) {
        final sum = maybe.fold<int>(0, (s, l) => s + asInt(l['amount']));
        add(Icons.help_outline, '${maybe.map((l) => l['name']).join(', ')} · +${fm(sum)} maybe', () => open(const FreeScreen()));
      }
      final freeNow = asInt(f['free']);
      if (freeNow < 0) {
        final parts = <(String, int)>[
          ('Lineup', asInt(f['lineupTotal'])),
          ('must-pay', asInt(f['mustTotal'])),
          ('planned', asInt(f['plannedTotal'])),
          ('goals', asInt(f['goalsTotal'])),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        final why = parts.where((p) => p.$2 > 0).take(2).map((p) => '${p.$1} ${fm(p.$2)}').join(' and ');
        add(Icons.warning_amber_outlined, 'Short ${fm(-freeNow)} this month${why.isEmpty ? '' : ': $why need more than you\'ll have'}',
            () => open(const FreeScreen()),
            strong: true);
      }
    }
    final pending = pendingDetections(store).length;
    if (pending > 0) add(Icons.sms_outlined, '$pending to confirm from messages', () => open(const ConfirmScreen()));
    final month = today.substring(0, 7);
    final cameIn = store.entries.where((e) => e.date.startsWith(month) && e.kind == 'income' && e.oneOff != true).toList();
    final session = ref.watch(sessionProvider);
    if (cameIn.isNotEmpty && session.planSkip != month && shouldSuggestPlan(store, today)) {
      final salary = cameIn.any((e) => (store.source(e.sourceId)?.name ?? '').toLowerCase().contains('salary'));
      final lastMonth = addMonthsTo('$month-01', -1).substring(0, 7);
      final last = [
        for (final p in store.monthPlans.where((p) => p.month == lastMonth && p.amount > 0))
          '${fm(p.amount)} to ${linkName(store, p.targetKind, p.targetId) ?? 'a plan'}',
      ];
      add(
        Icons.event_note_outlined,
        '${salary ? "Salary's" : "Money's"} in. Put extra towards your loan or investments this month?'
        '${last.isEmpty ? '' : '\nLast month: ${last.take(2).join(', ')}'}',
        null,
        actions: [
          ('Plan it', () => showPlanMonth(context, ref)),
          ('Not this month', () => session.setPref('planSkip', month)),
        ],
      );
    }
    if (rows.isEmpty) return const SizedBox(height: 8);
    return Padding(padding: const EdgeInsets.only(bottom: 24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows));
  }
}

/// An account's card colour: its own colour, else one per kind. Used by the wallet and the add sheet.
Color accountInk(Account a) {
  if (a.colour != null) return parseHex(a.colour!);
  return switch (a.kind) {
    'credit_card' => const Color(0xFF8A2E2A),
    'cash' => const Color(0xFFB7862E),
    'upi_wallet' => const Color(0xFF2F3E6B),
    _ => const Color(0xFF1F3A2E),
  };
}

/// Account cards you can swipe through; ink card, faint guilloché rosette, serial-style number.
class _Wallet extends StatelessWidget {
  final List<Account> accounts;
  final List<Entry> entries;
  final List<Iou> ious;
  const _Wallet({required this.accounts, required this.entries, required this.ious});

  static const _kindNames = {
    'bank': 'Savings', 'cash': 'Cash', 'upi_wallet': 'Wallet', 'foreign_cash': 'Foreign cash',
    'credit_card': 'Card', 'loan': 'Loan', 'investment': 'Investment',
  };

  Color _ink(Account a, TabulaColors c) => accountInk(a);

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final n = accounts.length;
    return SizedBox(
      height: 190,
      child: PageView.builder(
        itemCount: n,
        controller: PageController(viewportFraction: 0.94),
        padEnds: false,
        itemBuilder: (context, i) {
          final a = accounts[i];
          final ink = _ink(a, c);
          return GestureDetector(
            onTap: a.kind != 'credit_card'
                ? null
                : () {
                    Feel.open();
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardScreen(card: a)));
                  },
            child: Padding(
            padding: const EdgeInsets.only(right: 10, top: 6, bottom: 12),
            child: Container(
              decoration: BoxDecoration(
                color: ink,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 14, offset: const Offset(0, 6))],
              ),
              child: Stack(children: [
                Positioned(right: -10, top: 0, bottom: 0, child: CustomPaint(size: const Size(170, 170), painter: _Rosette())),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Label('${a.name} · ${_kindNames[a.kind]}', color: Colors.white70)),
                      Label('${i + 1} of $n', color: Colors.white70),
                    ]),
                    const Spacer(),
                    Money(balanceOf(a, entries, ious), a.currency, size: 34, color: Colors.white, minor: MinorMode.never),
                    if ((a.minBalance ?? 0) > 0) Text('keeps ${formatMoney(a.minBalance!, a.currency, minor: MinorMode.never)} minimum', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
              ]),
            ),
          ),
          );
        },
      ),
    );
  }
}

/// 12 ellipses rotated 15° apart, hairline, faint.
class _Rosette extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    final center = size.center(Offset.zero);
    canvas.translate(center.dx, center.dy);
    for (var i = 0; i < 12; i++) {
      canvas.save();
      canvas.rotate(i * 15 * 3.14159265 / 180);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: size.width * 0.9, height: size.height * 0.36), p);
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, size.width * 0.16, p);
  }

  @override
  bool shouldRepaint(_Rosette old) => false;
}

