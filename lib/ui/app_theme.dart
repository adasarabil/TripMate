import 'package:material_ui/material_ui.dart';

/// TripMate palette: indigo for actions, pink for food, soft lilac tints.
abstract final class AppColors {
  static const white = Color(0xFFFFFFFF);
  static const indigo = Color(0xFF3B3FA8);
  static const ink = Color(0xFF1B1D33);
  static const muted = Color(0xFF62657E);
  static const page = Color(0xFFF6F6FB);
  static const lilac = Color(0xFFE5E5FA);
  static const pink = Color(0xFFC2497A);
  static const error = Color(0xFFBA2D3F);
}

abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const page = 20.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

abstract final class AppTheme {
  static final light = _build(Brightness.light);
  static final dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final family = ColorScheme.fromSeed(
      seedColor: AppColors.indigo,
      brightness: brightness,
    );
    // Food places use the tertiary (pink) pair and activities the secondary
    // (lilac) pair, so both stay readable in light and dark mode.
    final colors = isDark
        ? family.copyWith(
            primary: const Color(0xFFA9ABF5),
            onPrimary: const Color(0xFF1B1D4F),
            primaryContainer: const Color(0xFF2E3170),
            onPrimaryContainer: const Color(0xFFE0E0FF),
            secondaryContainer: const Color(0xFF2E3170),
            onSecondaryContainer: const Color(0xFFE0E0FF),
            tertiary: const Color(0xFFF08DB5),
            tertiaryContainer: const Color(0xFF5A2440),
            onTertiaryContainer: const Color(0xFFFFD9E6),
            surface: const Color(0xFF1C1D2E),
            surfaceContainerLowest: const Color(0xFF12131F),
            surfaceContainerHighest: const Color(0xFF272839),
            onSurface: const Color(0xFFECECF6),
            onSurfaceVariant: const Color(0xFFA8AAC2),
            outline: const Color(0xFF5B5D78),
            outlineVariant: const Color(0xFF303248),
            error: const Color(0xFFFFB4AB),
          )
        : family.copyWith(
            primary: AppColors.indigo,
            onPrimary: AppColors.white,
            primaryContainer: AppColors.lilac,
            onPrimaryContainer: const Color(0xFF23267A),
            secondaryContainer: AppColors.lilac,
            onSecondaryContainer: AppColors.indigo,
            tertiary: AppColors.pink,
            tertiaryContainer: const Color(0xFFFBE3EE),
            onTertiaryContainer: const Color(0xFF8E2A55),
            surface: AppColors.white,
            surfaceContainerLowest: AppColors.page,
            surfaceContainerHighest: const Color(0xFFEEEEF6),
            onSurface: AppColors.ink,
            onSurfaceVariant: AppColors.muted,
            outline: const Color(0xFFB9BBD0),
            outlineVariant: const Color(0xFFE2E3EF),
            error: AppColors.error,
          );
    final base = ThemeData(
      colorScheme: colors,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: colors.surfaceContainerLowest,
    );
    final text = base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontSize: 30,
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w700,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontSize: 19,
        fontWeight: FontWeight.w600,
      ),
      titleSmall: base.textTheme.titleSmall?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(fontSize: 14),
      bodySmall: base.textTheme.bodySmall?.copyWith(fontSize: 12),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontWeight: FontWeight.w600,
      ),
    );
    const navigationLabel = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w400,
      height: 1.35,
    );
    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    OutlineInputBorder inputBorder(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarThemeData(
        toolbarHeight: 58,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleLarge?.copyWith(color: colors.onSurface),
        shape: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        margin: EdgeInsets.zero,
        elevation: 2,
        shadowColor: colors.shadow.withValues(alpha: isDark ? 0.22 : 0.13),
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.55),
          ),
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        isDense: true,
        filled: true,
        fillColor: colors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        enabledBorder: inputBorder(colors.outline),
        focusedBorder: inputBorder(colors.primary, width: 2),
        errorBorder: inputBorder(colors.error),
        focusedErrorBorder: inputBorder(colors.error, width: 2),
        errorMaxLines: 3,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: controlShape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          foregroundColor: colors.primary,
          side: BorderSide(color: colors.primary),
          shape: controlShape,
          textStyle: text.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          side: WidgetStatePropertyAll(
            BorderSide(color: colors.outlineVariant),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? colors.primary
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? colors.onPrimary
                : colors.onSurface,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        elevation: 3,
        shape: const CircleBorder(),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        type: BottomNavigationBarType.fixed,
        elevation: 0,
        backgroundColor: Colors.transparent,
        selectedItemColor: colors.onPrimaryContainer,
        unselectedItemColor: colors.onSurfaceVariant,
        selectedIconTheme: const IconThemeData(size: 23),
        unselectedIconTheme: const IconThemeData(size: 21),
        selectedLabelStyle: navigationLabel.copyWith(
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: navigationLabel,
      ),
      tabBarTheme: TabBarThemeData(
        indicatorSize: TabBarIndicatorSize.tab,
        indicatorColor: colors.primary,
        labelColor: colors.primary,
        unselectedLabelColor: colors.onSurfaceVariant,
        dividerColor: colors.outlineVariant,
        labelStyle: text.labelLarge,
      ),
    );
  }
}
