// lib/src/viewmodels/theme_viewmodel.dart
import 'dart:async';

import 'package:broker_wallet/src/services/launch_appearance.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeViewModel extends ChangeNotifier {
  // Key for storing the theme preference
  static const String _themeKey = 'themeMode';

  // Until the person picks one, the app follows the phone's setting.
  ThemeMode _themeMode = ThemeMode.system;

  ThemeMode get themeMode => _themeMode;
  bool get isDark => _themeMode == ThemeMode.dark;

  ThemeViewModel() {
    // Load the saved theme when the ViewModel is created
    _loadTheme();
  }

  /// Loads the saved theme from SharedPreferences.
  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    // Nothing saved: the phone decides.
    _themeMode = switch (prefs.getString(_themeKey)) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
    notifyListeners();
    unawaited(LaunchAppearance.apply(_themeMode));
  }

  /// Sets the new theme mode and saves it to SharedPreferences.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return; // No change needed

    _themeMode = mode;
    notifyListeners();
    unawaited(LaunchAppearance.apply(mode));

    final prefs = await SharedPreferences.getInstance();
    // Following the phone is what "nothing saved" means.
    if (mode == ThemeMode.system) {
      await prefs.remove(_themeKey);
    } else {
      await prefs.setString(
          _themeKey, mode == ThemeMode.dark ? 'dark' : 'light');
    }
  }

  /// Toggles the theme between light and dark.
  void toggleTheme() {
    setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }
}
