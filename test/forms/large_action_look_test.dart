// The full-width actions of the Profile screens and the e-mail sheet use the
// app's one large-action recipe (AppButtonStyles, 48 dp) instead of their own
// radius (14/24/28), height (50) or padding. Source guards: they prove the
// wiring, not how the buttons look on a device.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const screens = [
    'lib/src/views/Screens/home/Profile/feedback_view.dart',
    'lib/src/views/Screens/home/Profile/info_placeholder_view.dart',
    'lib/src/views/Screens/home/Profile/share_app_view.dart',
    'lib/src/views/Screens/home/Profile/contact_us_view.dart',
    'lib/src/views/Screens/home/Profile/language_view.dart',
    'lib/src/views/Widgets/email_addition_dialog.dart',
  ];

  for (final path in screens) {
    final name = path.split('/').last;

    test('$name: its large action is the shared recipe', () {
      final source = File(path).readAsStringSync();

      expect(source, contains('AppButtonStyles.'));
      expect(source, contains('AppControlSizes.standardButtonHeight'));
      expect(
        RegExp(r'(Elevated|Filled|Outlined)Button\.styleFrom').hasMatch(source),
        isFalse,
        reason: 'a private button recipe is back',
      );
    });
  }
}
