// Dialogs and sheets follow the same field and action look as the pages:
// the phone dialog's field is a boxed field, its confirm is the filled large
// action, destructive actions share one shape, nothing a person taps is below
// 48 dp, and words on a tinted banner use the theme's text colour. Source
// guards: they prove the wiring, not how the screens look on a device.

import 'dart:io';

import 'package:broker_wallet/src/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  test('the phone dialog field is boxed like the Add forms', () {
    final source = _read('lib/src/views/Widgets/phone_addition_dialog.dart');
    expect(source, contains('outlined: true'));
  });

  test('the phone dialog actions are the large actions, confirm is filled', () {
    final source = _read('lib/src/views/Widgets/phone_addition_dialog.dart');
    expect(source, contains('AppButtonStyles.primaryOutlined'));
    expect(source, contains('AppButtonStyles.primaryElevated'));
    expect(source, contains('AppControlSizes.standardButtonHeight'));
    expect(source, isNot(contains('Size(0, 40)')));
    expect(source, isNot(contains('fontSize: 11')));
  });

  test('banner and notice words are not coloured orange', () {
    for (final file in [
      'lib/src/views/Widgets/phone_addition_dialog.dart',
      'lib/src/views/Widgets/email_addition_dialog.dart',
      'lib/src/views/Widgets/email_verification_dialog.dart',
    ]) {
      final source = _read(file);
      expect(
        RegExp(r'color: Colors\.orange\[800\]').hasMatch(source),
        isFalse,
        reason: '$file: orange text on a pale tint is about 3:1',
      );
    }
  });

  test('the current-email row is a read-only field, not a black box', () {
    final source = _read('lib/src/views/Widgets/email_change_sheet.dart');
    expect(source, contains('AppInputStyle.fieldRadius'));
    expect(source, contains('AppInputStyle.border('));
    expect(source, isNot(contains('colors.outlineVariant')));
    expect(source, contains('AppButtonStyles.primaryFilled'));
  });

  test('destructive account actions share one style', () {
    final source = _read('lib/src/views/Widgets/delete_account_sheet.dart');
    expect(source, contains('AppButtonStyles.destructiveFilled'));
    expect(source, isNot(contains('FilledButton.styleFrom')));
  });

  test('the destructive style is a pill, at least 48 dp tall', () {
    final style = AppButtonStyles.destructiveFilled(
      ColorScheme.fromSeed(seedColor: const Color(0xFF02957D)),
    );
    expect(style.minimumSize?.resolve({})?.height, 48);
    final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(AppButtonStyles.radius));
  });

  test('delete confirmation, share and plan attachment buttons are pills', () {
    for (final file in [
      'lib/src/views/Widgets/delete_confirmation_dialog.dart',
      'lib/src/views/Widgets/share_options_dialog.dart',
      'lib/src/views/Widgets/plan_attachment_details_card.dart',
    ]) {
      expect(_read(file), contains('AppButtonStyles.radius'), reason: file);
    }
  });

  test('no plan attachment action is below the touch target', () {
    for (final file in [
      'lib/src/views/Widgets/plan_attachment_details_card.dart',
      'lib/src/views/Widgets/plan_attachment_section.dart',
    ]) {
      final source = _read(file);
      expect(source, isNot(contains('Size(0, 44)')), reason: file);
      expect(source, isNot(contains('Size(0, 36)')), reason: file);
    }
  });

  test('password visibility toggles use the field icon colour, not green', () {
    for (final file in [
      'lib/src/views/Screens/Sign-Up-Log-In/login_view.dart',
      'lib/src/views/Screens/Sign-Up-Log-In/signup_view.dart',
    ]) {
      final source = _read(file);
      expect(
        RegExp(r'hide-password\.svg.{0,120}?colors\.primary', dotAll: true)
            .hasMatch(source),
        isFalse,
        reason: file,
      );
    }
  });

  test('Contact Us card is a bordered box without an outer margin', () {
    final source =
        _read('lib/src/views/Screens/home/Profile/contact_us_view.dart');
    expect(source, contains('margin: EdgeInsets.zero'));
    expect(source, contains('AppInputStyle.border('));
  });

  test('the Language screen uses the same 16 dp side margin', () {
    final source =
        _read('lib/src/views/Screens/home/Profile/language_view.dart');
    expect(source, contains('kHorizontalPadding = 16'));
  });
}
