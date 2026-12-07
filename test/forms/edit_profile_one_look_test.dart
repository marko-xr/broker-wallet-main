// Edit Profile's Name field and its Email, Phone and Password rows are one
// control family: the Add forms' field box (one height, one radius, one border),
// one leading-icon size and colour, one trailing-icon size, and the Save action
// is the app's large action. The app bar never tints while a list scrolls
// under it. Source and theme guards: they prove the wiring, not how the screen
// looks on a device.

import 'dart:io';

import 'package:broker_wallet/src/common/themes/app_theme.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _source() => File(
      'lib/src/views/Screens/home/Profile/edit_profile_view.dart',
    ).readAsStringSync();

void main() {
  group('Edit Profile uses one look for its fields and rows', () {
    test('the Name field is the shared field, not a private text box', () {
      final source = _source();
      expect(source, contains('AppTextField('));
      expect(source, isNot(contains('ProfileTextField')));
    });

    test('Email, Phone and Password rows are built by one row widget', () {
      final source = _source();
      expect(source, contains('class _ProfileRow'));
      expect(
        RegExp(r'_ProfileRow\(').allMatches(source).length,
        greaterThanOrEqualTo(6),
        reason: 'email (2), phone (2) and password (1) states, plus the class',
      );
      expect(source, isNot(contains('_FieldLeadingIcon')));
      expect(source, isNot(contains('_fieldCardDecoration')));
      expect(source, isNot(contains('arrow_forward_ios')));
    });

    test('the rows use the field height, border and radius tokens', () {
      final source = _source();
      expect(source, contains('AppControlSizes.fieldHeight'));
      expect(source, contains('AppInputStyle.border('));
      expect(source, contains('AppInputStyle.fieldRadius'));
      expect(source, contains('AppInputStyle.icon('));
    });

    test('Save is the app\'s large action', () {
      final source = _source();
      expect(source, contains('AppButtonStyles.primaryElevated'));
      expect(source, contains('AppControlSizes.standardButtonHeight'));
    });

    test('row icons use the field icon colour, not the text colour', () {
      final source = _source();
      expect(
        source,
        isNot(contains('Theme.of(context).colorScheme.onSurfaceVariant')),
      );
      expect(
        RegExp(
          r'chevron_right_rounded,\s+size: _rowActionIconSize,\s+'
          r'color: colors\.onSurfaceVariant',
        ).hasMatch(source),
        isFalse,
      );
    });

    test('section labels have no upper-casing or letter spacing', () {
      final source = _source();
      expect(source, isNot(contains('toUpperCase')));
      expect(source, isNot(contains('letterSpacing')));
    });

    test('the page uses the same 16 dp side padding as the other forms', () {
      expect(_source(), contains('EdgeInsets.fromLTRB(16, 12, 16, 28)'));
    });
  });

  group('one field height', () {
    test('the shared field height is 52 and the standard action is 48', () {
      expect(AppControlSizes.fieldHeight, 52);
      expect(AppControlSizes.standardButtonHeight, 48);
    });
  });

  group('the app bar is flat while content scrolls under it', () {
    test('light and dark themes switch the Material 3 tint off', () {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        expect(theme.appBarTheme.scrolledUnderElevation, 0);
        expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
      }
    });
  });
}
