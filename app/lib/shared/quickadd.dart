// Dart copy of shared/src/quickadd.ts, so saving works offline. Pinned by spec/cases/quickadd.json.

import 'dates.dart';
import 'money.dart';

class QaAccount {
  final String id;
  final String? nickname;
  final String name;
  const QaAccount(this.id, this.nickname, this.name);
}

class QaCategory {
  final String id;
  final String name;
  final String direction;
  final List<String> keywords;
  const QaCategory(this.id, this.name, this.direction, this.keywords);
}

class QuickAddContext {
  final String today;
  final String baseCurrency;
  final List<QaAccount> accounts;
  final List<QaCategory> categories;
  final String? defaultAccountId;
  final String? lastUsedAccountId;
  final List<({String note, String categoryId})> history;

  const QuickAddContext({
    required this.today,
    required this.baseCurrency,
    required this.accounts,
    required this.categories,
    this.defaultAccountId,
    this.lastUsedAccountId,
    this.history = const [],
  });
}

class QuickAddSplit {
  final List<String> people;
  final int? ways;
  const QuickAddSplit(this.people, this.ways);
}

class QuickAddResult {
  final bool ok;
  final String? error;
  final String direction;
  final int? amount;
  final String currency;
  final String? accountId;
  final String? categoryId;
  final String date;
  final String note;
  final List<String> tags;
  final QuickAddSplit? split;

  /// Fields understood from the words (solid chips). Anything else set was a default (dashed).
  final Set<String> parsed;

  const QuickAddResult({
    required this.ok,
    this.error,
    required this.direction,
    required this.amount,
    required this.currency,
    required this.accountId,
    required this.categoryId,
    required this.date,
    required this.note,
    required this.tags,
    required this.split,
    required this.parsed,
  });
}

final _amount = RegExp(r'^\+?\d[\d,]*(\.\d+)?[kl]?$', caseSensitive: false);
final _oneOrTwoDigits = RegExp(r'^\d{1,2}$');
final _iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _ways = RegExp(r'^/\d+$');

String? _dayMonth(int day, int month, String today) {
  final ty = int.parse(today.substring(0, 4));
  for (final y in [ty, ty - 1]) {
    if (day < 1 || day > daysInMonth(y, month)) continue;
    final d = ymd(y, month, day);
    if (d.compareTo(today) <= 0) return d;
  }
  return null;
}

String? guessCategory(String note, QuickAddContext ctx, String direction) {
  final words = note.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return null;
  final cats = ctx.categories.where((c) => c.direction == direction).toList();
  bool known(String id) => cats.any((c) => c.id == id);
  final lower = note.toLowerCase();
  for (final h in ctx.history) {
    if (h.note.toLowerCase() == lower && known(h.categoryId)) return h.categoryId;
  }
  for (final w in words) {
    for (final c in cats) {
      if (c.name.toLowerCase() == w) return c.id;
    }
    for (final c in cats) {
      if (c.keywords.any((k) => k.toLowerCase() == w)) return c.id;
    }
  }
  for (final h in ctx.history) {
    final hw = h.note.toLowerCase().split(RegExp(r'\s+'));
    if (words.any((w) => w.length > 2 && hw.contains(w)) && known(h.categoryId)) return h.categoryId;
  }
  return null;
}

QuickAddResult parseQuickAdd(String line, QuickAddContext ctx) {
  final raw = line.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final lower = raw.map((w) => w.toLowerCase()).toList();
  final used = List<bool>.filled(raw.length, false);
  final parsed = <String>{};

  // 1. Dates first, so "12 dec" is not read as an amount.
  String? date;
  for (var i = 0; i < raw.length && date == null; i++) {
    final w = lower[i];
    if (w == 'today') {
      date = ctx.today;
    } else if (w == 'yday' || w == 'yesterday') {
      date = addDays(ctx.today, -1);
    } else if (_iso.hasMatch(w)) {
      date = w;
    } else {
      final n = _oneOrTwoDigits.hasMatch(w) ? int.parse(w) : null;
      final nextMonth = i + 1 < raw.length ? monthFromWord(lower[i + 1]) : null;
      final thisMonth = monthFromWord(w);
      final nextDay = i + 1 < raw.length && _oneOrTwoDigits.hasMatch(lower[i + 1]) ? int.parse(lower[i + 1]) : null;
      if (n != null && nextMonth != null) {
        date = _dayMonth(n, nextMonth, ctx.today);
        if (date != null) used[i + 1] = true;
      } else if (thisMonth != null && nextDay != null) {
        date = _dayMonth(nextDay, thisMonth, ctx.today);
        if (date != null) used[i + 1] = true;
      }
      if (date == null) continue;
    }
    used[i] = true;
    parsed.add('date');
  }

  // 2. Amount: the first number left. A leading + means money in.
  var amountIdx = -1;
  for (var i = 0; i < raw.length; i++) {
    if (!used[i] && _amount.hasMatch(raw[i])) {
      amountIdx = i;
      used[i] = true;
      break;
    }
  }
  final direction = amountIdx >= 0 && raw[amountIdx].startsWith('+') ? 'income' : 'expense';

  // 3. Currency word right before or after the amount.
  var currency = ctx.baseCurrency;
  if (amountIdx >= 0) {
    for (final j in [amountIdx - 1, amountIdx + 1]) {
      if (j >= 0 && j < raw.length && !used[j] && knownCurrencies.contains(raw[j].toUpperCase())) {
        currency = raw[j].toUpperCase();
        used[j] = true;
        parsed.add('currency');
        break;
      }
    }
  }
  final amount = amountIdx >= 0 ? parseAmount(raw[amountIdx].replaceFirst('+', ''), currency) : null;
  if (amount != null) parsed.add('amount');

  // 4. Tags (#word), split (@person, /N), account nickname.
  String? accountId;
  final tags = <String>[];
  final people = <String>[];
  int? ways;
  for (var i = 0; i < raw.length; i++) {
    if (used[i]) continue;
    final w = lower[i];
    if (w.startsWith('#') && w.length > 1) {
      tags.add(raw[i].substring(1));
      used[i] = true;
    } else if (w.startsWith('@') && w.length > 1) {
      people.add(raw[i].substring(1));
      used[i] = true;
    } else if (_ways.hasMatch(w) && int.parse(w.substring(1)) >= 2) {
      ways = int.parse(w.substring(1));
      used[i] = true;
    } else if (accountId == null) {
      for (final a in ctx.accounts) {
        if (a.nickname?.toLowerCase() == w) {
          accountId = a.id;
          used[i] = true;
          parsed.add('account');
          break;
        }
      }
    }
  }
  final split = people.isNotEmpty || ways != null ? QuickAddSplit(people, ways) : null;
  if (split != null) parsed.add('split');

  // 5. Whatever is left is the note.
  final note = [for (var i = 0; i < raw.length; i++) if (!used[i]) raw[i]].join(' ');
  final categoryId = guessCategory(note, ctx, direction);
  if (categoryId != null) parsed.add('category');

  return QuickAddResult(
    ok: amount != null,
    error: amount == null ? 'no_amount' : null,
    direction: direction,
    amount: amount,
    currency: currency,
    accountId: accountId ??
        ctx.defaultAccountId ??
        ctx.lastUsedAccountId ??
        (ctx.accounts.isEmpty ? null : ctx.accounts.first.id),
    categoryId: categoryId,
    date: date ?? ctx.today,
    note: note,
    tags: tags,
    split: split,
    parsed: parsed,
  );
}
