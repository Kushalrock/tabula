// Who is signed in (or "Just this phone, no server"), and device preferences (theme, hidden amounts,
// feedback, review nudge).

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'db.dart';
import 'feel.dart';
import 'ids.dart';
import 'store.dart';

/// Public page for sync links when there is no server (private mode). Editable in Settings.
/// Public address for sync links when there is no server (private mode). Set at build time with
/// `--dart-define=TABULA_SYNC_HOST=https://your-host` (and the matching manifest host); empty = `tabula://` links.
const defaultSyncHost = String.fromEnvironment('TABULA_SYNC_HOST');

enum SessionState { loading, signedOut, mustChangePassword, signedIn }

enum ThemeChoice { auto, note, vault, passbook }

class Session extends ChangeNotifier {
  final Api api;
  final AppDb db;
  final Store store;
  SessionState state = SessionState.loading;
  String? email;

  /// Private mode ("Just this phone, no server"): no account, no sync, no server address. Per device.
  bool private = false;

  /// When this phone last saved a backup file (ISO time), for the weekly nudge in private mode.
  String? lastBackup;

  // Device preferences, kept in the local Meta table, never synced.
  ThemeChoice theme = ThemeChoice.auto;

  bool hideAmounts = false;

  /// Swipe-in handle: always, trips (only while trip mode is on), off.
  String handleMode = 'off';
  bool appLock = false;
  int lockMinutes = 1;
  bool hideWidgetAmounts = true;
  /// Review nudge: off, daily, weekly. Daily at 21:30 unless changed.
  String reviewMode = 'daily';
  /// Touch feedback (Settings → Feedback). Both on by default.
  bool vibrate = true;
  /// "Plan this month" was put off for this month ("YYYY-MM").
  String? planSkip;
  bool sound = true;
  String reviewTime = '21:30';
  /// 1 = Monday … 7 = Sunday.
  int reviewWeekday = 7;
  /// Where sync links point in private mode (server mode uses the server's own address).
  String syncHost = defaultSyncHost;
  /// The name friends see on bills you send (and how you are found on bills they send). Null = ask once.
  String? myName;

  Session(this.api, this.db, this.store);

  Future<void> start() async {
    await api.load();
    await store.load();
    theme = ThemeChoice.values.asNameMap()[await db.getMeta('theme')] ?? ThemeChoice.auto;
    hideAmounts = await db.getMeta('hideAmounts') == '1';
    handleMode = await db.getMeta('pref.handle') ?? 'off';
    appLock = await db.getMeta('pref.appLock') == '1';
    lockMinutes = int.tryParse(await db.getMeta('pref.lockMinutes') ?? '') ?? 1;
    hideWidgetAmounts = await db.getMeta('pref.hideWidget') != '0';
    reviewMode = await db.getMeta('pref.review') ?? 'daily';
    vibrate = await db.getMeta('pref.vibrate') != '0';
    planSkip = await db.getMeta('pref.planSkip');
    sound = await db.getMeta('pref.sound') != '0';
    Feel.vibrate = vibrate;
    Feel.sound = sound;
    reviewTime = await db.getMeta('pref.reviewTime') ?? '21:30';
    reviewWeekday = int.tryParse(await db.getMeta('pref.reviewWeekday') ?? '') ?? 7;
    lastBackup = await db.getMeta('pref.lastBackup');
    syncHost = await db.getMeta('pref.syncHost') ?? defaultSyncHost;
    myName = await db.getMeta('pref.myName');
    private = await db.getMeta('pref.dataMode') == 'private';
    store.localOnly = private;
    if (private) {
      // Records live only in the local store; nothing talks to a server.
      api.token = null;
      state = SessionState.signedIn;
    } else if (api.token == null) {
      state = SessionState.signedOut;
    } else {
      // Offline-first: stay signed in with local data; check the server in the background.
      state = SessionState.signedIn;
      _refreshMe();
      store.sync();
    }
    notifyListeners();
  }

  Future<void> _refreshMe() async {
    try {
      final me = await api.call('/auth/me');
      email = me['email'] as String?;
      if (me['must_change_password'] == true) state = SessionState.mustChangePassword;
      notifyListeners();
    } on ApiError catch (e) {
      if (e.status == 401) await _signedOutLocally();
    }
  }

  Future<void> signIn(String server, String emailAddress, String password) async {
    api.baseUrl = server.trim();
    api.token = null;
    final res = await api.call('/auth/sign-in', body: {
      'email': emailAddress.trim().toLowerCase(),
      'password': password,
      'device_name': 'Android phone',
      'platform': 'android',
    });
    api.token = res['token'] as String;
    await api.save();
    await _setPrivate(false);
    final user = (res['user'] as Map).cast<String, dynamic>();
    email = user['email'] as String;
    await store.clear();
    if (user['must_change_password'] == true) {
      state = SessionState.mustChangePassword;
    } else {
      state = SessionState.signedIn;
      await store.sync();
    }
    notifyListeners();
  }

