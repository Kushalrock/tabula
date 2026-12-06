/// Typed wrapper for the Android `tabula/native` method channel.
///
/// Every call is safe off Android and in tests: a missing plugin or platform
/// error returns a harmless default (denied, false, empty, null) instead of
/// throwing.
library;

import 'dart:async';

import 'package:flutter/services.dart';

/// One transaction-like SMS from the inbox.
class SmsMessage {
  const SmsMessage({
    required this.id,
    required this.address,
    required this.body,
    required this.date,
  });

  /// Inbox row id (unique per phone).
  final String id;

  /// Sender, e.g. `VM-HDFCBK`.
  final String address;
  final String body;

  /// When it arrived, milliseconds since epoch.
  final int date;

  DateTime get receivedAt => DateTime.fromMillisecondsSinceEpoch(date);

  static SmsMessage fromMap(Map<Object?, Object?> m) => SmsMessage(
        id: '${m['id'] ?? ''}',
        address: '${m['address'] ?? ''}',
        body: '${m['body'] ?? ''}',
        date: (m['date'] as num?)?.toInt() ?? 0,
      );
}

/// One transaction-like notification from a payment or bank app.
class AppNotification {
  const AppNotification({
    required this.key,
    required this.package,
    required this.title,
    required this.text,
    required this.postedAt,
  });

  /// Android's notification key (stable while the notification lives).
  final String key;

  /// Posting app, e.g. `com.phonepe.app`.
  final String package;
  final String title;
  final String text;

  /// Milliseconds since epoch.
  final int postedAt;

  DateTime get posted => DateTime.fromMillisecondsSinceEpoch(postedAt);

  static AppNotification fromMap(Map<Object?, Object?> m) => AppNotification(
        key: '${m['key'] ?? ''}',
        package: '${m['package'] ?? ''}',
        title: '${m['title'] ?? ''}',
        text: '${m['text'] ?? ''}',
        postedAt: (m['postedAt'] as num?)?.toInt() ?? 0,
      );
}

/// Launch action sent by the edge handle, Quick Settings tile and widget.
const String quickAddAction = 'quick_add';

/// Android-only features: SMS, notifications, edge handle, widget, tile
/// launches, UPI.
///
/// ```dart
/// final native = NativeBridge();
/// final first = await native.launchAction(); // e.g. 'quick_add'
/// native.actions.listen((a) { ... });        // later launches
/// ```
class NativeBridge {
  NativeBridge({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('tabula/native');

  final MethodChannel _channel;
  StreamController<String>? _actions;
  final StreamController<String?> _nfc = StreamController<String?>.broadcast();
  bool _listening = false;

  /// One handler for every native → Dart call (`onAction`, `onNfc`).
  void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAction' && call.arguments is String) {
        (_actions ??= StreamController<String>.broadcast()).add(call.arguments as String);
      }
      if (call.method == 'onNfc') _nfc.add(call.arguments as String?);
      return null;
    });
  }

  Future<T> _call<T>(String method, T fallback, [Object? args]) async {
    try {
      final value = await _channel.invokeMethod<Object?>(method, args);
      return value is T ? value : fallback;
    } on MissingPluginException {
      return fallback;
    } on PlatformException {
      return fallback;
    }
  }

  Future<List<Object?>> _list(String method, [Object? args]) =>
      _call<List<Object?>>(method, const [], args);

  // ---- SMS ----

  /// `"granted"` or `"denied"`.
  Future<String> smsStatus() => _call<String>('smsStatus', 'denied');

  /// Shows the system SMS permission prompt; resolves with the new status.
  Future<String> requestSms() => _call<String>('requestSms', 'denied');

  /// Transaction-like inbox messages newer than [sinceMs] (epoch ms), oldest
  /// first, at most 500. OTPs are already dropped. Empty without permission.
  Future<List<SmsMessage>> readSms(int sinceMs) async =>
      (await _list('readSms', {'sinceMs': sinceMs}))
          .whereType<Map<Object?, Object?>>()
          .map(SmsMessage.fromMap)
          .toList();

  // ---- Notifications ----

  /// Whether notification access is switched on for Tabula.
  Future<bool> notificationStatus() =>
      _call<bool>('notificationStatus', false);

  /// Opens the system "Notification access" screen.
  Future<void> openNotificationSettings() =>
      _call<Object?>('openNotificationSettings', null);

  /// Takes every queued payment notification and empties the queue.
  Future<List<AppNotification>> drainNotifications() async =>
      (await _list('drainNotifications'))
          .whereType<Map<Object?, Object?>>()
          .map(AppNotification.fromMap)
          .toList();

  // ---- Edge handle ----

  /// Whether "Display over other apps" is allowed.
  Future<bool> overlayStatus() => _call<bool>('overlayStatus', false);

  /// Opens the system "Display over other apps" screen for Tabula.
  Future<void> requestOverlay() => _call<Object?>('requestOverlay', null);

  /// Shows or hides the swipe-in handle. Returns true if it is now showing
  /// (false when hidden or when overlay permission is missing). The choice is
  /// remembered natively and restored after a reboot.
  Future<bool> setEdgeHandle(bool show) =>
      _call<bool>('setEdgeHandle', false, {'show': show});

  // ---- Widget ----

  /// Sets the home-screen widget sentence. With [hidden], the widget shows
  /// "Tabula" instead of [line].
  Future<void> updateWidget(String line, {bool hidden = false}) =>
      _call<Object?>('updateWidget', null, {'line': line, 'hidden': hidden});

  // ---- Launch actions ----

  /// The action that launched the app (e.g. [quickAddAction]), or null.
  /// Consumed: a second call returns null.
  Future<String?> launchAction() => _call<String?>('getLaunchAction', null);

  /// Actions that arrive while the app is already running.
  Stream<String> get actions {
    _listen();
    return (_actions ??= StreamController<String>.broadcast()).stream;
  }

  // ---- Tap to sync (NFC) ----

  /// "on", "off" (switched off in settings), "readonly" (can read, cannot act as a card) or "none".
  Future<String> nfcStatus() => _call<String>('nfcStatus', 'none');

  /// Acts as an NFC card holding [payload] until [nfcStop] (or the app leaves the screen).
  Future<bool> nfcSend(String payload) => _call<bool>('nfcSend', false, {'payload': payload});

  /// Reader mode: reads a payload from a phone that is sending. Results arrive on [nfcReads].
  Future<bool> nfcReceive() => _call<bool>('nfcReceive', false);

  Future<void> nfcStop() => _call<Object?>('nfcStop', null);

  /// Opens the system NFC settings.
  Future<void> openNfcSettings() => _call<Object?>('openNfcSettings', null);

  /// What reader mode read: the payload text, or null for a failed tap.
  Stream<String?> get nfcReads {
    _listen();
    return _nfc.stream;
  }

  // ---- UPI ----

  /// Opens a `upi://pay?...` link in a UPI app chooser. False when no UPI app
  /// is installed.
  Future<bool> openUpi(String uri) =>
      _call<bool>('openUpi', false, {'uri': uri});
}
