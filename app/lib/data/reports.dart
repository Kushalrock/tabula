// Planning reports. Free to spend, the month, Coming up, insights, where you stand, cards and friends are
// worked out on the phone from the local records with the Dart copies in lib/shared (pinned to the TypeScript
// maths by spec/cases), so Home works offline and updates as soon as something is saved. The answers keep
// the JSON shapes of GET /api/reports/:name, so screens read them the same way, trips included.
// Anything not computed here comes from the server (when signed in) and is cached for offline viewing.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../shared/cards.dart';
import '../shared/dates.dart';
import '../shared/free.dart';
import '../shared/friends.dart';
import '../shared/planning.dart';
import '../shared/position.dart';
import '../shared/trips.dart';
import 'api.dart';
import 'db.dart';
import 'store.dart';

class Reports extends ChangeNotifier {
  final Api api;
  final AppDb db;
  final Store store;
  Reports(this.api, this.db, this.store) {
    store.addListener(_storeChanged);
  }

  /// Reports computed on the phone.
  static const local = {'home', 'free', 'month', 'insights', 'coming-up', 'position', 'card', 'friends', 'trip'};

  final Map<String, Map<String, dynamic>> _cache = {};
  final Map<String, Map<String, dynamic>?> _computed = {};
  String _computedFor = '';
  final Set<String> _loading = {};
  String? error;

  static String key(String name, [Map<String, String> params = const {}]) {
    final q = params.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&');
    return q.isEmpty ? name : '$name?$q';
  }

  void _storeChanged() {
    if (_computed.isEmpty) return;
    _computed.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    store.removeListener(_storeChanged);
    super.dispose();
  }

  /// Last known answer. Local reports are computed now (and kept until the records or the day change);
  /// server reports come from memory, then the local cache, and refresh in the background.
  Map<String, dynamic>? get(String name, [Map<String, String> params = const {}]) {
    final k = key(name, params);
    if (local.contains(name)) {
      final today = localToday();
      if (_computedFor != today) {
        _computed.clear();
        _computedFor = today;
      }
      if (_computed.containsKey(k)) return _computed[k];
      try {
        final r = compute(name, params, today);
        _computed[k] = r;
        return r;
      } catch (e, s) {
        // A bad record should not take Home down: show nothing for this report and say why quietly.
        debugPrint('report $k failed: $e\n$s');
        error = 'Could not work this out: $e';
        _computed[k] = null;
        return null;
      }
    }
    if (!_loading.contains(k)) refresh(name, params);
    return _cache[k];
  }

