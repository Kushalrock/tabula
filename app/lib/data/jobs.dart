// Jobs the server runs daily (server/src/jobs.ts), done on the phone in private mode: auto-charged Lineup
// items record their own entry on their date and roll forward (postAutoLineup), and repeat charges become
// Lineup items, with auto items rolling forward when their charge arrives (detectAllSubscriptions).
// Run on app open and again when the day changes (no background worker).

import '../schema/entities.g.dart';
import '../shared/dates.dart';
import '../shared/js.dart';
import '../shared/lineup.dart';
import '../shared/subscriptions.dart';
import 'db.dart';
import 'ids.dart';
import 'store.dart';

typedef Write = (String, Map<String, dynamic>);

/// postAutoLineup for one user: auto items with an account write their entry on `ends_on` (once, id
/// `auto_<item>_<date>`) and roll forward, up to 24 cycles.
List<Write> autoLineupWrites(List<LineupItem> lineup, List<Entry> entries, String today) {
  final ids = {for (final e in entries) e.id};
  final out = <Write>[];
  for (final item in lineup.where((l) => !l.deleted && l.active && l.kind == 'auto' && l.accountId != null)) {
    var endsOn = item.endsOn;
    for (var n = 0; n < 24 && endsOn.compareTo(today) <= 0; n++) {
      final id = 'auto_${item.id}_$endsOn';
      if (!ids.contains(id)) {
        out.add(('entry', {
          'id': id, 'kind': 'expense', 'amount': item.usualAmount, 'currency': item.currency, 'base_amount': item.usualAmount, 'rate': '1',
          'account_id': item.accountId, 'to_account_id': null, 'category_id': item.categoryId, 'note': item.name, 'merchant': null,
          'date': endsOn, 'tags': <String>[], 'source': 'auto', 'for_kind': 'lineup', 'for_id': item.id,
        }));
        ids.add(id);
      }
      final next = renewedFields(endsOn, endsOn, item.usualDays, item.usualAmount);
      out.add(('lineup_item', {'id': item.id, ...next}));
      endsOn = next['ends_on'] as String;
    }
  }
  return out;
}

const _periodDays = {'monthly': 30, 'quarterly': 91, 'yearly': 365, 'none': 30};

/// detectAllSubscriptions for one user: new repeat charges become auto Lineup items; an auto item rolls
/// forward on its latest matching charge once at least half a cycle has passed.
List<Write> subscriptionWrites(List<Entry> entries, List<LineupItem> lineup, String Function() makeId) {
  final live = lineup.where((l) => !l.deleted).toList();
  final out = <Write>[];
  final known = [for (final l in live) (l.match ?? l.name).toLowerCase()];
  for (final c in detectSubscriptions(entries, known)) {
    out.add(('lineup_item', {
      'id': 'ln_${makeId()}', 'name': c.name, 'kind': 'auto', 'ends_on': c.nextDate, 'started_on': c.lastCharged,
      'usual_amount': c.amount, 'usual_days': _periodDays[c.period] ?? 30, 'currency': c.currency, 'options': null, 'match': c.match,
      'account_id': c.accountId, 'category_id': c.categoryId, 'remind_days': 3, 'set_aside': 0, 'active': true, 'note': null,
    }));
  }
  for (final l in live.where((l) => l.active && l.kind == 'auto')) {
    // A charge counts as the next renewal only once at least half a cycle has passed (an SMS a day after
    // the auto entry is the same charge, not another one).
    final after = addDays(l.startedOn, l.usualDays ~/ 2);
    final found = sortStable(
      possibleRenewals(l, entries).where((e) => e.date.compareTo(after) > 0 && (e.forKind == null || e.forKind!.isEmpty)).toList(),
      (a, b) => a.date.compareTo(b.date) < 0 ? 1 : -1,
    );
    if (found.isEmpty) continue;
    final last = found.first;
    out.add(('entry', {'id': last.id, 'for_kind': 'lineup', 'for_id': l.id}));
    out.add(('lineup_item', {'id': l.id, ...renewedFields(l.endsOn, last.date, l.usualDays, last.amount)}));
  }
  return out;
}

/// Runs the local jobs in private mode: on the first chance after the app opens, then once a day.
class LocalJobs {
  final AppDb db;
  LocalJobs(this.db);
  bool _ranThisLaunch = false;
  bool _running = false;

  Future<void> runIfDue(Store s) async {
    if (!s.localOnly || s.settings == null || _running) return;
    final today = localToday();
    if (_ranThisLaunch && await db.getMeta('jobs.lastRun') == today) return;
    _running = true;
    try {
      _ranThisLaunch = true;
      await db.setMeta('jobs.lastRun', today);
      final auto = autoLineupWrites(s.lineup, s.entries, today);
      if (auto.isNotEmpty) await s.write(auto);
      final subs = subscriptionWrites(s.entries, s.lineup, newId);
      if (subs.isNotEmpty) await s.write(subs);
    } finally {
      _running = false;
    }
  }
}
