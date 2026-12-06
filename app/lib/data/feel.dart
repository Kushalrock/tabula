// Touch feedback: one place that respects the Settings → Feedback toggles (vibration, sound).
// The switches are per device; Session sets them at start and when they change.
// Vibration goes through the phone's vibration motor (native "haptic" call) so it is felt on Samsung
// phones too; Flutter's HapticFeedback is the fallback where the native side is missing.

import 'package:flutter/services.dart';

class Feel {
  static bool vibrate = true;
  static bool sound = true;
  static const _channel = MethodChannel('tabula/native');

  static Future<void> _buzz(String kind, Future<void> Function() fallback) async {
    try {
      await _channel.invokeMethod<Object?>('haptic', {'kind': kind});
    } on MissingPluginException {
      await fallback();
    } on PlatformException {
      await fallback();
    }
  }

  /// Keypad presses, chips, tab switches: a crisp tick.
  static void tap() {
    if (vibrate) _buzz('tap', HapticFeedback.selectionClick);
  }

  /// Opening a sheet or a card: a click.
  static void open() {
    if (vibrate) _buzz('open', HapticFeedback.lightImpact);
  }

  /// Something saved: a heavy click and a soft sound.
  static void saved() {
    if (vibrate) _buzz('saved', HapticFeedback.mediumImpact);
    if (sound) SystemSound.play(SystemSoundType.click);
  }

  /// Delete or undo: a double click.
  static Future<void> removed() async {
    if (vibrate) await _buzz('removed', HapticFeedback.lightImpact);
  }
}
