import 'package:broker_wallet/src/common/data/place_label.dart';
import 'package:broker_wallet/src/common/data/uae_city_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

/// What Android answers for a pin in Ajman with the app in Arabic: the "street"
/// is the whole address line, then the city and the emirate repeat it.
const _androidArabic = <String>[
  'CG46+R3Q - الحميدية 1 - عجمان - الإمارات العربية المتحدة',
  'عجمان',
  'عجمان',
];

void main() {
  group('a fresh geocoder answer', () {
    test('drops the Plus Code, the country and the repeated city', () {
      expect(
        PlaceLabel.compose(_androidArabic, country: 'الإمارات العربية المتحدة'),
        'الحميدية 1، عجمان',
      );
    });

    test('reads the English answer the same way', () {
      expect(
        PlaceLabel.compose(
          ['CG46+R3Q Ajman', 'Al Hamidiya 1', 'Ajman', 'Ajman Emirate'],
          country: 'United Arab Emirates',
        ),
        'Ajman, Al Hamidiya 1',
      );
    });

    test('keeps a road name and a hyphenated name', () {
      expect(
        PlaceLabel.compose(
            ['Sheikh Ammar Road', 'Al-Jurf', 'Ajman', 'Ajman', null, '']),
        'Sheikh Ammar Road, Al-Jurf, Ajman',
      );
    });

    test('drops an unnamed road', () {
      expect(PlaceLabel.compose(['Unnamed Road', 'Dubai', 'Dubai']), 'Dubai');
    });

    test('falls back when nothing names the place', () {
      expect(
        PlaceLabel.compose(['CG46+R3Q', 'UAE'], fallback: '25.4, 55.5'),
        '25.4, 55.5',
      );
    });
  });

  group('a text already saved', () {
    test('is shortened without losing the city', () {
      const saved =
          'CG46+R3Q - الحميدية 1 - عجمان - الإمارات العربية المتحدة, عجمان, عجمان';
      expect(PlaceLabel.clean(saved), 'الحميدية 1، عجمان');
      expect(
        UaeCityMatcher(labelsOf: (city) => [if (city == 'Ajman') 'عجمان'])
            .cityIn(PlaceLabel.clean(saved)),
        'Ajman',
      );
    });

    test('stays the same when it is already short', () {
      for (final text in ['الحميدية 1، عجمان', 'Business Bay, Dubai', '']) {
        expect(PlaceLabel.clean(text), text);
      }
    });

    test('keeps coordinates as they are', () {
      const text = '25.407211, 55.510349';
      expect(PlaceLabel.clean(text), text);
      expect(PlaceLabel.isCoordinates(text), isTrue);
      expect(PlaceLabel.isCoordinates('Al Hamidiya 1, Ajman'), isFalse);
      expect(PlaceLabel.coordinates(25.4072114, 55.5103486),
          '25.407211, 55.510349');
    });

    test('keeps a text it would otherwise empty', () {
      expect(PlaceLabel.clean('CG46+R3Q'), 'CG46+R3Q');
    });
  });
}
