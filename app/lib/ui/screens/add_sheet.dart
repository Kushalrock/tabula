// Swipe-up add: big amount, note, category chips, account chips, keypad. "Type it instead" switches
// to the one-line quick add. The same sheet edits an existing entry.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ledger.dart';
import '../../data/store.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../shared/money.dart';
import '../../shared/quickadd.dart';
import '../entry_row.dart' show shortDate;
import '../link.dart';
import '../sync_sheet.dart';
import 'home.dart' show accountInk;
import 'manage.dart' show editCategory;
import 'splits.dart' show showSplitSheet;
import '../theme.dart';
import '../widgets.dart';

/// Opens quick add. `transferFrom`/`transferTo`/`amount` prefill a transfer (e.g. "Move from HDFC").
Future<void> showAddSheet(BuildContext context, {Entry? existing, bool typing = false, int? amount, String? transferFrom, String? transferTo}) async {
  final messenger = ScaffoldMessenger.of(context);
  final sync = ProviderScope.containerOf(context, listen: false).read(billSyncProvider);
  Feel.open();
  final saved = await showModalBottomSheet<_Saved>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => AddSheet(existing: existing, startTyping: typing, amount: amount, transferFrom: transferFrom, transferTo: transferTo),
  );
  if (saved == null) return;
  // A bill shared with friends (received from or sent to them): offer to send them the change.
  final shared = saved.syncEntryId;
  if (shared != null && await sync.wasShared(shared)) {
    return offerSend(messenger, saved.message, sync.forEntry(shared), undo: saved.undo == null ? null : () {
      Feel.removed();
      saved.undo!();
    });
  }
  messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(
      content: Text(saved.message),
      duration: const Duration(seconds: 5),
      action: saved.undo == null
          ? null
          : SnackBarAction(
              label: 'Undo',
              onPressed: () {
                Feel.removed();
                saved.undo!();
              }),
    ));
}

class _Saved {
  final String message;
  final VoidCallback? undo;
  /// A split entry that was edited or deleted (may need "Send update").
  final String? syncEntryId;
  _Saved(this.message, this.undo, [this.syncEntryId]);
}

