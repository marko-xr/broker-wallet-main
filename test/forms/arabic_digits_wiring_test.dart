// Every numeric field that a person can type into on an Arabic keyboard must
// convert Arabic digits to Latin ones (DigitNormalizingFormatter, directly or
// through AppInputFormatters), because the app stores and parses Latin digits
// only. Source guards, so a new numeric field cannot silently drop the rule.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

int _count(String source, String needle) =>
    RegExp(RegExp.escape(needle)).allMatches(source).length;

void main() {
  test('the price and area boxes of Offers and Requests convert digits', () {
    for (final path in const [
      'lib/src/views/Screens/ViewAdd/add_offers_view.dart',
      'lib/src/views/Screens/ViewAdd/add_requested_view.dart',
    ]) {
      final source = _read(path);
      expect(source.contains('DigitNormalizingFormatter()'), isTrue,
          reason: '$path price box');
      expect(source.contains('AppInputFormatters.decimal()'), isTrue,
          reason: '$path area box');
      expect(source.contains('FilteringTextInputFormatter.allow'), isFalse,
          reason: '$path still drops Arabic digits');
    }
  });

  test('both map price fields convert digits', () {
    final source = _read('lib/src/views/Screens/home/map/map_filter_bar.dart');
    expect(_count(source, 'DigitNormalizingFormatter()'), 2);
  });

  test('the profile phone code dialog converts digits', () {
    final source =
        _read('lib/src/views/Screens/home/Profile/edit_profile_view.dart');
    expect(source.contains('DigitNormalizingFormatter()'), isTrue);
  });

  test('the Toolkit page-number fields convert digits', () {
    final combine = _read(
      'lib/src/views/Screens/home/Toolkit/combine_pdfs_view.dart',
    );
    expect(_count(combine, 'DigitNormalizingFormatter()'), 2,
        reason: 'from and to page of the page-range dialog');

    final goTo = _read(
      'lib/src/views/Screens/home/Toolkit/signature/document_view.dart',
    );
    expect(goTo.contains('DigitNormalizingFormatter()'), isTrue,
        reason: 'the go-to-page dialog');
  });
}
