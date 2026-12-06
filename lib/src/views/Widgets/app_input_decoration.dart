import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:flutter/material.dart';

/// The shared field look for the Material `TextField` / `TextFormField` inputs
/// that need Flutter's own error text, labels or autofill (the password,
/// e-mail and reset sheets).
///
/// It draws the same box as `AppTextField`: [AppControlSizes.fieldHeight] tall,
/// [AppInputStyle.fieldRadius] corners, [AppInputStyle.borderWidth] border in
/// the approved border colours, the approved hint and icon colours. Style
/// values only: it changes no behaviour, validation or focus handling.
abstract final class AppInputDecoration {
  static OutlineInputBorder _border(
    ColorScheme colors, {
    bool focused = false,
    bool hasError = false,
  }) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
        borderSide: BorderSide(
          color: AppInputStyle.border(
            colors,
            focused: focused,
            hasError: hasError,
          ),
          width: AppInputStyle.borderWidth,
        ),
      );

  static InputDecoration material(
    ColorScheme colors, {
    String? hintText,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: AppTextStyles.hintText.copyWith(
        color: AppInputStyle.hint(colors),
      ),
      prefixIcon: prefixIcon,
      prefixIconColor: WidgetStateColor.resolveWith(
        (states) => AppInputStyle.icon(
          colors,
          focused: states.contains(WidgetState.focused),
          hasError: states.contains(WidgetState.error),
        ),
      ),
      suffixIcon: suffixIcon,
      isDense: true,
      constraints: const BoxConstraints(
        minHeight: AppControlSizes.fieldHeight,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      filled: true,
      fillColor: colors.surface,
      border: _border(colors),
      enabledBorder: _border(colors),
      focusedBorder: _border(colors, focused: true),
      errorBorder: _border(colors, hasError: true),
      focusedErrorBorder: _border(colors, focused: true, hasError: true),
    );
  }
}
