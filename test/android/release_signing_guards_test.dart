// Source guards for Android release signing.
//
// The rule they protect: a release APK or App Bundle is never signed with the
// Android debug key by accident. Before 2026-12-09 android/app/build.gradle
// fell back to the debug key whenever android/key.properties was missing, which
// is how both earlier "release APK" builds ended up debug-key signed and not
// uploadable (docs/INTEGRATION_01F_2026-11-28.md, docs/ANDROID_AGP_UPGRADE.md).
// The configuration is now fail-closed, and these tests fail if that protection
// is weakened, if a credential reaches the build file, or if the ignore rules
// that keep keystores and passwords out of Git are removed.
//
// They read the configuration files: they prove how the build is configured,
// not how a build behaves. The behavioural check is the build itself refusing
// to run, plus tool/verify_android_signing.ps1.
//
// docs/ANDROID_RELEASE_SIGNING.md, docs/NMO_DIGITAL_SIGNING_STANDARD.md

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  /// The body of `buildTypes { release { ... } }` in [gradle], read with
  /// balanced braces so a nested block cannot cut it short.
  String releaseBuildTypeBody(String gradle) {
    final buildTypes = gradle.indexOf('buildTypes {');
    expect(buildTypes, isNot(-1), reason: 'no buildTypes block');
    final release = gradle.indexOf('release {', buildTypes);
    expect(release, isNot(-1), reason: 'no release build type');
    var depth = 1;
    var end = gradle.indexOf('{', release) + 1;
    final start = end;
    while (end < gradle.length && depth > 0) {
      if (gradle[end] == '{') depth++;
      if (gradle[end] == '}') depth--;
      end++;
    }
    expect(depth, 0, reason: 'unbalanced braces in the release build type');
    return gradle.substring(start, end - 1);
  }

  /// [source] with its `//` and `/* */` comments removed.
  ///
  /// The build file explains its own rules in prose, so a check about the code
  /// has to read the code. Without this, a comment naming a construct would
  /// fail an absence check, and a comment describing a refusal would satisfy a
  /// presence check without the refusal existing.
  String codeOnly(String source) => source
          .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
          .split('\n')
          .map((String line) {
        final int slashes = line.indexOf('//');
        return slashes == -1 ? line : line.substring(0, slashes);
      }).join('\n');

  const String gradlePath = 'android/app/build.gradle';

  group('android/app/build.gradle', () {
    test('the release build type never falls back to the debug key', () {
      final body = releaseBuildTypeBody(codeOnly(read(gradlePath)));

      // The old trap, in either DSL form.
      expect(body, isNot(contains('signingConfigs.debug')));
      expect(body, isNot(contains("getByName('debug')")));
      expect(body, isNot(contains('getByName("debug")')));

      // The signing config may only come from the single decision made above
      // the android block, which is what the gate judges.
      expect(body, contains('releaseSigningReady'));
    });

    test('a release build is stopped when signing is not configured', () {
      final code = codeOnly(read(gradlePath));

      // The gate runs on the real task graph, so only a build that actually
      // produces or installs a release artifact is judged.
      expect(code, contains('gradle.taskGraph.whenReady'));
      expect(code, contains('GradleException'));
      expect(code, contains(r'(assemble|bundle|package|install)Release'));

      // Every entry is required, and the keystore must really exist.
      for (final property in const [
        'storeFile',
        'storePassword',
        'keyAlias',
        'keyPassword',
      ]) {
        expect(code, contains('"$property"'), reason: property);
      }
      expect(code, contains('releaseSigningProblems'));
    });

    test('nothing can switch a release build onto the debug key', () {
      final code = codeOnly(read(gradlePath));

      // The diagnostic override was removed on 2026-12-09 (owner's review):
      // a second signing path is a second way to ship a debug-signed release,
      // and nothing needed it. Debug and profile builds already compile and run
      // the app without the upload key.
      expect(code, isNot(contains('releaseWithDebugKey')));

      // No property, environment variable or system property may choose the
      // signing key at all. Read from the code only: the build file's own
      // comments say in prose that no such switch exists.
      for (final reader in const [
        'project.hasProperty',
        'startParameter',
        'System.getenv',
        'System.getProperty',
        'environment',
      ]) {
        expect(code, isNot(contains(reader)), reason: reader);
      }
    });

    test('a debug keystore offered as the release key is refused', () {
      final code = codeOnly(read(gradlePath));

      // The debug keystore's alias and password are published, so anyone could
      // sign an update with it. Pointing key.properties at it must fail, not
      // produce a store artifact.
      expect(code, contains('debug.keystore'));
      expect(code, contains('androiddebugkey'));
      expect(code, contains(r'keystoreRaw("storePassword") == "android"'));
    });

    test('no keystore path and no password is written in the build file', () {
      final gradle = read(gradlePath);
      expect(gradle, isNot(contains('.jks')));
      // A quoted literal that contains a path separator and ends in .keystore
      // or .jks is a hard-coded keystore location. The bare file name
      // "debug.keystore", which the refusal above compares against, is not.
      expect(
        RegExp(r'''['"][^'"]*[/\\][^'"]*\.(keystore|jks)''').hasMatch(gradle),
        isFalse,
        reason: 'a keystore path belongs in android/key.properties',
      );
      for (final property in const ['storePassword', 'keyPassword']) {
        // A quoted literal right after the property name is a hard-coded
        // secret. `keystoreRaw("storePassword")` and a list of property names
        // are not: no quote follows the name directly after whitespace.
        expect(
          RegExp('$property\\s*[=:]\\s*[\'"]').hasMatch(gradle),
          isFalse,
          reason: property,
        );
        expect(
          RegExp('$property\\s+[\'"]').hasMatch(gradle),
          isFalse,
          reason: property,
        );
      }
    });

    test('debug and profile builds are not touched by the gate', () {
      final gradle = read(gradlePath);
      // Only the release variant is gated. A pattern that also matched debug or
      // profile tasks would break `flutter run` and the production-acceptance
      // build class, which is a debug build against production.
      expect(gradle, isNot(contains('assembleDebug')));
      expect(gradle, isNot(contains('assembleProfile')));
    });
  });

  group('Git protection', () {
    test('.gitignore keeps keystores and signing passwords out', () {
      final root = read('.gitignore');
      final android = read('android/.gitignore');
      final combined = '$root\n$android';

      // A bare pattern, so a copy at any depth is ignored. android/.gitignore
      // alone left a key.properties at the repository root unignored.
      expect(
        root.split('\n').map((line) => line.trim()),
        contains('key.properties'),
      );
      for (final pattern in const ['*.jks', '*.keystore']) {
        expect(
          combined.split('\n').map((line) => line.trim()),
          contains(pattern),
          reason: pattern,
        );
      }
      // Apple's Sign in with Apple key and other private keys, unchanged.
      for (final pattern in const ['*.p8', '*.pem', '*.p12']) {
        expect(
          root.split('\n').map((line) => line.trim()),
          contains(pattern),
          reason: pattern,
        );
      }
    });

    test('the key.properties template holds placeholders only', () {
      final example = read('android/key.properties.example');
      for (final property in const [
        'storeFile',
        'storePassword',
        'keyAlias',
        'keyPassword',
      ]) {
        expect(example, contains('$property='), reason: property);
      }
      // Every secret value is a placeholder, and the alias is the standard one.
      expect(example, contains('storePassword=REPLACE_WITH'));
      expect(example, contains('keyPassword=REPLACE_WITH'));
      expect(example, contains('keyAlias=upload'));
      expect(example, contains('REPLACE_WITH_KEYSTORE_FILE'));
    });

    test('the approved certificate list is tracked and holds no secret', () {
      const path = 'android/signing_certificates.properties';
      final file = read(path);

      // Tracked on purpose: a fingerprint is public, and a change to which
      // certificate counts as approved has to be visible in a diff.
      expect(File(path).existsSync(), isTrue);
      expect(file, contains('upload.sha256'));
      expect(file, contains('play.sha256'));

      // Values only. The header comment says in prose that no password belongs
      // here, and that sentence must not be read as one.
      final values = file
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('#'))
          .join('\n');
      expect(values.toLowerCase(), isNot(contains('password')));
      expect(values, isNot(contains('PRIVATE KEY')));

      // The declared sets, read the way the verifier reads them: a trailing
      // backslash continues a line, commas separate values, and a repeated key
      // adds to its set.
      final sets = <String, Set<String>>{};
      final logical = values.replaceAll(RegExp(r'\\\s*\n\s*'), '');
      for (final line in logical.split('\n')) {
        final match =
            RegExp(r'^\s*([A-Za-z][\w.]*)\s*=\s*(.*)$').firstMatch(line);
        if (match == null) continue;
        final parsed = match
            .group(2)!
            .split(',')
            .map((value) => value.replaceAll(RegExp('[^0-9a-fA-F]'), ''))
            .where((value) => value.isNotEmpty)
            .map((value) => value.toLowerCase());
        sets.putIfAbsent(match.group(1)!, () => <String>{}).addAll(parsed);
      }

      // Every declared fingerprint is a real SHA-256, and none of them is the
      // debug certificate of this workstation.
      const debugSha256 =
          '6dcf852de490e490e37237e9d7e37885bd8e5bc482a83d3a34b939289ef39f61';
      for (final entry in sets.entries) {
        for (final fingerprint in entry.value) {
          expect(fingerprint.length, 64, reason: '${entry.key}: $fingerprint');
          expect(fingerprint, isNot(debugSha256), reason: entry.key);
        }
      }

      // The three Google-managed Play certificates the owner read from Play
      // Console, as an unordered set: no pairing with a SHA-1 is assumed.
      expect(sets['play.sha256'], hasLength(3));
      // The upload certificate does not exist yet. One value once it does; the
      // app is only ever uploaded with one upload key.
      expect(sets['upload.sha256'] ?? const <String>{}, hasLength(lessThan(2)));
    });
  });

  group('signing tools', () {
    test('the key-creation script cannot take a password', () {
      final script = read('tool/create_upload_keystore.ps1');

      // keytool must prompt on the console. A password on a command line
      // reaches the process list, the shell history and any transcript.
      expect(script, isNot(contains('-storepass')));
      expect(script, isNot(contains('-keypass')));
      expect(
        RegExp(r'\$\w*Password\b').hasMatch(script),
        isFalse,
        reason: 'no password variable or parameter',
      );

      // The NMO DIGITAL key parameters.
      expect(script, contains('-keyalg RSA'));
      expect(script, contains('PKCS12'));
      expect(script, contains('SHA256withRSA'));
      expect(script, contains(r"$Alias = 'upload'"));
      expect(script, contains(r'$KeySize = 4096'));

      // It never overwrites or opens an existing keystore, and refuses unsafe
      // locations.
      expect(script, contains('already exists'));
      expect(script, contains(r'\Downloads'));
      expect(script, contains(r'\OneDrive'));
      expect(script, contains('inside the Git repository'));
    });

    test('the verifier reads certificates and never a password', () {
      final script = read('tool/verify_android_signing.ps1');
      expect(script, isNot(contains('-storepass')));
      expect(script, isNot(contains('-keypass')));
      // It fails on the debug certificate: the mistake the whole configuration
      // exists to prevent.
      expect(script, contains('CN=Android Debug'));
      expect(script, contains('ANDROID DEBUG certificate'));
    });

    test('store-readiness is decided by the approved fingerprint', () {
      final script = read('tool/verify_android_signing.ps1');

      // Identity comes from equality with the approved fingerprint, so a
      // renamed or regenerated debug keystore - any unapproved key - fails on
      // the same comparison. Rejecting CN=Android Debug is only the cheap case.
      expect(script, contains('signing_certificates.properties'));
      expect(script, contains(r'$expected -notcontains $_'));
      expect(script, contains('is NOT the \$label certificate'));

      // No approved fingerprint recorded means no verdict, never a pass.
      expect(script, contains('CANNOT be reported as store-ready'));
      expect(
        RegExp(
          r"\$expected\.Count -eq 0[\s\S]{0,400}?Write-Result 'FAIL'",
        ).hasMatch(script),
        isTrue,
        reason: 'an unconfigured approved fingerprint must FAIL, not pass',
      );

      // The old wording passed any artifact that merely was not debug-signed.
      expect(script, isNot(contains('the artifact is not debug-signed')));

      // The debug certificate can never be declared approved either.
      expect(script, contains('The debug key is never approved for anything'));
    });

    test('a store build verifies its own artifact and leaves phone sign-in off',
        () {
      final script = read('tool/build_android_production_apk.ps1');
      expect(script, contains('verify_android_signing.ps1'));
      expect(script, contains('Do not upload this artifact'));
      // Phone codes reach one allowlisted number, so a store artifact must not
      // offer that tab unless it is asked for explicitly.
      expect(script, contains(r"$phoneAuthOn = if ($Mode -eq 'store')"));

      // The settings the script really passes, ignoring what its comments
      // discuss. It may turn on exactly these two: the public-release and
      // subscription readiness gates stay the app's own (BW_PUBLIC_RELEASE,
      // SUBSCRIPTION_BACKEND), a release build cannot carry a staging gate key
      // (WORKER_STAGING_KEY), and the Worker URL stays at its production
      // default. The one other setting is BW_MAPS_ENV, which only names the
      // Google Maps environment (never a key, never a gate): Gradle then puts
      // that environment's Android key in the manifest, and stops the build
      // when it is missing (docs/GOOGLE_MAPS_KEYS.md).
      final passed = script
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('#'))
          .expand(
              (line) => RegExp(r'--dart-define=([A-Z0-9_]+)').allMatches(line))
          .map((match) => match.group(1))
          .toSet();
      expect(passed, {'GOOGLE_WEB_CLIENT_ID', 'PHONE_AUTH_ENABLED', 'BW_MAPS_ENV'});
    });
  });
}
