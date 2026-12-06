// The assistant in private mode: the phone calls OpenRouter directly with the user's own key, kept in
// secure storage on this phone (never synced). The figures it sees are built here with the same three levels
// and the same wording as server/src/assistant.ts assistantContext. In server mode the server does this.

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../schema/entities.g.dart';
import '../shared/dates.dart';
import '../shared/free.dart';
import '../shared/js.dart';
import '../shared/money.dart';
import '../shared/planning.dart';
import 'api.dart';
import 'ledger.dart';
import 'store.dart';

/// Used when no model is set (same as the server's default).
const defaultAssistantModel = 'anthropic/claude-sonnet-5.5';

/// Presets in Settings → Assistant → Model. OpenRouter ids change often: edit this list freely; "Type any
/// model name" covers everything else.
const assistantModelPresets = [
  ('anthropic/claude-sonnet-5.5', 'Claude Sonnet 5.5'),
  ('anthropic/claude-sonnet-4.5', 'Claude Sonnet 4.5'),
  ('openai/gpt-4o-mini', 'GPT-4o mini'),
  ('google/gemini-2.0-flash', 'Gemini 2.0 Flash'),
];

const _system = '''You are the assistant inside Tabula, a private money ledger. Be brief and plain: short sentences, no jargon
("kept", not "net profit"; "free to spend", not "free cash flow"), no exclamation marks. Use the figures given; never invent
numbers. When asked to draft a message (e.g. a payment reminder to a client), write it ready to send. You cannot change data.''';

/// What the assistant may see: "totals", + "merchants", or "everything". The saved level is the default;
/// a single chat may pass its own.
String assistantContext(Store s, String today, [String? override]) {
  final settings = s.settings;
  if (settings == null) return 'The user has not finished setting up.';
  final base = settings.baseCurrency;
  final grouping = groupingOf(settings);
  String money(int v) => formatMoney(v, base, grouping: grouping, minor: MinorMode.never);
  final scope = override ?? settings.assistantScope ?? 'totals';
  final pd = PlanData(
    settings: settings, accounts: s.allAccounts, entries: s.entries, shares: s.shares, planned: s.allPlanned, sources: s.sources,
    subscriptions: s.subscriptions, owed: s.owed, investments: s.investments, ious: s.ious, categories: s.categories, lineup: s.lineup,
  );
  final fd = FreeData(
    baseCurrency: base, accounts: s.allAccounts, entries: s.entries, shares: s.shares, ious: s.ious, sources: s.sources,
    planned: s.allPlanned, lineup: s.lineup, owed: s.owed, investments: s.investments, plans: s.monthPlans, goals: s.goals,
    people: s.allPeople,
  );
  final ins = insights(pd, monthStart(today), monthEnd(today));
  final free = freeToSpend(fd, today);
  final rep = monthReport(fd, today.substring(0, 7), today);
  final cu = comingUp(pd, today, 30);
  String catName(String id) => s.category(id)?.name ?? 'Uncategorised';
  final lines = [
    'Today is $today. Base currency $base.',
    'This month: spent ${money(ins.spent)}, came in ${money(ins.earned)}, kept ${money(ins.kept)}.',
    'By category: ${ins.categories.take(10).map((c) => '${catName(c.id)} ${money(c.total)} (usual ${money(c.usual)})').join('; ')}.',
    'Free to spend till ${free.monthEnd}: ${money(free.free)} (about ${money(free.perDay)} a day). In accounts ${money(free.inAccounts)}, '
        'still coming ${money(free.comingTotal)}, minimums ${money(free.minimums)}, Lineup ${money(free.lineupTotal)}, must-pay '
        '${money(free.mustTotal)}, planned ${money(free.plannedTotal)}, goals ${money(free.goalsTotal)}.',
    'This month: gone ${money(rep.gone)}, debt down ${money(rep.debtDown)}, built ${money(rep.built)}, lent ${money(rep.lent)}.',
    'Next 30 days: lowest balance ${money(cu.lowest.balance)} on ${cu.lowest.date}; ${cu.items.length} planned items.',
  ];
  final from = monthStart(today);
  if (scope != 'totals') {
    final merchants = <String, int>{};
    for (final e in s.entries) {
      final m = e.merchant;
      if (e.date.compareTo(from) >= 0 && m != null && m.isNotEmpty) merchants[m] = (merchants[m] ?? 0) + e.baseAmount;
    }
    final top = sortStable(merchants.entries.toList(), (a, b) => b.value - a.value).take(15);
    lines.add('Top merchants this month: ${top.map((x) => '${x.key} ${money(x.value)}').join('; ')}.');
    final lineup = s.lineup.where((l) => l.active).map((l) => '${l.name} ${money(l.usualAmount)} every ${l.usualDays} days, next ${l.endsOn}').join('; ');
    lines.add('Lineup: ${lineup.isEmpty ? 'none' : lineup}.');
  }
  if (scope == 'everything') {
    final recent = sortStable(s.entries.where((e) => e.date.compareTo(from) >= 0).toList(), (a, b) => a.date.compareTo(b.date) < 0 ? 1 : -1)
        .take(80);
    String line(Entry e) => '${e.date} ${e.kind} ${money(e.baseAmount)} ${e.merchant ?? e.note} [${catName(e.categoryId ?? '')}]';
    lines.add('Entries this month:\n${recent.map(line).join('\n')}');
  }
  return lines.join('\n');
}

