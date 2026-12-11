// Source guards for the Google Maps key injection (docs/GOOGLE_MAPS_KEYS.md,
// "Environment contract"). They read the repository; no key is ever printed:
// a key-shaped string is reported by file name and the first 12 characters of
// its SHA-256 only.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

final _keyShape = RegExp(r'AIza[0-9A-Za-z_-]{35}');

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

List<String> _trackedFiles() {
  final result = Process.runSync('git', ['ls-files', '-z']);
  if (result.exitCode != 0) return const [];
  return (result.stdout as String)
      .split('\u0000')
      .where((p) => p.isNotEmpty)
      .toList();
}

Set<String> _retiredHashes() => _read('config/maps/retired_maps_keys.sha256')
    .split('\n')
    .map((l) => l.trim().toLowerCase())
    .where((l) => l.isNotEmpty && !l.startsWith('#'))
    .toSet();

/// The Firebase configuration files carry Firebase's own client keys, which
/// are not Maps keys and are out of scope here.
const _firebaseConfig = {
  'android/app/google-services.json',
  'ios/Runner/GoogleService-Info.plist',
};

void main() {
  group('no Maps key in source', () {
    test('the platform files carry no key literal', () {
      for (final path in [
        'android/app/src/main/AndroidManifest.xml',
        'android/app/build.gradle',
        'android/app/maps.gradle',
        'ios/Runner/AppDelegate.swift',
        'ios/Runner/Info.plist',
        'ios/Flutter/Debug.xcconfig',
        'ios/Flutter/Release.xcconfig',
        'ios/Flutter/bw_maps_config.sh',
        'ios/Runner.xcodeproj/project.pbxproj',
        'web/index.html',
        '.vscode/launch.json',
        'android/maps.properties.example',
        'ios/Flutter/MapsKeys.xcconfig.example',
        'config/maps/web_keys.example.json',
        'tool/build_android_production_apk.ps1',
        'tool/build_web_production.ps1',
        'config/dart_defines/mobile_development.json',
        'config/dart_defines/web_development.json',
        'config/dart_defines/ios_production.json',
        'config/dart_defines/web_production.json',
      ]) {
        final hits = _keyShape.allMatches(_read(path)).length;
        expect(hits, 0, reason: '$path contains a Google API key literal');
      }
    });

    test('no tracked file outside the Firebase configuration holds a key',
        () {
      final offenders = <String>[];
      for (final path in _trackedFiles()) {
        if (_firebaseConfig.contains(path)) continue;
        if (path.startsWith('docs/archive/')) continue;
        final file = File(path);
        if (!file.existsSync()) continue;
        final List<int> bytes;
        try {
          bytes = file.readAsBytesSync();
        } catch (_) {
          continue;
        }
        if (bytes.length > 4 * 1024 * 1024) continue;
        final text = latin1.decode(bytes, allowInvalid: true);
        for (final match in _keyShape.allMatches(text)) {
          offenders.add('$path (${_hash(match[0]!).substring(0, 12)})');
        }
      }
      expect(offenders, isEmpty);
    });

    test('the retired shared key is listed and appears nowhere tracked', () {
      final retired = _retiredHashes();
      expect(
          retired,
          contains(
              'eedcc88c12efedabdc8cef7ca67488eb063dca852e63ecfeb3a7a01784356bc4'));
      for (final path in _trackedFiles()) {
        final file = File(path);
        if (!file.existsSync() || path.startsWith('docs/archive/')) continue;
        String text;
        try {
          text = latin1.decode(file.readAsBytesSync(), allowInvalid: true);
        } catch (_) {
          continue;
        }
        for (final match in _keyShape.allMatches(text)) {
          expect(retired, isNot(contains(_hash(match[0]!))), reason: path);
        }
      }
    });

    test('the key files are git-ignored and their templates are not', () {
      for (final ignored in [
        'android/maps.properties',
        'ios/Flutter/MapsKeys.xcconfig',
        'config/maps/web_keys.json',
      ]) {
        final r = Process.runSync('git', ['check-ignore', '-q', ignored]);
        expect(r.exitCode, 0, reason: '$ignored must be git-ignored');
      }
      for (final tracked in [
        'android/maps.properties.example',
        'ios/Flutter/MapsKeys.xcconfig.example',
        'config/maps/web_keys.example.json',
        'config/maps/retired_maps_keys.sha256',
        'ios/Flutter/bw_maps_config.sh',
      ]) {
        final r = Process.runSync('git', ['check-ignore', '-q', tracked]);
        expect(r.exitCode, 1, reason: '$tracked must not be ignored');
      }
    });

    test('the templates name every key and hold no value', () {
      final android = _read('android/maps.properties.example');
      expect(android, contains('\nBW_MAPS_ANDROID_API_KEY_DEVELOPMENT=\n'));
      expect(android, contains('\nBW_MAPS_ANDROID_API_KEY_PRODUCTION=\n'));
      final ios = _read('ios/Flutter/MapsKeys.xcconfig.example');
      expect(ios, contains('\nBW_MAPS_IOS_API_KEY_DEVELOPMENT =\n'));
      expect(ios, contains('\nBW_MAPS_IOS_API_KEY_PRODUCTION =\n'));
      final web = jsonDecode(_read('config/maps/web_keys.example.json'))
          as Map<String, dynamic>;
      expect(web, {
        'BW_MAPS_WEB_API_KEY_DEVELOPMENT': '',
        'BW_MAPS_WEB_API_KEY_PRODUCTION': '',
      });
    });
  });

  group('Android', () {
    test('the manifest takes the key and its environment from Gradle', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      expect(
          manifest,
          contains('android:name="com.google.android.geo.API_KEY"\n'
              r'            android:value="${bwMapsApiKey}"/>'));
      expect(
          manifest,
          contains(
              'android:name="com.nmodigital.brokerwallet.MAPS_ENVIRONMENT"\n'
              r'            android:value="${bwMapsEnvironment}"/>'));
      expect('com.google.android.geo.API_KEY'.allMatches(manifest).length, 1);
    });

    test('Gradle reads only BW_MAPS_ENV and the key named after it', () {
      final gradle = _read('android/app/maps.gradle');
      expect(gradle, contains('project.property("dart-defines")'));
      expect(gradle, contains('bwDartDefines["BW_MAPS_ENV"]'));
      expect(gradle,
          contains('"BW_MAPS_ANDROID_API_KEY_" + bwMapsEnvironment.toUpperCase()'));
      expect(gradle, contains('rootProject.file("maps.properties")'));
      expect(gradle, contains('System.getenv(keyName)'));
      expect(gradle, contains('config/maps/retired_maps_keys.sha256'));
      expect(gradle, contains(r'==~ /AIza[0-9A-Za-z_-]{35}/'));
      // Exactly the two environments, spelled out; nothing derived from the
      // build type.
      expect(gradle, contains('bwMapsEnvironment in ["development", "production"]'));
      expect(gradle, isNot(contains('BW_MAPS_ANDROID_API_KEY_DEVELOPMENT"')));
      expect(gradle, isNot(contains('BW_MAPS_ANDROID_API_KEY_PRODUCTION"')));
      expect(gradle, isNot(contains('GOOGLE_MAPS_WEB_API_KEY')));
      // An unusable configuration never injects anything.
      expect(gradle, contains('if (!bwMapsProblems.isEmpty()) {\n'
          '    // Never inject anything from an unusable configuration.\n'
          '    bwMapsApiKey = ""'));
      expect(gradle, contains('bwMapsApiKey: bwMapsApiKey,'));
    });

    test('Gradle stops release artifacts without a selection, and AABs '
        'without production', () {
      final gradle = _read('android/app/maps.gradle');
      expect(gradle, contains('if (releaseArtifact && !bwMapsEnvironment) {'));
      expect(gradle,
          contains('if (playBundle && bwMapsEnvironment != "production") {'));
      expect(gradle, contains('failures.addAll(bwMapsProblems)'));
      expect(gradle, contains('throw new GradleException('));
    });

    test('the Maps script is applied once and never touches signing', () {
      // build.gradle may read no property or environment variable at all, so
      // nothing can choose the signing key (release_signing_guards_test). The
      // Maps selection lives in maps.gradle, which in turn may not reach
      // signing in any way.
      final build = _read('android/app/build.gradle');
      expect('apply from: "maps.gradle"'.allMatches(build).length, 1);
      expect(build, isNot(contains('bwMaps')));
      expect(build, isNot(contains('BW_MAPS')));
      final maps = _read('android/app/maps.gradle');
      for (final signing in const [
        'signingConfig',
        'storeFile',
        'storePassword',
        'keyAlias',
        'keyPassword',
        'key.properties',
        'keystore',
        'buildTypes',
        'apply from',
      ]) {
        expect(maps, isNot(contains(signing)), reason: signing);
      }
      // Only the placeholders of the manifest are configured on `android`.
      expect('android {'.allMatches(maps).length, 1);
      expect(maps, contains('    defaultConfig {\n'
          '        manifestPlaceholders += ['));
    });

    test('MainActivity reports presence and environment, never the key', () {
      final activity = _read(
          'android/app/src/main/kotlin/com/nmodigital/brokerwallet/MainActivity.kt');
      expect(activity, contains('"com.nmodigital.brokerwallet/maps_config"'));
      expect(activity, contains('"keyConfigured" to key.isNotBlank()'));
      expect(activity, isNot(contains('"key" to')));
      expect(activity, isNot(contains('"apiKey"')));
    });

    test('the acceptance build script passes BW_MAPS_ENV explicitly', () {
      final script = _read('tool/build_android_production_apk.ps1');
      expect(script, contains(r'"--dart-define=BW_MAPS_ENV=$MapsEnvironment"'));
      expect(script, contains("[ValidateSet('development', 'production', 'none')]"));
      expect(script,
          contains(r"if ($AppBundle -and $MapsEnvironment -ne 'production')"));
    });
  });

  group('iOS', () {
    test('both configurations include the optional key file', () {
      for (final path in [
        'ios/Flutter/Debug.xcconfig',
        'ios/Flutter/Release.xcconfig',
      ]) {
        expect(_read(path), contains('#include? "MapsKeys.xcconfig"'),
            reason: path);
      }
    });

    test('the Runner target runs the key phase after Thin Binary', () {
      final project = _read('ios/Runner.xcodeproj/project.pbxproj');
      const id = 'B3A7E0D21F4C4A6E9D0C5A11';
      final runner = project.substring(
          project.indexOf('97C146ED1CF9000F007C117D /* Runner */ = {'));
      final phases = runner.substring(0, runner.indexOf(');'));
      expect(phases.indexOf('/* Thin Binary */'), greaterThan(0));
      expect(phases.indexOf('$id /* Google Maps Key */'),
          greaterThan(phases.indexOf('/* Thin Binary */')));
      final phase = project.substring(
          project.indexOf('$id /* Google Maps Key */ = {'));
      final body = phase.substring(0, phase.indexOf('};'));
      expect(body, contains('alwaysOutOfDate = 1;'));
      expect(body, contains(r'"${TARGET_BUILD_DIR}/${INFOPLIST_PATH}",'));
      expect(body,
          contains(r'shellScript = "/bin/sh \"${SRCROOT}/Flutter/bw_maps_config.sh\"\n";'));
      expect(project, contains(r'ENABLE_USER_SCRIPT_SANDBOXING = NO;'));
    });

    test('the phase script selects one key, refuses archives without '
        'production, and never prints the key', () {
      final script = _read('ios/Flutter/bw_maps_config.sh');
      expect(script, contains(r'BW_MAPS_ENV=*) environment="${decoded#BW_MAPS_ENV=}"'));
      expect(script, contains('development) name=BW_MAPS_IOS_API_KEY_DEVELOPMENT'));
      expect(script, contains('production) name=BW_MAPS_IOS_API_KEY_PRODUCTION'));
      expect(script, contains(r'[ "${ACTION:-}" = "install" ] && archive=1'));
      expect(script, contains('needs BW_MAPS_ENV=production'));
      expect(script, contains('retired_maps_keys.sha256'));
      expect(script, contains("grep -Eq '^AIza[0-9A-Za-z_-]{35}\$'"));
      for (final line in script.split('\n')) {
        // What reaches the build log: echo lines and fail messages.
        final at = line.indexOf('fail "');
        final logged = line.trimLeft().startsWith('echo')
            ? line
            : at >= 0
                ? line.substring(at)
                : '';
        expect(logged, isNot(contains(r'$key')), reason: line);
      }
      // A selection never falls back to the other environment's key.
      expect(RegExp(r'BW_MAPS_IOS_API_KEY_').allMatches(script).length,
          greaterThanOrEqualTo(2));
      expect(script, isNot(contains(r':-$BW_MAPS_IOS')));
    });

    test('AppDelegate reads the key from Info.plist and reports only '
        'presence', () {
      final delegate = _read('ios/Runner/AppDelegate.swift');
      expect(delegate,
          contains('Bundle.main.object(forInfoDictionaryKey: "BWMapsApiKey")'));
      expect(delegate, contains('GMSServices.provideAPIKey(key)'));
      expect(delegate, isNot(contains('provideAPIKey("')));
      expect(delegate, contains('"com.nmodigital.brokerwallet/maps_config"'));
      expect(delegate, contains('"keyConfigured": self?.mapsKeyProvided'));
    });
  });

  group('Web', () {
    test('only the selected key is compiled in, with no fallback', () {
      final loader = _read('lib/src/services/web_maps_loader_web.dart');
      expect(
          loader,
          contains("const String _key = _environment == 'production'\n"
              "    ? String.fromEnvironment('BW_MAPS_WEB_API_KEY_PRODUCTION')\n"
              "    : _environment == 'development'\n"
              "        ? String.fromEnvironment('BW_MAPS_WEB_API_KEY_DEVELOPMENT')\n"
              "        : '';"));
      expect(loader, isNot(contains("fromEnvironment('GOOGLE_MAPS_WEB_API_KEY')")));
      expect(loader, contains("getElementById'.toJS, _scriptId.toJS"));
      expect(loader, contains("globalContext['gm_authFailure']"));
      expect(_read('web/index.html'), isNot(contains('maps.googleapis.com')));
    });

    test('the retired define is read only to switch Maps off', () {
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final text = _read(file.path);
        if (!text.contains("fromEnvironment('GOOGLE_MAPS_WEB_API_KEY')")) {
          continue;
        }
        expect(file.path.replaceAll('\\', '/'),
            endsWith('lib/src/config/maps_config.dart'));
        expect(text,
            contains("String.fromEnvironment('GOOGLE_MAPS_WEB_API_KEY') != ''"));
      }
    });

    // 2026-12-11: one web development launch, on the one port both the Web
    // Development Maps key and the Supabase Google return address allow.
    test('the one web launch has Maps and Google sign-in on localhost:8080', () {
      final webLaunches =
          _launches().where((c) => c['deviceId'] == 'chrome').toList();
      expect(webLaunches, hasLength(1));
      final web = webLaunches.single;
      expect(web['name'], 'Broker Wallet (web, localhost:8080)');
      expect(web['toolArgs'], containsAll([
        '--web-hostname=localhost',
        '--web-port=8080',
        '--dart-define-from-file=config/maps/web_keys.json',
      ]));
      final defines = _effectiveDefines(web);
      expect(defines['BW_MAPS_ENV'], 'development');
      expect(defines['GOOGLE_SIGN_IN_WEB'], 'true');
      // The phone tabs stayed off on the web before; they still do.
      expect(defines.containsKey('PHONE_AUTH_ENABLED'), isFalse);
      for (final c in _launches()) {
        expect(_args(c), isNot(contains('--web-port=5000')),
            reason: c['name'] as String);
      }
    });

    // 2026-12-11: a daily phone launch without the selection showed "Map not
    // available" on the owner's Samsung. Every "all sign-in methods" launch
    // selects development (a release one too: Gradle refuses a release with
    // no selection); "email only" stays the unconfigured build; no launch
    // selects production, which belongs to store builds only.
    test('the daily phone launches select Maps development', () {
      final daily = _launches()
          .where((c) => (c['name'] as String)
              .startsWith('Broker Wallet (all sign-in methods'))
          .toList();
      expect(daily.map((c) => c['flutterMode']),
          containsAll(['debug', 'profile', 'release']));
      for (final c in daily) {
        expect(_effectiveDefines(c)['BW_MAPS_ENV'], 'development',
            reason: c['name'] as String);
      }
      final emailOnly = _launches()
          .singleWhere((c) => c['name'] == 'Broker Wallet (email only)');
      expect(_effectiveDefines(emailOnly), isEmpty);
      for (final c in _launches()) {
        final defines = _effectiveDefines(c);
        expect(defines['BW_MAPS_ENV'], isNot('production'),
            reason: c['name'] as String);
        expect(defines.containsKey('BW_ACCEPTANCE_ISOLATED'), isFalse,
            reason: c['name'] as String);
      }
    });
  });

  group('the app', () {
    test('every GoogleMap is built under MapsGate', () {
      var maps = 0;
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final text = _read(file.path);
        for (final match in RegExp(r'\bGoogleMap\(').allMatches(text)) {
          maps++;
          final before = text.substring(0, match.start);
          final lastLine = before.substring(before.lastIndexOf('\n') + 1);
          expect(lastLine, contains('mapBuilder: (context) => '),
              reason: '${file.path}: a GoogleMap outside MapsGate');
        }
      }
      // Home map, location picker and the four details cards.
      expect(maps, 6);
    });

    test('the Android warm-up loads the SDK only for a Maps build', () {
      final warmup = _read('lib/src/services/map_sdk_warmup.dart');
      final body = warmup.substring(warmup.indexOf('_warmUpAndroid() async {'));
      expect(body.indexOf('MapsRuntime.instance.resolve()'),
          lessThan(body.indexOf('platform.warmup()')));
      expect(body, contains('if (!maps.isAvailable) return;'));
    });

    test('the app decides Maps availability at startup', () {
      final main = _read('lib/main.dart');
      expect(main, contains('final maps = MapsRuntime.instance.resolve();'));
      expect(main, isNot(contains('loadGoogleMapsForWeb()')));
    });
  });
}

