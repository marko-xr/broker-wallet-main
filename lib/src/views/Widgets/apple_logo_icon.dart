import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart'
    show AppleLogoPainter;

/// Apple's logo for "Continue with Apple", drawn with the Sign in with Apple
/// plugin's own logo path.
///
/// Apple's guidelines ask for the logo and the title in one colour, so it
/// takes the colour of the button text around it (the button's foreground,
/// which also greys it out with the label while the button is disabled). It
/// fills the same [size] square as the other social icons, so a progress
/// indicator of that size can take its place without moving the label.
class AppleLogoIcon extends StatelessWidget {
  const AppleLogoIcon({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(context).style.color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    return SizedBox.square(
      dimension: size,
      child: Center(
        // The logo is taller than it is wide: 25 by 31, as in Apple's button.
        child: SizedBox(
          width: size * 25 / 31,
          height: size,
          child: CustomPaint(painter: AppleLogoPainter(color: color)),
        ),
      ),
    );
  }
}
