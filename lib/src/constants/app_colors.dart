//Broker_wallet/lib/src/constants/app_colors.dart
import 'package:flutter/material.dart';

class AppColors {
  static const Color primary = Color(0xFF02957D); // Main color

  // The brand green as a fill under white words: a filled button, a selected
  // chip, a toast. White on [primary] is 3.75:1; on this it is 4.9:1, past the
  // 4.5:1 minimum. Icons, links and the logo keep [primary].
  static const Color primaryFill = Color(0xFF027F6B);
  static const Color background = Color(0xFFFAFAFA);
  static const Color surface = Color(0xFFF6F6F8);
  static const Color card = Color(0xFFEBEFEF);
  static const Color textPrimary = Color(0xFF141918);
  static const Color textSecondary = Color(0xFF617770);

  // Unselected icons of the bottom navigation bar.
  static const Color navIconInactive = Color(0xFFBFCCCE);

  static const Color white = Color(0xFFFFFFFF);
  static const Color tilePrimary = Color.fromARGB(255, 230, 237, 235);
  static const Color tileSecondary = Color.fromARGB(255, 206, 212, 212);

  // Brand accents for the theme's secondary and tertiary roles. Without them
  // Flutter falls back to its own Material baseline (a bright #03DAC6 teal
  // with white text at 1.8:1), which is not a Broker Wallet colour.
  //
  // primaryDeep: the brand green blended 40 % toward textPrimary. 6.6:1 on
  // surface, so it is safe for small text, borders and the tints built from
  // it. primaryLight is its dark-theme counterpart, 6.8:1 on darkSurface.
  static const Color primaryDeep = Color(0xFF096355);
  static const Color primaryLight = Color(0xFF67BFB1);

  /// Unread-count badge (the bell): the standard alert red, the same in light
  /// and dark mode; white digits on it meet WCAG AA (about 5:1).
  static const Color notificationBadge = Color(0xFFD32F2F);

  // Dark theme. Neutrals carry a little of the brand's green, so the dark app
  // is still recognisably Broker Wallet. Depth is lightness, not shadow: the
  // page is darkest and every layer above it is a step lighter.
  static const Color darkBackground = Color(0xFF0F1413); // the page
  static const Color darkSurface = Color(0xFF1B2321); // cards, fields, bars
  static const Color darkSurfaceLowest = Color(0xFF0B0F0E);
  static const Color darkSurfaceLow = Color(0xFF161C1B);
  static const Color darkSurfaceContainer = Color(0xFF1D2523); // menus
  static const Color darkSurfaceHigh = Color(0xFF232C2A); // dialogs
  static const Color darkSurfaceHighest = Color(0xFF2B3533); // chips, wells

  // Text on those surfaces, never pure white: 13.8:1 and 8.4:1 on cards.
  static const Color textPrimaryDark = Color(0xFFE6EDEB);
  static const Color textSecondaryDark = Color(0xFFAFBCB8);

  // Borders that must be seen (4.2:1) and decorative hairlines.
  static const Color outlineDark = Color(0xFF76857F);
  static const Color outlineVariantDark = Color(0xFF313B39);

  // The brand green lifted for words and icons on dark (7.6:1 on cards), and
  // the ink on it. Fills under white words keep [primaryFill].
  static const Color primaryOnDark = Color(0xFF4CC3AE);
  static const Color onPrimaryOnDark = Color(0xFF06231D);

  // Box Decoration colors
  static const Color boxDecoration = Color(0xFFF0F0F0);
  static const Color boxDecorationDark = darkSurface;

  // Approved text-field styling, shared by Login / Signup and the entity forms
  // (read through AppInputStyle). Contrast is measured against the field fill
  // (surface / darkSurface): borders and icons >= 3:1, hint and label text
  // >= 4.5:1.
  static const Color inputBorder = Color(0xFF7F8A86);
  static const Color inputBorderDark = Color(0xFF76817C);
  static const Color inputFocusedBorder = primary;
  static const Color inputIcon = Color(0xFF6B7773);
  static const Color inputIconDark = Color(0xFF8E9994);
  static const Color inputFocusedIcon = primary;
  static const Color inputHint = Color(0xFF66726D);
  static const Color inputHintDark = Color(0xFF9AA5A0);
  static const Color inputLabel = Color(0xFF55655F);
  static const Color inputLabelDark = Color(0xFFEBEFEF);

  // The filled field (the Quotation form): no border, a soft green-grey that
  // reads as a field on a white card, and a hint dark enough on it (4.9:1).
  static const Color inputFill = card;
  static const Color inputFillDark = darkSurfaceHighest;
  static const Color inputFilledHint = Color(0xFF5E6A65);
}

/// Colour roles the Material [ColorScheme] has no slot for.
extension AppColorRoles on ColorScheme {
  /// Behind a screen's content: a `Scaffold` or `AppBar`. In dark it sits
  /// below [ColorScheme.surface], so cards on it stand out without shadows.
  Color get page =>
      brightness == Brightness.dark ? AppColors.darkBackground : surface;

  /// Behind a form of filled fields: white in light, because the field fill is
  /// too close to the grey [page] to be seen on it.
  Color get formPage => brightness == Brightness.dark ? page : AppColors.white;

