// Nothing a person has to tap is below the 48 dp touch target, icon-only
// buttons say what they do, and status words use readable scheme tokens rather
// than the pale Material primaries. Source guards plus a contrast check: they
// prove the wiring, not how the screens look on a device.

import 'dart:io';

import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('status colours', () {
    test('success and warning read as text on white in the light theme', () {
      final light = ColorScheme.fromSeed(seedColor: const Color(0xFF02957D));
      expect(_contrast(AppStatusColors.success(light), Colors.white),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(AppStatusColors.warning(light), Colors.white),
          greaterThanOrEqualTo(4.5));
    });

    test('success and warning are lighter on the dark theme', () {
      final dark = ColorScheme.fromSeed(
        seedColor: const Color(0xFF02957D),
        brightness: Brightness.dark,
      );
      expect(_contrast(AppStatusColors.success(dark), const Color(0xFF121212)),
          greaterThanOrEqualTo(4.5));
      expect(_contrast(AppStatusColors.warning(dark), const Color(0xFF121212)),
          greaterThanOrEqualTo(4.5));
    });

    test('Login and Signup error words use the theme error colour', () {
      for (final file in [
        'lib/src/views/Screens/Sign-Up-Log-In/login_view.dart',
        'lib/src/views/Screens/Sign-Up-Log-In/signup_view.dart',
      ]) {
        expect(_read(file), isNot(contains('color: Colors.red')), reason: file);
      }
    });

    test('notices and banners use the status tokens, not pale primaries', () {
      for (final file in [
        'lib/src/views/Widgets/phone_addition_dialog.dart',
        'lib/src/views/Widgets/email_addition_dialog.dart',
        'lib/src/views/Widgets/email_verification_dialog.dart',
      ]) {
        final source = _read(file);
        expect(source, contains('AppStatusColors.'), reason: file);
        expect(source, isNot(contains('Colors.orange[')), reason: file);
        expect(source, isNot(contains('Colors.green[')), reason: file);
      }
    });
  });

  group('touch targets', () {
    test('no icon button is shrunk to a compact density', () {
      for (final file in [
        'lib/src/views/Screens/home/Toolkit/combine_pages_screen.dart',
        'lib/src/views/Screens/home/Toolkit/combine_pdfs_view.dart',
        'lib/src/views/Screens/home/Toolkit/image_to_pdf_view.dart',
        'lib/src/views/Screens/home/Toolkit/scanner_view.dart',
        'lib/src/views/Screens/home/Toolkit/signature/signature_view.dart',
      ]) {
        expect(
          _read(file),
          isNot(contains('VisualDensity.compact')),
          reason: file,
        );
      }
    });

    test('the Add forms keep the default 48 dp close button on the banner', () {
      for (final file in [
        'lib/src/views/Screens/ViewAdd/add_brokers_view.dart',
        'lib/src/views/Screens/ViewAdd/add_offices_view.dart',
        'lib/src/views/Screens/ViewAdd/add_watchmen_view.dart',
      ]) {
        final source = _read(file);
        expect(source, isNot(contains('constraints: const BoxConstraints(),')),
            reason: file);
        expect(source, contains("translate('close')"), reason: file);
      }
    });

    test('the settings switch is not scaled down or shrink-wrapped', () {
      final source = _read('lib/src/views/Widgets/settings_tile.dart');
      expect(source, isNot(contains('Transform.scale')));
      expect(source, isNot(contains('MaterialTapTargetSize.shrinkWrap')));
    });

    test('the toolkit grid toggle and the map button are 48 dp', () {
      expect(
        _read('lib/src/views/Screens/home/Toolkit/toolkit_view.dart'),
        isNot(contains('minWidth: 40')),
      );
      final pickup = _read('lib/src/views/Widgets/pickup_location_widget.dart');
      expect(pickup, isNot(contains('Size.zero')));
      expect(pickup, isNot(contains('minHeight: 36')));
    });
  });
}
