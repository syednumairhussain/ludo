import 'package:flutter/material.dart';

/// Solid corporate palette. No gradients, glows, gold or heavy shadows.
class AppColors {
  const AppColors._();

  // Light
  static const Color navy = Color(0xFF14243A);
  static const Color charcoal = Color(0xFF20252B);
  static const Color offWhite = Color(0xFFF5F6F8);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color textLight = Color(0xFF17212F);
  static const Color slate = Color(0xFF737D89);
  static const Color accent = Color(0xFF356AC3);
  static const Color borderLight = Color(0xFFE1E5EA);

  // Dark
  static const Color backgroundDark = Color(0xFF15191F);
  static const Color surfaceDark = Color(0xFF20262E);
  static const Color textDark = Color(0xFFFFFFFF);
  static const Color secondaryDark = Color(0xFFAAB2BD);
  static const Color accentDark = Color(0xFF5B8FE8);
  static const Color borderDark = Color(0xFF2E353F);

  // Semantic
  static const Color danger = Color(0xFFC0453B);
  static const Color success = Color(0xFF2F855A);
  static const Color warning = Color(0xFFB7791F);

  /// Seat colours used by the board and player chips. Solid, distinct hues.
  static const List<Color> seats = [
    Color(0xFF356AC3),
    Color(0xFFC0453B),
    Color(0xFF2F855A),
    Color(0xFF6B5BA8),
    Color(0xFFC26A2B),
    Color(0xFF2C7A7B),
  ];

  static Color seat(int index) => seats[index % seats.length];

  static Color parseHex(String hex) {
    final value = hex.replaceFirst('#', '');
    final normalized = value.length == 6 ? 'FF$value' : value;
    return Color(int.tryParse(normalized, radix: 16) ?? 0xFF356AC3);
  }
}

class AppTheme {
  const AppTheme._();

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: AppColors.accent,
      onPrimary: Colors.white,
      secondary: AppColors.navy,
      onSecondary: Colors.white,
      surface: AppColors.surfaceLight,
      onSurface: AppColors.textLight,
      error: AppColors.danger,
      onError: Colors.white,
      outline: AppColors.borderLight,
    );
    return _base(
      scheme: scheme,
      background: AppColors.offWhite,
      surface: AppColors.surfaceLight,
      text: AppColors.textLight,
      muted: AppColors.slate,
      border: AppColors.borderLight,
    );
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: AppColors.accentDark,
      onPrimary: Colors.white,
      secondary: AppColors.accentDark,
      onSecondary: Colors.white,
      surface: AppColors.surfaceDark,
      onSurface: AppColors.textDark,
      error: Color(0xFFE07A72),
      onError: Colors.black,
      outline: AppColors.borderDark,
    );
    return _base(
      scheme: scheme,
      background: AppColors.backgroundDark,
      surface: AppColors.surfaceDark,
      text: AppColors.textDark,
      muted: AppColors.secondaryDark,
      border: AppColors.borderDark,
    );
  }

  static ThemeData _base({
    required ColorScheme scheme,
    required Color background,
    required Color surface,
    required Color text,
    required Color muted,
    required Color border,
  }) {
    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: border),
    );
    return base.copyWith(
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: border,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: text,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      textTheme: base.textTheme.apply(bodyColor: text, displayColor: text).copyWith(
            headlineMedium: base.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
            headlineSmall: base.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
            titleLarge: base.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.2,
            ),
            titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            labelLarge: base.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
      iconTheme: IconThemeData(color: text),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2),
        ),
        errorBorder: fieldBorder.copyWith(
          borderSide: const BorderSide(color: AppColors.danger),
        ),
        hintStyle: TextStyle(color: muted),
        labelStyle: TextStyle(color: muted),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: buttonShape,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(52),
          side: BorderSide(color: border),
          foregroundColor: text,
          shape: buttonShape,
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.charcoal,
        contentTextStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? Colors.white : muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? scheme.primary : border,
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: scheme.primary,
        inactiveTrackColor: border,
        thumbColor: scheme.primary,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
    );
  }
}
