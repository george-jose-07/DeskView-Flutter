import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The app's font. It is declared in pubspec.yaml (assets/font/BebasNeue-Regular.ttf).
const String appFont = 'BebasNeue';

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

const Map<String, AppPalette> palettes = {
  "midnight": AppPalette(
    background: Color(0xFF181D27), panel: Color(0xFF1F2633), line: Color(0xFF303949),
    text: Color(0xFFE9EDF4), muted: Color(0xFF8C97AA), accent: Color(0xFF7AA7F7),
    good: Color(0xFF63D3A0), warn: Color(0xFFF2B544), bad: Color(0xFFF26B66),
    series1: Color(0xFFF2B544), series2: Color(0xFF6FA8FF),
  ),
  "ocean": AppPalette(
    background: Color(0xFF0B2230), panel: Color(0xFF102D3F), line: Color(0xFF1D4358),
    text: Color(0xFFE4F4F8), muted: Color(0xFF88AEBD), accent: Color(0xFF3CC8E0),
    good: Color(0xFF4FDBB5), warn: Color(0xFFFFC65C), bad: Color(0xFFFF7B72),
    series1: Color(0xFF3CC8E0), series2: Color(0xFFA7B8FF),
  ),
  "forest": AppPalette(
    background: Color(0xFF131F19), panel: Color(0xFF1A2A21), line: Color(0xFF2B3F32),
    text: Color(0xFFE8F1E9), muted: Color(0xFF93AB9A), accent: Color(0xFF86CF8E),
    good: Color(0xFF86CF8E), warn: Color(0xFFE3BC5B), bad: Color(0xFFEE7B66),
    series1: Color(0xFFD9C76A), series2: Color(0xFF6CC5B0),
  ),
  "plum": AppPalette(
    background: Color(0xFF221A2C), panel: Color(0xFF2C2139), line: Color(0xFF42334F),
    text: Color(0xFFF2EAF6), muted: Color(0xFFAC99BA), accent: Color(0xFFC795F2),
    good: Color(0xFF75D6B0), warn: Color(0xFFF4B862), bad: Color(0xFFFF7A8E),
    series1: Color(0xFFF29BC4), series2: Color(0xFFA9A0FF),
  ),
  "graphite": AppPalette(
    background: Color(0xFF191A1C), panel: Color(0xFF222427), line: Color(0xFF35383C),
    text: Color(0xFFECEDEE), muted: Color(0xFF999DA3), accent: Color(0xFFC9CED6),
    good: Color(0xFF8CC7A1), warn: Color(0xFFDDB46A), bad: Color(0xFFE5807A),
    series1: Color(0xFFD5D8DD), series2: Color(0xFF82A6C9),
  ),
  "light": AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFF3F5F8), panel: Color(0xFFFFFFFF), line: Color(0xFFDDE2EA),
    text: Color(0xFF17202E), muted: Color(0xFF5A6678), accent: Color(0xFF2F62C9),
    good: Color(0xFF137A50), warn: Color(0xFF9A6200), bad: Color(0xFFC2352F),
    series1: Color(0xFFB26A00), series2: Color(0xFF2F62C9),
  ),
};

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

/// The chosen theme, remembered on this phone
class ThemeController {
  static const _key = "theme";
  static final ValueNotifier<String> choice = ValueNotifier("midnight");

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    if (saved == "auto" || palettes.containsKey(saved)) choice.value = saved!;
  }

  static Future<void> select(String name) async {
    choice.value = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, name);
  }
}
