
import 'package:material_ui/material_ui.dart';

/// Brand colours. The four shapes carry the same meaning on every screen:
/// ✕ income (blue), ○ on credit (coral), △ collected (green), □ expenses (purple).
@immutable
class Brand extends ThemeExtension<Brand> {
  const Brand({
    required this.bg, required this.surface, required this.surface2, required this.ink,
    required this.muted, required this.line, required this.x, required this.o,
    required this.t, required this.s, required this.accent, required this.heroA, required this.heroB,
  });

  final Color bg, surface, surface2, ink, muted, line;
  final Color x, o, t, s;
  final Color accent, heroA, heroB;

  static const light = Brand(
    bg: Color(0xFFF4F5FA), surface: Color(0xFFFFFFFF), surface2: Color(0xFFECEEF6), ink: Color(0xFF0F1430),
    muted: Color(0xFF5D6588), line: Color(0xFFE1E4F0), x: Color(0xFF3B63F5), o: Color(0xFFE5533D),
    t: Color(0xFF14975F), s: Color(0xFFA03FAB), accent: Color(0xFF3B63F5), heroA: Color(0xFF26338F), heroB: Color(0xFF0E1330),
  );
  static const dark = Brand(
    bg: Color(0xFF0B0F20), surface: Color(0xFF151B36), surface2: Color(0xFF1E2646), ink: Color(0xFFEEF1FF),
    muted: Color(0xFF9AA4CE), line: Color(0xFF29315C), x: Color(0xFF7FA0FF), o: Color(0xFFFF8070),
    t: Color(0xFF45D893), s: Color(0xFFDC8AE6), accent: Color(0xFF7FA0FF), heroA: Color(0xFF2A3A9E), heroB: Color(0xFF0F1432),
  );

  Color shape(String k) => switch (k) { 'x' => x, 'o' => o, 't' => t, _ => s };
  Color soft(Color c) => c.withValues(alpha: .14);

  @override
  Brand copyWith() => this;
  @override
  Brand lerp(ThemeExtension<Brand>? other, double t) => this;
}

extension BrandContext on BuildContext {
  Brand get brand => Theme.of(this).extension<Brand>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

const _tabular = [FontFeature.tabularFigures()];

TextStyle num(TextStyle? s) => (s ?? const TextStyle()).copyWith(fontFeatures: _tabular);

ThemeData buildTheme(Brightness br) {
  final b = br == Brightness.dark ? Brand.dark : Brand.light;
  final base = ThemeData(brightness: br, useMaterial3: true);
  final text = base.textTheme.apply(bodyColor: b.ink, displayColor: b.ink).copyWith(
        headlineMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.6, color: b.ink),
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -.3, color: b.ink),
        titleMedium: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -.2, color: b.ink),
        bodyLarge: TextStyle(fontSize: 16, color: b.ink, fontFeatures: _tabular),
        bodyMedium: TextStyle(fontSize: 14.5, color: b.ink, fontFeatures: _tabular),
        bodySmall: TextStyle(fontSize: 13, color: b.muted, fontFeatures: _tabular),
        labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: b.ink),
      );
  return base.copyWith(
    scaffoldBackgroundColor: b.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: b.accent, brightness: br).copyWith(
      primary: b.accent, onPrimary: br == Brightness.dark ? const Color(0xFF0B0F20) : Colors.white,
      surface: b.surface, onSurface: b.ink, error: b.o,
    ),
    textTheme: text,
    dividerColor: b.line,
    splashFactory: InkSparkle.splashFactory,
    extensions: [b],
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? b.accent : b.muted.withValues(alpha: .7)),
      thumbColor: WidgetStateProperty.resolveWith((s) => br == Brightness.dark ? b.bg : Colors.white),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating, backgroundColor: b.ink,
      contentTextStyle: TextStyle(color: b.bg, fontWeight: FontWeight.w600, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: b.surface, contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: b.accent, width: 2)),
      hintStyle: TextStyle(color: b.muted.withValues(alpha: .7)),
    ),
  );
}
