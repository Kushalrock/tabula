// Dart copy of server/src/inbound/text.ts.

import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

bool _tzReady = false;

/// Calendar day ("YYYY-MM-DD") of an instant in the money time zone `zone` (an IANA name like
/// "Asia/Kolkata"), or in the phone's own time zone when `zone` is null.
String dayOf(DateTime instant, [String? zone]) {
  DateTime d;
  if (zone == null) {
    d = instant.toLocal();
  } else {
    if (!_tzReady) {
      tzdata.initializeTimeZones();
      _tzReady = true;
    }
    d = tz.TZDateTime.from(instant, tz.getLocation(zone));
  }
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}
