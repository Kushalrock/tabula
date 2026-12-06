// Phone: bottom bar Home, Ledger, Add (centre), Lineup, More (Events live in More). In splits mode:
// Home, Trips, Add a split, Friends, More. Tablet (wider than 720): a left rail
// with the same places and wider content. The assistant bubble shows when it's switched on.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../settings_more.dart';
import '../theme.dart';
import '../widgets.dart';
import 'add_sheet.dart';
import 'events.dart';
import 'friends.dart';
import 'home.dart';
import 'ledger.dart';
import 'lineup.dart';
import 'more.dart';
import 'splits.dart';
import 'tour.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showTourOnce(context, ref);
    });
  }

  void go(int i) {
    if (i != _tab) Feel.tap();
    setState(() => _tab = i);
  }

  static const _full = [
    (Icons.home_outlined, 'Home'),
    (Icons.receipt_long_outlined, 'Ledger'),
    (Icons.add, 'Add'),
    (Icons.autorenew, 'Lineup'),
    (Icons.more_horiz, 'More'),
  ];
  static const _splitPlaces = [
    (Icons.home_outlined, 'Home'),
    (Icons.luggage_outlined, 'Trips'),
    (Icons.add, 'Add'),
    (Icons.people_outline, 'Friends'),
    (Icons.more_horiz, 'More'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final settings = ref.watch(storeProvider).settings;
    final wide = MediaQuery.of(context).size.width > 720;
    final bubble =
        settings?.assistantOn == true && settings?.assistantBubble != false;
    final splits = settings?.mode == 'splits';
    final places = splits ? _splitPlaces : _full;
    void add() {
      if (splits) {
        showSplitSheet(context, ref);
      } else {
        showAddSheet(context);
      }
    }
    final pages = IndexedStack(
      index: _tab,
      children: splits
          ? [
              SplitsHome(onOpenFriends: () => go(3), onOpenTrips: () => go(1)),
              const EventsScreen(),
              const SizedBox.shrink(),
              const FriendsScreen(),
              const MoreScreen(),
            ]
          : [
              HomeScreen(onOpenLedger: () => go(1)),
              const LedgerScreen(),
              const SizedBox.shrink(),
              const LineupScreen(),
              const MoreScreen(),
            ],
    );
    final fab = bubble
        ? FloatingActionButton(
            heroTag: 'assistant',
            backgroundColor: c.accent,
            foregroundColor: c.onAccent,
            shape: const CircleBorder(),
            tooltip: 'Assistant',
            onPressed: () => showAssistant(context, ref),
            child: Text('T', style: serifStyle(24, color: c.onAccent)),
          )
        : null;

    if (wide) {
      return Scaffold(
        floatingActionButton: fab,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                backgroundColor: c.bg,
                selectedIndex: _tab,
                labelType: NavigationRailLabelType.all,
                indicatorColor: c.surface2,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text('Tabula', style: serifStyle(24, color: c.accent)),
                ),
                onDestinationSelected: (i) =>
                    i == 2 ? add() : go(i),
                destinations: [
                  for (final (icon, label) in places)
                    NavigationRailDestination(
                      icon: Icon(
                        icon,
                        color: label == 'Add' ? c.accent : c.inkQuiet,
                      ),
                      selectedIcon: Icon(icon, color: c.accent),
                      label: Text(label),
                    ),
                ],
              ),
              VerticalDivider(width: 1, color: c.rule),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: pages,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget item(int i, IconData icon, String label) {
      final on = _tab == i;
      return Expanded(
        child: InkWell(
          onTap: () => go(i),
          child: SizedBox(
            height: 60,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: on ? c.accent : c.inkQuiet),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: on ? c.accent : c.inkQuiet,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      floatingActionButton: fab,
      body: SafeArea(bottom: false, child: pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: c.bg,
          border: Border(top: BorderSide(color: c.rule)),
        ),
        child: SafeArea(
          top: false,
          // Fixed height: the centred Add button would otherwise stretch the bar over the whole screen.
          child: SizedBox(
            height: 64,
            child: Row(
              children: [
                item(0, places[0].$1, places[0].$2),
                item(1, places[1].$1, places[1].$2),
                Expanded(
                  child: Center(
                    child: Semantics(
                      label: 'Add',
                      button: true,
                      child: Pressable(child: GestureDetector(
                        onTap: add,
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: c.accent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.add, color: c.onAccent, size: 28),
                        ),
                      )),
                    ),
                  ),
                ),
                item(3, places[3].$1, places[3].$2),
                item(4, places[4].$1, places[4].$2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
