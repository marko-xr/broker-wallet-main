// Task 02D: Delete Account for Google and Apple accounts. The account confirms
// with the provider's own sheet after a server challenge; an account with an
// Apple identity must confirm with Apple (the server revokes the app's Apple
// tokens). The password and phone paths are unchanged.
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/themes/app_theme.dart';
import 'package:broker_wallet/src/services/account_deletion_service.dart';
import 'package:broker_wallet/src/services/apple_id_token_source.dart';
import 'package:broker_wallet/src/services/google_id_token_source.dart';
import 'package:broker_wallet/src/viewmodels/delete_account_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/delete_account_sheet.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

const _uid = '55555555-5555-4555-8555-555555555555';
const _other = '66666666-6666-4666-8666-666666666666';
const _appleNonce = 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdE';
const _googleIdToken = 'google-id-token';
const _appleIdToken = 'apple-id-token';
const _appleCode = 'apple-authorization-code';

class _Session implements AccountDeletionSession {
  @override
  String? currentUserId = _uid;

  @override
  bool isPasswordRecoveryActive = false;

  final List<String> completed = [];
  final List<String> reconciled = [];
  AccountDeletionConvergence convergence = AccountDeletionConvergence.none;

  @override
  Future<void> completeAccountDeletion(String deletedUid) async {
    completed.add(deletedUid);
  }

  @override
  Future<AccountDeletionConvergence> reconcileAccountDeletion(
      String uid) async {
    reconciled.add(uid);
    return convergence;
  }
}

class _Markers extends AccountDeletionMarkers {
  final List<String> remembered = [];
  final List<String> forgotten = [];

  @override
  Future<void> remember(String uid) async => remembered.add(uid);

  @override
  Future<void> forgetIfOwnedBy(String uid) async => forgotten.add(uid);
}

class _Gateway
    implements AccountDeletionGateway, ProviderAccountDeletionGateway {
  final List<(String, AccountDeletionProvider)> challenges = [];
  final List<(String, AccountDeletionProvider, String, String?)> deletes = [];
  final List<String> passwordDeletes = [];
  AccountDeletionFailure? challengeFails;
  AccountDeletionFailure? deleteFails;
  String? appleNonce = _appleNonce;

  @override
  Future<ProviderDeletionChallenge> requestProviderChallenge({
    required String expectedUid,
    required AccountDeletionProvider provider,
  }) async {
    challenges.add((expectedUid, provider));
    if (challengeFails != null) throw challengeFails!;
    return ProviderDeletionChallenge(
      appleNonce: provider == AccountDeletionProvider.apple ? appleNonce : null,
    );
  }

  @override
  Future<void> deleteAccountWithProvider({
    required String expectedUid,
    required AccountDeletionProvider provider,
    required String idToken,
    String? authorizationCode,
  }) async {
    deletes.add((expectedUid, provider, idToken, authorizationCode));
    if (deleteFails != null) throw deleteFails!;
  }

  @override
  Future<void> deleteAccount({
    required String expectedUid,
    required String password,
  }) async {
    passwordDeletes.add(expectedUid);
  }
}

class _Google implements GoogleIdTokenSource {
  bool configured = true;
  GoogleIdTokens? tokens =
      const GoogleIdTokens(idToken: _googleIdToken, nonce: 'process-nonce');
  Object? error;

  /// Reauthentications (the deletion's Google sheet).
  int calls = 0;

  /// Sign-ins: the deletion must never use one.
  int signIns = 0;

  /// Runs when the sheet opens.
  void Function()? onReauthenticate;

  @override
  bool get isConfigured => configured;

  @override
  Future<GoogleIdTokens?> obtain() async {
    signIns++;
    return tokens;
  }

  @override
  Future<String?> reauthenticate() async {
    calls++;
    onReauthenticate?.call();
    if (error != null) throw error!;
    return tokens?.idToken;
  }
}

