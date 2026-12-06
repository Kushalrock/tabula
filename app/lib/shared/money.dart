// Dart copy of shared/src/money.ts. Pinned by spec/cases/money.json (see test/spec_test.dart).
// Money is integer minor units plus a currency code. Never doubles.

const _zeroDecimals = {'JPY', 'KRW', 'VND', 'IDR', 'CLP', 'ISK', 'HUF', 'TWD'};
const _threeDecimals = {'BHD', 'KWD', 'OMR', 'JOD', 'TND'};

const knownCurrencies = [
  'INR', 'USD', 'EUR', 'GBP', 'AED', 'SGD', 'THB', 'JPY', 'AUD', 'CAD', 'CHF', 'LKR', 'NPR', 'MYR', //
  'IDR', 'VND', 'HKD', 'NZD', 'SAR', 'QAR', 'OMR', 'KWD', 'BHD', 'KRW', 'CNY', 'TRY', 'ZAR', 'EGP',
];

const _symbols = {
  'INR': '₹', 'USD': r'$', 'EUR': '€', 'GBP': '£', 'JPY': '¥', 'KRW': '₩', 'THB': '฿', 'VND': '₫', 'TRY': '₺',
};

enum Grouping { indian, international }

int decimalsOf(String currency) {
  if (_zeroDecimals.contains(currency)) return 0;
  if (_threeDecimals.contains(currency)) return 3;
  return 2;
}

String symbolOf(String currency) => _symbols[currency] ?? '$currency ';

String groupDigits(String digits, Grouping grouping) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  final rest = digits.substring(0, digits.length - 3);
  final size = grouping == Grouping.indian ? 2 : 3;
  final parts = <String>[];
  for (var end = rest.length; end > 0; end -= size) {
    parts.insert(0, rest.substring(end - size < 0 ? 0 : end - size, end));
  }
  return '${parts.join(',')},$last3';
}

enum MinorMode { auto, always, never }

/// Digit grouping used when a caller passes none: the app sets it from the user's settings, so every
/// amount on screen follows Indian or international grouping without threading it through.
Grouping defaultGrouping = Grouping.international;

String formatMoney(
  int amount,
  String currency, {
  Grouping? grouping,
  MinorMode minor = MinorMode.auto,
  bool signIn = false,
  bool bare = false,
}) {
  final d = decimalsOf(currency);
  final neg = amount < 0;
  var abs = amount.abs();
  var unit = 1;
  for (var i = 0; i < d; i++) {
    unit *= 10;
  }
  if (minor == MinorMode.never && d > 0) abs = ((abs + unit ~/ 2) ~/ unit) * unit;
  final major = abs ~/ unit;
  final rem = abs % unit;
  var text = groupDigits('$major', grouping ?? defaultGrouping);
  if (d > 0 && (minor == MinorMode.always || (minor == MinorMode.auto && rem != 0))) {
    text += '.${'$rem'.padLeft(d, '0')}';
  }
  final sym = bare ? '' : symbolOf(currency);
  final sign = neg ? '−' : (signIn && amount > 0 ? '+' : '');
  return '$sign$sym$text';
}

final _amountRe = RegExp(r'^(\d[\d,]*)(?:\.(\d+))?([kl])?$', caseSensitive: false);

/// "5600", "5,600", "1240.5", "1.5k", "2l" → minor units, or null.
int? parseAmount(String text, String currency) {
  final m = _amountRe.firstMatch(text.trim());
  if (m == null) return null;
  final intPart = m.group(1)!.replaceAll(',', '');
  final frac = m.group(2) ?? '';
  final suffix = m.group(3)?.toLowerCase();
  final zeros = suffix == 'k' ? 3 : suffix == 'l' ? 5 : 0;
  final shift = zeros + decimalsOf(currency);
  final padded = (frac + '0' * shift).substring(0, shift);
  final dropped = frac.length > shift ? frac.substring(shift) : '';
  var value = int.parse(intPart + padded);
  if (dropped.isNotEmpty && int.parse(dropped[0]) >= 5) value += 1;
  return value;
}
