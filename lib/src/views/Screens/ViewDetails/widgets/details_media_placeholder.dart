import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The frame a record without media shows where its photos would be.
class DetailsMediaPlaceholder extends StatelessWidget {
  const DetailsMediaPlaceholder({super.key, required this.asset});

  final String asset;

  /// The frame's fill. In light it is a brand tint darker than the page, so the
  /// frame reads as an empty frame and not as blank space; dark already does.
  static Color background(ColorScheme colors) => colors.adaptive(
        Color.alphaBlend(
            AppColors.primary.withValues(alpha: 0.14), AppColors.card),
        Color.alphaBlend(colors.primary.withValues(alpha: 0.06),
            colors.surfaceContainerHighest),
      );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: background(colors),
      child: Center(
        child: SvgPicture.asset(
          asset,
          width: 56,
          height: 56,
          // The deeper green holds its contrast on the light tint.
          colorFilter: ColorFilter.mode(
              colors.adaptive(AppColors.primaryFill, colors.primary),
              BlendMode.srcIn),
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}