/// The OpenRouter key and chat for private mode.
class LocalAssistant {
  static const _storage = FlutterSecureStorage();
  static const _keyName = 'openrouter_key';

  /// Swappable for tests.
  static http.Client Function() client = http.Client.new;

  static Future<bool> hasKey() async => ((await _storage.read(key: _keyName)) ?? '').isNotEmpty;

  /// Saves the key on this phone; empty removes it.
  static Future<void> setKey(String key) async {
    if (key.trim().isEmpty) {
      await _storage.delete(key: _keyName);
    } else {
      await _storage.write(key: _keyName, value: key.trim());
    }
  }

  /// One reply. `messages` are {role: user|assistant, content}; errors come back as [ApiError] with a plain message.
  static Future<String> chat(Store s, List<Map<String, String>> messages, {String? scope, String? today}) async {
    final settings = s.settings;
    if (settings?.assistantOn != true) throw ApiError(400, 'The assistant is off. Turn it on in Settings.');
    final key = await _storage.read(key: _keyName);
    if (key == null || key.isEmpty) throw ApiError(400, 'Add your OpenRouter key in Settings › Assistant.');
    final history = [
      for (final m in messages)
        if ((m['role'] == 'user' || m['role'] == 'assistant') && m['content'] != null)
          {'role': m['role'], 'content': m['content']!.length > 4000 ? m['content']!.substring(0, 4000) : m['content']},
    ];
    final last20 = history.length > 20 ? history.sublist(history.length - 20) : history;
    if (last20.isEmpty) throw ApiError(400, 'Say something first.');
    final level = const ['totals', 'merchants', 'everything'].contains(scope) ? scope : null;
    final model = (settings!.assistantModel ?? '').trim();
    final body = jsonEncode({
      'model': model.isEmpty ? defaultAssistantModel : model,
      'messages': [
        {'role': 'system', 'content': '$_system\n\nThe user\'s figures:\n${assistantContext(s, today ?? localToday(), level)}'},
        ...last20,
      ],
      'max_tokens': 800,
    });
    final c = client();
    http.Response res;
    try {
      res = await c
          .post(Uri.parse('https://openrouter.ai/api/v1/chat/completions'),
              headers: {'authorization': 'Bearer $key', 'content-type': 'application/json', 'x-title': 'Tabula'}, body: body)
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw ApiError(0, 'Could not reach OpenRouter.');
    } finally {
      c.close();
    }
    Map<String, dynamic> out;
    try {
      out = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      out = {};
    }
    if (res.statusCode >= 400) {
      throw ApiError(502, ((out['error'] as Map?)?['message'] ?? 'OpenRouter said ${res.statusCode}').toString());
    }
    final choices = out['choices'] as List?;
    return ((choices?.firstOrNull as Map?)?['message'] as Map?)?['content'] as String? ?? '';
  }
}
