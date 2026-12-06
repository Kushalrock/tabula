import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'data/api.dart';
import 'data/billsync.dart';
import 'data/capture.dart';
import 'data/db.dart';
import 'data/device.dart';
import 'data/jobs.dart';
import 'data/ledger.dart';
import 'data/reports.dart';
import 'data/session.dart';
import 'data/store.dart';
import 'native/bridge.dart';
import 'shared/money.dart';
import 'ui/screens/add_sheet.dart';
import 'ui/screens/backup.dart';
import 'ui/screens/change_password.dart';
import 'ui/screens/onboarding.dart';
import 'ui/screens/lineup.dart';
import 'ui/screens/review.dart';
import 'ui/screens/shell.dart';
import 'ui/screens/sign_in.dart';
import 'ui/sync_sheet.dart';
import 'ui/theme.dart';

final dbProvider = Provider<AppDb>((ref) => AppDb());
final apiProvider = Provider<Api>((ref) => Api());
final nativeProvider = Provider<NativeBridge>((ref) => NativeBridge());
final storeProvider = ChangeNotifierProvider<Store>((ref) => Store(ref.watch(dbProvider), ref.watch(apiProvider)));
final reportsProvider =
    ChangeNotifierProvider<Reports>((ref) => Reports(ref.watch(apiProvider), ref.watch(dbProvider), ref.read(storeProvider)));
final captureProvider = Provider<Capture>(
    (ref) => Capture(ref.watch(nativeProvider), ref.watch(apiProvider), ref.watch(dbProvider), ref.read(storeProvider)));
final jobsProvider = Provider<LocalJobs>((ref) => LocalJobs(ref.watch(dbProvider)));
final deviceProvider = Provider<Device>((ref) => Device(ref.watch(nativeProvider)));
final sessionProvider = ChangeNotifierProvider<Session>(
  (ref) => Session(ref.watch(apiProvider), ref.watch(dbProvider), ref.read(storeProvider))..start(),
);

/// Link to sync and tap to sync (payloads to and from friends).
final billSyncProvider = Provider<BillSync>(
  (ref) => BillSync(ref.read(storeProvider), ref.read(sessionProvider), ref.read(apiProvider), ref.read(dbProvider))..load(),
);

/// For opening sheets from outside the widget tree (launch actions, notifications).
final navigatorKey = GlobalKey<NavigatorState>();

class TabulaApp extends ConsumerStatefulWidget {
  const TabulaApp({super.key});

  @override
  ConsumerState<TabulaApp> createState() => _TabulaAppState();
}

class _TabulaAppState extends ConsumerState<TabulaApp> with WidgetsBindingObserver {
  StreamSubscription<String>? _actions;
  bool _locked = false;
  bool _wired = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _wire());
  }

  void _wire() {
    if (_wired) return;
    _wired = true;
    final store = ref.read(storeProvider);
    final capture = ref.read(captureProvider);
    final device = ref.read(deviceProvider);
    final native = ref.read(nativeProvider);
    final jobs = ref.read(jobsProvider);
    store.beforeSync = () async {
      await capture.run();
      // Private mode: the server's daily jobs (auto Lineup entries, repeat charges) run here.
      await jobs.runIfDue(store);
    };
    store.onSynced = () {
      final s = ref.read(sessionProvider);
      ref.read(reportsProvider).invalidate();
      device.updateWidget(s, store);
      device.applyHandle(s, store);
      device.applyLineup(store);
    };
    // Edge handle, tile and widget open quick add.
    native.launchAction().then(_onAction);
    _actions = native.actions.listen(_onAction);
    device.pendingRoute.addListener(_openPending);
    final s = ref.read(sessionProvider);
    // Private mode has no sync to start things off: read new messages and run the jobs once the session is up.
    void kick() {
      if (s.state == SessionState.loading) return;
      s.removeListener(kick);
      if (store.localOnly) store.sync();
    }

    s.addListener(kick);
    kick();
    if (device.shouldLock(s, coldStart: true)) setState(() => _locked = true);
    device.applyReview(s);
    // Weekly backup nudge (private mode only), once the session knows its mode.
    void backupNudge() {
      if (s.state == SessionState.loading) return;
      s.removeListener(backupNudge);
      device.applyBackupReminder(s);
    }

    s.addListener(backupNudge);
    backupNudge();
  }

  void _onAction(String? action) {
    if (action != null && action.startsWith('link:')) return _onLink(action.substring(5));
    if (action != quickAddAction) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = navigatorKey.currentContext;
      if (ctx != null && ref.read(storeProvider).settings?.onboarded == true) showAddSheet(ctx, typing: true);
    });
  }

  /// A sync link opened (https://…/s#…, tabula://s#…): confirm and add, once the app is ready.
  void _onLink(String url) {
    final s = ref.read(sessionProvider);
    void go() {
      if (s.state == SessionState.loading) return;
      s.removeListener(go);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) receiveSync(ctx, url);
      });
    }

    s.addListener(go);
    go();
  }

  void _openPending() {
    final device = ref.read(deviceProvider);
    final route = device.pendingRoute.value;
    if (route != reviewPayload && route != 'lineup' && route != backupPayload) return;
    device.pendingRoute.value = null;
    navigatorKey.currentState?.push(MaterialPageRoute(
      builder: (_) => switch (route) {
        'lineup' => const LineupScreen(),
        backupPayload => const BackupScreen(start: true),
        _ => const ReviewScreen(),
      },
    ));
  }

  @override
  void dispose() {
    _actions?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final device = ref.read(deviceProvider);
    if (s == AppLifecycleState.paused) device.backgrounded();
    if (s == AppLifecycleState.resumed) {
      if (device.shouldLock(ref.read(sessionProvider))) setState(() => _locked = true);
      ref.read(storeProvider).sync();
      ref.read(reportsProvider).invalidate();
    }
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  TabulaColors _colors(ThemeChoice t) {
    switch (t) {
      case ThemeChoice.note:
        return TabulaColors.note;
      case ThemeChoice.vault:
        return TabulaColors.vault;
      case ThemeChoice.passbook:
        return TabulaColors.passbook;
      case ThemeChoice.auto:
        final dark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
        return dark ? TabulaColors.vault : TabulaColors.note;
    }
  }

  Future<void> _unlock() async {
    if (await ref.read(deviceProvider).unlock()) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final store = ref.watch(storeProvider);
    final colors = _colors(session.theme);
    defaultGrouping = groupingOf(store.settings);

    final Widget home = switch (session.state) {
      SessionState.loading => const SizedBox.shrink(),
      SessionState.signedOut => const SignInScreen(),
      SessionState.mustChangePassword => const ChangePasswordScreen(),
      SessionState.signedIn => store.settings?.onboarded == true ? const Shell() : const OnboardingScreen(),
    };

    return MaterialApp(
      title: 'Tabula',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(colors),
      home: home,
      builder: (context, child) => Stack(fit: StackFit.expand, children: [
        child ?? const SizedBox.shrink(),
        if (_locked && session.state == SessionState.signedIn) _LockScreen(onUnlock: _unlock),
      ]),
    );
  }
}

class _LockScreen extends StatefulWidget {
  final VoidCallback onUnlock;
  const _LockScreen({required this.onUnlock});
  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onUnlock());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Positioned.fill(
      child: Material(
        color: c.bg,
        child: SafeArea(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Tabula', style: serifStyle(40, color: c.accent)),
              const SizedBox(height: 24),
              FilledButton(onPressed: widget.onUnlock, child: const Text('Unlock')),
            ]),
          ),
        ),
      ),
    );
  }
}
