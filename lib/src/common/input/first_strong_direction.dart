import 'package:broker_wallet/src/common/input/input_formatters.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show Bidi;

/// Which way a piece of typed text reads, decided like the Unicode
/// bidirectional algorithm decides a paragraph (rules P2 and P3): by the FIRST
/// strong character, skipping digits, punctuation and spaces.
///
/// This is what a native text field does. A text field that simply follows the
/// screen direction lays English words and numbers out as an RTL paragraph in an
/// Arabic screen (and Arabic as an LTR paragraph in an English one), which moves
/// punctuation and number runs to the wrong side and makes the caret cross runs.
abstract final class FirstStrongDirection {
  /// The direction of the first strong character of [text], or `null` when
  /// [text] has none (empty, digits, punctuation, spaces only).
  static TextDirection? of(String text) {
    if (text.isEmpty) return null;
    // intl's character classes put the whole Arabic block (U+0591-U+06EF) on
    // the RTL side, which includes the Arabic-Indic digits, the Arabic comma
    // and the percent sign. They are numbers and punctuation in the Unicode
    // algorithm, not strong characters, so they are removed before looking.
    final probe = DigitNormalizingFormatter.normalize(text)
        .replaceAll(_arabicWeakMarks, '');
    if (Bidi.startsWithRtl(probe)) return TextDirection.rtl;
    if (Bidi.startsWithLtr(probe)) return TextDirection.ltr;
    return null;
  }

  // U+060C Arabic comma, U+066A Arabic percent sign.
  static final RegExp _arabicWeakMarks = RegExp('[،٪]');

  /// The direction a field should use for [text], given the one it had.
  ///
  /// Text with no strong character keeps [previous]: typing digits after a word,
  /// or deleting down to a number, must never flip the field. Only an EMPTY
  /// text forgets it (`null`, so the screen direction applies again and the
  /// hint sits where the screen reads from).
  static TextDirection? next(String text, {required TextDirection? previous}) {
    if (text.isEmpty) return null;
    return of(text) ?? previous;
  }
}