class _Apple implements AppleReauthenticationSource {
  bool configured = true;
  AppleReauthentication? result = const AppleReauthentication(
    idToken: _appleIdToken,
    authorizationCode: _appleCode,
  );
  Object? error;
  final List<String> nonces = [];

  @override
  bool get isConfigured => configured;

  @override
  Future<AppleReauthentication?> reauthenticate(String serverNonce) async {
    nonces.add(serverNonce);
    if (error != null) throw error!;
    return result;
  }
}

DeleteAccountViewModel _vm({
  required Set<String> providers,
  _Gateway? gateway,
  _Session? session,
  _Markers? markers,
  _Google? google,
  _Apple? apple,
  String? phone,
}) =>
    DeleteAccountViewModel(
      gateway: gateway ?? _Gateway(),
      session: session ?? _Session(),
      markers: markers ?? _Markers(),
      signInPhoneE164: phone,
      canUsePassword: providers.contains('email'),
      signInProviders: providers,
      googleTokens: google ?? _Google(),
      appleReauthentication: apple ?? _Apple(),
    );

DeleteAccountViewModel _atConfirm(DeleteAccountViewModel vm) {
  vm.continueToConfirmation();
  vm.setAcknowledged(true);
  return vm;
}

String _jwt(Map<String, Object?> claims) {
  String b64(Object value) =>
      base64Url.encode(utf8.encode(json.encode(value))).replaceAll('=', '');
  return '${b64({'alg': 'RS256'})}.${b64(claims)}.signature';
}