  /// The report worked out from the local records, in the server's JSON shape (Maps become objects).
  Map<String, dynamic>? compute(String name, Map<String, String> params, String today) {
    final s = store;
    // Friends work before setup, like on the server.
    if (name == 'friends') {
      final net = groupNet(s.entries, s.shares);
      return _json({
        'balances': balances(s.entries, s.shares, s.ious),
        'net': net,
        'payments': [for (final p in simplify(net)) p.toJson()],
      });
    }
    if (name == 'trip') {
      final ev = s.event(params['id']);
      if (ev == null) return null;
      return _json({
        ...tripSummary(ev, s.entries, s.shares, s.allPeople, s.categories, leaveOutPersonal: params['leaveOutPersonal'] == '1').toJson(),
        'balances': balances(s.entries, s.shares, s.ious, ev.id),
      });
    }
    final settings = s.settings;
    if (settings == null) return null;
    final base = settings.baseCurrency;
    final fd = FreeData(
      baseCurrency: base, accounts: s.allAccounts, entries: s.entries, shares: s.shares, ious: s.ious, sources: s.sources,
      planned: s.allPlanned, lineup: s.lineup, owed: s.owed, investments: s.investments, plans: s.monthPlans, goals: s.goals,
      people: s.allPeople,
    );
    final pd = PlanData(
      settings: settings, accounts: s.allAccounts, entries: s.entries, shares: s.shares, planned: s.allPlanned, sources: s.sources,
      subscriptions: s.subscriptions, owed: s.owed, investments: s.investments, ious: s.ious, categories: s.categories, lineup: s.lineup,
    );
    switch (name) {
      case 'home':
        return _json({
          'today': today,
          'month': totals(s.entries, s.shares, monthStart(today), today).toJson(),
          'free': freeToSpend(fd, today).toJson(),
          'report': monthReport(fd, today.substring(0, 7), today).toJson(),
          'comingUp': comingUp(pd, today, 7).toJson(),
          'late': [for (final l in lateSources(s.sources, s.entries, today)) l.toJson()],
          'friends': balances(s.entries, s.shares, s.ious),
        });
      case 'free':
        return _json(freeToSpend(fd, today).toJson());
      case 'month':
        return _json(monthReport(fd, params['month'] ?? today.substring(0, 7), today).toJson());
      case 'coming-up':
        return _json(comingUp(pd, today, int.tryParse(params['days'] ?? '') ?? 30).toJson());
      case 'insights':
        final from = params['from'] ?? monthStart(today);
        final to = params['to'] ?? monthEnd(today);
        return _json({
          ...insights(pd, from, to, today).toJson(),
          'free': freeToSpend(fd, today).toJson(),
          'report': monthReport(fd, from.substring(0, 7), today).toJson(),
          'fyStart': fyStart(today, settings.fyStartMonth),
        });
      case 'position':
        final d = PositionData(
          baseCurrency: base, accounts: s.allAccounts, entries: s.entries, shares: s.shares, ious: s.ious, owed: s.owed,
          investments: s.investments, people: s.allPeople,
        );
        return _json(position(d, today).toJson());
      case 'card':
        final card = s.account(params['id']);
        if (card == null) return null;
        return _json(cardSummary(card, s.entries, s.owed, today).toJson());
    }
    return null;
  }

  /// Plain JSON maps and lists, exactly what the server's answer decodes to.
  static Map<String, dynamic> _json(Object? v) => (jsonDecode(jsonEncode(v)) as Map).cast<String, dynamic>();

  Future<void> refresh(String name, [Map<String, String> params = const {}]) async {
    final k = key(name, params);
    if (local.contains(name)) {
      _computed.remove(k);
      notifyListeners();
      if (kDebugMode && name == 'home') await _check();
      return;
    }
    // Not signed in (private mode): there is no server to ask, and nothing to complain about.
    if (api.token == null) return;
    if (_loading.contains(k)) return;
    _loading.add(k);
    if (!_cache.containsKey(k)) {
      final saved = await db.getMeta('report:$k');
      if (saved != null) {
        _cache[k] = jsonDecode(saved) as Map<String, dynamic>;
        notifyListeners();
      }
    }
    try {
      final res = await api.call('/reports/$k');
      _cache[k] = res;
      error = null;
      await db.setMeta('report:$k', jsonEncode(res));
    } on ApiError catch (e) {
      error = e.message;
    } finally {
      // Keep the key marked for a moment so rebuilds don't refetch in a loop.
      Future.delayed(const Duration(seconds: 20), () => _loading.remove(k));
      notifyListeners();
    }
  }

  /// Debug builds: the server works Home out from the same maths; log any difference (usually records not
  /// yet synced, or a copy that drifted from shared/src).
  Future<void> _check() async {
    if (api.token == null) return;
    try {
      final server = await api.call('/reports/home?today=${localToday()}');
      final mine = get('home');
      if (mine == null) return;
      for (final (part, field) in const [('free', 'free'), ('free', 'inAccounts'), ('free', 'mustTotal'), ('report', 'gone'), ('report', 'in')]) {
        final a = (mine[part] as Map?)?[field], b = (server[part] as Map?)?[field];
        if (a != b) debugPrint('home.$part.$field: phone $a, server $b');
      }
    } catch (_) {
      // Offline: nothing to compare.
    }
  }

  /// After a sync or a change: work local reports out again and let server reports fetch again.
  void invalidate() {
    _loading.clear();
    _computed.clear();
    notifyListeners();
  }
}