class AddSheet extends ConsumerStatefulWidget {
  final Entry? existing;
  final bool startTyping;
  final int? amount;
  final String? transferFrom;
  final String? transferTo;
  const AddSheet({super.key, this.existing, this.startTyping = false, this.amount, this.transferFrom, this.transferTo});
  @override
  ConsumerState<AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends ConsumerState<AddSheet> {
  late bool _typing = widget.startTyping;
  String _amountText = '';
  final _note = TextEditingController();
  final _line = TextEditingController();
  bool _income = false;
  bool _transfer = false;
  String? _toAccountId;
  /// Trip this entry goes into (trip mode), and whether it's "just me".
  String? _eventId;
  bool _justMe = false;
  String? _categoryId;
  String? _accountId;
  /// What this money was for (Lineup item, owed, investment, goal, planned), and one-off income.
  String? _forKind;
  String? _forId;
  String? _sourceId;
  bool _oneOff = false;
  late String _date = localToday();
  late String _currency;
  /// Showing the saved check before closing.
  bool _flash = false;

  Future<void> _confirmed() async {
    if (!mounted || MediaQuery.of(context).disableAnimations) return;
    setState(() => _flash = true);
    await Future<void>.delayed(const Duration(milliseconds: 380));
  }

  @override
  void initState() {
    super.initState();
    final store = ref.read(storeProvider);
    final s = store.settings!;
    _currency = s.baseCurrency;
    final e = widget.existing;
    if (e != null) {
      _currency = e.currency;
      final d = decimalsOf(e.currency);
      final unit = _pow10(d);
      final major = e.amount ~/ unit, minor = e.amount % unit;
      _amountText = minor == 0 ? '$major' : '$major.${'$minor'.padLeft(d, '0')}'.replaceFirst(RegExp(r'0+$'), '');
      _note.text = e.note;
      _income = isMoneyIn(e);
      _categoryId = e.categoryId;
      _accountId = e.accountId;
      _forKind = e.forKind;
      _forId = e.forId;
      _sourceId = e.sourceId;
      _oneOff = e.oneOff ?? false;
      _date = e.date;
      _transfer = e.kind == 'transfer' || e.kind == 'card_payment';
      _toAccountId = e.toAccountId;
      _eventId = e.eventId;
      _justMe = e.justMe ?? false;
    } else {
      _eventId = s.activeEventId;
      final ctx = quickAddContext(store);
      _accountId = ctx.defaultAccountId ?? ctx.lastUsedAccountId ?? store.accounts.firstOrNull?.id;
      if (widget.transferTo != null) {
        _transfer = true;
        _accountId = widget.transferFrom ?? _accountId;
        _toAccountId = widget.transferTo;
        _eventId = null;
      }
      final pre = widget.amount;
      if (pre != null && pre > 0) {
        final d = decimalsOf(_currency);
        final unit = _pow10(d);
        final major = pre ~/ unit, minor = pre % unit;
        _amountText = minor == 0 ? '$major' : '$major.${'$minor'.padLeft(d, '0')}';
      }
    }
  }

  static int _pow10(int d) => [1, 10, 100, 1000][d];

  int? get _amount => _amountText.isEmpty ? null : parseAmount(_amountText, _currency);

  void _key(String k) {
    Feel.tap();
    setState(() {
      if (k == '⌫') {
        if (_amountText.isNotEmpty) _amountText = _amountText.substring(0, _amountText.length - 1);
        return;
      }
      if (k == '.') {
        if (_amountText.contains('.') || decimalsOf(_currency) == 0) return;
        _amountText = _amountText.isEmpty ? '0.' : '$_amountText.';
        return;
      }
      final dot = _amountText.indexOf('.');
      if (dot >= 0 && _amountText.length - dot > decimalsOf(_currency)) return;
      if (_amountText == '0') _amountText = '';
      if (_amountText.replaceAll('.', '').length >= 12) return;
      _amountText += k;
    });
  }

  String _displayAmount(Grouping g) {
    if (_amountText.isEmpty) return '0';
    final parts = _amountText.split('.');
    final major = groupDigits(parts[0].isEmpty ? '0' : parts[0], g);
    return parts.length > 1 ? '$major.${parts[1]}' : major;
  }

  Future<void> _saveKeypad() async {
    final store = ref.read(storeProvider);
    final amount = _amount;
    if (amount == null || amount == 0 || _accountId == null) return;
    final fields = newEntryFields(
      income: _income,
      amount: amount,
      currency: _currency,
      baseCurrency: store.settings!.baseCurrency,
      accountId: _accountId!,
      categoryId: _categoryId,
      note: _note.text.trim(),
      date: _date,
      tags: widget.existing?.tags ?? const [],
      source: widget.existing?.source ?? 'keypad',
    );
    if (_transfer) {
      if (_toAccountId == null || _toAccountId == _accountId) return;
      fields['kind'] = store.account(_toAccountId)?.kind == 'credit_card' ? 'card_payment' : 'transfer';
      fields['to_account_id'] = _toAccountId;
      fields['category_id'] = null;
    } else {
      fields['event_id'] = _eventId;
      fields['just_me'] = _eventId == null ? null : _justMe;
      fields['for_kind'] = _forKind;
      fields['for_id'] = _forKind == null ? null : _forId;
      fields['source_id'] = _income ? _sourceId : null;
      fields['one_off'] = _income ? _oneOff : null;
    }
    await _commit(fields);
  }

  Future<void> _saveLine(QuickAddResult r) async {
    final store = ref.read(storeProvider);
    if (!r.ok || r.accountId == null) return;
    await _commit(newEntryFields(
      income: r.direction == 'income',
      amount: r.amount!,
      currency: r.currency,
      baseCurrency: store.settings!.baseCurrency,
      accountId: r.accountId!,
      categoryId: r.categoryId,
      note: r.note,
      date: r.date,
      tags: r.tags,
      source: 'quick_add',
    )
      ..['event_id'] = store.settings!.activeEventId
      ..['just_me'] = store.settings!.activeEventId == null ? null : false);
  }

  Future<void> _commit(Map<String, dynamic> fields) async {
    final store = ref.read(storeProvider);
    final existing = widget.existing;
    // The link moves its item (renewal, loan left, put in so far); a changed link or amount undoes the old effect.
    final linked = await relink(context, store, before: existing, after: fields);
    if (linked == null) return;
    if (existing != null) {
      final before = existing.toJson();
      await store.write([
        ('entry', {...fields, 'id': existing.id, 'kind': _keepKind(existing, fields)}),
        ...linked.writes,
      ]);
      Feel.saved();
      await _confirmed();
      if (mounted) Navigator.pop(context, _Saved('Saved', () => store.write([('entry', before), ...linked.restore]), _splitId(existing.id)));
    } else {
      final rec = (await store.write([('entry', fields), ...linked.writes])).first;
      Feel.saved();
      // Trip mode, "Split with the trip": equal shares among everyone on the trip, paid by me.
      final ev = store.event(fields['event_id'] as String?);
      if (ev != null && fields['just_me'] == false && ev.memberIds.isNotEmpty && (fields['kind'] == 'expense')) {
        final members = <String?>[null, ...ev.memberIds];
        final amount = fields['amount'] as int;
        final base = amount ~/ members.length;
        var left = amount - base * members.length;
        await store.write([
          for (final m in members)
            ('share', {
              'entry_id': rec['id'], 'person_id': m, 'owed': base + (left-- > 0 ? 1 : 0), 'paid': m == null ? amount : 0,
            }),
        ]);
      }
      await _confirmed();
      if (mounted) {
        Navigator.pop(context, _Saved('Saved', () => store.write([('entry', {'id': rec['id'], 'deleted': true}), ...linked.restore])));
      }
    }
  }

  /// Editing must not turn a transfer or refund into a plain expense.
  String _keepKind(Entry e, Map<String, dynamic> f) =>
      (e.kind == 'expense' || e.kind == 'income' || _transfer) ? f['kind'] as String : e.kind;

  Future<void> _delete() async {
    final store = ref.read(storeProvider);
    final e = widget.existing!;
    final split = _splitId(e.id);
    final restore = await deleteEntry(store, e);
    if (mounted) Navigator.pop(context, _Saved('Deleted', () => store.write(restore), split));
  }

  /// The entry id when it is split with friends.
  String? _splitId(String id) => ref.read(storeProvider).shares.any((s) => s.entryId == id && s.personId != null) ? id : null;

  void _sendToFriends() {
    final payload = ref.read(billSyncProvider).forEntry(widget.existing!.id);
    if (payload == null) return;
    Navigator.pop(context);
    final ctx = navigatorKey.currentContext;
    if (ctx != null) showSyncSheet(ctx, payload: payload);
  }

  Future<void> _pickDate() async {
    final p = _date.split('-').map(int.parse).toList();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(p[0], p[1], p[2]),
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 366)),
    );
    if (d != null) setState(() => _date = ymd(d.year, d.month, d.day));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final grouping = groupingOf(store.settings);
    final accent = c.accent;

    final header = Row(children: [
      TextButton.icon(
        onPressed: () => setState(() => _typing = !_typing),
        icon: Icon(_typing ? Icons.dialpad : Icons.short_text, size: 18, color: c.inkQuiet),
        label: Text(_typing ? 'Use the keypad' : 'Type it instead', style: TextStyle(color: c.inkQuiet)),
      ),
      const Spacer(),
    ]);

    return Stack(children: [
      Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            header,
            if (_typing) _QuickLine(controller: _line, onSave: _saveLine) else ..._keypadBody(c, store, grouping, accent),
          ]),
        ),
      ),
      // Saved: a check for a moment before the sheet closes.
      if (_flash)
        Positioned.fill(
          child: ColoredBox(
            color: c.bg.withValues(alpha: 0.85),
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.6, end: 1),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                builder: (_, s, child) => Transform.scale(scale: s, child: child),
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                  child: Icon(Icons.check, size: 46, color: c.onAccent),
                ),
              ),
            ),
          ),
        ),
    ]);
  }

  List<Widget> _keypadBody(TabulaColors c, Store store, Grouping grouping, Color accent) {
    final cats = categoriesByUse(store, _income ? 'income' : 'expense');
    final canSave = (_amount ?? 0) > 0 && _accountId != null;
    final linked = linkName(store, _forKind, _forId) ?? (_income ? linkName(store, 'source', _sourceId) : null);
    Widget key(String k) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Pressable(child: Material(
              color: c.surface2,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _key(k),
                child: SizedBox(
                  height: 58,
                  child: Center(
                    child: k == '⌫'
                        ? Icon(Icons.backspace_outlined, color: c.ink, semanticLabel: 'Delete')
                        : Text(k, style: monoStyle(28, color: c.ink)),
                  ),
                ),
              ),
            )),
          ),
        );
    return [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(symbolOf(_currency).trim(), style: monoStyle(26, color: c.inkQuiet)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${_income ? '+' : ''}${_displayAmount(grouping)}',
              style: monoStyle(64, color: _income ? accent : (c.isDark ? c.accent : c.ink)),
            ),
          ),
        ),
      ]),
      TextField(
        controller: _note,
        style: serifStyle(26, color: c.ink, style: FontStyle.italic),
        decoration: InputDecoration(
          hintText: 'What was it for?',
          filled: false,
          border: UnderlineInputBorder(borderSide: BorderSide(color: c.ruleStrong)),
          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: c.ruleStrong)),
          focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent)),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          PillChip(_transfer ? 'Transfer' : (_income ? 'Money in' : 'Money out'), selected: _income || _transfer, fill: accent, onTap: () => setState(() {
                // Out → In → Transfer → Out.
                if (_transfer) {
                  _transfer = false;
                  _income = false;
                } else if (_income) {
                  _income = false;
                  _transfer = true;
                } else {
                  _income = true;
                }
                _categoryId = null;
                _forKind = null;
                _forId = null;
                _sourceId = null;
              })),
          const SizedBox(width: 8),
          if (!_transfer) ...[
            for (final cat in cats) ...[
              PillChip(cat.name,
                  selected: cat.id == _categoryId,
                  onTap: () {
                    Feel.tap();
                    setState(() => _categoryId = cat.id == _categoryId ? null : cat.id);
                  }),
              const SizedBox(width: 8),
            ],
            PillChip('+ New', dashed: true, onTap: () async {
              final id = await editCategory(context, ref, null, _income ? 'income' : 'expense');
              if (id != null && mounted) setState(() => _categoryId = id);
            }),
          ],
        ]),
      ),
      if (!_transfer) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            PillChip(linked == null ? 'Link to…' : (_income && _forKind == 'investment' ? 'Taken out of $linked' : 'For $linked'),
                dashed: linked == null,
                selected: linked != null,
                fill: accent,
                onTap: () async {
                  final l = await pickLink(context, ref,
                      kind: _forKind ?? (_sourceId == null ? null : 'source'), id: _forId ?? _sourceId, income: _income);
                  if (l != null) {
                    setState(() {
                      // Expected income is the entry's source, not a for_kind link.
                      final source = l.kind == 'source';
                      _sourceId = source ? l.id : (l.kind == null ? null : _sourceId);
                      _forKind = source ? null : l.kind;
                      _forId = source ? null : l.id;
                    });
                  }
                }),
            if (!_income && widget.existing == null) ...[
              const SizedBox(width: 8),
              PillChip('Split…', dashed: true, onTap: () async {
                // The split sheet opens on top with what is typed so far; this sheet closes once it is saved.
                final note = _note.text.trim();
                final saved = await showSplitSheet(context, ref, amount: _amount, note: note.isEmpty ? null : note);
                if (saved && mounted) Navigator.of(context).pop();
              }),
            ],
            if (_income) ...[
              const SizedBox(width: 8),
              PillChip('One-off', selected: _oneOff, fill: accent, onTap: () {
                Feel.tap();
                setState(() => _oneOff = !_oneOff);
              }),
            ],
            for (final t in widget.existing?.tags ?? const <String>[]) ...[const SizedBox(width: 8), PillChip('#$t')],
          ]),
        ),
      ],
      const SizedBox(height: 8),
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final a in store.accounts) ...[
            PillChip(a.name, selected: a.id == _accountId, fill: accountInk(a), onTap: () => setState(() => _accountId = a.id)),
            const SizedBox(width: 8),
          ],
          PillChip(_date == localToday() ? 'Today' : shortDate(_date), dashed: _date == localToday(), onTap: _pickDate),
        ]),
      ),
      if (_transfer) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 46,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            Center(child: Text('To  ', style: TextStyle(color: c.inkQuiet))),
            for (final a in store.accounts.where((a) => a.id != _accountId)) ...[
              PillChip(a.name, selected: a.id == _toAccountId, fill: accountInk(a), onTap: () => setState(() => _toAccountId = a.id)),
              const SizedBox(width: 8),
            ],
          ]),
        ),
      ],
      if (!_transfer && _eventId != null && store.event(_eventId) != null) ...[
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _TripChoice(
              title: 'Split with ${store.event(_eventId)!.name} · ${store.event(_eventId)!.memberIds.length + 1}',
              hint: (_amount ?? 0) > 0 ? '${formatMoney((_amount ?? 0) ~/ (store.event(_eventId)!.memberIds.length + 1), _currency, grouping: grouping)} each' : 'Equal shares',
              selected: !_justMe,
              onTap: () => setState(() => _justMe = false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: _TripChoice(title: 'Just me', hint: 'Still in the trip', selected: _justMe, onTap: () => setState(() => _justMe = true))),
        ]),
      ],
      const SizedBox(height: 12),
      for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['.', '0', '⌫']])
        Row(children: [for (final k in row) key(k)]),
      const SizedBox(height: 10),
      Row(children: [
        if (widget.existing != null) ...[
          IconButton(
            tooltip: 'Delete entry',
            onPressed: _delete,
            icon: Icon(Icons.delete_outline, color: c.inkQuiet),
          ),
          if (_splitId(widget.existing!.id) != null)
            IconButton(
              tooltip: 'Sync with friends',
              onPressed: _sendToFriends,
              icon: Icon(Icons.contactless_outlined, color: c.inkQuiet),
            ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: PrimaryButton(
            widget.existing != null ? 'Save' : 'Add',
            onPressed: canSave ? _saveKeypad : null,
          ),
        ),
      ]),
    ];
  }
}

