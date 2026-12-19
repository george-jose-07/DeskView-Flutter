import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String appFont = 'Saira';

/// The colours of one theme. Read them with `context.palette`.
class AppPalette extends ThemeExtension<AppPalette> {
  final Brightness brightness;
  final Color background, panel, line, text, muted, accent;
  final Color good, warn, bad; // load levels
  final Color series1, series2; // chart lines

  const AppPalette({
    this.brightness = Brightness.dark,
    required this.background,
    required this.panel,
    required this.line,
    required this.text,
    required this.muted,
    required this.accent,
    required this.good,
    required this.warn,
    required this.bad,
    required this.series1,
    required this.series2,
  });

  Color level(double percent) => percent < 60 ? good : (percent < 85 ? warn : bad);

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(AppPalette? other, double t) => t < 0.5 || other == null ? this : other;
}

extension PaletteContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>()!;
}

/// The colour families you can pick. "default" is plain white / plain black.
const List<String> themeColors = ["default", "blue", "green", "red", "purple"];

/// Light mode: every colour is a soft, pale tint of itself.
const Map<String, AppPalette> _lightPalettes = {
  "default": AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFFFFFFF), panel: Color(0xFFF4F5F7), line: Color(0xFFE1E4E8),
    text: Color(0xFF111827), muted: Color(0xFF5A6472), accent: Color(0xFF2F62C9),
    good: Color(0xFF137A50), warn: Color(0xFF9A6200), bad: Color(0xFFC2352F),
    series1: Color(0xFFB26A00), series2: Color(0xFF2F62C9),
  ),
  "blue": AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFE3F0FD), panel: Color(0xFFF5F9FF), line: Color(0xFFBBD3F0),
    text: Color(0xFF0F1D33), muted: Color(0xFF4F6580), accent: Color(0xFF1565C0),
    good: Color(0xFF137A50), warn: Color(0xFF9A6200), bad: Color(0xFFC2352F),
    series1: Color(0xFFB26A00), series2: Color(0xFF1565C0),
  ),
  "green": AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFE4F4E8), panel: Color(0xFFF6FBF7), line: Color(0xFFB7DBC0),
    text: Color(0xFF11261A), muted: Color(0xFF4E6A58), accent: Color(0xFF2E7D32),
    good: Color(0xFF137A50), warn: Color(0xFF9A6200), bad: Color(0xFFC2352F),
    series1: Color(0xFFB26A00), series2: Color(0xFF2E7D32),
  ),
  "red": AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFFDE7E8), panel: Color(0xFFFFF6F6), line: Color(0xFFF0BDBF),
    text: Color(0xFF2B1214), muted: Color(0xFF7A5557), accent: Color(0xFFC62828),
    good: Color(0xFF137A50), warn: Color(0xFF9A6200), bad: Color(0xFFC2352F),
    series1: Color(0xFFB26A00), series2: Color(0xFFC62828),
  ),
  "purple": AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFF0E6F8), panel: Color(0xFFFAF6FD), line: Color(0xFFD9C4EA),
    text: Color(0xFF22132F), muted: Color(0xFF6B5580), accent: Color(0xFF6A1B9A),
    good: Color(0xFF137A50), warn: Color(0xFF9A6200), bad: Color(0xFFC2352F),
    series1: Color(0xFFB26A00), series2: Color(0xFF6A1B9A),
  ),
};

