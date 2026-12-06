// The pure helpers behind the shared text input: first-strong direction, the
// caret-keeping text replacement and the digit formatters. Plain `test()`s, no
// widget tree, so they run under flutter_test or the plain Dart VM harness.
//
// Arabic text is written with \u escapes so this file reads the same in any
// editor, whatever it does with right-to-left runs.

import 'package:broker_wallet/src/common/input/first_strong_direction.dart';
import 'package:broker_wallet/src/common/input/input_formatters.dart';
import 'package:broker_wallet/src/common/input/text_controller_selection.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const String _arabicWord = 'مرحبا'; // "hello"
const String _arabicDigits = '١٢٣'; // 123
const String _persianDigits = '۴۵۶'; // 456
const String _arabicComma = '،';

TextEditingValue _apply(
  List<TextInputFormatter> formatters,
  TextEditingValue oldValue,
  TextEditingValue newValue,
) {
  var value = newValue;
  for (final formatter in formatters) {
    value = formatter.formatEditUpdate(oldValue, value);
  }
  return value;
}

void main() {
  group('FirstStrongDirection.of', () {
    test('empty text has no direction', () {
      expect(FirstStrongDirection.of(''), isNull);
    });

    test('Arabic and Latin letters decide by the first strong character', () {
      expect(FirstStrongDirection.of(_arabicWord), TextDirection.rtl);
      expect(FirstStrongDirection.of('Villa'), TextDirection.ltr);
      expect(FirstStrongDirection.of('$_arabicWord Villa'), TextDirection.rtl);
      expect(FirstStrongDirection.of('Villa $_arabicWord'), TextDirection.ltr);
    });

    test('digits, spaces and punctuation are skipped', () {
      expect(FirstStrongDirection.of('123'), isNull);
      expect(FirstStrongDirection.of('  (12) - '), isNull);
      expect(FirstStrongDirection.of('(12) $_arabicWord'), TextDirection.rtl);
      expect(FirstStrongDirection.of('12 Villa'), TextDirection.ltr);
    });

    test('Arabic-Indic and Persian digits and the Arabic comma are weak', () {
      expect(FirstStrongDirection.of(_arabicDigits), isNull);
      expect(FirstStrongDirection.of(_persianDigits), isNull);
      expect(FirstStrongDirection.of(_arabicComma), isNull);
      expect(
          FirstStrongDirection.of('$_arabicDigits Villa'), TextDirection.ltr);
      expect(
        FirstStrongDirection.of('$_arabicDigits $_arabicWord'),
        TextDirection.rtl,
      );
    });
  });

  group('FirstStrongDirection.next', () {
    test('a number keeps the direction the field already had', () {
      expect(
        FirstStrongDirection.next('12', previous: TextDirection.ltr),
        TextDirection.ltr,
      );
      expect(
        FirstStrongDirection.next('12', previous: TextDirection.rtl),
        TextDirection.rtl,
      );
      expect(FirstStrongDirection.next('12', previous: null), isNull);
    });

    test('only an empty text forgets it', () {
      expect(
        FirstStrongDirection.next('', previous: TextDirection.ltr),
        isNull,
      );
    });

    test('a strong character replaces it', () {
      expect(
        FirstStrongDirection.next('Villa', previous: TextDirection.rtl),
        TextDirection.ltr,
      );
    });
  });

  group('TextControllerSelection.replaceTextKeepingSelection', () {
    test('identical text changes nothing and does not notify', () {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'abcdef',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 1, end: 3),
        ),
      );
      addTearDown(controller.dispose);
      var notified = 0;
      controller.addListener(() => notified++);

      controller.replaceTextKeepingSelection('abcdef');

      expect(notified, 0);
      expect(controller.selection, const TextSelection.collapsed(offset: 3));
      expect(controller.value.composing, const TextRange(start: 1, end: 3));
    });

    test('a caret at the end stays at the end of the new text', () {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'abc',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      addTearDown(controller.dispose);

      controller.replaceTextKeepingSelection('abcdefgh');

      expect(controller.text, 'abcdefgh');
      expect(controller.selection, const TextSelection.collapsed(offset: 8));
    });

    test('a caret in the middle keeps its offset', () {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'abcdef',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      addTearDown(controller.dispose);

      controller.replaceTextKeepingSelection('xxxxxxxx');

      expect(controller.selection, const TextSelection.collapsed(offset: 2));
    });

    test('offsets past a shorter text are clamped, ranges stay ranges', () {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'abcdefgh',
          selection: TextSelection(baseOffset: 2, extentOffset: 6),
        ),
      );
      addTearDown(controller.dispose);

      controller.replaceTextKeepingSelection('abcd');

      expect(controller.selection.baseOffset, 2);
      expect(controller.selection.extentOffset, 4);
    });

    test('an invalid selection puts the caret at the end', () {
      final controller = TextEditingController(text: 'abc');
      addTearDown(controller.dispose);
      controller.selection = const TextSelection.collapsed(offset: -1);

      controller.replaceTextKeepingSelection('abcdef');

      expect(controller.selection, const TextSelection.collapsed(offset: 6));
    });

    test('composing is cleared when the text really changed', () {
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'abc',
          selection: TextSelection.collapsed(offset: 1),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      addTearDown(controller.dispose);

      controller.replaceTextKeepingSelection('xyz');

      expect(controller.value.composing, TextRange.empty);
    });

    test('Flutter hazard this exists for: the text setter drops the caret', () {
      // Characterization of the framework behaviour behind the old
      // `didUpdateWidget` -> `controller.text = value` pattern. If a Flutter
      // upgrade changes it, this test says so.
      final controller = TextEditingController.fromValue(
        const TextEditingValue(
          text: 'abcdef',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 1, end: 3),
        ),
      );
      addTearDown(controller.dispose);

      controller.text = 'abcdef'; // the very same text

      expect(controller.selection.isValid, isFalse);
      expect(controller.value.composing, TextRange.empty);
    });
  });

  group('DigitNormalizingFormatter', () {
    const formatter = DigitNormalizingFormatter();

    test('converts Arabic-Indic and Persian digits one for one', () {
      expect(DigitNormalizingFormatter.normalize(_arabicDigits), '123');
      expect(DigitNormalizingFormatter.normalize(_persianDigits), '456');
      expect(
        DigitNormalizingFormatter.normalize('١٬٥٠٠٫٥'),
        '1,500.5',
      );
    });

    test('text without Arabic digits is returned untouched', () {
      const value = TextEditingValue(
        text: 'Villa 12',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4),
      );
      expect(
          identical(formatter.formatEditUpdate(value, value), value), isTrue);
    });

    test('selection and composing are left exactly as the keyboard sent them',
        () {
      const old = TextEditingValue(text: '1');
      const typed = TextEditingValue(
        text: '1٢٣',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 1, end: 3),
      );

      final result = formatter.formatEditUpdate(old, typed);

      expect(result.text, '123');
      expect(result.selection, typed.selection);
      expect(result.composing, typed.composing);
    });
  });

  group('AppInputFormatters.decimal', () {
    test('Arabic digits are converted, not rejected', () {
      final result = _apply(
        AppInputFormatters.decimal(),
        TextEditingValue.empty,
        const TextEditingValue(
          text: _arabicDigits,
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      expect(result.text, '123');
      expect(result.selection, const TextSelection.collapsed(offset: 3));
    });

    test('letters are still refused and the caret does not move past text', () {
      const old = TextEditingValue(
        text: '12',
        selection: TextSelection.collapsed(offset: 2),
      );
      const typed = TextEditingValue(
        text: '12a',
        selection: TextSelection.collapsed(offset: 3),
      );

      final result = _apply(AppInputFormatters.decimal(), old, typed);

      expect(result.text, '12');
      expect(result.selection.isValid, isTrue);
      expect(result.selection.extentOffset, lessThanOrEqualTo(2));
    });

    test('a delete in the middle keeps the caret where the user put it', () {
      const old = TextEditingValue(
        text: '12345',
        selection: TextSelection.collapsed(offset: 3),
      );
      const typed = TextEditingValue(
        text: '1245',
        selection: TextSelection.collapsed(offset: 2),
      );

      final result = _apply(AppInputFormatters.decimal(), old, typed);

      expect(result.text, '1245');
      expect(result.selection, const TextSelection.collapsed(offset: 2));
    });

    test('1,500,000.50 style values stay valid', () {
      const typed = TextEditingValue(
        text: '1,500,000.50',
        selection: TextSelection.collapsed(offset: 12),
      );
      expect(
        _apply(AppInputFormatters.decimal(), TextEditingValue.empty, typed)
            .text,
        '1,500,000.50',
      );
    });
  });
}
