import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// The colour families you can pick. Same tokens as DeskView Server.
const List<String> themeColors = ["default", "blue", "green", "red", "purple", "orange", "teal", "pink"];

AppPalette _make(Brightness br, int bg, int panel, int line, int text, int muted, int accent) {
  final dark = br == Brightness.dark;
  return AppPalette(
    brightness: br,
    background: Color(bg), panel: Color(panel), line: Color(line),
    text: Color(text), muted: Color(muted), accent: Color(accent),
    good: Color(dark ? 0xFF63D3A0 : 0xFF137A50),
    warn: Color(dark ? 0xFFF2B544 : 0xFF9A6200),
    bad: Color(dark ? 0xFFF26B66 : 0xFFC2352F),
    series1: Color(dark ? 0xFFF2B544 : 0xFFB26A00),
    series2: Color(accent),
  );
}

// background, panel, line, text, muted, light accent, dark accent
const Map<String, List<int>> _families = {
  "default": [0xFFFFFFFF, 0xFFF5F6F8, 0xFFE2E5EA, 0xFF14171C, 0xFF5B6470, 0xFF2F62C9, 0xFF7AA7F7],
  "blue": [0xFFE3F0FF, 0xFFF4F9FF, 0xFFBFD8F5, 0xFF0E2038, 0xFF4C6584, 0xFF1F6FEB, 0xFF5B9BFF],
  "green": [0xFFE2F5E8, 0xFFF3FBF5, 0xFFBCE0C6, 0xFF0F2A18, 0xFF4A6B56, 0xFF178A4A, 0xFF4CD085],
  "red": [0xFFFDE7E7, 0xFFFFF5F5, 0xFFF2BDBD, 0xFF331010, 0xFF7A4A4A, 0xFFD32F2F, 0xFFFF6B66],
  "purple": [0xFFF0E8FC, 0xFFFAF6FF, 0xFFD9C8F2, 0xFF25103F, 0xFF66527F, 0xFF7B3FE4, 0xFFB38CFF],
  "orange": [0xFFFFEFDA, 0xFFFFF8EE, 0xFFF5D3A3, 0xFF33200A, 0xFF7A5C34, 0xFFE56F00, 0xFFFFA14A],
  "teal": [0xFFDDF5F3, 0xFFF0FBFA, 0xFFB2E0DC, 0xFF0B2B29, 0xFF44706C, 0xFF0E9488, 0xFF2FD6C6],
  "pink": [0xFFFDE8F2, 0xFFFFF5FA, 0xFFF3BFD8, 0xFF3A1230, 0xFF85506E, 0xFFD6336C, 0xFFFF73A8],
};

/// Dark mode is black with neutral panels; the family only supplies the accent.
AppPalette paletteFor(String color, Brightness brightness) {
  final f = _families[color] ?? _families["default"]!;
  return brightness == Brightness.light
      ? _make(brightness, f[0], f[1], f[2], f[3], f[4], f[5])
      : _make(brightness, 0xFF000000, 0xFF111214, 0xFF2A2D32, 0xFFF2F3F5, 0xFF959BA5, f[6]);
}

/// Condensed headline type, as on the desktop app
TextStyle displayStyle(double size, {Color? color}) =>
    TextStyle(fontFamily: 'BebasNeue', fontSize: size, color: color, height: 1.05);

ThemeData themeFor(AppPalette p) {
  final page = ThemeController.glass.value ? Colors.transparent : p.background;
  final onAccent = p.brightness == Brightness.dark ? p.background : Colors.white;
  final soft = Color.lerp(p.panel, p.accent, 0.16)!;
  final colors = ColorScheme.fromSeed(seedColor: p.accent, brightness: p.brightness).copyWith(
    primary: p.accent, onPrimary: onAccent, secondaryContainer: soft,
    surface: p.background, onSurface: p.text, onSurfaceVariant: p.muted,
    outline: p.line, error: p.bad,
  );
  RoundedRectangleBorder round(double r, [Color? edge]) => RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(r),
    side: edge == null ? BorderSide.none : BorderSide(color: edge),
  );
  OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  const size = Size(64, 48);
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    extensions: [p],
    scaffoldBackgroundColor: page,
    appBarTheme: AppBarTheme(
      backgroundColor: page, foregroundColor: p.text,
      scrolledUnderElevation: 0, titleTextStyle: displayStyle(28, color: p.text),
    ),
    cardTheme: CardThemeData(elevation: 0, margin: EdgeInsets.zero, color: p.panel, shape: round(18, p.line)),
    dialogTheme: DialogThemeData(backgroundColor: p.panel, shape: round(18, p.line)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.panel),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: p.background,
      border: field(p.line), enabledBorder: field(p.line), focusedBorder: field(p.accent, 1.6),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: round(12), minimumSize: size)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: round(12), side: BorderSide(color: p.line), foregroundColor: p.text, minimumSize: size),
    ),
    tabBarTheme: TabBarThemeData(
      indicatorSize: TabBarIndicatorSize.tab,
      indicator: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(10)),
      splashBorderRadius: BorderRadius.circular(10),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating, backgroundColor: p.panel,
      contentTextStyle: TextStyle(color: p.text), shape: round(12, p.line),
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
  static const _glassKey = "theme_glass";

  static final ValueNotifier<bool> glass = ValueNotifier(true);

  static Future<void> setGlass(bool on) async {
    glass.value = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_glassKey, on);
  }

  static final ValueNotifier<String> color = ValueNotifier("default");
  static final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.light);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    glass.value = prefs.getBool(_glassKey) ?? true;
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