  /// The brand green as a fill that carries white words or icons. In dark,
  /// [ColorScheme.primary] is a light tint for text, too pale to sit under
  /// white.
  Color get brandFill =>
      brightness == Brightness.dark ? AppColors.primaryFill : primary;

  /// Words and icons on [brandFill]: white in both themes.
  Color get onBrandFill => AppColors.white;

  /// For a colour the light theme names itself: [light] there, [dark] in dark.
  Color adaptive(Color light, Color dark) =>
      brightness == Brightness.dark ? dark : light;

  /// A pale wash behind an accent icon or word. [light] is the light theme's
  /// own tint; dark washes the card with the [accent] instead.
  Color wash(Color light, Color accent) => brightness == Brightness.dark
      ? Color.alphaBlend(accent.withValues(alpha: 0.18), surface)
      : light;

  /// A saturated [accent] used for words or icons, lifted to stay readable on
  /// a dark surface.
  Color lifted(Color accent) => brightness == Brightness.dark
      ? Color.lerp(accent, AppColors.white, 0.4)!
      : accent;
}

/// Resolves the approved text-field colors and border width for the current
/// theme. Style values only: it adds no widget and changes no layout.
class AppInputStyle {
  const AppInputStyle._();

  static const double borderWidth = 1.0;
  static const double fieldRadius = 10;

  static bool _isDark(ColorScheme colors) =>
      colors.brightness == Brightness.dark;

  static Color border(
    ColorScheme colors, {
    required bool focused,
    bool hasError = false,
  }) {
    if (hasError) return colors.error;
    if (focused) {
      return _isDark(colors) ? colors.primary : AppColors.inputFocusedBorder;
    }
    return _isDark(colors) ? AppColors.inputBorderDark : AppColors.inputBorder;
  }

  static Color icon(
    ColorScheme colors, {
    required bool focused,
    bool hasError = false,
  }) {
    if (hasError) return colors.error;
    if (focused) {
      return _isDark(colors) ? colors.primary : AppColors.inputFocusedIcon;
    }
    return _isDark(colors) ? AppColors.inputIconDark : AppColors.inputIcon;
  }

  static Color hint(ColorScheme colors) =>
      _isDark(colors) ? AppColors.inputHintDark : AppColors.inputHint;

  static Color fill(ColorScheme colors) =>
      _isDark(colors) ? AppColors.inputFillDark : AppColors.inputFill;

  static Color filledHint(ColorScheme colors) =>
      _isDark(colors) ? AppColors.inputHintDark : AppColors.inputFilledHint;

  static Color label(ColorScheme colors) =>
      _isDark(colors) ? AppColors.inputLabelDark : AppColors.inputLabel;

  /// The single field outline. Use it as a `foregroundDecoration` on the
  /// field's existing box: it paints over that box, so it adds no size.
  static BoxDecoration outline(
    ColorScheme colors, {
    required bool focused,
    bool hasError = false,
  }) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(fieldRadius),
      border: Border.all(
        color: border(colors, focused: focused, hasError: hasError),
        width: borderWidth,
      ),
    );
  }
}

/// Lets a field's State repaint its [AppInputStyle.outline] when it gains or
/// loses focus. Pass [inputFocusNode] to the field's TextField; it only
/// observes focus and changes no focus behaviour.
mixin InputFocusOutlineMixin<T extends StatefulWidget> on State<T> {
  final FocusNode inputFocusNode = FocusNode();

  bool get inputFocused => inputFocusNode.hasFocus;

  @override
  void initState() {
    super.initState();
    inputFocusNode.addListener(_repaintOutline);
  }

  void _repaintOutline() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    inputFocusNode.dispose();
    super.dispose();
  }
}

/// Login / Signup entry point to [AppInputStyle]; the values are the same.
class AuthInputStyle {
  const AuthInputStyle._();

  static const double borderWidth = AppInputStyle.borderWidth;

  static Color border(
    ColorScheme colors, {
    required bool focused,
    required bool hasError,
  }) =>
      AppInputStyle.border(colors, focused: focused, hasError: hasError);

  static Color icon(
    ColorScheme colors, {
    required bool focused,
    required bool hasError,
  }) =>
      AppInputStyle.icon(colors, focused: focused, hasError: hasError);

  static Color hint(ColorScheme colors) => AppInputStyle.hint(colors);

  static Color label(ColorScheme colors) => AppInputStyle.label(colors);
}

/// Status colours that the Material [ColorScheme] has no slot for (it has an
/// error colour, but no success or warning). Each is a dark enough shade to be
/// read as text or as an icon on a white card in the light theme, and a light
/// shade on the dark theme; a status tint is the colour at a low alpha. Use
/// these instead of `Colors.green` / `Colors.orange`, which are too pale to
/// read as words on a pale tint.
class AppStatusColors {
  const AppStatusColors._();

  /// Confirmation: verified, ready, done. 5.1:1 on white.
  static Color success(ColorScheme colors) =>
      colors.brightness == Brightness.dark
          ? const Color(0xFF81C784)
          : const Color(0xFF2E7D32);

  /// Caution: needs attention, pending. 5.4:1 on white.
  static Color warning(ColorScheme colors) =>
      colors.brightness == Brightness.dark
          ? const Color(0xFFFFB74D)
          : const Color(0xFF9A5B00);

  /// Neutral information: a note, an info banner.
  static Color info(ColorScheme colors) => colors.primary;
}
