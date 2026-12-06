// Tabula themes (Note, Vault, Passbook) as a ThemeExtension, plus type helpers.
// Colours come from tokens.dart (generated from design/design-language/tokens.json).

import 'package:flutter/material.dart';

import '../tokens.dart';

@immutable
class TabulaColors extends ThemeExtension<TabulaColors> {
  final Color bg, surface, surface2, ink, inkQuiet, accent, onAccent, ruleStrong, rule;
  const TabulaColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.ink,
    required this.inkQuiet,
    required this.accent,
    required this.onAccent,
    required this.ruleStrong,
    required this.rule,
  });

  static const note = TabulaColors(
    bg: TabulaNote.bg, surface: TabulaNote.surface, surface2: TabulaNote.surface2, ink: TabulaNote.ink,
    inkQuiet: TabulaNote.inkQuiet, accent: TabulaNote.accent, onAccent: TabulaNote.onAccent,
    ruleStrong: TabulaNote.ruleStrong, rule: TabulaNote.rule,
  );
  static const vault = TabulaColors(
    bg: TabulaVault.bg, surface: TabulaVault.surface, surface2: TabulaVault.surface2, ink: TabulaVault.ink,
    inkQuiet: TabulaVault.inkQuiet, accent: TabulaVault.accent, onAccent: TabulaVault.onAccent,
    ruleStrong: TabulaVault.ruleStrong, rule: TabulaVault.rule,
  );
  static const passbook = TabulaColors(
    bg: TabulaPassbook.bg, surface: TabulaPassbook.surface, surface2: TabulaPassbook.surface2, ink: TabulaPassbook.ink,
    inkQuiet: TabulaPassbook.inkQuiet, accent: TabulaPassbook.accent, onAccent: TabulaPassbook.onAccent,
    ruleStrong: TabulaPassbook.ruleStrong, rule: TabulaPassbook.rule,
  );

  bool get isDark => bg.computeLuminance() < 0.2;

  @override
  TabulaColors copyWith({Color? accent, Color? onAccent}) => TabulaColors(
        bg: bg, surface: surface, surface2: surface2, ink: ink, inkQuiet: inkQuiet,
        accent: accent ?? this.accent, onAccent: onAccent ?? this.onAccent, ruleStrong: ruleStrong, rule: rule,
      );

  @override
  TabulaColors lerp(ThemeExtension<TabulaColors>? other, double t) => t < 0.5 ? this : other as TabulaColors;
}

Color parseHex(String hex) => Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));

const serif = 'InstrumentSerif';
const mono = 'GeistMono';
const sans = 'Geist';

ThemeData buildTheme(TabulaColors c) {
  final dark = c.isDark;
  final base = ThemeData(
    brightness: dark ? Brightness.dark : Brightness.light,
    fontFamily: sans,
    scaffoldBackgroundColor: c.bg,
    colorScheme: ColorScheme(
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: c.accent,
      onPrimary: c.onAccent,
      secondary: c.accent,
      onSecondary: c.onAccent,
      error: TabulaInks.oxblood,
      onError: Colors.white,
      surface: c.bg,
      onSurface: c.ink,
    ),
    extensions: [c],
    splashFactory: InkSparkle.splashFactory,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
    dividerColor: c.rule,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ruleStrong)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.ruleStrong)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.accent)),
      hintStyle: TextStyle(color: c.inkQuiet),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.bg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.ink,
      contentTextStyle: TextStyle(color: c.bg, fontFamily: sans),
      actionTextColor: TabulaInks.gold,
      behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStatePropertyAll(c.surface),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : c.surface2),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}

extension TabulaContext on BuildContext {
  TabulaColors get tc => Theme.of(this).extension<TabulaColors>()!;
}

/// Small-caps style label: 11px uppercase with wide letter-spacing.
TextStyle labelStyle(TabulaColors c, {Color? color}) =>
    TextStyle(fontSize: 11, letterSpacing: 1.8, fontWeight: FontWeight.w500, color: color ?? c.inkQuiet);

TextStyle serifStyle(double size, {Color? color, FontStyle? style, double height = 1.2}) =>
    TextStyle(fontFamily: serif, fontSize: size, color: color, fontStyle: style, height: height);

TextStyle monoStyle(double size, {Color? color, FontWeight weight = FontWeight.w400}) => TextStyle(
      fontFamily: mono,
      fontSize: size,
      color: color,
      fontWeight: weight,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
