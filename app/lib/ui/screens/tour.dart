// A short first-run walkthrough after setup (per mode), re-openable from More → "How Tabula works".

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../theme.dart';
import '../widgets.dart';

const _full = [
  (Icons.savings_outlined, 'Free to spend',
      'The big number on Home: what you can spend on anything till month end, after everything that already has a job. Tap it to see how it is worked out.'),
  (Icons.donut_large_outlined, 'Where your money sits',
      'The bar under it splits what you will have into jars: minimums, Lineup, must-pay, planned, goals and free. Tap it to see each account.'),
  (Icons.autorenew, 'Lineup',
      'Things that come round (Netflix, Jio, skincare), what you owe (EMIs, loans) and what you invest. Forced costs are kept aside before they happen; extra payments only when you plan them.'),
  (Icons.add_circle_outline, 'Add, and link it',
      'Tap + and type the amount. "Link to…" says what it was for: a renewal moves its end date, a loan payment lowers what is left.'),
  (Icons.nightlight_outlined, 'A minute each evening',
      'The daily review is a short checklist: payments to confirm, things due, cash check. It ends when you are done.'),
];

const _splits = [
  (Icons.call_split, 'Add a split', 'Tap +, put in the amount and who it was with. Tabula keeps the running balance with each friend.'),
  (Icons.luggage_outlined, 'Trips', 'Make a trip and everything you add during it is split with the people on it. Share a receipt at the end.'),
  (Icons.handshake_outlined, 'Settle up', 'Open a friend to settle up over UPI, or share what they owe. They don\'t need Tabula.'),
];

/// Shows the walkthrough once after setup.
Future<void> showTourOnce(BuildContext context, WidgetRef ref) async {
  final db = ref.read(dbProvider);
  if (await db.getMeta('tour.done') != null) return;
  await db.setMeta('tour.done', '1');
  if (context.mounted) await openTour(context, ref);
}

Future<void> openTour(BuildContext context, WidgetRef ref) {
  final splits = ref.read(storeProvider).settings?.mode == 'splits';
  Feel.open();
  return Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => TourScreen(splits: splits)));
}

class TourScreen extends StatelessWidget {
  final bool splits;
  const TourScreen({super.key, required this.splits});
  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: TourPages(
            cards: [for (final (icon, title, text) in splits ? _splits : _full) TourCard(icon, title, text)],
            onDone: () => Navigator.pop(context),
          ),
        ),
      );
}

/// One card of a walkthrough; `action` is an optional button under the text (e.g. "Allow bank SMS").
class TourCard {
  final IconData icon;
  final String title, text;
  final Widget? action;
  const TourCard(this.icon, this.title, this.text, {this.action});
}

/// Swipeable cards with Skip, dots and Next / the last button. Used by the tour and the intro before setup.
class TourPages extends StatefulWidget {
  final List<TourCard> cards;
  final VoidCallback onDone;
  final String doneLabel;
  const TourPages({super.key, required this.cards, required this.onDone, this.doneLabel = 'Start'});
  @override
  State<TourPages> createState() => _TourState();
}

class _TourState extends State<TourPages> {
  final _pages = PageController();
  int _at = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final cards = widget.cards;
    final last = _at == cards.length - 1;
    return Column(children: [
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(onPressed: widget.onDone, child: Text('Skip', style: TextStyle(color: c.inkQuiet))),
      ),
      Expanded(
        child: PageView(
          controller: _pages,
          onPageChanged: (i) {
            Feel.tap();
            setState(() => _at = i);
          },
          children: [
            for (final card in cards)
              SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: MediaQuery.of(context).size.height * 0.5),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(card.icon, size: 48, color: c.accent),
                    const SizedBox(height: 20),
                    Text(card.title, style: serifStyle(36, color: c.ink)),
                    const SizedBox(height: 12),
                    Text(card.text, style: TextStyle(fontSize: 17, color: c.ink, height: 1.4)),
                    if (card.action != null) ...[const SizedBox(height: 16), card.action!],
                  ]),
                ),
              ),
          ],
        ),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < cards.length; i++)
          Container(
            width: i == _at ? 18 : 7,
            height: 7,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: i == _at ? c.accent : c.ruleStrong, borderRadius: BorderRadius.circular(99)),
          ),
      ]),
      Padding(
        padding: const EdgeInsets.all(20),
        child: PrimaryButton(last ? widget.doneLabel : 'Next', onPressed: () {
          if (last) {
            widget.onDone();
          } else {
            _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
          }
        }),
      ),
    ]);
  }
}
