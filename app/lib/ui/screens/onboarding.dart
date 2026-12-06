// Guided setup for newcomers. First a few skippable intro cards (what Tabula does, reading SMS, privacy; once per
// device, meta intro.done), then "What do you want Tabula for?" (settings.mode), then a few short steps,
// every one skippable, with defaults filled in:
//   full:   currency → accounts → regular income → Lineup quick picks → loans → investments → daily review
//   splits: currency → friends → first trip
// Nothing is written until Done; the walkthrough follows.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ids.dart';
import '../../shared/dates.dart';
import '../../shared/lineup.dart' show addMonthsTo, monthEndOf;
import '../../shared/money.dart';
import '../../shared/owed.dart' show emiLeft;
import '../entry_row.dart' show shortDate;
import '../theme.dart';
import '../widgets.dart';
import 'tour.dart' show TourCard, TourPages;

const monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

class _Acc {
  String kind;
  final name = TextEditingController();
  final balance = TextEditingController();
  final min = TextEditingController();
  final limit = TextEditingController();
  final billDay = TextEditingController();
  final dueDay = TextEditingController();
  _Acc(this.kind, String n) {
    name.text = n;
  }
}

class _Income {
  final name = TextEditingController(text: 'Salary');
  final amount = TextEditingController();
  final day = TextEditingController(text: '1');
}

class _Pick {
  final String name, kind;
  final int days;
  final int inr;
  bool on = false;
  final amount = TextEditingController();
  late String endsOn;
  _Pick(this.name, this.kind, this.days, this.inr);
}

class _Loan {
  final name = TextEditingController();
  final monthly = TextEditingController();
  final months = TextEditingController();
  final day = TextEditingController(text: '5');
}

class _Sip {
  final name = TextEditingController();
  final amount = TextEditingController();
  final day = TextEditingController(text: '10');
}

class _Friend {
  final name = TextEditingController();
  final email = TextEditingController();
}

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _State();
}

class _State extends ConsumerState<OnboardingScreen> {
  /// Intro cards first; null while checking whether this phone has seen them.
  bool? _intro;
  String? _mode;
  String? _currency;
  int _step = 0;
  bool _busy = false;
  final _accounts = <_Acc>[_Acc('cash', 'Cash'), _Acc('bank', '')];
  final _income = <_Income>[_Income()];
  final _picks = <_Pick>[
    _Pick('Netflix', 'auto', 30, 64900),
    _Pick('Spotify', 'auto', 30, 11900),
    _Pick('YouTube Premium', 'auto', 30, 14900),
    _Pick('Amazon Prime', 'auto', 365, 149900),
    _Pick('Phone recharge', 'prepaid', 84, 97900),
    _Pick('Rent', 'bill', 30, 0),
    _Pick('Insurance', 'bill', 365, 0),
    _Pick('Skincare', 'runs_out', 60, 150000),
  ];
  final _loans = <_Loan>[];
  final _sips = <_Sip>[];
  String _review = '21:30';
  final _friends = <_Friend>[_Friend()];
  final _trip = TextEditingController();

  List<String> get _steps => _mode == 'splits'
      ? const ['mode', 'currency', 'friends', 'trip']
      : const ['mode', 'currency', 'accounts', 'income', 'lineup', 'loans', 'investments', 'review'];

  @override
  void initState() {
    super.initState();
    final today = localToday();
    for (final p in _picks) {
      p.endsOn = addDays(today, p.days == 365 ? 180 : p.days ~/ 2);
    }
    ref.read(dbProvider).getMeta('intro.done').then((v) {
      if (mounted) setState(() => _intro = v == null);
    });
  }

  /// The intro covers what the after-setup tour would, so the tour is not shown again (it stays in More).
  Future<void> _introDone() async {
    final db = ref.read(dbProvider);
    await db.setMeta('intro.done', '1');
    await db.setMeta('tour.done', '1');
    if (mounted) setState(() => _intro = false);
  }

