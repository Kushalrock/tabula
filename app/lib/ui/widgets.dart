import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../data/feel.dart';
import '../data/ledger.dart';
import '../shared/money.dart';
import 'theme.dart';

/// Press feedback for the few things you press often ((+), keypad keys, Save, chips): shrinks to 97% while
/// held and springs back. No motion when the phone asks for reduced animations.
class Pressable extends StatefulWidget {
  final Widget child;
  final bool enabled;
  const Pressable({super.key, required this.child, this.enabled = true});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.of(context).disableAnimations) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: Duration(milliseconds: _down ? 70 : 160),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

/// Small-caps label.
class Label extends StatelessWidget {
  final String text;
  final Color? color;
  const Label(this.text, {super.key, this.color});
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: labelStyle(context.tc, color: color));
}

/// The accountant's double rule under headings and totals.
class DoubleRule extends StatelessWidget {
  const DoubleRule({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.tc.ruleStrong;
    return Column(children: [
      Container(height: 1, color: c),
      const SizedBox(height: 2),
      Container(height: 1, color: c),
    ]);
  }
}

/// Section title in serif with an optional "All"-style link on the right.
class SectionHead extends StatelessWidget {
  final String title;
  final String? link;
  final VoidCallback? onLink;
  const SectionHead(this.title, {super.key, this.link, this.onLink});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DoubleRule(),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: Text(title, style: serifStyle(30, color: c.ink))),
        if (link != null)
          InkWell(
            onTap: onLink,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(link!, style: TextStyle(color: c.accent, fontSize: 14)),
            ),
          ),
      ]),
      const SizedBox(height: 6),
    ]);
  }
}

/// A money figure in Geist Mono that honours "hide amounts" and the user's grouping.
class Money extends ConsumerWidget {
  final int amount;
  final String currency;
  final double size;
  final Color? color;
  final bool signIn;
  final MinorMode minor;
  final FontWeight weight;
  const Money(this.amount, this.currency,
      {super.key, this.size = 15, this.color, this.signIn = false, this.minor = MinorMode.auto, this.weight = FontWeight.w400});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hide = ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final grouping = groupingOf(ref.watch(storeProvider).settings);
    final text = hide
        ? '${symbolOf(currency)}••••'
        : formatMoney(amount, currency, grouping: grouping, signIn: signIn, minor: minor);
    return Text(text, style: monoStyle(size, color: color ?? context.tc.ink, weight: weight));
  }
}

/// 36px circle with the first letter in serif, for merchants and people.
class Monogram extends StatelessWidget {
  final String text;
  final Color? tint;
  const Monogram(this.text, {super.key, this.tint});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final t = tint ?? c.accent;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: t.withValues(alpha: 0.12)),
      child: Text(text.isEmpty ? '·' : text.characters.first.toUpperCase(), style: serifStyle(18, color: t)),
    );
  }
}

/// Pill chip. `dashed` = a default you can tap to change; `selected` = filled.
class PillChip extends StatelessWidget {
  final String text;
  final bool selected;
  final bool dashed;
  final Color? fill;
  final VoidCallback? onTap;
  final Widget? trailing;
  const PillChip(this.text, {super.key, this.selected = false, this.dashed = false, this.fill, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    final bg = selected ? (fill ?? c.ink) : Colors.transparent;
    final fg = selected ? (fill != null ? Colors.white : c.bg) : (dashed ? c.inkQuiet : c.ink);
    final child = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: dashed
          ? null
          : BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: selected ? bg : c.ruleStrong),
            ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(text, style: TextStyle(color: fg, fontSize: 15)),
        if (trailing != null) ...[const SizedBox(width: 6), trailing!],
      ]),
    );
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: Pressable(
        enabled: onTap != null,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: dashed ? CustomPaint(painter: _DashedPill(c.ruleStrong), child: child) : child,
        ),
      ),
    );
  }
}

class _DashedPill extends CustomPainter {
  final Color color;
  _DashedPill(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2)).deflate(0.75);
    final path = Path()..addRRect(r);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedPill old) => old.color != color;
}

