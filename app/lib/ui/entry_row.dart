import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../data/ledger.dart';
import '../schema/entities.g.dart';
import 'link.dart';
import 'screens/entry_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "2 Dec"; adds the year when it isn't this year ("1 Jun 2035").
String shortDate(String date) {
  final s = '${int.parse(date.substring(8, 10))} ${_months[int.parse(date.substring(5, 7)) - 1]}';
  final y = int.parse(date.substring(0, 4));
  return y == DateTime.now().year ? s : '$s $y';
}

/// Ledger row: monogram, name, small-caps meta line, amount right-aligned.
class EntryRow extends ConsumerWidget {
  final Entry e;
  final bool showDate;
  const EntryRow(this.e, {super.key, this.showDate = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final cat = store.category(e.categoryId)?.name;
    final acc = store.account(e.accountId)?.name;
    final linked = linkName(store, e.forKind, e.forId);
    final name = e.merchant ?? (e.note.isNotEmpty ? e.note : (cat ?? 'Entry'));
    final inMoney = isMoneyIn(e);
    final meta = [
      if (showDate) shortDate(e.date),
      ?cat,
      ?acc,
      ?linked,
      for (final t in e.tags) '#$t',
    ].join(' · ');
    return InkWell(
      onTap: () => showEntrySheet(context, e),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
        child: Row(children: [
          Monogram(name),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: TextStyle(fontSize: 16, color: c.ink), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(meta.toUpperCase(), style: labelStyle(c).copyWith(letterSpacing: 1.2), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 10),
          Money(e.amount, e.currency,
              size: 17, signIn: inMoney, color: inMoney ? c.accent : (isQuiet(e) ? c.inkQuiet : c.ink)),
        ]),
      ),
    );
  }
}
