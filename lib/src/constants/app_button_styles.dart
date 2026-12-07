import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';

import 'app_control_sizes.dart';
import 'constants.dart';

/// The look of a full-width large action, shared by every screen that has one.
///
/// It is the recipe the Login and Sign Up primary buttons already use:
/// [AppControlSizes.standardButtonHeight] tall (the caller sizes it), a
/// [radius] pill corner, the theme's primary colour, a white
/// [AppTextStyles.buttonText] label and no extra padding. Keeping it here means
/// a screen picks the look instead of re-typing it, so two screens cannot drift
/// apart on height, corner or label again.
///
/// The styles keep Flutter's own button types, so a test that finds an
/// `ElevatedButton`, `FilledButton` or `OutlinedButton` still finds it.
abstract final class AppButtonStyles {
  /// The corner radius of a large action.
  static const double radius = 32;

  static final RoundedRectangleBorder _shape =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

  /// The pill corner, for an action that keeps its own colours (a tool's
  /// accent, a button inside a toolbar).
  static RoundedRectangleBorder get pillShape => _shape;

  /// The smallest size of such an action: any width, the standard height.
  static const Size pillMinimumSize =
      Size(0, AppControlSizes.standardButtonHeight);

  /// The style of a filled large action built with [ElevatedButton].
  static ButtonStyle primaryElevated(ColorScheme colors) =>
      ElevatedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: AppColors.primaryFill,
        shape: _shape,
        padding: EdgeInsets.zero,
      );

  /// The style of a filled large action built with [FilledButton].
  static ButtonStyle primaryFilled(ColorScheme colors) =>
      FilledButton.styleFrom(
        backgroundColor: AppColors.primaryFill,
        shape: _shape,
        padding: EdgeInsets.zero,
      );

  /// The style of an outlined large action built with [OutlinedButton]: the
  /// same size and corner, a primary-colour border and no fill.
  static ButtonStyle primaryOutlined(ColorScheme colors) =>
      OutlinedButton.styleFrom(
        side: BorderSide(color: colors.primary),
        shape: _shape,
        padding: EdgeInsets.zero,
      );

  /// The style of a destructive large action (delete account) built with
  /// [FilledButton]: the same corner and at least the same height, in the
  /// error colours. It is a minimum height, so a larger system font grows it.
  static ButtonStyle destructiveFilled(ColorScheme colors) =>
      FilledButton.styleFrom(
        backgroundColor: colors.error,
        foregroundColor: colors.onError,
        shape: _shape,
        minimumSize: const Size.fromHeight(AppControlSizes.standardButtonHeight),
      );

  /// The label of a filled large action.
  static final TextStyle filledLabel =
      AppTextStyles.buttonText.copyWith(color: Colors.white);

  /// The label of an outlined large action.
  static TextStyle outlinedLabel(ColorScheme colors) =>
      AppTextStyles.buttonText.copyWith(color: colors.primary);
}

/// The busy indicator inside a large action: the 20 dp, 2 dp ring that replaces
/// the label while the action runs. White on a filled button, the primary
/// colour on an outlined one.
class AppButtonSpinner extends StatelessWidget {
  const AppButtonSpinner({super.key, this.color = Colors.white});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2, color: color),
    );
  }
}
