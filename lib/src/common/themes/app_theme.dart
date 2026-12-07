import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_typography.dart';

class AppTheme {
  /// A filled button has white words, so it takes the deeper green.
  static final FilledButtonThemeData _filledButtonTheme = FilledButtonThemeData(
    style: FilledButton.styleFrom(backgroundColor: AppColors.primaryFill),
  );

  static final ThemeData lightTheme = ThemeData(
    colorScheme: const ColorScheme.light(
      primary: AppColors.primary,
      // Sale and other non-rent accents: white text on it is 4.8:1.
      secondary: AppColors.textSecondary,
      onSecondary: AppColors.white,
      tertiary: AppColors.primaryDeep,
      onTertiary: AppColors.white,
      surface: AppColors.surface,
      onPrimary: Colors.white,
      onSurface: AppColors.textPrimary,
    ),
    scaffoldBackgroundColor: AppColors.background,
    fontFamily: AppTypography.fontFamily,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.background,
      iconTheme: IconThemeData(color: AppColors.primary),
      elevation: 0,
      // One flat bar on every screen: Material 3 would otherwise tint it
      // while a list scrolls underneath.
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: AppTypography.heading,
      centerTitle: false,
    ),
    textTheme: AppTypography.textTheme,
    iconTheme: const IconThemeData(color: AppColors.primary),
    filledButtonTheme: _filledButtonTheme,
  );

  /// The phone's status and navigation bars for a screen of this brightness.
  /// Screens without an app bar would otherwise keep whatever the last one
  /// asked for, dark clock digits on a dark page included.
  static SystemUiOverlayStyle systemBars(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: ink,
      statusBarBrightness: brightness,
      systemNavigationBarColor: dark ? AppColors.darkSurface : AppColors.white,
      systemNavigationBarIconBrightness: ink,
    );
  }

  /// Every role is named. A `ColorScheme` answers a missing one with a
  /// neighbour: secondary text became full-strength text, borders became that
  /// same white, and chips, dialogs and sheets all became the card colour.
  static const ColorScheme _darkScheme = ColorScheme.dark(
    primary: AppColors.primaryOnDark,
    onPrimary: AppColors.onPrimaryOnDark,
    primaryContainer: Color(0xFF0B4A3F),
    onPrimaryContainer: Color(0xFFB6EFE2),
    // A fill under white words (sale badges), as in the light theme.
    secondary: AppColors.textSecondary,
    onSecondary: AppColors.white,
    secondaryContainer: Color(0xFF28403A),
    onSecondaryContainer: Color(0xFFD3E8E1),
    tertiary: AppColors.primaryLight,
    onTertiary: AppColors.textPrimary,
    tertiaryContainer: Color(0xFF123F37),
    onTertiaryContainer: Color(0xFFC4EEE5),
    error: Color(0xFFFF8A80),
    onError: Color(0xFF3A0A08),
    errorContainer: Color(0xFF5C1D18),
    onErrorContainer: Color(0xFFFFDAD6),
    surface: AppColors.darkSurface,
    onSurface: AppColors.textPrimaryDark,
    onSurfaceVariant: AppColors.textSecondaryDark,
    surfaceDim: AppColors.darkBackground,
    surfaceBright: Color(0xFF37413F),
    surfaceContainerLowest: AppColors.darkSurfaceLowest,
    surfaceContainerLow: AppColors.darkSurfaceLow,
    surfaceContainer: AppColors.darkSurfaceContainer,
    surfaceContainerHigh: AppColors.darkSurfaceHigh,
    surfaceContainerHighest: AppColors.darkSurfaceHighest,
    outline: AppColors.outlineDark,
    outlineVariant: AppColors.outlineVariantDark,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: Color(0xFFE1E8E6),
    onInverseSurface: AppColors.darkSurface,
    inversePrimary: AppColors.primaryFill,
    surfaceTint: Colors.transparent,
  );

  static final ThemeData darkTheme = ThemeData(
    colorScheme: _darkScheme,
    scaffoldBackgroundColor: AppColors.darkBackground,
    canvasColor: AppColors.darkSurface,
    cardColor: AppColors.darkSurface,
    dividerColor: AppColors.outlineVariantDark,
    fontFamily: AppTypography.fontFamily,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.darkBackground,
      foregroundColor: AppColors.textPrimaryDark,
      iconTheme: const IconThemeData(color: AppColors.primaryOnDark),
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle:
          AppTypography.heading.copyWith(color: AppColors.textPrimaryDark),
      centerTitle: false,
    ),
    textTheme: AppTypography.textThemeDark,
    iconTheme: const IconThemeData(color: AppColors.primaryOnDark),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primaryFill,
        foregroundColor: Colors.white,
      ),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.outlineVariantDark),
    dialogTheme: const DialogThemeData(
      backgroundColor: AppColors.darkSurfaceHigh,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.darkSurface,
      modalBackgroundColor: AppColors.darkSurface,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: const PopupMenuThemeData(
      color: AppColors.darkSurfaceContainer,
      surfaceTintColor: Colors.transparent,
    ),
  );
}
