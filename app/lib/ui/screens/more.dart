// More: accounts, categories, events, friends, goals, planned, insights, review and settings.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../theme.dart';
import '../widgets.dart';
import 'confirm.dart';
import 'events.dart';
import 'friends.dart';
import 'ledger.dart';
import 'manage.dart';
import 'money.dart' show StandScreen;
import 'planning.dart';
import 'review.dart';
import 'settings.dart';
import 'tour.dart';

class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final splits = store.settings?.mode == 'splits';
    Widget row(String title, String meta, Widget Function()? page, {bool ready = true, VoidCallback? onTap}) => InkWell(
          onTap: onTap ??
              (ready && page != null
                  ? () {
                      Feel.open();
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page()));
                    }
                  : null),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: serifStyle(24, color: ready ? c.ink : c.inkQuiet)),
                  const SizedBox(height: 2),
                  Label(meta),
                ]),
              ),
              if (ready) Icon(Icons.chevron_right, color: c.inkQuiet),
            ]),
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
      Text('More', style: serifStyle(36, color: c.ink)),
      const SizedBox(height: 12),
      const DoubleRule(),
      if (splits) ...[
        row('Categories', '${store.categories.length} categories', () => const CategoriesScreen()),
        row('Ledger', 'Everything you added', () => const _Titled(LedgerScreen())),
      ] else ...[
        row('Accounts', '${store.accounts.length} accounts', () => const AccountsScreen()),
        row('Categories', '${store.categories.length} categories', () => const CategoriesScreen()),
        row('To confirm', 'Payments read from messages', () => const ConfirmScreen()),
        row('Coming up', 'The next 30–90 days', () => const ComingUpScreen()),
        row('Events', '${store.events.length} trips and occasions', () => const _EventsPage()),
        row('Friends', '${store.people.length} people', () => const FriendsScreen()),
        row('Goals', '${store.goals.length} goals', () => const GoalsScreen()),
        row('Planned', 'Money expected in or out', () => const PlannedScreen()),
        row('Insights', 'Where it went · by category', () => const InsightsScreen()),
        row('Daily review', 'Anything to add from today?', () => const ReviewScreen()),
      ],
      if (!splits) row('Where you stand', 'An estimate of what you have and owe', () => const StandScreen()),
      row('How Tabula works', 'A short tour', null, onTap: () => openTour(context, ref)),
      row('Settings', 'Quick add · money · look · account', () => const SettingsScreen()),
    ]);
  }
}

/// A tab page opened from More, with a back bar.
class _Titled extends StatelessWidget {
  final Widget child;
  const _Titled(this.child);
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(backgroundColor: context.tc.bg, scrolledUnderElevation: 0), body: child);
}

/// Events used to be a tab; it now opens from More.
class _EventsPage extends StatelessWidget {
  const _EventsPage();
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Scaffold(appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0), body: const EventsScreen());
  }
}
