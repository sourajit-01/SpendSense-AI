import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

const background = Color(0xff101010);
const accent = Color(0xfff56a1c);
const gold = Color(0xfff89048);
const muted = Color(0xffb9aca4);

ThemeData spendTheme() {
  final colors =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: accent,
        onPrimary: const Color(0xff201008),
        primaryContainer: const Color(0xff3b1f12),
        onPrimaryContainer: const Color(0xffffaa73),
        secondary: gold,
        onSecondary: const Color(0xff291709),
        secondaryContainer: const Color(0xff39281d),
        onSecondaryContainer: const Color(0xffffb883),
        tertiary: const Color(0xffec9b6d),
        onTertiary: const Color(0xff301811),
        surface: background,
        surfaceContainerLowest: const Color(0xff0d0d0d),
        surfaceContainerLow: const Color(0xff171717),
        surfaceContainer: const Color(0xff1b1a19),
        surfaceContainerHigh: const Color(0xff232120),
        surfaceContainerHighest: const Color(0xff292624),
        onSurface: const Color(0xfff6efe9),
        onSurfaceVariant: muted,
        outline: const Color(0xff88786f),
        outlineVariant: const Color(0xff39312d),
        surfaceTint: Colors.transparent,
      );
  final corner = BorderRadius.circular(15);
  final base = ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme: colors,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['InterCurrency', 'sans-serif'],
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: colors.surface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      elevation: 0,
      height: 68,
      backgroundColor: colors.surfaceContainer,
      indicatorColor: colors.primaryContainer,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? colors.primary
              : colors.onSurfaceVariant,
          size: 21,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: 'Inter',
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? colors.primary
              : colors.onSurfaceVariant,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: corner),
      enabledBorder: OutlineInputBorder(
        borderRadius: corner,
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: corner,
        borderSide: BorderSide(color: colors.primary, width: 1.3),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: corner),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: corner),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
  );
  TextStyle? heading(TextStyle? style, {bool hero = false}) => style?.copyWith(
    fontFamily: 'Manrope',
    fontFamilyFallback: const ['InterCurrency', 'Inter', 'sans-serif'],
    fontWeight: hero ? FontWeight.w800 : FontWeight.w700,
    letterSpacing: hero ? -.8 : -.25,
  );
  final t = base.textTheme;
  return base.copyWith(
    textTheme: t.copyWith(
      displayLarge: heading(t.displayLarge, hero: true),
      displayMedium: heading(t.displayMedium, hero: true),
      displaySmall: heading(t.displaySmall, hero: true),
      headlineLarge: heading(t.headlineLarge, hero: true),
      headlineMedium: heading(t.headlineMedium, hero: true),
      headlineSmall: heading(t.headlineSmall, hero: true),
      titleLarge: heading(t.titleLarge),
      titleMedium: heading(t.titleMedium),
      titleSmall: heading(t.titleSmall),
    ),
  );
}

class SpendMark extends StatelessWidget {
  const SpendMark({super.key, this.size = 42});
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: Image.asset(
      'assets/branding/spendsense.png',
      width: size,
      height: size,
    ),
  );
}

/// The curved linework is decorative and does not encode spending data.
class SpendPanel extends StatelessWidget {
  const SpendPanel({super.key, required this.child, required this.padding});
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(26),
      border: Border.all(color: const Color(0xff60321d)),
      gradient: const LinearGradient(
        colors: [Color(0xff351c11), Color(0xff211510), Color(0xff141313)],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
    ),
    child: CustomPaint(
      painter: const _OrbitLines(),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class _OrbitLines extends CustomPainter {
  const _OrbitLines();

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width - 18, 22);
    final fine = Paint()
      ..color = accent.withValues(alpha: .15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final radius in [24.0, 38.0, 52.0, 66.0, 80.0, 94.0]) {
      canvas.drawCircle(origin, radius, fine);
    }
    canvas.drawCircle(
      origin.translate(-37, 11),
      2.3,
      Paint()..color = accent.withValues(alpha: .62),
    );
    canvas.drawCircle(
      origin.translate(-66, -3),
      1.4,
      Paint()..color = gold.withValues(alpha: .62),
    );
  }

  @override
  bool shouldRepaint(_OrbitLines oldDelegate) => false;
}
