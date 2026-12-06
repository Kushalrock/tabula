// Dart copy of shared/src/dates.ts. Calendar dates as YYYY-MM-DD strings.

String ymd(int y, int m, int d) =>
    '${'$y'.padLeft(4, '0')}-${'$m'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';

String addDays(String date, int days) {
  final p = date.split('-').map(int.parse).toList();
  final t = DateTime.utc(p[0], p[1], p[2] + days);
  return ymd(t.year, t.month, t.day);
}

int daysInMonth(int y, int m) => DateTime.utc(y, m + 1, 0).day;

const _fullMonths = [
  'january', 'february', 'march', 'april', 'may', 'june', //
  'july', 'august', 'september', 'october', 'november', 'december',
];

/// 1–12 from "dec", "december"; null otherwise.
int? monthFromWord(String word) {
  final w = word.toLowerCase();
  if (w.length < 3) return null;
  final i = _fullMonths.indexWhere((m) => m.startsWith(w));
  return i == -1 ? null : i + 1;
}

String localToday([DateTime? now]) {
  final n = now ?? DateTime.now();
  return ymd(n.year, n.month, n.day);
}

/// Start date of the financial year containing `date` (fyStartMonth 1–12).
String fyStart(String date, int fyStartMonth) {
  final y = int.parse(date.substring(0, 4));
  final m = int.parse(date.substring(5, 7));
  return ymd(m >= fyStartMonth ? y : y - 1, fyStartMonth, 1);
}

/// Same day N months later, clamped to the month's last day (31 Jan + 1 → 28/29 Feb).
String addMonths(String date, int n) {
  final p = date.split('-').map(int.parse).toList();
  final idx = p[0] * 12 + (p[1] - 1) + n;
  final ny = (idx / 12).floor();
  final nm = idx - ny * 12 + 1;
  final dim = daysInMonth(ny, nm);
  return ymd(ny, nm, p[2] < dim ? p[2] : dim);
}

/// Whole calendar months from a to b (by year and month only).
int monthsBetween(String a, String b) {
  final ay = int.parse(a.substring(0, 4)), am = int.parse(a.substring(5, 7));
  final by = int.parse(b.substring(0, 4)), bm = int.parse(b.substring(5, 7));
  return (by - ay) * 12 + (bm - am);
}

int daysBetween(String a, String b) =>
    (DateTime.parse('${b}T00:00:00Z').difference(DateTime.parse('${a}T00:00:00Z')).inHours / 24).round();

/// The given day-of-month in the month of `date`, clamped.
String dayInMonth(String date, int day) {
  final y = int.parse(date.substring(0, 4)), m = int.parse(date.substring(5, 7));
  final dim = daysInMonth(y, m);
  return ymd(y, m, day < dim ? day : dim);
}

String monthStart(String date) => '${date.substring(0, 7)}-01';

String monthEnd(String date) {
  final y = int.parse(date.substring(0, 4)), m = int.parse(date.substring(5, 7));
  return ymd(y, m, daysInMonth(y, m));
}