/// One-line quick add with solid (understood) and dashed (default) chips.
class _QuickLine extends ConsumerStatefulWidget {
  final TextEditingController controller;
  final Future<void> Function(QuickAddResult) onSave;
  const _QuickLine({required this.controller, required this.onSave});
  @override
  ConsumerState<_QuickLine> createState() => _QuickLineState();
}

class _QuickLineState extends ConsumerState<_QuickLine> {
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final line = widget.controller.text;
    final r = line.trim().isEmpty ? null : parseQuickAdd(line, quickAddContext(store));
    final grouping = groupingOf(store.settings);
    Widget chip(String field, String text) => PillChip(text, selected: false, dashed: !(r?.parsed.contains(field) ?? false));
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      TextField(
        controller: widget.controller,
        autofocus: true,
        style: monoStyle(22, color: c.ink),
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: '5600 shoes cash'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => r != null ? widget.onSave(r) : null,
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (r != null && !r.ok) const PillChip('Add an amount', dashed: true),
        if (r != null && r.ok) ...[
          chip('amount', '${r.direction == 'income' ? '+' : ''}${formatMoney(r.amount!, r.currency, grouping: grouping)}'),
          if (r.note.isNotEmpty) PillChip(r.note),
          chip('category', store.category(r.categoryId)?.name ?? 'No category'),
          chip('account', store.account(r.accountId)?.name ?? 'No account'),
          chip('date', r.date == localToday() ? 'Today' : shortDate(r.date)),
          if (r.split != null)
            chip('split', r.split!.ways != null ? 'Split ${r.split!.ways} ways' : 'Split with ${r.split!.people.join(', ')}'),
          for (final t in r.tags) PillChip('#$t'),
        ],
      ]),
      if (r?.split != null) ...[
        const SizedBox(height: 8),
        Text('Splitting arrives with friends and trips; this saves your whole amount for now.',
            style: TextStyle(color: c.inkQuiet, fontSize: 13)),
      ],
      const SizedBox(height: 10),
      Text('Words in any order. cash · hdfc for the account, #tag, yday or 12 dec, usd 40, +28000 for money in.',
          style: TextStyle(color: c.inkQuiet, fontSize: 13)),
      const SizedBox(height: 16),
      PrimaryButton('Add', onPressed: r?.ok == true ? () => widget.onSave(r!) : null),
    ]);
  }
}

class _TripChoice extends StatelessWidget {
  final String title;
  final String hint;
  final bool selected;
  final VoidCallback onTap;
  const _TripChoice({required this.title, required this.hint, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? c.surface2 : null,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? c.accent : c.ruleStrong, width: selected ? 1.5 : 1),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
        ]),
      ),
    );
  }
}