  List<TourCard> _introCards() {
    final private = ref.read(sessionProvider).private;
    return [
      const TourCard(Icons.savings_outlined, 'Free to spend',
          'One number on Home: what you can spend on anything till month end. Money that already has a job (bills, EMIs, minimum balances) is kept aside first. Tap it to see the sum, account by account.'),
      const TourCard(Icons.autorenew, 'Lineup',
          'Things that come round: Netflix, phone recharge, rent, EMIs, SIPs. Their share is kept aside before they charge, so a renewal never catches you short.'),
      const TourCard(Icons.call_split, 'Splits and trips',
          'Split a bill and see who owes whom. Start a trip and everything you add is split with the people on it. Friends don\'t need Tabula.'),
      TourCard(
        Icons.sms_outlined,
        'Payments from SMS',
        private
            ? 'If you allow it, Tabula reads bank and card SMS that look like payments and puts them in To confirm. They are read on this phone and never leave it. Android asks you first; turn it off any time in Settings.'
            : 'If you allow it, Tabula reads bank and card SMS that look like payments and puts them in To confirm. Only those messages go to your server; nothing else is read. Android asks you first; turn it off any time in Settings.',
        action: const _AllowSms(),
      ),
      TourCard(
        Icons.lock_outline,
        'Private by default',
        private
            ? 'Everything stays on this phone: no account, no ads, no tracking. Save an encrypted backup file now and then; a reminder comes weekly. Hide amounts with one tap, and turn on App lock in Settings.'
            : 'Your money lives on your own server, not ours: no ads, no tracking. Hide amounts with one tap, and turn on App lock in Settings.',
      ),
    ];
  }

  void _pickCurrency(String c) => setState(() {
        _currency = c;
        for (final p in _picks) {
          p.amount.text = c == 'INR' && p.inr > 0 ? amountInput(p.inr, c) : '';
        }
      });

  bool get _canNext => switch (_steps[_step]) {
        'mode' => _mode != null,
        'currency' => _currency != null,
        _ => true,
      };

  void _next() {
    Feel.tap();
    if (_step == _steps.length - 1) {
      _finish();
    } else {
      setState(() => _step++);
    }
  }

  void _back() {
    Feel.tap();
    if (_step > 0) setState(() => _step--);
  }

  int? _amt(TextEditingController t) => parseAmount(t.text.trim(), _currency!);
  int? _day(TextEditingController t) {
    final d = int.tryParse(t.text.trim());
    return d == null || d < 1 || d > 31 ? null : d;
  }

