// Accounts and categories: list, add, rename, archive.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ids.dart';
import '../../data/ledger.dart';
import '../../schema/entities.g.dart';
import '../../shared/money.dart';
import '../theme.dart';
import '../widgets.dart';
import 'planning.dart';

const accountKindNames = {
  'bank': 'Bank', 'cash': 'Cash', 'upi_wallet': 'UPI wallet', 'foreign_cash': 'Foreign cash',
  'credit_card': 'Credit card', 'loan': 'Loan', 'investment': 'Investment',
};

class _Page extends StatelessWidget {
  final String title;
  final String addLabel;
  final VoidCallback onAdd;
  final List<Widget> children;
  const _Page({required this.title, required this.addLabel, required this.onAdd, required this.children});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: c.bg,
        scrolledUnderElevation: 0,
        actions: [TextButton(onPressed: onAdd, child: Text(addLabel))],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text(title, style: serifStyle(36, color: c.ink)),
        const SizedBox(height: 10),
        const DoubleRule(),
        ...children,
      ]),
    );
  }
}

Widget _row(BuildContext context, {required String title, required String meta, Widget? trailing, VoidCallback? onTap, VoidCallback? onLongPress, Color? swatch}) {
  final c = context.tc;
  return InkWell(
    onTap: onTap,
    onLongPress: onLongPress,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
      child: Row(children: [
        if (swatch != null) ...[
          Container(width: 12, height: 28, decoration: BoxDecoration(color: swatch, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 16)),
            const SizedBox(height: 2),
            Label(meta),
          ]),
        ),
        ?trailing,
      ]),
    ),
  );
}

// ---- Accounts ------------------------------------------------------------------------------------

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storeProvider);
    return _Page(
      title: 'Accounts',
      addLabel: 'Add account',
      onAdd: () => _editAccount(context, ref, null),
      children: [
        for (final a in store.accounts)
          _row(context,
              title: a.name,
              meta: [accountKindNames[a.kind], if (a.nickname != null) 'word: ${a.nickname}', a.currency].join(' · '),
              trailing: Money(balanceOf(a, store.entries, store.ious), a.currency),
              onTap: () {
                if (a.kind == 'credit_card') {
                  Feel.open();
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => CardScreen(card: a)));
                } else {
                  _editAccount(context, ref, a);
                }
              },
              onLongPress: () => _editAccount(context, ref, a)),
      ],
    );
  }
}

