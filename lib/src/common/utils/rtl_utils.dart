import 'package:flutter/widgets.dart';

extension RtlX on BuildContext {
  bool get isRTL {
    final dir = Directionality.maybeOf(this);
    if (dir != null) return dir == TextDirection.rtl;
    // Fallback to locale if Directionality not found
    final locale = Localizations.maybeLocaleOf(this);
    return (locale?.languageCode ?? 'en') == 'ar';
  }
}

/// Force a subtree’s text direction (useful for phone/email fields in Arabic).
/// The side the screen starts reading from, as a physical alignment: right in
/// Arabic, left in English.
///
/// For a field that is always left to right (email, password). `start` or `end`
/// cannot be used there: the typed text resolves them by the field's direction
/// and the hint by the screen's, so the two end up on opposite sides.
TextAlign screenStartAlign(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl
        ? TextAlign.right
        : TextAlign.left;

class ForceDirectionality extends StatelessWidget {
  final TextDirection direction;
  final Widget child;
  const ForceDirectionality(
      {super.key, required this.direction, required this.child});
  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: direction, child: child);
}
