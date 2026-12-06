// Dart copy of server/src/inbound/rules.ts: bank and wallet message formats as data (rules/*.json, embedded
// in rules_data.g.dart by `bun run gen`). A message is matched against the rules for its sender first, then
// the generic fallback. Pinned by spec/cases/inbound.json.

import 'dart:convert';

import '../money.dart';
import 'rules_data.g.dart';

class Parsed {
  final String rule;
  final String direction;
  final int amount;
  final String currency;
  final String? last4;
  final String? merchant;
  const Parsed({required this.rule, required this.direction, required this.amount, required this.currency, this.last4, this.merchant});
  Map<String, Object?> toJson() =>
      {'rule': rule, 'direction': direction, 'amount': amount, 'currency': currency, 'last4': last4, 'merchant': merchant};
}

class RulePattern {
  final String direction;
  final RegExp re;
  RulePattern(this.direction, this.re);
}

class RuleFile {
  final String id;
  final List<String> emailSenders;
  final List<String> smsSenders;

  /// Android package names of the bank's apps, for alerts that arrive as notifications.
  final List<String> appPackages;
  final List<RegExp> ignore;
  final List<RulePattern> patterns;
  RuleFile._(this.id, this.emailSenders, this.smsSenders, this.appPackages, this.ignore, this.patterns);

  factory RuleFile.fromJson(Map<String, dynamic> j) => RuleFile._(
        j['id'] as String,
        [for (final s in j['email_senders'] as List) s as String],
        [for (final s in j['sms_senders'] as List) s as String],
        [for (final s in (j['app_packages'] as List?) ?? const []) s as String],
        [for (final r in j['ignore'] as List) RegExp(r as String, caseSensitive: false)],
        [
          for (final p in j['patterns'] as List)
            RulePattern((p as Map)['direction'] as String, RegExp(p['regex'] as String, caseSensitive: false)),
        ],
      );
}

class Rules {
  final List<RuleFile> banks;
  final RuleFile generic;
  Rules._(this.banks, this.generic);

  /// From the rule files' JSON (a list of rules/*.json contents, in file-name order).
  factory Rules.fromJson(List<dynamic> files) {
    final all = [for (final f in files) RuleFile.fromJson((f as Map).cast<String, dynamic>())];
    final generic = all.where((r) => r.id == 'generic').firstOrNull;
    if (generic == null) throw StateError('rules/generic.json is missing');
    return Rules._(all.where((r) => r.id != 'generic').toList(), generic);
  }
}

Rules? _builtIn;

/// The rules shipped with the app (rules/*.json at build time).
Rules get builtInRules => _builtIn ??= Rules.fromJson(jsonDecode(rulesJson) as List);

bool _senderMatches(RuleFile rule, String source, String sender) {
  if (source == 'email') {
    final s = sender.toLowerCase();
    return rule.emailSenders.any((e) => s.contains(e.toLowerCase()));
  }
  if (source == 'notification' && rule.appPackages.any((p) => sender.toLowerCase() == p.toLowerCase())) return true;
  return rule.smsSenders.any((id) => sender.toUpperCase().contains(id));
}

final _last4 = RegExp(r'(?:a\/c|acct|account|card)[^\d\n]{0,24}?(?:ending(?: with)?\s*|no\.?\s*)?[x*•]*\s*(\d{4})\b', caseSensitive: false);
final _currency = RegExp(r'\b(USD|EUR|GBP|AED|SGD|THB)\s*\d', caseSensitive: false);
final _suffixes = RegExp(r'\b(?:private|pvt|limited|ltd|llp|india|technologies)\b\.?', caseSensitive: false);
final _edgePunctuation = RegExp(r'^[\s.,;:-]+|[\s.,;:-]+$');

/// "SWIGGY LIMITED" → "Swiggy"; trims company suffixes and shouting.
String? cleanMerchant(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  var m = raw.replaceAll(RegExp(r'\s+'), ' ').trim().replaceAll(RegExp(r'[.,;:]+$'), '');
  m = m.replaceAll(_suffixes, '').replaceAll(RegExp(r'\s+'), ' ').replaceAll(_edgePunctuation, '');
  if (m.isEmpty) return null;
  if (m == m.toUpperCase()) m = m.toLowerCase().replaceAllMapped(RegExp(r'\b\w'), (x) => x[0]!.toUpperCase());
  return m.length > 60 ? m.substring(0, 60) : m;
}

String? _group(RegExpMatch m, String name) => m.groupNames.contains(name) ? m.namedGroup(name) : null;

/// A Parsed, null (no pattern matched), or [_ignore].
const _ignore = Object();

Object? _tryRule(RuleFile rule, String text) {
  if (rule.ignore.any((r) => r.hasMatch(text))) return _ignore;
  for (final p in rule.patterns) {
    final m = p.re.firstMatch(text);
    if (m == null) continue;
    final amountText = _group(m, 'amount');
    if (amountText == null || amountText.isEmpty) continue;
    final currency = _group(m, 'currency')?.toUpperCase() ?? _currency.firstMatch(text)?.group(1)?.toUpperCase() ?? 'INR';
    final amount = parseAmount(amountText, currency);
    if (amount == null || amount == 0) continue;
    return Parsed(
      rule: rule.id,
      direction: p.direction,
      amount: amount,
      currency: currency,
      last4: _group(m, 'last4') ?? _last4.firstMatch(text)?.group(1),
      merchant: cleanMerchant(_group(m, 'merchant')),
    );
  }
  return null;
}

/// Reads one message (`source` is "sms", "notification" or "email"). Null when it is not a payment (OTP,
/// statement notice, promotion…).
Parsed? parseMessage(String source, String sender, String text, [Rules? rules]) {
  final r = rules ?? builtInRules;
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  final g = _tryRule(r.generic, flat);
  if (identical(g, _ignore)) return null;
  for (final b in r.banks) {
    if (!_senderMatches(b, source, sender)) continue;
    final p = _tryRule(b, flat);
    if (identical(p, _ignore)) return null;
    if (p != null) return p as Parsed;
  }
  return g as Parsed?;
}
