import 'package:flutter/services.dart';

/// Turns Arabic-Indic (٠-٩), Eastern Arabic-Indic (۰-۹) digits and the Arabic
/// decimal and thousands marks into the Latin forms the app stores (`0-9`,
/// `.`, `,`), as the user types or pastes.
///
/// Every character is replaced by exactly one character, so the text keeps its
/// length: the caret, a selection and the keyboard's composing region stay valid
/// without any offset arithmetic. Put it BEFORE any filtering formatter, so an
/// Arabic digit becomes a Latin one instead of being rejected.
class DigitNormalizingFormatter extends TextInputFormatter {
  const DigitNormalizingFormatter();

  /// [text] with every Arabic digit and mark replaced one for one.
  static String normalize(String text) {
    StringBuffer? out;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      final mapped = _map(unit);
      if (mapped != unit) {
        out ??= StringBuffer(text.substring(0, i));
        out.writeCharCode(mapped);
      } else {
        out?.writeCharCode(unit);
      }
    }
    return out?.toString() ?? text;
  }

  static int _map(int unit) {
    if (unit >= 0x0660 && unit <= 0x0669) return 0x30 + (unit - 0x0660);
    if (unit >= 0x06F0 && unit <= 0x06F9) return 0x30 + (unit - 0x06F0);
    if (unit == 0x066B) return 0x2E; // ٫ Arabic decimal separator -> .
    if (unit == 0x066C) return 0x2C; // ٬ Arabic thousands separator -> ,
    return unit;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final normalized = normalize(newValue.text);
    if (normalized == newValue.text) return newValue;
    // Same length: selection and composing remain valid as they are.
    return newValue.copyWith(text: normalized);
  }
}

/// The formatter lists the app's number fields use.
abstract final class AppInputFormatters {
  /// Digits, `.` and `,` only (the same characters the price and area boxes
  /// always accepted), with Arabic digits accepted and converted.
  static List<TextInputFormatter> decimal() => [
        const DigitNormalizingFormatter(),
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      ];

  /// Digits only, with Arabic digits accepted and converted.
  static List<TextInputFormatter> digits() => [
        const DigitNormalizingFormatter(),
        FilteringTextInputFormatter.digitsOnly,
      ];
}