  Future<void> _finish() async {
    final store = ref.read(storeProvider);
    final session = ref.read(sessionProvider);
    final cur = _currency!;
    final today = localToday();
    setState(() => _busy = true);
    final writes = <(String, Map<String, dynamic>)>[];
    final accountIds = <String>[];
    var sort = 0;
    if (_mode == 'splits') {
      // Splits mode: a Cash account quietly, so entries have somewhere to come from.
      writes.add(('account', {
        'id': newId(), 'name': 'Cash', 'nickname': 'cash', 'kind': 'cash', 'currency': cur, 'opening_balance': 0, 'colour': null, 'last4': null,
        'archived': false, 'sort': 0,
      }));
      final memberIds = <String>[];
      for (final f in _friends.where((f) => f.name.text.trim().isNotEmpty)) {
        final id = newId();
        memberIds.add(id);
        writes.add(('person', {
          'id': id, 'name': f.name.text.trim(), 'email': f.email.text.trim().isEmpty ? null : f.email.text.trim().toLowerCase(), 'upi_id': null,
          'archived': false,
        }));
      }
      if (_trip.text.trim().isNotEmpty) {
        final id = newId();
        writes.add(('event', {
          'id': id, 'name': _trip.text.trim(), 'kind': 'trip', 'start': today, 'end': null, 'currency': cur, 'budget': null,
          'member_ids': memberIds, 'trip_rate': null, 'colour': '#2F3E6B', 'settled': false, 'archived': false,
        }));
      }
    } else {
      // Untouched extra rows are dropped; Cash is always there so entries have somewhere to come from.
      final keep = _accounts.where((a) => a.kind == 'cash' || a.name.text.trim().isNotEmpty || a.balance.text.trim().isNotEmpty).toList();
      if (!keep.any((a) => a.kind == 'cash')) keep.insert(0, _Acc('cash', 'Cash'));
      _accounts
        ..clear()
        ..addAll(keep);
      for (final a in _accounts) {
        final name = a.name.text.trim().isEmpty ? (a.kind == 'cash' ? 'Cash' : a.kind == 'credit_card' ? 'Card' : a.kind == 'upi_wallet' ? 'Wallet' : 'Bank') : a.name.text.trim();
        final bal = _amt(a.balance) ?? 0;
        final id = newId();
        accountIds.add(id);
        writes.add(('account', {
          'id': id, 'name': name, 'nickname': name.toLowerCase().split(RegExp(r'\s+')).first, 'kind': a.kind, 'currency': cur,
          'opening_balance': a.kind == 'credit_card' ? -bal : bal, 'colour': null, 'last4': null, 'archived': false, 'sort': sort++,
          'min_balance': a.kind == 'credit_card' ? null : _amt(a.min),
          'credit_limit': a.kind == 'credit_card' ? _amt(a.limit) : null,
          'bill_day': a.kind == 'credit_card' ? _day(a.billDay) : null,
          'due_day': a.kind == 'credit_card' ? _day(a.dueDay) : null,
        }));
      }
      final bi = _accounts.indexWhere((a) => a.kind == 'bank');
      final bank = bi >= 0 ? accountIds[bi] : accountIds.firstOrNull;
      for (final s in _income) {
        final v = _amt(s.amount);
        if (v == null || v == 0) continue;
        writes.add(('source', {
          'id': newId(), 'name': s.name.text.trim().isEmpty ? 'Salary' : s.name.text.trim(), 'direction': 'income', 'expected': v,
          'day': _day(s.day) ?? 1, 'grace_days': 3, 'recurring': true, 'keywords': <String>[s.name.text.trim().toLowerCase()], 'archived': false,
        }));
      }
      for (final p in _picks.where((p) => p.on)) {
        writes.add(('lineup_item', {
          'id': newId(), 'name': p.name, 'kind': p.kind, 'ends_on': p.endsOn, 'started_on': addDays(p.endsOn, -p.days),
          'usual_amount': _amt(p.amount) ?? 0, 'usual_days': p.days, 'currency': cur, 'options': null, 'match': p.name.toLowerCase(),
          'account_id': bank, 'category_id': null, 'remind_days': 3, 'set_aside': 0, 'active': true, 'note': null,
        }));
      }
      for (final l in _loans.where((l) => l.name.text.trim().isNotEmpty)) {
        final m = _amt(l.monthly) ?? 0;
        final n = int.tryParse(l.months.text.trim()) ?? 0;
        writes.add(('owed', {
          'id': newId(), 'name': l.name.text.trim(), 'kind': 'emi', 'left': emiLeft(m, n), 'must_amount': m, 'due_day': _day(l.day),
          'months_left': n, 'usual_amount': null, 'currency': cur, 'account_id': bank, 'remind_days': 3, 'active': true, 'note': null,
        }));
      }
      for (final s in _sips.where((s) => s.name.text.trim().isNotEmpty)) {
        writes.add(('investment', {
          'id': newId(), 'name': s.name.text.trim(), 'mode': 'fixed', 'amount': _amt(s.amount) ?? 0, 'day': _day(s.day), 'currency': cur,
          'account_id': bank, 'put_in': 0, 'worth': null, 'worth_on': null, 'remind_days': 1, 'active': true, 'note': null,
        }));
      }
    }
    writes.add(('settings', {
      'id': 'main', 'base_currency': cur, 'grouping': cur == 'INR' ? 'indian' : 'international', 'fy_start_month': cur == 'INR' ? 4 : 1,
      'default_account_id': null, 'onboarded': true, 'mode': _mode,
    }));
    await store.write(writes);
    if (_mode == 'full') {
      await session.setPref('review', _review == 'off' ? 'off' : 'daily');
      if (_review != 'off') await session.setPref('reviewTime', _review);
      await ref.read(deviceProvider).applyReview(session);
    }
    Feel.saved();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    if (_intro != false) {
      return Scaffold(
        body: SafeArea(child: _intro == null ? const SizedBox.shrink() : TourPages(cards: _introCards(), onDone: _introDone, doneLabel: 'Set up')),
      );
    }
    final step = _steps[_step];
    final optional = !const {'mode', 'currency'}.contains(step);
    final last = _step == _steps.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(children: [
              if (_step > 0) IconButton(tooltip: 'Back', onPressed: _back, icon: Icon(Icons.arrow_back, color: c.ink)) else const SizedBox(width: 48),
              Expanded(
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < _steps.length; i++)
                    Container(
                      width: i == _step ? 18 : 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(color: i <= _step ? c.accent : c.ruleStrong, borderRadius: BorderRadius.circular(99)),
                    ),
                ]),
              ),
              if (optional && !last)
                TextButton(onPressed: _next, child: Text('Skip', style: TextStyle(color: c.inkQuiet)))
              else
                const SizedBox(width: 64),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: switch (step) {
              'mode' => _modeStep(c),
              'currency' => _currencyStep(c),
              'accounts' => _accountsStep(c),
              'income' => _incomeStep(c),
              'lineup' => _lineupStep(c),
              'loans' => _loansStep(c),
              'investments' => _sipsStep(c),
              'review' => _reviewStep(c),
              'friends' => _friendsStep(c),
              _ => _tripStep(c),
            }),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: PrimaryButton(
              last ? 'Done' : 'Next',
              onPressed: !_canNext || _busy || (last && store.categories.isEmpty) ? null : _next,
            ),
          ),
          if (last && store.categories.isEmpty)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Fetching your categories…', style: TextStyle(color: c.inkQuiet))),
        ]),
      ),
    );
  }

  List<Widget> _title(TabulaColors c, String t, String hint) => [
        Text(t, style: serifStyle(34, color: c.ink)),
        const SizedBox(height: 8),
        Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 15)),
        const SizedBox(height: 20),
      ];

  Widget _choice(TabulaColors c, String title, String hint, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: on ? c.surface2 : null,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? c.accent : c.ruleStrong, width: on ? 2 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: serifStyle(24, color: c.ink)),
            const SizedBox(height: 4),
            Text(hint, style: TextStyle(color: c.inkQuiet)),
          ]),
        ),
      );

  List<Widget> _modeStep(TabulaColors c) => [
        ..._title(c, 'What do you want Tabula for?', 'So Tabula only asks about what you need. You can change this any time in Settings.'),
        _choice(c, 'Everything', 'Know what is really free to spend: accounts, bills, loans, savings.', _mode == 'full', () => setState(() => _mode = 'full')),
        _choice(c, 'Just trips and splitting', 'Split costs with friends and see who owes whom. Nothing else to set up.', _mode == 'splits',
            () => setState(() => _mode = 'splits')),
      ];

  List<Widget> _currencyStep(TabulaColors c) => [
        ..._title(c, 'Your currency', 'Totals and Free to spend are shown in it. Other currencies keep their own amount and rate.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final cur in knownCurrencies) PillChip(cur, selected: cur == _currency, fill: c.accent, onTap: () => _pickCurrency(cur)),
        ]),
      ];

  List<Widget> _accountsStep(TabulaColors c) {
    const kinds = {'cash': 'Cash', 'bank': 'Bank', 'credit_card': 'Card', 'upi_wallet': 'Wallet'};
    return [
      ..._title(c, 'Where your money is', 'Free to spend starts from what each holds right now. Rough is fine; you can correct it later.'),
      for (final a in _accounts)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.ruleStrong)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Label(kinds[a.kind]!),
              const Spacer(),
              InkWell(onTap: () => setState(() => _accounts.remove(a)), child: Icon(Icons.close, size: 18, color: c.inkQuiet)),
            ]),
            if (a.kind != 'cash') TextField(controller: a.name, decoration: InputDecoration(labelText: 'Name', hintText: a.kind == 'credit_card' ? 'Axis card' : 'HDFC')),
            const SizedBox(height: 8),
            AmountField(a.balance, a.kind == 'credit_card' ? 'Owes now' : 'Has now'),
            if (a.kind == 'bank') ...[
              const SizedBox(height: 8),
              AmountField(a.min, 'Minimum to keep (optional)'),
            ],
            if (a.kind == 'credit_card') ...[
              const SizedBox(height: 8),
              AmountField(a.limit, 'Limit (optional)'),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: a.billDay, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Bill on day'))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: a.dueDay, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Due on day'))),
              ]),
            ],
          ]),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final k in kinds.entries) PillChip('+ ${k.value}', dashed: true, onTap: () => setState(() => _accounts.add(_Acc(k.key, k.key == 'cash' ? 'Cash' : '')))),
      ]),
    ];
  }

  List<Widget> _incomeStep(TabulaColors c) => [
        ..._title(c, 'Money that comes in', 'Income still to come this month counts towards Free to spend. Add your salary and the day it usually arrives.'),
        for (final s in _income)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Expanded(flex: 3, child: TextField(controller: s.name, decoration: const InputDecoration(labelText: 'What'))),
              const SizedBox(width: 8),
              Expanded(flex: 3, child: AmountField(s.amount, 'Amount')),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: TextField(controller: s.day, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Day'))),
            ]),
          ),
        Align(alignment: Alignment.centerLeft, child: PillChip('+ Another', dashed: true, onTap: () => setState(() => _income.add(_Income()..name.clear())))),
      ];

  List<Widget> _lineupStep(TabulaColors c) => [
        ..._title(c, 'Things that come round', 'Tap what you pay for, so its share is kept aside before it charges. Change the amount or date if it is off.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in _picks) PillChip(p.name, selected: p.on, fill: c.accent, onTap: () => setState(() => p.on = !p.on)),
        ]),
        const SizedBox(height: 14),
        for (final p in _picks.where((p) => p.on))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.name, style: const TextStyle(fontSize: 15)),
                  Text(p.days == 365 ? 'every year' : 'every ${p.days} days', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
                ]),
              ),
              SizedBox(width: 110, child: AmountField(p.amount, 'Amount')),
              const SizedBox(width: 8),
              PillChip(shortDate(p.endsOn), onTap: () async {
                final d = await showDatePicker(context: context, initialDate: DateTime.parse(p.endsOn), firstDate: DateTime(2020), lastDate: DateTime(2100));
                if (d != null) setState(() => p.endsOn = ymd(d.year, d.month, d.day));
              }),
            ]),
          ),
        if (_picks.any((p) => p.on)) Text('The date is when it next charges or runs out.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
      ];

  List<Widget> _loansStep(TabulaColors c) {
    final today = localToday();
    return [
      ..._title(c, 'Loans and EMIs', 'Optional. The monthly part is kept aside, so an EMI never comes out of Free to spend by surprise.'),
      for (final l in _loans) ...[
        TextField(controller: l.name, decoration: const InputDecoration(labelText: 'Name', hintText: 'Phone EMI, education loan')),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(flex: 3, child: AmountField(l.monthly, 'Monthly', onChanged: (_) => setState(() {}))),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: TextField(controller: l.months, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Months left'), onChanged: (_) => setState(() {}))),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: TextField(controller: l.day, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Due day'))),
        ]),
        Builder(builder: (_) {
          final m = _amt(l.monthly) ?? 0, n = int.tryParse(l.months.text) ?? 0;
          return Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 16),
            child: Text(m > 0 && n > 0 ? '${formatMoney(emiLeft(m, n), _currency!, minor: MinorMode.never)} left, ends ${shortDate(monthEndOf(addMonthsTo(today, n - 1)))}' : '',
                style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          );
        }),
      ],
      Align(alignment: Alignment.centerLeft, child: PillChip('+ A loan or EMI', dashed: true, onTap: () => setState(() => _loans.add(_Loan())))),
      const SizedBox(height: 10),
      Text('Loans with no fixed end can be added later in the Lineup.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
    ];
  }

  List<Widget> _sipsStep(TabulaColors c) => [
        ..._title(c, 'Investments', 'Optional. A fixed monthly amount, like a SIP, is kept aside each month so it is not spent by accident.'),
        for (final s in _sips)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Expanded(flex: 3, child: TextField(controller: s.name, decoration: const InputDecoration(labelText: 'Name'))),
              const SizedBox(width: 8),
              Expanded(flex: 3, child: AmountField(s.amount, 'Monthly')),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: TextField(controller: s.day, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Day'))),
            ]),
          ),
        Align(alignment: Alignment.centerLeft, child: PillChip('+ An investment', dashed: true, onTap: () => setState(() => _sips.add(_Sip())))),
      ];

  List<Widget> _reviewStep(TabulaColors c) => [
        ..._title(c, 'A minute each evening', 'A short checklist keeps the numbers right: payments to confirm, things due, anything missed. It ends when you are done.'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in const ['20:00', '21:30', '22:30']) PillChip(t, selected: _review == t, fill: c.accent, onTap: () => setState(() => _review = t)),
          PillChip('Other time', selected: !const ['20:00', '21:30', '22:30', 'off'].contains(_review), fill: c.accent, onTap: () async {
            final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 21, minute: 30));
            if (t != null) setState(() => _review = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
          }),
          PillChip('No reminder', selected: _review == 'off', fill: c.accent, onTap: () => setState(() => _review = 'off')),
        ]),
      ];

  List<Widget> _friendsStep(TabulaColors c) => [
        ..._title(c, 'Who do you split with?', 'So splitting a bill takes one tap. Names are enough; they don\'t need Tabula.'),
        for (final f in _friends)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Expanded(child: TextField(controller: f.name, decoration: const InputDecoration(labelText: 'Name'))),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: f.email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (optional)'))),
            ]),
          ),
        Align(alignment: Alignment.centerLeft, child: PillChip('+ Another', dashed: true, onTap: () => setState(() => _friends.add(_Friend())))),
        const SizedBox(height: 10),
        Text('If a friend uses Tabula too, add their email and your balances show up for them.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
      ];

  List<Widget> _tripStep(TabulaColors c) => [
        ..._title(c, 'A trip coming up?', 'Optional. Everything you add during it is split with the people on it, so nobody keeps a tally.'),
        TextField(controller: _trip, decoration: const InputDecoration(labelText: 'Trip name', hintText: 'Goa in March')),
      ];
}

/// On the SMS intro card: asks Android for SMS access right there (optional; Settings → Reading your money later).
class _AllowSms extends ConsumerStatefulWidget {
  const _AllowSms();
  @override
  ConsumerState<_AllowSms> createState() => _AllowSmsState();
}

class _AllowSmsState extends ConsumerState<_AllowSms> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    ref.read(captureProvider).smsOn.then((v) {
      if (mounted) setState(() => _on = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    if (_on == null) return const SizedBox(height: 44);
    if (_on!) return Text('Reading bank SMS is on.', style: TextStyle(color: c.accent, fontSize: 15, fontWeight: FontWeight.w600));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      OutlinedButton(
        onPressed: () async {
          final cap = ref.read(captureProvider);
          await cap.setSms(true);
          final on = await cap.smsOn;
          if (mounted) setState(() => _on = on);
        },
        child: const Text('Allow bank SMS'),
      ),
      const SizedBox(height: 4),
      Text('Or later, in Settings.', style: TextStyle(color: c.inkQuiet, fontSize: 13)),
    ]);
  }
}
