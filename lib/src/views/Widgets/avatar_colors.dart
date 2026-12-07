import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The list avatars are drawn as a pale disc with a brand glyph. In dark the
/// disc would glare, so both colours are swapped as the artwork is read.
class _DarkAvatarColors extends ColorMapper {
  const _DarkAvatarColors();

  static const _disc = Color(0xFFE4F1EF);
  static const _darkDisc = Color(0xFF223A35);

  @override
  Color substitute(
      String? id, String elementName, String attributeName, Color color) {
    if (color == _disc) return _darkDisc;
    if (color == AppColors.primary) return AppColors.primaryOnDark;
    return color;
  }
}

/// The colour swap the avatar artwork needs under this theme, if any.
ColorMapper? avatarColorsOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const _DarkAvatarColors()
        : null;
