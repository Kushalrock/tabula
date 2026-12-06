// Dart copies of shared/src/ids.ts (ULID) and shared/src/clock.ts (hybrid logical clock).

import 'dart:math';

const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
final _rand = Random.secure();

String newId([int? nowMs]) {
  var ms = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final time = List.filled(10, '0');
  for (var i = 9; i >= 0; i--) {
    time[i] = _alphabet[ms % 32];
    ms ~/= 32;
  }
  final rand = List.generate(16, (_) => _alphabet[_rand.nextInt(32)]);
  return time.join() + rand.join();
}

String formatHlc(int ms, int counter, String node) =>
    '${'$ms'.padLeft(13, '0')}:${'$counter'.padLeft(4, '0')}:$node';

class Clock {
  final String node;
  int _ms = 0;
  int _counter = 0;
  Clock(this.node);

  String now() {
    final w = DateTime.now().millisecondsSinceEpoch;
    if (w > _ms) {
      _ms = w;
      _counter = 0;
    } else {
      _counter++;
    }
    return formatHlc(_ms, _counter, node);
  }

  void receive(String remote) {
    final parts = remote.split(':');
    final rms = int.tryParse(parts[0]) ?? 0;
    final rc = int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0;
    final w = DateTime.now().millisecondsSinceEpoch;
    final mx = max(w, max(_ms, rms));
    if (mx == _ms && mx == rms) {
      _counter = max(_counter, rc) + 1;
    } else if (mx == _ms) {
      _counter++;
    } else if (mx == rms) {
      _counter = rc + 1;
    } else {
      _counter = 0;
    }
    _ms = mx;
  }
}