List<Map<String, dynamic>> _launches() =>
    ((jsonDecode(_read('.vscode/launch.json')) as Map<String, dynamic>)[
            'configurations'] as List)
        .cast<Map<String, dynamic>>();

List<String> _args(Map<String, dynamic> launch) =>
    ((launch['toolArgs'] as List?) ?? const []).cast<String>();

/// What a launch really passes: its define files (the git-ignored key file
/// excluded, it is checked elsewhere), then its --dart-define entries, which
/// win over the files as they do in Flutter.
Map<String, String> _effectiveDefines(Map<String, dynamic> launch) {
  final defines = <String, String>{};
  for (final arg in _args(launch)) {
    const fromFile = '--dart-define-from-file=';
    if (!arg.startsWith(fromFile)) continue;
    final file = arg.substring(fromFile.length);
    if (file == 'config/maps/web_keys.json') continue;
    final json = jsonDecode(_read(file)) as Map<String, dynamic>;
    json.forEach((key, value) => defines[key] = '$value');
  }
  for (final arg in _args(launch)) {
    const define = '--dart-define=';
    if (!arg.startsWith(define)) continue;
    final pair = arg.substring(define.length);
    final eq = pair.indexOf('=');
    defines[pair.substring(0, eq)] = pair.substring(eq + 1);
  }
  return defines;
}
