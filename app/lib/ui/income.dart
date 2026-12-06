// Expected income that is due or late: Arrived, New date, Didn't happen. Recurring sources change just that
// month (source.override_month / override_date, synced); planned income moves or stops.

import 'package:flutter/material.dart';

import '../data/feel.dart';
import '../data/ledger.dart';
import '../data/store.dart';
import '../schema/entities.g.dart';
import '../shared/dates.dart';
import '../shared/lineup.dart' show addMonthsTo, dayInMonthOf;
import 'widgets.dart';

/// The date a recurring source is expected in month "YYYY-MM", or null when marked as not coming.
/// Mirrors shared/src/free.ts sourceDate.
String? sourceDate(Source s, String month) {
  if (s.overrideMonth == month) return s.overrideDate;
  return s.day == null ? null : dayInMonthOf('$month-01', s.day!);
}

/// Income arrived: an income entry linked to its source (or planned item), into its account.
Future<void> incomeArrived(BuildContext context, Store store, {required String kind, required String id}) async {
  final base = store.settings!.baseCurrency;
  String name;
  int? amount;
  String? sourceId, accountId, plannedId;
  var cur = base;
  if (kind == 'source') {
    final s = store.source(id);
    if (s == null) return;
    name = s.name;
    amount = s.expected;
    sourceId = s.id;
  } else {
    final p = store.plannedItem(id);
    if (p == null) return;
    name = p.name;
    amount = p.amount;
    sourceId = p.sourceId;
    accountId = p.accountId;
    plannedId = p.id;
    cur = p.currency;
  }
  if (amount == null || amount == 0) {
    amount = await askAmount(context, 'How much came in?', cur);
    if (amount == null || amount == 0) return;
  }
  final acc = accountId ??
      store.settings?.defaultAccountId ??
      store.accounts.where((a) => a.kind == 'bank').firstOrNull?.id ??
      store.accounts.firstOrNull?.id;
  if (acc == null) return;
  await store.write([
    ('entry', newEntryFields(income: true, amount: amount, currency: cur, baseCurrency: base, accountId: acc, note: name, source: 'keypad')
      ..['source_id'] = sourceId
      ..['for_kind'] = plannedId == null ? null : 'planned'
      ..['for_id'] = plannedId),
  ]);
  Feel.saved();
}

/// Expected on another day this month (or later).
Future<void> incomeNewDate(BuildContext context, Store store, {required String kind, required String id}) async {
  final today = localToday();
  final d = await showDatePicker(context: context, initialDate: DateTime.parse(addDays(today, 1)), firstDate: DateTime.parse(today), lastDate: DateTime(2100));
  if (d == null) return;
  final date = ymd(d.year, d.month, d.day);
  if (kind == 'source') {
    await store.write([('source', {'id': id, 'override_month': today.substring(0, 7), 'override_date': date})]);
  } else {
    await store.write([('planned', {'id': id, 'date': date})]);
  }
  Feel.saved();
}

/// Won't come this time: a source skips this month; one-off planned income stops; repeating moves on a step.
Future<void> incomeSkip(Store store, {required String kind, required String id}) async {
  final month = localToday().substring(0, 7);
  if (kind == 'source') {
    await store.write([('source', {'id': id, 'override_month': month, 'override_date': null})]);
  } else {
    final p = store.plannedItem(id);
    if (p == null) return;
    final step = p.repeat == 'monthly' ? 1 : p.repeat == 'quarterly' ? 3 : p.repeat == 'yearly' ? 12 : 0;
    if (step == 0) {
      await store.write([('planned', {'id': id, 'active': false})]);
    } else {
      var date = p.date;
      for (var n = 0; n < 600 && date.substring(0, 7).compareTo(month) <= 0; n++) {
        date = addMonthsTo(date, step);
      }
      await store.write([('planned', {'id': id, 'date': date})]);
    }
  }
  Feel.tap();
}