String _sha256Hex(String value) =>
    crypto.sha256.convert(utf8.encode(value)).toString();

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> en;
  late Map<String, dynamic> ar;

  setUpAll(() async {
    binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (ByteData? message) async {
        final key = utf8.decode(message!.buffer.asUint8List());
        final file = File(key);
        if (!file.existsSync()) return null;
        final bytes = Uint8List.fromList(file.readAsBytesSync());
        return ByteData.view(bytes.buffer);
      },
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('PonnamKarthik/fluttertoast'),
      (call) async => true,
    );
    await AppLocalizations.preloadAllLanguages();
    en = json.decode(
      File('lib/src/common/localization/app_en.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    ar = json.decode(
      File('lib/src/common/localization/app_ar.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
  });

  group('Which proof', () {
    test(
        'an Apple identity always means Apple; Google without a password '
        'means Google; everything else is unchanged', () {
      expect(_vm(providers: {'apple'}).proof, DeleteAccountProof.apple);
      expect(
          _vm(providers: {'email', 'apple'}).proof, DeleteAccountProof.apple);
      expect(_vm(providers: {'phone', 'apple'}, phone: '+971501111111').proof,
          DeleteAccountProof.apple);
      expect(_vm(providers: {'google'}).proof, DeleteAccountProof.google);
      expect(_vm(providers: {'email', 'google'}).proof,
          DeleteAccountProof.password);
      expect(_vm(providers: {'phone'}, phone: '+971501111111').proof,
          DeleteAccountProof.phoneCode);
      expect(_vm(providers: {'email'}).proof, DeleteAccountProof.password);
      expect(_vm(providers: const {}).proof, DeleteAccountProof.password,
          reason: 'a backend that cannot tell keeps the password step');
    });

    test('an Apple account cannot switch to another proof', () {
      final vm = _atConfirm(
          _vm(providers: {'phone', 'email', 'apple'}, phone: '+971501111111'));
      expect(vm.canSwitchProof, isFalse);
      vm.useProof(DeleteAccountProof.password);
      vm.useProof(DeleteAccountProof.phoneCode);
      expect(vm.proof, DeleteAccountProof.apple);
    });
  });

  group('Google', () {
    test(
        'a challenge, then Google\'s sheet, then the deletion of the captured '
        'account', () async {
      final gateway = _Gateway();
      final session = _Session();
      final markers = _Markers();
      final google = _Google();
      // The sheet opens only after the server issued the challenge, so the
      // token Google issues for it is newer than the challenge.
      var challengesWhenSheetOpened = -1;
      google.onReauthenticate =
          () => challengesWhenSheetOpened = gateway.challenges.length;
      final vm = _atConfirm(_vm(
        providers: {'google'},
        gateway: gateway,
        session: session,
        markers: markers,
        google: google,
      ));

      expect(await vm.submitProvider(), isTrue);
      expect(gateway.challenges, [(_uid, AccountDeletionProvider.google)]);
      expect(google.calls, 1);
      expect(challengesWhenSheetOpened, 1);
      expect(google.signIns, 0,
          reason: 'a sign-in token may predate the challenge');
      expect(gateway.deletes,
          [(_uid, AccountDeletionProvider.google, _googleIdToken, null)]);
      expect(markers.remembered, [_uid]);
      expect(session.completed, [_uid]);
      expect(vm.isCompleted, isTrue);
      expect(gateway.passwordDeletes, isEmpty);
    });

    test('closing Google\'s sheet sends nothing and shows no error', () async {
      final gateway = _Gateway();
      final markers = _Markers();
      final google = _Google()..tokens = null;
      final vm = _atConfirm(_vm(
          providers: {'google'},
          gateway: gateway,
          markers: markers,
          google: google));
      expect(await vm.submitProvider(), isFalse);
      expect(gateway.deletes, isEmpty);
      expect(markers.remembered, isEmpty);
      expect(vm.errorKey, isNull);
      expect(vm.step, DeleteAccountStep.confirm);
      expect(vm.isSendingCode, isFalse);
    });

    test('a Google failure is explained and sends nothing', () async {
      final gateway = _Gateway();
      final google = _Google()
        ..error = const GoogleTokenException(GoogleTokenFailure.failed);
      final vm = _atConfirm(
          _vm(providers: {'google'}, gateway: gateway, google: google));
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorProvider');
      expect(gateway.deletes, isEmpty);
    });

    test('a device without Google sign-in sends nothing', () async {
      final gateway = _Gateway();
      final vm = _atConfirm(_vm(
          providers: {'google'},
          gateway: gateway,
          google: _Google()..configured = false));
      expect(vm.providerProofAvailableHere, isFalse);
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorProviderUnavailableHere');
      expect(gateway.challenges, isEmpty);
    });
  });

  group('Apple', () {
    test(
        'the server\'s nonce goes to Apple; the token and the one-time code '
        'go back to the server', () async {
      final gateway = _Gateway();
      final apple = _Apple();
      final session = _Session();
      final vm = _atConfirm(_vm(
          providers: {'email', 'apple'},
          gateway: gateway,
          apple: apple,
          session: session));
      expect(await vm.submitProvider(), isTrue);
      expect(gateway.challenges, [(_uid, AccountDeletionProvider.apple)]);
      expect(apple.nonces, [_appleNonce]);
      expect(gateway.deletes,
          [(_uid, AccountDeletionProvider.apple, _appleIdToken, _appleCode)]);
      expect(session.completed, [_uid]);
    });

    test(
        'an Apple account on a device without Sign in with Apple is told to '
        'use an iPhone, and nothing is sent', () async {
      final gateway = _Gateway();
      final vm = _atConfirm(_vm(
          providers: {'apple'},
          gateway: gateway,
          apple: _Apple()..configured = false));
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorAppleRequired');
      expect(gateway.challenges, isEmpty);
    });

    test('a challenge without a nonce never reaches Apple', () async {
      final gateway = _Gateway()..appleNonce = null;
      final apple = _Apple();
      final vm =
          _atConfirm(_vm(providers: {'apple'}, gateway: gateway, apple: apple));
      expect(await vm.submitProvider(), isFalse);
      expect(apple.nonces, isEmpty);
      expect(vm.errorKey, 'deleteAccountErrorUnknown');
    });
  });

  group('Server answers', () {
    Future<(DeleteAccountViewModel, _Session, _Markers)> deleteWith(
        AccountDeletionFailureCode code,
        {Set<String> providers = const {'apple'}}) async {
      final gateway = _Gateway()..deleteFails = AccountDeletionFailure(code);
      final session = _Session();
      final markers = _Markers();
      final vm = _atConfirm(_vm(
          providers: providers,
          gateway: gateway,
          session: session,
          markers: markers));
      expect(await vm.submitProvider(), isFalse);
      return (vm, session, markers);
    }

    test('refusals that delete nothing are explained and never reconciled',
        () async {
      final cases = {
        AccountDeletionFailureCode.providerMismatch:
            'deleteAccountErrorProviderMismatch',
        AccountDeletionFailureCode.appleRevocationFailed:
            'deleteAccountErrorAppleRevocation',
        AccountDeletionFailureCode.appleReauthenticationRequired:
            'deleteAccountErrorAppleRequired',
        AccountDeletionFailureCode.reauthenticationFailed:
            'deleteAccountErrorProvider',
        AccountDeletionFailureCode.codeExpired: 'deleteAccountErrorProvider',
        AccountDeletionFailureCode.mediaCleanupFailed:
            'deleteAccountErrorNotDeleted',
        AccountDeletionFailureCode.unavailable: 'deleteAccountErrorUnavailable',
      };
      for (final entry in cases.entries) {
        final (vm, session, markers) = await deleteWith(entry.key);
        expect(vm.errorKey, entry.value, reason: entry.key.name);
        expect(session.reconciled, isEmpty, reason: entry.key.name);
        expect(session.completed, isEmpty, reason: entry.key.name);
        expect(markers.forgotten, [_uid], reason: entry.key.name);
        expect(vm.step, DeleteAccountStep.confirm, reason: entry.key.name);
      }
    });

    test('an unknown outcome is settled through Supabase Auth, never assumed',
        () async {
      final (vm, session, markers) =
          await deleteWith(AccountDeletionFailureCode.network);
      expect(session.reconciled, [_uid]);
      expect(session.completed, isEmpty);
      expect(markers.forgotten, isEmpty);
      expect(vm.isCompleted, isFalse);
    });

    test('a refused challenge is explained and the provider sheet never opens',
        () async {
      final gateway = _Gateway()
        ..challengeFails = const AccountDeletionFailure(
            AccountDeletionFailureCode.appleReauthenticationRequired);
      final apple = _Apple();
      final vm =
          _atConfirm(_vm(providers: {'apple'}, gateway: gateway, apple: apple));
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorAppleRequired');
      expect(apple.nonces, isEmpty);
      expect(gateway.deletes, isEmpty);
    });

    test('local refusals reach no server', () async {
      final gateway = _Gateway();
      final session = _Session();
      final vm = _vm(providers: {'google'}, gateway: gateway, session: session);
      vm.continueToConfirmation();
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorAcknowledge');

      vm.setAcknowledged(true);
      session.currentUserId = _other;
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorAccountChanged');

      session
        ..currentUserId = _uid
        ..isPasswordRecoveryActive = true;
      expect(await vm.submitProvider(), isFalse);
      expect(vm.errorKey, 'deleteAccountErrorSession');
      expect(gateway.challenges, isEmpty);
    });
  });

  group('Worker gateway', () {
    WorkerAccountDeletionGateway gatewayAnswering(
      List<http.Request> sent,
      http.Response Function(http.Request) answer,
    ) =>
        WorkerAccountDeletionGateway(
          httpClient: MockClient((request) async {
            sent.add(request);
            return answer(request);
          }),
          readCredentials: () => const AccountDeletionCredentials(
            userId: _uid,
            accessToken: 'live-token',
          ),
        );

    test('the challenge names only the provider; Apple\'s nonce is returned',
        () async {
      final sent = <http.Request>[];
      final gateway = gatewayAnswering(
          sent,
          (_) => http.Response(
              json.encode({
                'status': 'challenge_issued',
                'method': 'apple',
                'expiresInSeconds': 600,
                'nonce': _appleNonce,
              }),
              200));
      final challenge = await gateway.requestProviderChallenge(
          expectedUid: _uid, provider: AccountDeletionProvider.apple);
      expect(challenge.appleNonce, _appleNonce);
      expect(sent.single.url.path, '/account/delete/challenge');
      expect(sent.single.headers['Authorization'], 'Bearer live-token');
      expect(json.decode(sent.single.body), {'method': 'apple'});
      expect(challenge.toString().contains(_appleNonce), isFalse);
    });

    test('the deletion sends the method, the token and, for Apple, the code',
        () async {
      final sent = <http.Request>[];
      final gateway = gatewayAnswering(
          sent, (_) => http.Response('{"status":"deleted"}', 200));
      await gateway.deleteAccountWithProvider(
        expectedUid: _uid,
        provider: AccountDeletionProvider.apple,
        idToken: _appleIdToken,
        authorizationCode: _appleCode,
      );
      await gateway.deleteAccountWithProvider(
        expectedUid: _uid,
        provider: AccountDeletionProvider.google,
        idToken: _googleIdToken,
      );
      expect(
          sent.map((r) => r.url.path), ['/account/delete', '/account/delete']);
      expect(json.decode(sent[0].body), {
        'method': 'apple',
        'idToken': _appleIdToken,
        'authorizationCode': _appleCode,
      });
      expect(json.decode(sent[1].body),
          {'method': 'google', 'idToken': _googleIdToken});
      for (final request in sent) {
        expect(request.body.contains(_uid), isFalse);
      }
    });

    test(
        'a challenge for another provider, or an Apple one without a usable '
        'nonce, is not accepted', () {
      AccountDeletionFailureCode failureOf(
          String body, AccountDeletionProvider provider,
          [int status = 200]) {
        try {
          interpretProviderChallengeResponse(status, body, provider: provider);
        } on AccountDeletionFailure catch (error) {
          return error.code;
        }
        fail('expected a failure');
      }

      expect(
          interpretProviderChallengeResponse(
                  200, '{"status":"challenge_issued","method":"google"}',
                  provider: AccountDeletionProvider.google)
              .appleNonce,
          isNull);
      expect(
          failureOf('{"status":"challenge_issued","method":"apple"}',
              AccountDeletionProvider.google),
          AccountDeletionFailureCode.unknown);
      expect(
          failureOf('{"status":"challenge_issued","method":"apple"}',
              AccountDeletionProvider.apple),
          AccountDeletionFailureCode.unknown);
      expect(
          failureOf(
              '{"status":"challenge_issued","method":"apple","nonce":"short"}',
              AccountDeletionProvider.apple),
          AccountDeletionFailureCode.unknown);
      expect(
          failureOf('{"error":"revocation_unavailable"}',
              AccountDeletionProvider.apple, 503),
          AccountDeletionFailureCode.unavailable);
      expect(
          failureOf('{"error":"apple_reauthentication_required"}',
              AccountDeletionProvider.google, 409),
          AccountDeletionFailureCode.appleReauthenticationRequired);
      expect(
          failureOf('{"error":"reauthentication_unsupported"}',
              AccountDeletionProvider.google, 409),
          AccountDeletionFailureCode.reauthenticationUnsupported);
    });

    test(
        'a Worker without the challenge route reads as unavailable, the '
        'staging gate as unknown', () {
      // Task 02D, iPhone Apple run of 2026-12-03: the production Worker before
      // H5 has no /account/delete/challenge route and answers its fallback
      // 404; the staging Worker answers 403 to a request without its gate key.
      // The two must stay distinguishable from the message alone.
      AccountDeletionFailureCode failureOf(int status, String body) {
        try {
          interpretProviderChallengeResponse(status, body,
              provider: AccountDeletionProvider.apple);
        } on AccountDeletionFailure catch (error) {
          return error.code;
        }
        fail('expected a failure');
      }

      final missingRoute = failureOf(404, '{"error":"Not found"}');
      expect(missingRoute, AccountDeletionFailureCode.unavailable);
      expect(deleteAccountErrorKey(missingRoute),
          'deleteAccountErrorUnavailable');
      final gateRefused = failureOf(403, '{"error":"Forbidden"}');
      expect(gateRefused, AccountDeletionFailureCode.unknown);
      expect(deleteAccountErrorKey(gateRefused),
          isNot('deleteAccountErrorUnavailable'));
    });

    test('the new server codes map to fixed outcomes', () {
      AccountDeletionFailureCode deleteCode(int status, String body) {
        try {
          interpretAccountDeletionResponse(status, body);
        } on AccountDeletionFailure catch (error) {
          return error.code;
        }
        fail('expected a failure');
      }

      expect(deleteCode(403, '{"error":"provider_mismatch"}'),
          AccountDeletionFailureCode.providerMismatch);
      expect(deleteCode(502, '{"error":"apple_revocation_failed"}'),
          AccountDeletionFailureCode.appleRevocationFailed);
      expect(deleteCode(503, '{"error":"revocation_unavailable"}'),
          AccountDeletionFailureCode.unavailable);
      expect(deleteCode(502, '{"error":"storage_cleanup_failed"}'),
          AccountDeletionFailureCode.mediaCleanupFailed);
      expect(deleteCode(409, '{"error":"apple_reauthentication_required"}'),
          AccountDeletionFailureCode.appleReauthenticationRequired);
      for (final code in [
        AccountDeletionFailureCode.providerMismatch,
        AccountDeletionFailureCode.appleRevocationFailed,
        AccountDeletionFailureCode.appleReauthenticationRequired,
        AccountDeletionFailureCode.mediaCleanupFailed,
      ]) {
        expect(accountDeletionNotAttempted, contains(code), reason: code.name);
      }
    });
  });

  group('Apple sheet adapter', () {
    PluginAppleIdTokenSource adapter({
      required Future<AuthorizationCredentialAppleID> Function({
        required List<AppleIDAuthorizationScopes> scopes,
        required String nonce,
      }) request,
      bool iosEnabled = true,
      TargetPlatform platform = TargetPlatform.iOS,
    }) =>
        PluginAppleIdTokenSource(
          iosEnabled: iosEnabled,
          platform: platform,
          requestCredential: request,
        );

    AuthorizationCredentialAppleID credential(String? token, String code) =>
        AuthorizationCredentialAppleID(
          userIdentifier: '001234.apple.subject',
          givenName: null,
          familyName: null,
          authorizationCode: code,
          email: null,
          identityToken: token,
          state: null,
        );

    test(
        'Apple receives the SHA-256 of the server nonce and no scope; the '
        'token and the code come back', () async {
      final requests = <(List<AppleIDAuthorizationScopes>, String)>[];
      final source =
          adapter(request: ({required scopes, required nonce}) async {
        requests.add((scopes, nonce));
        return credential(_jwt({'nonce': nonce, 'sub': 'x'}), _appleCode);
      });
      final result = await source.reauthenticate(_appleNonce);
      expect(requests.single.$1, isEmpty);
      expect(requests.single.$2, _sha256Hex(_appleNonce));
      expect(result!.authorizationCode, _appleCode);
      expect(
          result.idToken, _jwt({'nonce': _sha256Hex(_appleNonce), 'sub': 'x'}));
      expect(result.toString().contains(_appleCode), isFalse);
    });

    test('a token without that nonce, or without a code, is never returned',
        () async {
      Future<AppleTokenFailure> failure(
          AppleReauthenticationSource source) async {
        try {
          await source.reauthenticate(_appleNonce);
        } on AppleTokenException catch (error) {
          return error.reason;
        }
        fail('expected an AppleTokenException');
      }

      expect(
          await failure(adapter(
              request: ({required scopes, required nonce}) async =>
                  credential(_jwt({'nonce': 'another'}), _appleCode))),
          AppleTokenFailure.failed);
      expect(
          await failure(adapter(
              request: ({required scopes, required nonce}) async =>
                  credential(_jwt({'nonce': nonce}), ''))),
          AppleTokenFailure.failed);
      expect(
          await failure(adapter(
              request: ({required scopes, required nonce}) async =>
                  credential(null, _appleCode))),
          AppleTokenFailure.failed);
      expect(
          await failure(adapter(
              platform: TargetPlatform.android,
              request: ({required scopes, required nonce}) async =>
                  credential(_jwt({'nonce': nonce}), _appleCode))),
          AppleTokenFailure.notConfigured);
    });

    test('closing Apple\'s sheet returns null', () async {
      final source = adapter(
          request: ({required scopes, required nonce}) async =>
              throw const SignInWithAppleAuthorizationException(
                  code: AuthorizationErrorCode.canceled, message: 'closed'));
      expect(await source.reauthenticate(_appleNonce), isNull);
    });
  });

  group('Sheet', () {
    Widget app(Widget child, {Locale locale = const Locale('en')}) =>
        MaterialApp(
          locale: locale,
          theme: AppTheme.lightTheme,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );

    Future<void> openConfirm(WidgetTester tester, DeleteAccountViewModel vm,
        {Locale locale = const Locale('en')}) async {
      await tester.pumpWidget(app(
          DeleteAccountSheet(viewModel: vm, email: 'gia@gmail.example.test'),
          locale: locale));
      await tester.pumpAndSettle();
      final labels = locale.languageCode == 'ar' ? ar : en;
      await tester.tap(find.text(labels['deleteAccountContinue'] as String));
      await tester.pumpAndSettle();
    }

    testWidgets('a Google account confirms with Google and deletes',
        (tester) async {
      final gateway = _Gateway();
      final vm = _vm(providers: {'google'}, gateway: gateway);
      await openConfirm(tester, vm);

      expect(find.text(en['deleteAccountGoogleDescription'] as String),
          findsOneWidget);
      expect(find.byType(TextField), findsNothing, reason: 'no password field');
      final button = find.ancestor(
        of: find.text(en['deleteAccountConfirmWithGoogle'] as String),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(button).onPressed, isNull,
          reason: 'disabled until acknowledged');

      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(gateway.deletes.single.$2, AccountDeletionProvider.google);
      expect(vm.isCompleted, isTrue);
    });

    testWidgets(
        'an Apple account on a device without Apple sees why and '
        'cannot delete here', (tester) async {
      final vm = _vm(providers: {'apple'}, apple: _Apple()..configured = false);
      await openConfirm(tester, vm);
      expect(find.text(en['deleteAccountAppleDescription'] as String),
          findsOneWidget);
      expect(find.text(en['deleteAccountErrorAppleRequired'] as String),
          findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      final button = tester.widget<FilledButton>(find.ancestor(
        of: find.text(en['deleteAccountConfirmWithApple'] as String),
        matching: find.byType(FilledButton),
      ));
      expect(button.onPressed, isNull);
    });

    testWidgets('Arabic renders the provider step without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final vm = _vm(providers: {'apple'});
      await openConfirm(tester, vm, locale: const Locale('ar'));
      expect(find.text(ar['deleteAccountConfirmWithApple'] as String),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('every new string exists in English and Arabic', () {
      const keys = [
        'deleteAccountGoogleDescription',
        'deleteAccountAppleDescription',
        'deleteAccountConfirmWithGoogle',
        'deleteAccountConfirmWithApple',
        'deleteAccountErrorProvider',
        'deleteAccountErrorProviderMismatch',
        'deleteAccountErrorAppleRequired',
        'deleteAccountErrorProviderUnavailableHere',
        'deleteAccountErrorAppleRevocation',
      ];
      for (final key in keys) {
        expect((en[key] as String?)?.isNotEmpty, isTrue, reason: 'en $key');
        expect((ar[key] as String?)?.isNotEmpty, isTrue, reason: 'ar $key');
      }
    });
  });
}