class PrimaryButton extends StatelessWidget {
  final String text;
  final VoidCallback? onPressed;
  const PrimaryButton(this.text, {super.key, this.onPressed});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Pressable(
      enabled: onPressed != null,
      child: SizedBox(
      height: 54,
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          disabledBackgroundColor: c.surface2,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontFamily: sans, fontSize: 17, fontWeight: FontWeight.w500),
        ),
        onPressed: onPressed,
        child: Text(text),
      ),
    ),
    );
  }
}

/// Segmented control: pill track, selected segment filled with ink.
class Segmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  const Segmented({super.key, required this.options, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (v, label) in options)
          GestureDetector(
            onTap: () => onChanged(v),
            child: Container(
              constraints: const BoxConstraints(minHeight: 38),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: v == value ? c.ink : null, borderRadius: BorderRadius.circular(999)),
              child: Text(label, style: TextStyle(color: v == value ? c.bg : c.ink, fontSize: 14)),
            ),
          ),
      ]),
    );
  }
}

/// Opens a bottom sheet the usual way (scrolls, safe area, drag handle) with a light tap.
Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) {
  Feel.open();
  return showModalBottomSheet<T>(context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, builder: builder);
}

/// Sheet content: padded, scrolls, sits above the keyboard.
class SheetBody extends StatelessWidget {
  final List<Widget> children;
  const SheetBody({super.key, required this.children});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      );
}

/// Minor units as text for an input box ("1240.5", "5600").
String amountInput(int v, String currency) {
  if (v == 0) return '';
  final t = formatMoney(v, currency, bare: true).replaceAll(',', '');
  return t.replaceFirst('−', '-');
}

/// Money as text with the user's grouping, whole units ("₹1,24,000").
String moneyText(WidgetRef ref, int v, String currency, {bool signIn = false}) {
  if (ref.read(sessionProvider).hideAmounts) return '${symbolOf(currency)}••••';
  return formatMoney(v, currency, grouping: groupingOf(ref.read(storeProvider).settings), minor: MinorMode.never, signIn: signIn);
}

/// A labelled amount box.
class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  const AmountField(this.controller, this.hint, {super.key, this.onChanged, this.autofocus = false});
  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: monoStyle(18, color: context.tc.ink),
        decoration: InputDecoration(labelText: hint),
        onChanged: onChanged,
      );
}

/// A row of chips that scrolls sideways.
class ChipRow extends StatelessWidget {
  final List<Widget> children;
  const ChipRow(this.children, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final w in children) Padding(padding: const EdgeInsets.only(right: 8), child: w),
        ]),
      );
}

/// Chips for choosing an account (null allowed when `allowNone`).
class AccountChips extends ConsumerWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool allowNone;
  const AccountChips({super.key, required this.value, required this.onChanged, this.allowNone = false});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final accounts = ref.watch(storeProvider).accounts;
    return ChipRow([
      if (allowNone) PillChip('No account', selected: value == null, onTap: () => onChanged(null)),
      for (final a in accounts) PillChip(a.name, selected: a.id == value, fill: c.accent, onTap: () => onChanged(a.id)),
    ]);
  }
}

/// Asks a question with two or more answers; returns the chosen value or null.
Future<T?> ask<T>(BuildContext context, String title, List<(T, String)> answers, {String? text}) => showDialog<T>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: text == null ? null : Text(text),
        actions: [for (final (v, l) in answers) TextButton(onPressed: () => Navigator.pop(d, v), child: Text(l))],
      ),
    );

/// Asks for one amount; returns minor units or null.
Future<int?> askAmount(BuildContext context, String title, String currency, {int? initial, String? hint, String? text}) async {
  final ctl = TextEditingController(text: initial == null ? '' : amountInput(initial, currency));
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (text != null) ...[Text(text), const SizedBox(height: 10)],
        TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(hintText: hint ?? 'Amount'),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
      ],
    ),
  );
  if (ok != true) return null;
  final t = ctl.text.trim();
  if (t.isEmpty || t == '0') return 0;
  return parseAmount(t, currency);
}