Future<void> _editAccount(BuildContext context, WidgetRef ref, Account? a) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final name = TextEditingController(text: a?.name);
  final nick = TextEditingController(text: a?.nickname);
  final last4 = TextEditingController(text: a?.last4);
  final opening = TextEditingController(
      text: a == null || a.openingBalance == 0 ? '' : formatMoney(a.openingBalance, a.currency, bare: true).replaceAll(',', ''));
  final minimum = TextEditingController(text: a?.minBalance == null ? '' : amountInput(a!.minBalance!, a.currency));
  var kind = a?.kind ?? 'bank';
  var currency = a?.currency ?? base;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final c = ctx.tc;
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(a == null ? 'New account' : 'Edit account', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 14),
          TextField(controller: name, decoration: const InputDecoration(hintText: 'Name, e.g. HDFC Savings')),
          const SizedBox(height: 8),
          TextField(controller: nick, decoration: const InputDecoration(hintText: 'Quick-add word, e.g. hdfc')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in accountKindNames.entries)
              PillChip(k.value, selected: kind == k.key, onTap: () => setS(() => kind = k.key)),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: opening,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(hintText: 'Balance before Tabula'),
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: currency,
              onChanged: (v) => setS(() => currency = v ?? base),
              items: [for (final cur in knownCurrencies) DropdownMenuItem(value: cur, child: Text(cur))],
            ),
          ]),
          const SizedBox(height: 8),
          TextField(
            controller: last4,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: const InputDecoration(hintText: 'Last four digits (optional)', counterText: ''),
          ),
          if (kind == 'bank' || kind == 'cash' || kind == 'upi_wallet') ...[
            const SizedBox(height: 8),
            AmountField(minimum, 'Minimum balance (optional)'),
            const SizedBox(height: 4),
            Text('Never counted as free to spend, e.g. what the bank asks you to keep.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          ],
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final n = nick.text.trim().toLowerCase();
            await store.write([
              ('account', {
                'id': a?.id ?? newId(),
                'name': name.text.trim(),
                'nickname': n.isEmpty ? null : n.split(RegExp(r'\s+')).first,
                'kind': kind,
                'currency': currency,
                'opening_balance': parseAmount(opening.text.trim().replaceFirst('-', ''), currency) == null
                    ? 0
                    : parseAmount(opening.text.trim().replaceFirst('-', ''), currency)! * (opening.text.trim().startsWith('-') ? -1 : 1),
                'colour': a?.colour,
                'last4': last4.text.trim().isEmpty ? null : last4.text.trim(),
                'archived': false,
                'sort': a?.sort ?? store.accounts.length,
                'min_balance': kind == 'bank' || kind == 'cash' || kind == 'upi_wallet' ? parseAmount(minimum.text, currency) : null,
              }),
            ]);
            Feel.saved();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          if (a != null)
            TextButton(
              onPressed: () async {
                await store.write([('account', {'id': a.id, 'archived': true})]);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text('Archive (entries stay)', style: TextStyle(color: c.inkQuiet)),
            ),
        ]),
      );
    }),
  );
}

// ---- Categories ----------------------------------------------------------------------------------

class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});
  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesState();
}

class _CategoriesState extends ConsumerState<CategoriesScreen> {
  String _direction = 'expense';

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeProvider);
    return _Page(
      title: 'Categories',
      addLabel: 'Add',
      onAdd: () => editCategory(context, ref, null, _direction),
      children: [
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: Segmented<String>(
            options: const [('expense', 'Money out'), ('income', 'Money in')],
            value: _direction,
            onChanged: (v) => setState(() => _direction = v),
          ),
        ),
        const SizedBox(height: 8),
        for (final cat in store.categories.where((x) => x.direction == _direction))
          _row(context,
              title: cat.name,
              meta: cat.keywords.isEmpty ? 'No words yet' : cat.keywords.take(5).join(' · '),
              onTap: () => editCategory(context, ref, cat, _direction)),
      ],
    );
  }
}

/// New or edit category. Returns the category id when saved.
Future<String?> editCategory(BuildContext context, WidgetRef ref, Category? cat, String direction) async {
  final store = ref.read(storeProvider);
  String? savedId;
  final name = TextEditingController(text: cat?.name);
  final words = TextEditingController(text: cat?.keywords.join(', '));
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final c = ctx.tc;
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(cat == null ? 'New category' : 'Edit category', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 14),
          TextField(controller: name, decoration: const InputDecoration(hintText: 'Name')),
          const SizedBox(height: 8),
          TextField(controller: words, decoration: const InputDecoration(hintText: 'Words that mean this, comma separated')),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final id = cat?.id ?? newId();
            await store.write([
              ('category', {
                'id': id,
                'name': name.text.trim(),
                'direction': cat?.direction ?? direction,
                'keywords': words.text.split(',').map((w) => w.trim().toLowerCase()).where((w) => w.isNotEmpty).toList(),
                'archived': false,
                'sort': cat?.sort ?? store.categories.length,
              }),
            ]);
            savedId = id;
            Feel.saved();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          if (cat != null)
            TextButton(
              onPressed: () async {
                await store.write([('category', {'id': cat.id, 'archived': true})]);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text('Archive (entries keep it)', style: TextStyle(color: c.inkQuiet)),
            ),
        ]),
      );
    },
  );
  return savedId;
}
