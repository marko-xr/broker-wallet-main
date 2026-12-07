// The Material inputs that need Flutter's own error text or autofill (password,
// e-mail and reset fields) share the app field's box: one height, one radius,
// one border width, the approved border/hint/icon colours. The feedback comment
// is the app's multi-line field. Style and wiring guards, not a device check.

import 'dart:io';

import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/views/Widgets/app_input_decoration.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('AppInputDecoration.material', () {
    final light = ColorScheme.fromSeed(seedColor: const Color(0xFF02957D));
    final dark = ColorScheme.fromSeed(
      seedColor: const Color(0xFF02957D),
      brightness: Brightness.dark,
    );

    for (final colors in [light, dark]) {
      test('draws the field box in ${colors.brightness.name} mode', () {
        final d = AppInputDecoration.material(colors, hintText: 'hint');

        expect(d.constraints?.minHeight, AppControlSizes.fieldHeight);
        for (final border in [d.border, d.enabledBorder, d.focusedBorder]) {
          final outline = border! as OutlineInputBorder;
          expect(
            outline.borderRadius,
            BorderRadius.circular(AppInputStyle.fieldRadius),
          );
          expect(outline.borderSide.width, AppInputStyle.borderWidth);
        }
        expect(
          (d.enabledBorder! as OutlineInputBorder).borderSide.color,
          AppInputStyle.border(colors, focused: false),
        );
        expect(
          (d.focusedBorder! as OutlineInputBorder).borderSide.color,
          AppInputStyle.border(colors, focused: true),
        );
        expect(
          (d.errorBorder! as OutlineInputBorder).borderSide.color,
          colors.error,
        );
        expect(d.hintStyle?.color, AppInputStyle.hint(colors));
      });
    }

    test('the prefix icon is neutral, green on focus, red on error', () {
      final colors = ColorScheme.fromSeed(seedColor: const Color(0xFF02957D));
      final d = AppInputDecoration.material(colors);
      final color = d.prefixIconColor! as WidgetStateColor;

      expect(
        color.resolve({}),
        AppInputStyle.icon(colors, focused: false),
      );
      expect(
        color.resolve({WidgetState.focused}),
        AppInputStyle.icon(colors, focused: true),
      );
      expect(
        color.resolve({WidgetState.error}),
        colors.error,
      );
    });
  });

  group('the flat field uses the filled hint colour', () {
    testWidgets('light and dark', (tester) async {
      for (final brightness in Brightness.values) {
        final theme = ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF02957D),
            brightness: brightness,
          ),
        );
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
            body: AppTextField(
              controller: TextEditingController(),
              style: AppFieldStyle.flat,
              hint: 'hint',
            ),
          ),
        ));
        // A theme change animates; read the colour once it has settled.
        await tester.pumpAndSettle();

        final field = tester.widget<TextField>(find.byType(TextField));
        expect(
          field.decoration?.hintStyle?.color,
          AppInputStyle.filledHint(theme.colorScheme),
        );
      }
    });
  });

  group('who uses it', () {
    test('password, e-mail and reset fields use the shared decoration', () {
      for (final file in [
        'lib/src/views/Widgets/password_form_field.dart',
        'lib/src/views/Widgets/email_change_sheet.dart',
        'lib/src/views/Widgets/password_reset_request_sheet.dart',
        'lib/src/views/Widgets/email_addition_dialog.dart',
      ]) {
        final source = _read(file);
        expect(source, contains('AppInputDecoration.material('), reason: file);
        expect(source, isNot(contains('InputDecoration(')), reason: file);
      }
    });

    test('the feedback comment is the shared multi-line field', () {
      final source =
          _read('lib/src/views/Screens/home/Profile/feedback_view.dart');
      expect(source, contains('AppTextField('));
      expect(source, isNot(contains('InputDecoration(')));
    });

    test('the retired private profile field is gone', () {
      expect(
        File('lib/src/views/Widgets/profile_text_field.dart').existsSync(),
        isFalse,
      );
    });
  });
}