/// Dark mode: every colour is a deep, dark shade of itself.
const Map<String, AppPalette> _darkPalettes = {
  "default": AppPalette(
    background: Color(0xFF000000), panel: Color(0xFF141414), line: Color(0xFF2A2A2A),
    text: Color(0xFFF2F2F2), muted: Color(0xFF9A9A9A), accent: Color(0xFF7AA7F7),
    good: Color(0xFF63D3A0), warn: Color(0xFFF2B544), bad: Color(0xFFF26B66),
    series1: Color(0xFFF2B544), series2: Color(0xFF6FA8FF),
  ),
  "blue": AppPalette(
    background: Color(0xFF081426), panel: Color(0xFF0F2140), line: Color(0xFF1D3A66),
    text: Color(0xFFE6EEFA), muted: Color(0xFF8FA6C4), accent: Color(0xFF5FA2FF),
    good: Color(0xFF63D3A0), warn: Color(0xFFF2B544), bad: Color(0xFFF26B66),
    series1: Color(0xFFF2B544), series2: Color(0xFF5FA2FF),
  ),
  "green": AppPalette(
    background: Color(0xFF07170E), panel: Color(0xFF0E2618), line: Color(0xFF1D4630),
    text: Color(0xFFE6F3EA), muted: Color(0xFF8DAE98), accent: Color(0xFF5FD08A),
    good: Color(0xFF86CF8E), warn: Color(0xFFE3BC5B), bad: Color(0xFFEE7B66),
    series1: Color(0xFFD9C76A), series2: Color(0xFF5FD08A),
  ),
  "red": AppPalette(
    background: Color(0xFF1C0709), panel: Color(0xFF2B0F12), line: Color(0xFF4D1D22),
    text: Color(0xFFF8E8E9), muted: Color(0xFFB58F92), accent: Color(0xFFFF6B6B),
    good: Color(0xFF63D3A0), warn: Color(0xFFF2B544), bad: Color(0xFFFF8A80),
    series1: Color(0xFFF2B544), series2: Color(0xFFFF6B6B),
  ),
  "purple": AppPalette(
    background: Color(0xFF140A24), panel: Color(0xFF1F1236), line: Color(0xFF3A2562),
    text: Color(0xFFF0E8FA), muted: Color(0xFFA894C4), accent: Color(0xFFB98CFF),
    good: Color(0xFF75D6B0), warn: Color(0xFFF4B862), bad: Color(0xFFFF7A8E),
    series1: Color(0xFFF29BC4), series2: Color(0xFFB98CFF),
  ),
};

/// The palette for a colour family in light or dark mode
AppPalette paletteFor(String color, Brightness brightness) {
  final set = brightness == Brightness.light ? _lightPalettes : _darkPalettes;
  return set[color] ?? set["default"]!;
}

ThemeData themeFor(AppPalette p) {
  final colors = ColorScheme.fromSeed(seedColor: p.accent, brightness: p.brightness).copyWith(
    primary: p.accent,
    onPrimary: p.background,
    surface: p.background,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    outline: p.line,
    error: p.bad,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return ThemeData(
    useMaterial3: true,
    // Every Text, button, field, dialog and menu takes its font from here
    fontFamily: appFont,
    colorScheme: colors,
    extensions: [p],
    scaffoldBackgroundColor: p.background,
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.text,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(elevation: 0, margin: EdgeInsets.zero, color: p.panel, shape: shape),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: shape)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        side: BorderSide(color: p.line),
        foregroundColor: p.text,
      ),
    ),
    dividerTheme: DividerThemeData(color: p.line, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(linearTrackColor: p.line),
  );
}

/// The chosen theme, remembered on this phone: light or dark (sun / moon),
/// plus a colour family
class ThemeController {
  static const _colorKey = "theme_color";
  static const _darkKey = "theme_dark";

  static final ValueNotifier<String> color = ValueNotifier("default");
  static final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.light);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final savedColor = prefs.getString(_colorKey);
    if (savedColor != null && themeColors.contains(savedColor)) {
      color.value = savedColor;
    }
    // First launch: start in whatever the phone is set to
    final dark = prefs.getBool(_darkKey) ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    mode.value = dark ? ThemeMode.dark : ThemeMode.light;
  }

  static Future<void> selectColor(String name) async {
    color.value = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_colorKey, name);
  }

  static Future<void> setDark(bool dark) async {
    mode.value = dark ? ThemeMode.dark : ThemeMode.light;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkKey, dark);
  }
}
