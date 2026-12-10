// The Google Maps environment contract (docs/GOOGLE_MAPS_KEYS.md, "Environment
// contract"): one explicit selection, no fallback between environments, and a
// controlled unavailable state for every incomplete or isolated build.

import 'package:broker_wallet/src/config/maps_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseEnvironment', () {
    test('accepts exactly development and production', () {
      expect(MapsConfig.parseEnvironment('development'),
          MapsEnvironment.development);
      expect(MapsConfig.parseEnvironment('production'),
          MapsEnvironment.production);
    });

    test('never guesses: other spellings are invalid', () {
      for (final raw in [
        '',
        'dev',
        'prod',
        'Production',
        'DEVELOPMENT',
        ' production',
        'production ',
        'release',
        'debug',
        'staging',
      ]) {
        expect(MapsConfig.parseEnvironment(raw), isNull, reason: raw);
      }
    });
  });

  group('buildSelection', () {
    ({MapsEnvironment? environment, MapsUnavailableReason? reason}) select({
      String environment = '',
      bool isolated = false,
      String supabaseUrl = '',
      bool legacy = false,
    }) =>
        MapsConfig.buildSelection(
          environment: environment,
          isolated: isolated,
          supabaseUrl: supabaseUrl,
          legacyWebDefine: legacy,
        );

    test('no selection means no Maps, never a default environment', () {
      final s = select();
      expect(s.environment, isNull);
      expect(s.reason, MapsUnavailableReason.notSelected);
    });

    test('an explicit selection is used as given', () {
      expect(select(environment: 'development').environment,
          MapsEnvironment.development);
      expect(select(environment: 'production').environment,
          MapsEnvironment.production);
    });

    test('an invalid selection is refused, not mapped to another one', () {
      final s = select(environment: 'prod');
      expect(s.environment, isNull);
      expect(s.reason, MapsUnavailableReason.invalidEnvironment);
    });

    test('an isolated acceptance build never uses Maps, even when selected',
        () {
      final s = select(environment: 'development', isolated: true);
      expect(s.environment, isNull);
      expect(s.reason, MapsUnavailableReason.isolatedAcceptanceBuild);
    });

    test('a loopback Supabase stack never uses Maps, even when selected', () {
      for (final url in [
        'http://127.0.0.1:54321',
        'http://localhost:54321',
        'http://10.0.2.2:54321',
        'http://[::1]:54321',
      ]) {
        final s = select(environment: 'development', supabaseUrl: url);
        expect(s.reason, MapsUnavailableReason.localBackend, reason: url);
      }
    });

    test('the production project URL does not disable Maps', () {
      final s = select(
        environment: 'development',
        supabaseUrl: 'https://rbvcnvqpdqrhywcgxkne.supabase.co',
      );
      expect(s.environment, MapsEnvironment.development);
    });

    test('the retired web define switches Maps off instead of being used', () {
      final s = select(environment: 'development', legacy: true);
      expect(s.environment, isNull);
      expect(s.reason, MapsUnavailableReason.legacyWebDefine);
    });

    test('this test build has no selection (tests never contact Google)', () {
      expect(MapsConfig.selectedEnvironment, isEmpty);
      expect(MapsConfig.buildSelection().reason,
          MapsUnavailableReason.notSelected);
    });
  });

  group('decideNative', () {
    test('available only when the native key matches the selection', () {
      final a = MapsConfig.decideNative(
        MapsEnvironment.development,
        const MapsNativeStatus(environment: 'development', keyConfigured: true),
      );
      expect(a, const MapsAvailability.available(MapsEnvironment.development));
      expect(a.isAvailable, isTrue);
    });

    test('a native build without a key is unavailable', () {
      final a = MapsConfig.decideNative(
        MapsEnvironment.production,
        const MapsNativeStatus(environment: 'production', keyConfigured: false),
      );
      expect(a.reason, MapsUnavailableReason.nativeKeyMissing);
      expect(a.isAvailable, isFalse);
    });

    test('no fallback: a key of the other environment is refused', () {
      final a = MapsConfig.decideNative(
        MapsEnvironment.production,
        const MapsNativeStatus(environment: 'development', keyConfigured: true),
      );
      expect(a.reason, MapsUnavailableReason.nativeEnvironmentMismatch);

      final b = MapsConfig.decideNative(
        MapsEnvironment.development,
        const MapsNativeStatus(environment: 'production', keyConfigured: true),
      );
      expect(b.reason, MapsUnavailableReason.nativeEnvironmentMismatch);
    });

    test('a key with no environment recorded is refused', () {
      final a = MapsConfig.decideNative(
        MapsEnvironment.development,
        const MapsNativeStatus(environment: '', keyConfigured: true),
      );
      expect(a.reason, MapsUnavailableReason.nativeEnvironmentMismatch);
    });

    test('a native side that cannot be asked is unavailable', () {
      final a = MapsConfig.decideNative(MapsEnvironment.development, null);
      expect(a.reason, MapsUnavailableReason.nativeStatusUnreadable);
    });
  });

  test('availability values compare by content and describe no key', () {
    expect(const MapsAvailability.pending(), const MapsAvailability.pending());
    expect(const MapsAvailability.pending().pending, isTrue);
    expect(
      const MapsAvailability.unavailable(MapsUnavailableReason.notSelected)
          .toString(),
      'MapsAvailability.unavailable(notSelected)',
    );
    expect(
      const MapsAvailability.available(MapsEnvironment.production).toString(),
      'MapsAvailability.available(production)',
    );
  });
}
