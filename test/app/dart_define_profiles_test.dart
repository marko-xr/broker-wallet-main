// The committed build-setting files in config/dart_defines/ (docs/
// AUTH_BUILD_CONFIGURATION.md, "Commands"). They hold public switches only;
// these guards keep secrets, release gates and isolation switches out of them,
// and keep them in step with the Android build script.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Map<String, Object?> _profile(String name) =>
    jsonDecode(_read('config/dart_defines/$name.json')) as Map<String, Object?>;

const _profiles = [
  'mobile_development',
  'web_development',
  'ios_production',
  'web_production',
];

/// The only settings a profile may hold. Each is a public switch or a public
/// client identifier (docs/AUTH_BUILD_CONFIGURATION.md section 1).
const _allowed = {
  'GOOGLE_WEB_CLIENT_ID',
  'GOOGLE_SIGN_IN_IOS',
  'APPLE_SIGN_IN_IOS',
  'GOOGLE_SIGN_IN_WEB',
  'PHONE_AUTH_ENABLED',
  'BW_MAPS_ENV',
};

void main() {
  test('the folder holds exactly the documented profiles', () {
    final files = Directory('config/dart_defines')
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .toSet();
    expect(files, {for (final p in _profiles) '$p.json'});
  });

  test('profiles hold public switches only, as strings', () {
    for (final name in _profiles) {
      final profile = _profile(name);
      expect(profile.keys.toSet().difference(_allowed), isEmpty,
          reason: '$name: release gates (BW_PUBLIC_RELEASE, '
              'SUBSCRIPTION_BACKEND), staging or backend overrides '
              '(WORKER_STAGING_KEY, R2_UPLOAD_WORKER_URL, SUPABASE_URL), '
              'isolation (BW_ACCEPTANCE_ISOLATED) and keys never go here');
      for (final value in profile.values) {
        expect(value, isA<String>(), reason: name);
        expect(
            value as String, isNot(matches(RegExp(r'AIza[0-9A-Za-z_-]{35}'))),
            reason: name);
      }
    }
  });

  test('each profile names its Maps environment explicitly', () {
    expect(_profile('mobile_development')['BW_MAPS_ENV'], 'development');
    expect(_profile('web_development')['BW_MAPS_ENV'], 'development');
    expect(_profile('ios_production')['BW_MAPS_ENV'], 'production');
    expect(_profile('web_production')['BW_MAPS_ENV'], 'production');
  });

  test('sign-in switches match what each target supports', () {
    final mobile = _profile('mobile_development');
    expect(mobile['GOOGLE_SIGN_IN_IOS'], 'true');
    expect(mobile['APPLE_SIGN_IN_IOS'], 'true');
    expect(mobile['PHONE_AUTH_ENABLED'], 'true');
    // Store builds leave the phone tabs off: codes reach one allowlisted
    // number (the same default as the Android store script).
    expect(
        _profile('ios_production').containsKey('PHONE_AUTH_ENABLED'), isFalse);
    expect(_profile('web_development')['GOOGLE_SIGN_IN_WEB'], 'true');
    expect(
        _profile('web_development').containsKey('PHONE_AUTH_ENABLED'), isFalse);
    // The production web return address is not registered yet: Google
    // sign-in there is an explicit -GoogleSignIn of the web script.
    expect(
        _profile('web_production').containsKey('GOOGLE_SIGN_IN_WEB'), isFalse);
  });

  test('the Google client id is the one the Android script uses', () {
    final script = _read('tool/build_android_production_apk.ps1');
    final match = RegExp(r"\$GoogleWebClientId = '([^']+)'").firstMatch(script);
    expect(match, isNotNull);
    expect(_profile('mobile_development')['GOOGLE_WEB_CLIENT_ID'],
        match!.group(1));
    expect(_profile('ios_production')['GOOGLE_WEB_CLIENT_ID'], match.group(1));
  });

  group('the production web script', () {
    final script = _read('tool/build_web_production.ps1');
    final code = script
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('#'))
        .join('\n');

    test('builds from the production profile and the ignored key file', () {
      expect(code, contains("config/dart_defines/web_production.json"));
      expect(code, contains("config/maps/web_keys.json"));
      expect(code, contains('flutter build web --release'));
      expect(code, contains("'--dart-define=GOOGLE_SIGN_IN_WEB=true'"));
      expect(code, contains(r'if ($GoogleSignIn)'));
    });

    test('checks the key before building and the output after', () {
      expect(code, contains('retired_maps_keys.sha256'));
      expect(code, contains(r"'^AIza[0-9A-Za-z_-]{35}$'"));
      expect(code, contains(r'$production -ceq $development'));
      expect(code, contains(r'$withDevelopment -gt 0'));
      expect(code, contains(r'$withProduction -eq 0'));
    });

    test('never prints a key and never deploys', () {
      // The two key variables never reach output (counts of files are fine).
      final keyVariable =
          RegExp(r'\$(production|development)\b', caseSensitive: false);
      for (final line in code.split('\n')) {
        if (RegExp(r'Write-(Host|Output|Verbose|Warning)|\bthrow\b')
            .hasMatch(line)) {
          expect(keyVariable.hasMatch(line), isFalse, reason: line);
        }
      }
      for (final word in [
        'firebase deploy',
        'wrangler',
        'gsutil',
        'netlify',
        'vercel',
        'scp ',
        'Invoke-WebRequest',
        'Invoke-RestMethod',
      ]) {
        expect(code, isNot(contains(word)), reason: word);
      }
    });
  });
}
