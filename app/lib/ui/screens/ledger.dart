import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ledger.dart';
import '../../schema/entities.g.dart';
import '../../shared/money.dart';
import '../entry_row.dart';
import '../theme.dart';
import '../widgets.dart';
import '../link.dart' show deleteEntry;
import 'entry_sheet.dart';
import 'onboarding.dart' show monthNames;

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String longDate(String date) {
  final p = date.split('-').map(int.parse).toList();
  final wd = DateTime.utc(p[0], p[1], p[2]).weekday;
  return '${_weekdays[wd - 1]}, ${p[2]} ${monthNames[p[1] - 1]}';
}

class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key});
  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  String _query = '';
  String? _tag; // null = all
  bool _searching = false;
  int _shown = 60;

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final q = _query.trim().toLowerCase();
    final list = sortedEntries(store.entries.where((e) {
      if (_tag != null && !e.tags.contains(_tag)) return false;
      if (q.isEmpty) return true;
      final cat = store.category(e.categoryId)?.name.toLowerCase() ?? '';
      return e.note.toLowerCase().contains(q) || (e.merchant?.toLowerCase().contains(q) ?? false) || cat.contains(q);
    }));
    // Tags by how often they are used.
    final tagCount = <String, int>{};
    for (final e in store.entries) {
      for (final t in e.tags) {
        tagCount[t] = (tagCount[t] ?? 0) + 1;
      }
    }
    final tags = tagCount.keys.toList()..sort((a, b) => tagCount[b]!.compareTo(tagCount[a]!));
    final base = store.settings!.baseCurrency;
    var tagIn = 0, tagOut = 0;
    if (_tag != null) {
      for (final e in list) {
        if (e.currency != base && e.baseAmount == 0) continue;
        if (isMoneyIn(e)) tagIn += e.baseAmount;
        if (isSpending(e)) tagOut += e.baseAmount;
      }
    }
    final days = <(String, List<Entry>)>[];
    for (final e in list.take(_shown)) {
      if (days.isNotEmpty && days.last.$1 == e.date) {
        days.last.$2.add(e);
      } else {
        days.add((e.date, [e]));
      }
    }

    return RefreshIndicator(
      onRefresh: store.sync,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 400 && _shown < list.length) setState(() => _shown += 60);
          return false;
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
          Row(children: [
            Expanded(child: Text('Ledger', style: serifStyle(36, color: c.ink))),
            IconButton(
              tooltip: 'Search',
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _query = '';
              }),
              icon: Icon(_searching ? Icons.close : Icons.search, color: c.ink),
            ),
          ]),
          if (_searching) ...[
            const SizedBox(height: 8),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Search notes and categories'),
              onChanged: (v) => setState(() => _query = v),
            ),
          ],
          const SizedBox(height: 12),
          if (tags.isNotEmpty)
            ChipRow([
              PillChip('All', selected: _tag == null, onTap: () {
                Feel.tap();
                setState(() => _tag = null);
              }),
              for (final t in tags)
                PillChip('#$t', selected: _tag == t, fill: c.accent, onTap: () {
                  Feel.tap();
                  setState(() => _tag = _tag == t ? null : t);
                }),
            ]),
          if (_tag != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              for (final (label, v) in [('In', tagIn), ('Out', tagOut), ('Net', tagIn - tagOut)])
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Label(label),
                    Money(v, base, size: 17, minor: MinorMode.never, signIn: label == 'In', color: label == 'In' ? c.accent : c.ink),
                  ]),
                ),
            ]),
            const SizedBox(height: 4),
            Text('Everything tagged #$_tag${q.isEmpty ? '' : ' that matches “$_query”'}.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          ],
          const SizedBox(height: 8),
          if (days.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Text(q.isEmpty ? 'No entries yet.' : 'Nothing matches “$_query”.',
                  style: serifStyle(22, color: c.inkQuiet, style: FontStyle.italic)),
            ),
          for (final (date, items) in days) ...[
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: Label(longDate(date))),
              Money(items.where(isSpending).fold(0, (s, e) => s + e.baseAmount), store.settings!.baseCurrency,
                  size: 12, color: c.inkQuiet),
            ]),
            const SizedBox(height: 6),
            const DoubleRule(),
            for (final e in items) _SwipeRow(e),
          ],
        ]),
      ),
    );
  }
}

/// Swipe left to delete (with Undo), right to edit.
class _SwipeRow extends ConsumerWidget {
  final Entry e;
  const _SwipeRow(this.e);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    Widget side(IconData icon, String label, Alignment at, Color bg, Color fg) => Container(
          color: bg,
          alignment: at,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: fg, size: 20),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: fg)),
          ]),
        );
    return Dismissible(
      key: ValueKey('entry-${e.id}'),
      background: side(Icons.edit_outlined, 'Edit', Alignment.centerLeft, c.surface2, c.ink),
      secondaryBackground: side(Icons.delete_outline, 'Delete', Alignment.centerRight, c.ink, c.bg),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          showEntrySheet(context, e);
          return false;
        }
        final store = ref.read(storeProvider);
        final messenger = ScaffoldMessenger.of(context);
        final restore = await deleteEntry(store, e);
        messenger
          ..clearSnackBars()
          ..showSnackBar(SnackBar(
            content: const Text('Deleted'),
            duration: const Duration(seconds: 5),
            action: SnackBarAction(label: 'Undo', onPressed: () {
              Feel.removed();
              store.write(restore);
            }),
          ));
        return true;
      },
      child: EntryRow(e),
    );
  }
}
