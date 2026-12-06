// Pure calculations over records: spending, balances, quick-add context, building entries.

import '../schema/entities.g.dart';
import '../shared/dates.dart';
import '../shared/free.dart' show isTowardsFuture;
import '../shared/ledger.dart';
import '../shared/money.dart';
import '../shared/quickadd.dart';
import 'store.dart';

export '../shared/free.dart' show isTowardsFuture;
export '../shared/ledger.dart';

Grouping groupingOf(Settings? s) => s?.grouping == 'indian' ? Grouping.indian : Grouping.international;

/// Entries newest first (date, then last change).
List<Entry> sortedEntries(Iterable<Entry> list) => list.toList()
  ..sort((a, b) {
    final d = b.date.compareTo(a.date);
    return d != 0 ? d : b.updatedAt.compareTo(a.updatedAt);
  });

class MonthSummary {
  final int spent;
  final int earned;
  final List<String> topCategoryIds;

  /// Base-currency spending per day of the month (index 0 = day 1).
  final List<int> perDay;
  const MonthSummary(this.spent, this.earned, this.topCategoryIds, this.perDay);
}

/// `month` is "YYYY-MM". Loan and investment payments are not spending.
/// `shares` make split entries count only my part (like shared totals()).
MonthSummary monthSummary(List<Entry> entries, String month, [List<Share> shares = const []]) {
  final byEntry = <String, List<Share>>{};
  for (final s in shares) {
    if (!s.deleted) (byEntry[s.entryId] ??= []).add(s);
  }
  final y = int.parse(month.substring(0, 4));
  final m = int.parse(month.substring(5, 7));
  final perDay = List<int>.filled(daysInMonth(y, m), 0);
  var spent = 0, earned = 0;
  final byCat = <String, int>{};
  for (final e in entries) {
    if (!e.date.startsWith(month)) continue;
    if (isSpending(e) && !isTowardsFuture(e)) {
      final v = myBaseAmount(e, byEntry);
      spent += v;
      perDay[int.parse(e.date.substring(8, 10)) - 1] += v;
      final c = e.categoryId ?? '';
      byCat[c] = (byCat[c] ?? 0) + v;
    } else if (e.kind == 'income' || e.kind == 'refund') {
      earned += e.baseAmount;
    }
  }
  final top = (byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
      .where((e) => e.key.isNotEmpty)
      .take(2)
      .map((e) => e.key)
      .toList();
  return MonthSummary(spent, earned, top, perDay);
}

QuickAddContext quickAddContext(Store s) {
  final settings = s.settings;
  final recent = sortedEntries(s.entries);
  return QuickAddContext(
    today: localToday(),
    baseCurrency: settings?.baseCurrency ?? 'INR',
    accounts: [for (final a in s.accounts) QaAccount(a.id, a.nickname, a.name)],
    // Books are gone: every #word becomes a tag.
    categories: [for (final c in s.categories) QaCategory(c.id, c.name, c.direction, c.keywords)],
    defaultAccountId: settings?.defaultAccountId,
    lastUsedAccountId: recent.isEmpty ? null : recent.first.accountId,
    history: [
      for (final e in recent.take(300))
        if (e.categoryId != null && e.note.isNotEmpty) (note: e.note, categoryId: e.categoryId!),
    ],
  );
}

/// Fields for a new entry. Foreign currency: rate "0" (pending) until the rate job exists.
Map<String, dynamic> newEntryFields({
  required bool income,
  required int amount,
  required String currency,
  required String baseCurrency,
  required String accountId,
  String? categoryId,
  String note = '',
  String? date,
  List<String> tags = const [],
  required String source,
}) {
  final same = currency == baseCurrency;
  return {
    'kind': income ? 'income' : 'expense',
    'amount': amount,
    'currency': currency,
    'base_amount': same ? amount : 0,
    'rate': same ? '1' : '0',
    'account_id': accountId,
    'to_account_id': null,
    'category_id': categoryId,
    'note': note,
    'merchant': null,
    'date': date ?? localToday(),
    'tags': tags,
    'source': source,
  };
}

/// Categories ordered by how often they were used recently, then their own order.
List<Category> categoriesByUse(Store s, String direction) {
  final counts = <String, int>{};
  for (final e in sortedEntries(s.entries).take(200)) {
    if (e.categoryId != null) counts[e.categoryId!] = (counts[e.categoryId!] ?? 0) + 1;
  }
  final list = s.categories.where((c) => c.direction == direction).toList();
  list.sort((a, b) {
    final d = (counts[b.id] ?? 0).compareTo(counts[a.id] ?? 0);
    return d != 0 ? d : a.sort.compareTo(b.sort);
  });
  return list;
}
