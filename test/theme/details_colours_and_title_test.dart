import 'package:broker_wallet/src/common/themes/app_theme.dart';
import 'package:broker_wallet/src/common/utils/property_display_title.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/widgets/offer_details_style.dart';
import 'package:broker_wallet/src/views/Widgets/field_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('property title wording', () {
    test('Arabic: the category follows the unit and agrees with its gender',
        () {
      expect(
        PropertyDisplayTitle.compose(
            unit: 'شقة', category: 'مفروشة', arabic: true),
        'شقة مفروشة',
      );
      expect(
        PropertyDisplayTitle.compose(
            unit: 'استوديو', category: 'مفروش', arabic: true),
        'استوديو مفروش',
      );
    });

    test('English: the category comes before the unit', () {
      expect(
        PropertyDisplayTitle.compose(
            unit: 'Villa', category: 'Residential', arabic: false),
        'Residential Villa',
      );
    });

    test('either part alone is returned unchanged', () {
      expect(
          PropertyDisplayTitle.compose(unit: '', category: 'سكني', arabic: true),
          'سكني');
      expect(
          PropertyDisplayTitle.compose(
              unit: 'Villa', category: '', arabic: false),
          'Villa');
      expect(PropertyDisplayTitle.compose(unit: '', category: '', arabic: true),
          '');
    });

    test('feminine units are the ones whose Arabic name is feminine', () {
      for (final key in ['apartment', 'villa', 'land', 'farm', 'offices']) {
        expect(PropertyDisplayTitle.isFeminineUnit(key), isTrue, reason: key);
      }
      for (final key in ['studio', 'townhouse', 'penthouse', 'duplex', 'shop']) {
        expect(PropertyDisplayTitle.isFeminineUnit(key), isFalse, reason: key);
      }
    });
  });

  group('one set of colours for the whole app', () {
    for (final entry in {
      'light': AppTheme.lightTheme,
      'dark': AppTheme.darkTheme,
    }.entries) {
      test('${entry.key}: secondary and tertiary are brand colours', () {
        final scheme = entry.value.colorScheme;
        // Flutter's own fallback is the Material baseline #03DAC6.
        expect(scheme.secondary, isNot(const Color(0xFF03DAC6)));
        expect(scheme.tertiary, isNot(const Color(0xFF03DAC6)));
        // The sale badge: its label on the secondary fill.
        expect(_contrast(scheme.onSecondary, scheme.secondary),
            greaterThanOrEqualTo(4.5));
        // The price pill: tertiary text on its own 10 % tint of the surface.
        final tint = Color.alphaBlend(
            scheme.tertiary.withValues(alpha: 0.1), scheme.surface);
        expect(_contrast(scheme.tertiary, tint), greaterThanOrEqualTo(4.5));
        expect(_contrast(scheme.tertiary, scheme.surface),
            greaterThanOrEqualTo(4.5));
      });
    }

    test('field icons use the approved neutral icon colour in both themes', () {
      expect(FieldIcons.colorIn(AppTheme.lightTheme.colorScheme),
          AppColors.inputIcon);
      expect(FieldIcons.colorIn(AppTheme.darkTheme.colorScheme),
          AppColors.inputIconDark);
    });
  });

  group('Details cards and secondary text', () {
    for (final entry in {
      'light': AppTheme.lightTheme,
      'dark': AppTheme.darkTheme,
    }.entries) {
      test('${entry.key}: a card stands apart from its page', () {
        final scheme = entry.value.colorScheme;
        final details = OfferDetailsStyle.theme(entry.value, scale: 1);
        final card = details.colorScheme.surfaceContainerLowest;
        final page = OfferDetailsStyle.pageBackground(scheme);
        expect(card, isNot(page));
        expect(_contrast(card, page), greaterThanOrEqualTo(1.15));
      });

      test('${entry.key}: secondary text is quieter than values but legible',
          () {
        final scheme = entry.value.colorScheme;
        final details = OfferDetailsStyle.theme(entry.value, scale: 1);
        final secondary = details.colorScheme.onSurfaceVariant;
        expect(secondary, isNot(scheme.onSurface));
        for (final surface in [
          details.colorScheme.surfaceContainerLowest,
          OfferDetailsStyle.pageBackground(scheme),
        ]) {
          expect(_contrast(secondary, surface), greaterThanOrEqualTo(4.5));
        }
      });
    }
  });
}
