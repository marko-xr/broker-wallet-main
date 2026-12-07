import 'package:flutter/material.dart';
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

  static final ThemeData darkTheme = ThemeData(
    colorScheme: const ColorScheme.dark(
      primary: AppColors.primary,
      secondary: AppColors.textSecondary,
      onSecondary: AppColors.white,
      tertiary: AppColors.primaryLight,
      onTertiary: AppColors.textPrimary,
      surface: AppColors.darkSurface,
      onPrimary: Colors.white,
      onSurface: AppColors.textPrimaryDark,
    ),
    scaffoldBackgroundColor: AppColors.darkBackground,
    fontFamily: AppTypography.fontFamily,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.darkBackground,
      iconTheme: const IconThemeData(color: AppColors.primary),
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: AppTypography.heading.copyWith(color: Colors.white),
      centerTitle: false,
    ),
    textTheme: AppTypography.textThemeDark,
    iconTheme: const IconThemeData(color: AppColors.primary),
    filledButtonTheme: _filledButtonTheme,
  );
}