  Future<void> changePassword(String current, String next) async {
    await api.call('/auth/password', body: {'current_password': current, 'new_password': next});
    state = SessionState.signedIn;
    notifyListeners();
    await store.sync();
  }

  Future<void> signOut() async {
    try {
      await api.call('/auth/sign-out', method: 'POST');
    } catch (_) {}
    await _signedOutLocally();
  }

  Future<void> _signedOutLocally() async {
    api.token = null;
    await api.save();
    await store.clear();
    state = SessionState.signedOut;
    notifyListeners();
  }

  Future<void> _setPrivate(bool on) async {
    private = on;
    store.localOnly = on;
    await db.setMeta('pref.dataMode', on ? 'private' : null);
  }

  /// Switches this phone to private mode: forgets the account and token (nothing changes on the server)
  /// and clears the local copy. From first setup (`starter`), adds the starter categories the server
  /// would have made; when switching from a server, the export is imported next instead.
  Future<void> goPrivate({bool starter = false}) async {
    api.token = null;
    await api.save();
    email = null;
    await store.clear();
    await _setPrivate(true);
    if (starter && store.categories.isEmpty) await store.write(starterCategories());
    state = SessionState.signedIn;
    notifyListeners();
  }

  Future<void> setTheme(ThemeChoice t) async {
    theme = t;
    await db.setMeta('theme', t.name);
    notifyListeners();
  }

  Future<void> toggleHideAmounts() async {
    hideAmounts = !hideAmounts;
    await db.setMeta('hideAmounts', hideAmounts ? '1' : null);
    notifyListeners();
  }

  /// Saves one device preference (handle, lock, review…) and notifies listeners.
  Future<void> setPref(String name, String value) async {
    switch (name) {
      case 'handle':
        handleMode = value;
      case 'appLock':
        appLock = value == '1';
      case 'lockMinutes':
        lockMinutes = int.tryParse(value) ?? 1;
      case 'hideWidget':
        hideWidgetAmounts = value == '1';
      case 'review':
        reviewMode = value;
      case 'reviewTime':
        reviewTime = value;
      case 'planSkip':
        planSkip = value;
      case 'vibrate':
        vibrate = value == '1';
        Feel.vibrate = vibrate;
      case 'sound':
        sound = value == '1';
        Feel.sound = sound;
      case 'lastBackup':
        lastBackup = value;
      case 'reviewWeekday':
        reviewWeekday = int.tryParse(value) ?? 7;
      case 'syncHost':
        syncHost = value.trim().isEmpty ? defaultSyncHost : value.trim();
      case 'myName':
        myName = value.trim().isEmpty ? null : value.trim();
    }
    await db.setMeta('pref.$name', value);
    notifyListeners();
  }
}

/// The starter categories a new server user gets (server/src/seed.ts), for private mode.
List<(String, Map<String, dynamic>)> starterCategories() {
  const expense = <(String, List<String>)>[
    ('Food', ['swiggy', 'zomato', 'lunch', 'dinner', 'breakfast', 'chai', 'coffee', 'restaurant']),
    ('Groceries', ['grocery', 'groceries', 'blinkit', 'zepto', 'bigbasket', 'vegetables']),
    ('Travel', ['uber', 'ola', 'cab', 'auto', 'metro', 'flight', 'train', 'petrol', 'fuel']),
    ('Shopping', ['amazon', 'flipkart', 'myntra', 'shoes', 'clothes']),
    ('Bills', ['electricity', 'internet', 'wifi', 'recharge', 'phone', 'gas']),
    ('Rent and coworking', ['rent', 'coworking']),
    ('Health', ['doctor', 'medicine', 'pharmacy', 'gym']),
    ('Entertainment', ['movie', 'netflix', 'spotify', 'concert']),
    ('Gifts', ['gift']),
    ('Other', []),
  ];
  const income = <(String, List<String>)>[
    ('Salary', ['salary']),
    ('Client work', ['invoice', 'client']),
    ('Rent received', []),
    ('Interest', ['interest']),
    ('Refunds', ['refund', 'cashback']),
    ('Other income', []),
  ];
  return [
    for (final (dir, list) in [('expense', expense), ('income', income)])
      for (var i = 0; i < list.length; i++)
        ('category', {'id': newId(), 'name': list[i].$1, 'direction': dir, 'keywords': list[i].$2, 'archived': false, 'sort': i}),
  ];
}
