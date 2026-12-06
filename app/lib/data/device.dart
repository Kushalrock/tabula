// Phone-only services: app lock, the review nudge (local notification), the swipe-in handle and the
// home-screen widget line. All settings here are per device.

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:local_auth/local_auth.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../native/bridge.dart';
import '../shared/dates.dart';
import '../shared/lineup.dart' show addMonthsTo, dayInMonthOf;
import '../shared/money.dart';
import '../shared/owed.dart';
import 'ledger.dart';
import 'session.dart';
import 'store.dart';

const reviewPayload = 'review';
const backupPayload = 'backup';

class Device {
  final NativeBridge native;
  final FlutterLocalNotificationsPlugin _notes = FlutterLocalNotificationsPlugin();
  final LocalAuthentication _auth = LocalAuthentication();
  bool _notesReady = false;

  /// Set when the review notification is tapped; the shell opens the review.
  final ValueNotifier<String?> pendingRoute = ValueNotifier(null);

  DateTime? _backgroundedAt;
  bool locked = false;

  Device(this.native);

  Future<void> _initNotes() async {
    if (_notesReady) return;
    try {
      tzdata.initializeTimeZones();
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
      await _notes.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
        onDidReceiveNotificationResponse: (r) => pendingRoute.value = r.payload,
      );
      final launch = await _notes.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true) pendingRoute.value = launch!.notificationResponse?.payload;
      _notesReady = true;
    } catch (e) {
      debugPrint('notifications unavailable: $e');
    }
  }

  /// Schedules (or cancels) "Anything to add from today?".
  Future<void> applyReview(Session s) async {
    await _initNotes();
    if (!_notesReady) return;
    await _notes.cancel(id: 1);
    if (s.reviewMode == 'off') return;
    await _notes
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    final parts = s.reviewTime.split(':');
    final now = tz.TZDateTime.now(tz.local);
    var at = tz.TZDateTime(tz.local, now.year, now.month, now.day, int.parse(parts[0]), int.parse(parts[1]));
    if (s.reviewMode == 'weekly') {
      while (at.weekday != s.reviewWeekday || at.isBefore(now)) {
        at = at.add(const Duration(days: 1));
      }
    } else if (at.isBefore(now)) {
      at = at.add(const Duration(days: 1));
    }
    await _notes.zonedSchedule(
      id: 1,
      title: 'Anything to add from today?',
      body: 'Cash that left, entries to confirm, one line to add.',
      scheduledDate: at,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('review', 'Daily review', channelDescription: 'A quiet reminder to write things down', importance: Importance.low),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: s.reviewMode == 'weekly' ? DateTimeComponents.dayOfWeekAndTime : DateTimeComponents.time,
      payload: reviewPayload,
    );
  }

  /// Private mode: a weekly "Back up Tabula" nudge, a week after the last backup (7 pm), repeating weekly
  /// on that day until the next backup moves it. Tapping it opens Back up now. Cancelled otherwise.
  Future<void> applyBackupReminder(Session s) async {
    await _initNotes();
    if (!_notesReady) return;
    await _notes.cancel(id: 2);
    if (!s.private) return;
    final now = tz.TZDateTime.now(tz.local);
    final last = DateTime.tryParse(s.lastBackup ?? '')?.toLocal() ?? now;
    final due = last.add(const Duration(days: 7));
    var at = tz.TZDateTime(tz.local, due.year, due.month, due.day, 19);
    while (at.isBefore(now)) {
      at = at.add(const Duration(days: 1));
    }
    await _notes.zonedSchedule(
      id: 2,
      title: 'Back up Tabula',
      body: 'Your money lives only on this phone. One tap saves a copy.',
      scheduledDate: at,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('backup', 'Backup reminder', channelDescription: 'A weekly nudge to save a backup file', importance: Importance.low),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
      payload: backupPayload,
    );
  }

  /// One quiet reminder per Lineup item, `remind_days` before it ends (10 am). Ids 1000+.
  Future<void> applyLineup(Store store) async {
    await _initNotes();
    if (!_notesReady) return;
    for (var id = 1000; id < 1100; id++) {
      await _notes.cancel(id: id);
    }
    final now = tz.TZDateTime.now(tz.local);
    var id = 1000;
    for (final i in store.lineup.where((i) => i.active && i.kind != 'auto')) {
      if (id >= 1100) break;
      final end = DateTime.parse(i.endsOn).subtract(Duration(days: i.remindDays));
      final at = tz.TZDateTime(tz.local, end.year, end.month, end.day, 10);
      if (at.isBefore(now)) continue;
      await _notes.zonedSchedule(
        id: id++,
        title: i.kind == 'runs_out' ? '${i.name} is probably running low' : '${i.name} ends in ${i.remindDays} days',
        body: 'Renew, stretch it, or let it lapse.',
        scheduledDate: at,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('lineup', 'Lineup', channelDescription: 'Before something you pay for again runs out', importance: Importance.defaultImportance),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'lineup',
      );
    }
    await _applyDue(store);
  }

  /// Owed due days (ids 1100–1199) and fixed investments (ids 1200–1299): `remind_days` before the day,
  /// 10 am. A month already paid moves the reminder to next month.
  Future<void> _applyDue(Store store) async {
    for (var id = 1100; id < 1300; id++) {
      await _notes.cancel(id: id);
    }
    final now = tz.TZDateTime.now(tz.local);
    final today = localToday();
    final month = today.substring(0, 7);
    const details = NotificationDetails(
      android: AndroidNotificationDetails('due', 'Payments due', channelDescription: 'Before a loan payment or a fixed investment is due', importance: Importance.defaultImportance),
    );
    tz.TZDateTime? next(int day, int remind, bool paidThisMonth) {
      for (final m in [0, 1, 2]) {
        if (m == 0 && paidThisMonth) continue;
        final due = dayInMonthOf(addMonthsTo('$month-01', m), day);
        final d = DateTime.parse(due).subtract(Duration(days: remind));
        final at = tz.TZDateTime(tz.local, d.year, d.month, d.day, 10);
        if (at.isAfter(now)) return at;
      }
      return null;
    }

    var id = 1100;
    for (final o in store.owed.where((o) => o.active && o.dueDay != null && o.left > 0)) {
      if (id >= 1200) break;
      final at = next(o.dueDay!, o.remindDays, o.mustAmount > 0 && owedMustLeft(o, store.entries, month) == 0);
      if (at == null) continue;
      final must = o.mustAmount > 0 ? ' ${formatMoney(o.mustAmount, o.currency, minor: MinorMode.never)}' : '';
      await _notes.zonedSchedule(
        id: id++,
        title: '${o.name}$must is due ${o.remindDays == 0 ? 'today' : 'in ${o.remindDays} days'}',
        body: 'Pay it from the Lineup when it goes out.',
        scheduledDate: at,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'lineup',
      );
    }
    id = 1200;
    for (final i in store.investments.where((i) => i.active && i.mode == 'fixed' && i.day != null)) {
      if (id >= 1300) break;
      final at = next(i.day!, i.remindDays, investmentMustLeft(i, store.entries, month) == 0);
      if (at == null) continue;
      await _notes.zonedSchedule(
        id: id++,
        title: '${i.name} ${formatMoney(i.amount, i.currency, minor: MinorMode.never)} goes in ${i.remindDays == 0 ? 'today' : 'in ${i.remindDays} days'}',
        body: 'Mark it put in from the Lineup.',
        scheduledDate: at,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'lineup',
      );
    }
  }

  /// Shows or hides the swipe-in handle for the current mode and trip state.
  Future<void> applyHandle(Session s, Store store) async {
    final tripOn = store.settings?.activeEventId != null;
    final show = s.handleMode == 'always' || (s.handleMode == 'trips' && tripOn);
    if (show && !await native.overlayStatus()) return;
    await native.setEdgeHandle(show);
  }

  /// The widget's one line: "₹42,300 spent in December".
  Future<void> updateWidget(Session s, Store store) async {
    final settings = store.settings;
    if (settings == null) return;
    final today = localToday();
    final spent = monthSummary(store.entries, today.substring(0, 7), store.shares).spent;
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final line = '${formatMoney(spent, settings.baseCurrency, grouping: groupingOf(settings), minor: MinorMode.never)} spent in ${months[int.parse(today.substring(5, 7)) - 1]}';
    await native.updateWidget(line, hidden: s.hideWidgetAmounts || s.hideAmounts);
  }

  // ---- App lock ----

  void backgrounded() => _backgroundedAt = DateTime.now();

  /// True when the lock should show now (cold start, or back after `lockMinutes`).
  bool shouldLock(Session s, {bool coldStart = false}) {
    if (!s.appLock) return false;
    if (coldStart) return true;
    final at = _backgroundedAt;
    return at != null && DateTime.now().difference(at).inMinutes >= s.lockMinutes;
  }

  Future<bool> unlock() async {
    try {
      return await _auth.authenticate(localizedReason: 'Unlock Tabula');
    } catch (e) {
      debugPrint('auth failed: $e');
      return false;
    }
  }

  Future<bool> canLock() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }
}
