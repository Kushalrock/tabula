// Dart copy of shared/src/ledger.ts: the core ledger maths the planning copies (free.dart, planning.dart,
// position.dart, cards.dart) build on. app/lib/data/ledger.dart re-exports it for the screens.

import '../schema/entities.g.dart';
import 'js.dart';

bool isSpending(Entry e) => e.kind == 'expense' || e.kind == 'emi';
bool isMoneyIn(Entry e) => e.kind == 'income' || e.kind == 'refund' || e.kind == 'settlement';
bool isQuiet(Entry e) => e.kind == 'transfer' || e.kind == 'card_payment';

/// Account balance in its own currency: opening + in − out, with transfers moving between accounts.
/// IOUs paid from or into an account move it too (lent / settle_paid out, borrowed / settle_received in).
/// A bill a friend paid (`paid_by` set) never touches my accounts.
int balanceOf(Account a, List<Entry> entries, [List<Iou> ious = const []]) {
  var b = a.openingBalance;
  for (final e in entries) {
    if (e.deleted || e.paidBy != null) continue;
    if (e.accountId == a.id) {
      b += isMoneyIn(e) ? e.amount : -e.amount;
    } else if (e.toAccountId == a.id && isQuiet(e)) {
      b += e.toAmount ?? e.amount;
    }
  }
  for (final i in ious) {
    // Writing off (forgave) or being let off (forgiven) moves no money.
    if (i.deleted || i.accountId != a.id || i.kind == 'forgave' || i.kind == 'forgiven') continue;
    b += i.kind == 'borrowed' || i.kind == 'settle_received' ? i.amount : -i.amount;
  }
  return b;
}

Map<String, List<Share>> sharesByEntry(List<Share> shares) {
  final m = <String, List<Share>>{};
  for (final s in shares) {
    if (!s.deleted) (m[s.entryId] ??= []).add(s);
  }
  return m;
}

/// What an entry cost me in base currency: a split counts only my owed share.
int myBaseAmount(Entry e, Map<String, List<Share>> byEntry) {
  final list = byEntry[e.id];
  if (list == null || list.isEmpty) return e.baseAmount;
  final owed = list.where((s) => s.personId == null).firstOrNull?.owed ?? 0;
  return e.amount == 0 ? 0 : jsRound(owed * e.baseAmount / e.amount);
}
