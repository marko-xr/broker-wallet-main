// Firebase is for push notifications and nothing else.
//
// This replaces the legacy-quota-store guard of the same shape. That guard
// existed to prove the legacy Firestore quota code could not reach Firestore
// once Firebase was initialized for FCM. On 2026-12-09 the obsolete Firebase
// backend was removed outright (docs/FIRESTORE_SECURITY_FINDING.md), so the
// rule to protect is stronger and simpler: no Firestore, no Firebase Auth, no
// Firebase Storage, no Cloud Functions anywhere in the app or the repository.
//
// It does NOT assert anything about the subscription or payment system, which
// is Supabase's and is deliberately untouched.
import 'dart:io';

import 'package:broker_wallet/src/services/app_access_policy.dart';
import 'package:broker_wallet/src/services/combine_pdf/combine_usage_gate.dart';
import 'package:broker_wallet/src/services/image_to_pdf/image_pdf_usage_gate.dart';
import 'package:broker_wallet/src/services/quota_helper.dart';
import 'package:broker_wallet/src/services/scanner/scanner_usage_gate.dart';
import 'package:broker_wallet/src/services/signature/signature_usage_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(AppAccessPolicy.debugReset);
  tearDown(AppAccessPolicy.debugReset);

  Iterable<File> dartFilesUnder(String directory) sync* {
    for (final entity in Directory(directory).listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.dart')) yield entity;
    }
  }

  group('Firebase is push-only', () {
    test('no file in lib/ uses Firestore, Firebase Auth, Storage or Functions',
        () {
      const forbidden = <String>[
        'cloud_firestore',
        'FirebaseFirestore',
        'firebase_auth',
        'FirebaseAuth',
        'firebase_storage',
        'FirebaseStorage',
        'cloud_functions',
        'FirebaseFunctions',
      ];
      final offenders = <String>[];
      for (final file in dartFilesUnder('lib')) {
        final source = file.readAsStringSync();
        for (final name in forbidden) {
          if (source.contains(name)) {
            offenders.add('${file.path.replaceAll(r'\', '/')}: $name');
          }
        }
      }
      expect(offenders, isEmpty);
    });

    test('only firebase_core and firebase_messaging are depended on', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final firebasePackages =
          RegExp(r'^\s{2}(\w*firebase\w*|cloud_\w+):', multiLine: true)
              .allMatches(pubspec)
              .map((match) => match.group(1))
              .toList();
      expect(firebasePackages, ['firebase_core', 'firebase_messaging']);
    });

    test('the Android build adds no Firebase artifact beyond push', () {
      // Comments out first: the file explains in prose which artifact was
      // removed, and prose must neither satisfy nor break this assertion.
      final gradle = File('android/app/build.gradle')
          .readAsStringSync()
          .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
          .split('\n')
          .map((String line) {
        final int slashes = line.indexOf('//');
        return slashes == -1 ? line : line.substring(0, slashes);
      }).join('\n');
      for (final artifact in const [
        'firebase-firestore',
        'firebase-auth',
        'firebase-storage',
        'firebase-functions',
      ]) {
        expect(gradle, isNot(contains(artifact)), reason: artifact);
      }
    });

    test('no iOS pod pulls Firestore, Storage, Auth or Functions in', () {
      final lock = File('ios/Podfile.lock').readAsStringSync();
      for (final pod in const [
        'FirebaseFirestore',
        'FirebaseStorage',
        'FirebaseFunctions',
        'FirebaseAuth',
      ]) {
        expect(lock, isNot(contains(pod)), reason: pod);
      }
      // Note: the committed lock carries NO Firebase pod at all — it predates
      // iOS push (last written by 3717f52) and the Mac regenerates it on
      // `pod install`. So this file proves only that no retired Firebase pod
      // is pinned here; that push is wired is asserted below, from the code.
      expect(lock, isNot(contains('Firebase')));
    });

    test('push itself is still initialized on both platforms', () {
      expect(File('ios/Runner/AppDelegate.swift').readAsStringSync(),
          contains('FirebaseApp.configure()'));
      expect(
          File('lib/src/services/push/firebase_push_platform.dart')
              .readAsStringSync(),
          contains('Firebase.initializeApp()'));
      // Green here says the wiring is in place. It says NOTHING about whether
      // a message is delivered: FCM and APNs delivery is device acceptance
      // (docs/NOTIFICATIONS_PRODUCTION_PLAN.md), never proven by a test.
    });

    test('push keeps the project its platform config names', () {
      final android =
          File('android/app/google-services.json').readAsStringSync();
      expect(android, contains('"project_id": "broker-wallet"'));
      expect(android, contains('com.nmodigital.brokerwallet'));
    });

    test('the obsolete Firebase backend is gone from the repository', () {
      for (final path in const [
        'firebase.json',
        'firestore.rules',
        'firestore.rules.quota-option-a',
        'firestore.rules.quota-option-b',
        'firestore_quota_rules.rules',
        'firestore.indexes.json',
        'storage.rules',
        'functions',
        'lib/src/services/legacy_quota_store.dart',
      ]) {
        expect(
          FileSystemEntity.typeSync(path),
          FileSystemEntityType.notFound,
          reason: path,
        );
      }
    });
  });

  group('the Toolkit gates still answer, without Firebase', () {
    test('the four usage recorders complete and record nothing', () async {
      expect(AppAccessPolicy.isOnline, isTrue);
      await const LegacyFirestoreScannerUsageGate().recordScan('u1');
      await const LegacyFirestoreCombineUsageGate().recordCombine('u1');
      await const LegacyFirestoreImagePdfUsageGate().recordConversion('u1');
      await const LegacyFirestoreSignatureUsageGate()
          .recordSignedDocument('u1');
    });

    testWidgets(
        'with the subscription backend off the answer is allowed, no dialog, '
        'online and offline', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(Builder(builder: (c) {
        context = c;
        return const SizedBox();
      }));

      for (final offline in const [false, true]) {
        AppAccessPolicy.debugReset();
        if (offline) AppAccessPolicy.enterOfflineReadOnly();
        expect(AppAccessPolicy.isOnline, !offline);
        final allowed = await QuotaHelper.checkAndWarnQuota(
          context: context,
          uid: 'u1',
          section: 'scanner',
          toolName: 'scanner',
        );
        expect(allowed, isTrue, reason: 'offline: $offline');
        await tester.pump();
        expect(find.byType(Dialog), findsNothing, reason: 'offline: $offline');
      }
    });

    test('the four gates all defer to QuotaHelper and invent no allowance', () {
      const gates = {
        'lib/src/services/scanner/scanner_usage_gate.dart': 'allowNewScan',
        'lib/src/services/signature/signature_usage_gate.dart':
            'allowNewSignedDocument',
        'lib/src/services/image_to_pdf/image_pdf_usage_gate.dart':
            'allowNewConversion',
        'lib/src/services/combine_pdf/combine_usage_gate.dart':
            'allowNewCombine',
      };
      for (final MapEntry(key: path, value: method) in gates.entries) {
        final source = File(path).readAsStringSync();
        final start = source.indexOf('Future<bool> $method');
        expect(start, isNonNegative, reason: path);
        final body = source.substring(start, source.indexOf('\n  }', start));
        expect(body, contains('return QuotaHelper.checkAndWarnQuota('),
            reason: path);
        expect(body, isNot(contains('return true')), reason: path);
        expect(body, isNot(contains('return false')), reason: path);
      }
    });

    test('the public-release gates were not weakened to let this pass', () {
      // The cleanup must not have made a public build easier to start.
      final config =
          File('lib/src/config/supabase_config.dart').readAsStringSync();
      expect(config, contains("bool.fromEnvironment('BW_PUBLIC_RELEASE')"));
      final problem =
          config.substring(config.indexOf('String? get publicReleaseProblem'));
      final body = problem.substring(0, problem.indexOf('\n  }'));
      expect(body, contains('SUBSCRIPTION_BACKEND must be true'));
      expect(body, contains('BW_DEPLOYMENT_ENV must be production'));
      expect(body, contains('SUPABASE_URL must be the production project'));
    });

    test('the server path is still what decides when the backend is on', () {
      // The limit was not weakened by the Firebase removal: the only branch
      // that can refuse is the subscription one, and it is untouched.
      final source =
          File('lib/src/services/quota_helper.dart').readAsStringSync();
      expect(source, contains('SupabaseConfig.subscriptionBackendEnabled'));
      expect(source, contains('controller.decideWithoutServer(section)'));
      expect(source, contains('QuotaDecision.unavailable'));
      expect(source, isNot(contains('Fail open')));
    });
  });
}
