// Sign in with Apple on iOS (task 02B).
//
// A. The repository on a real SupabaseClient behind a recorded HTTP layer and
//    a fake Apple token source: the exact ID-token request (provider `apple`,
//    the raw nonce), the Single Active Device claim before any access, the
//    name Apple shares written only into an empty profile and only after the
//    claim, cancel, and the error mapping. No real network: loopback URL, a
//    recording client, a throwing Realtime transport.
// B. The sign_in_with_apple adapter against a fake request: configuration
//    gate (iOS with the build flag only), the email and name scopes, a fresh
//    nonce per attempt whose SHA-256 goes to Apple, a token accepted only
//    when it carries that hash, cancel and error codes.
// C. The shared screen flow against a real AuthViewModel, and the Login and
//    Sign-up view models' one-sign-in-at-a-time guards.
// D. The Login and Sign-up screens: the Apple button only when offered, the
//    same size as Google's, logo and title in one colour, English and Arabic.
// E. Guards: messages in both languages, nothing secret logged, the plugin
//    version, the entitlement, the build switch off by default.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/data/models/user_model.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/supabase_auth_repository.dart';
import 'package:broker_wallet/src/repositories/user_repository.dart';
import 'package:broker_wallet/src/services/apple_id_token_source.dart';
import 'package:broker_wallet/src/services/offline_pass_lifecycle.dart';
import 'package:broker_wallet/src/services/offline_session_lease.dart';
import 'package:broker_wallet/src/services/password_recovery_state_store.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/apple_sign_in_flow.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/login_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/signup_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/signup_view.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../responsive/r2_test_fakes.dart';
import '../responsive/responsive_harness.dart';

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _s1 = '11111111-1111-4111-8111-111111111111';
const _relayEmail = 'abc123xyz@privaterelay.appleid.com';

// ---------------------------------------------------------------------------
// A. Repository harness
// ---------------------------------------------------------------------------

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

/// The auth user Supabase returns for an Apple ID that chose "Hide My
/// Email": Apple's ID token carries the relay address and no name.
Map<String, Object?> _appleUserJson({bool confirmed = true}) => {
      'id': _uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': _relayEmail,
      if (confirmed) 'email_confirmed_at': '2026-11-30T10:00:00Z',
      'phone': '',
      'app_metadata': {
        'provider': 'apple',
        'providers': ['apple'],
      },
      'user_metadata': {
        'email': _relayEmail,
        'email_verified': true,
        'is_private_email': true,
        'iss': 'https://appleid.apple.com',
        'sub': '001234.apple.subject',
        'provider_id': '001234.apple.subject',
      },
      'created_at': '2026-11-30T09:59:00Z',
    };

Map<String, Object?> _sessionJson({Map<String, Object?>? user}) {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return {
    'access_token': '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
        '${_b64({
          'sub': _uid,
          'session_id': _s1,
          'exp': now + 3600,
          'iat': now,
          'role': 'authenticated',
          'aud': 'authenticated',
          'amr': [
            {'method': 'oauth', 'timestamp': now},
          ],
        })}.sig',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': now + 3600,
    'refresh_token': 'refresh-secret',
    'user': user ?? _appleUserJson(),
  };
}

class _Reply {
  const _Reply(this.status, this.body);
  final int status;
  final Object? body;
}

_Reply _authError(int status, String code) => _Reply(
      status,
      {'code': status, 'error_code': code, 'msg': 'raw-server-text $code'},
    );

/// Records every request; each endpoint answers what the test sets.
class _Net extends http.BaseClient {
  _Reply token = _Reply(200, _sessionJson());
  _Reply claim = const _Reply(200, true);
  bool tokenUnreachable = false;

  /// The profile name write: its answer, and what it does to the profile.
  int profileWriteStatus = 200;
  void Function(String name)? onProfileWrite;

  final List<http.Request> requests = [];

  Iterable<String> get paths => requests.map((r) => r.url.path);

  Iterable<http.Request> get tokenRequests =>
      requests.where((r) => r.url.path.endsWith('/auth/v1/token'));

  Iterable<http.Request> get profileWrites => requests.where(
      (r) => r.url.path.endsWith('/rest/v1/profiles') && r.method == 'PATCH');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final r = request as http.Request;
    requests.add(r);
    final path = r.url.path;
    _Reply reply;
    if (path.endsWith('/auth/v1/token')) {
      if (tokenUnreachable) {
        throw const SocketException('test transport: unreachable');
      }
      reply = token;
    } else if (path.endsWith('/rpc/claim_current_app_session')) {
      reply = claim;
    } else if (path.endsWith('/rpc/is_current_app_session')) {
      reply = const _Reply(200, true);
    } else if (path.endsWith('/auth/v1/logout')) {
      reply = const _Reply(204, null);
    } else if (path.endsWith('/rest/v1/profiles') && r.method == 'PATCH') {
      final name = (jsonDecode(r.body) as Map<String, dynamic>)['name'];
      if (profileWriteStatus == 200) {
        onProfileWrite?.call(name as String);
        reply = _Reply(200, {'name': name});
      } else {
        reply = _Reply(profileWriteStatus,
            {'code': 'XX000', 'message': 'raw-server-text write failed'});
      }
    } else {
      reply = const _Reply(200, <String, Object?>{});
    }
    final text = reply.body == null ? '' : jsonEncode(reply.body);
    return http.StreamedResponse(
      Stream.value(utf8.encode(text)),
      reply.status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _NoSocket {
  Never call(String url, Map<String, String> headers) =>
      throw const SocketException('test transport: no WebSocket is opened');
}

sb.SupabaseClient _client(_Net net) => sb.SupabaseClient(
      'http://127.0.0.1:9',
      'publishable-test-key',
      httpClient: net,
      authOptions: const sb.AuthClientOptions(autoRefreshToken: false),
      realtimeClientOptions:
          sb.RealtimeClientOptions(transport: _NoSocket().call),
    );

UserModel _profile({String name = 'Profile Name', bool verified = true}) =>
    UserModel(
      uid: _uid,
      name: name,
      email: _relayEmail,
      createdAt: DateTime(2026, 11, 30),
      isEmailVerified: verified,
      isPhoneVerified: false,
      subscription:
          UserSubscription(plan: 'test', isActive: false, features: const []),
      preferences: const {},
    );

class _Profiles implements UserRepository {
  UserModel? profile;
  bool readFails = false;

  @override
  Future<UserModel?> getUserById(String uid) async {
    if (readFails) throw StateError('test: profile read failed');
    return profile?.uid == uid ? profile : null;
  }

  @override
  Stream<UserModel?> getUserStream(String uid) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryStore implements OfflinePassStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// An Apple token source that answers what the test sets.
class _FakeTokens implements AppleIdTokenSource {
  bool configured = true;
  AppleIdTokens? tokens = const AppleIdTokens(
    idToken: 'apple-id-token',
    nonce: 'raw-nonce',
    givenName: 'Given',
    familyName: 'Family',
  );
  Object? error;
  int calls = 0;

  @override
  bool get isConfigured => configured;

  @override
  Future<AppleIdTokens?> obtain() async {
    calls++;
    if (error != null) throw error!;
    return tokens;
  }
}

class _Repo {
  _Repo._(this.net, this.client, this.profiles, this.apple, this.repo,
      this.identities, this.sub);

  final _Net net;
  final sb.SupabaseClient client;
  final _Profiles profiles;
  final _FakeTokens apple;
  final SupabaseAuthRepository repo;
  final List<UserModel?> identities;
  final StreamSubscription<UserModel?> sub;

  static Future<_Repo> start({_Net? net, _FakeTokens? apple}) async {
    final n = net ?? _Net();
    final a = apple ?? _FakeTokens();
    final client = _client(n);
    final profiles = _Profiles();
    n.onProfileWrite ??= (name) => profiles.profile =
        profiles.profile == null ? null : _profile(name: name);
    final repo = SupabaseAuthRepository(
      userRepository: profiles,
      client: client,
      appleIdTokens: a,
    );
    final identities = <UserModel?>[];
    final sub = repo.authStateChanges.listen(identities.add, onError: (_) {});
    await pumpEventQueue(times: 40);
    return _Repo._(n, client, profiles, a, repo, identities, sub);
  }

  Iterable<UserModel> get published => identities.whereType<UserModel>();

  Future<void> dispose() async {
    await sub.cancel();
    await repo.dispose();
  }
}

Future<AuthFailure> _failureOf(Future<Object?> Function() body) async {
  try {
    await body();
  } on AuthFailure catch (failure) {
    return failure;
  }
  fail('expected an AuthFailure');
}

// ---------------------------------------------------------------------------
// B. Plugin fakes
// ---------------------------------------------------------------------------

/// An unsigned JWT with [claims]: the adapter only reads the `nonce` claim,
/// Supabase Auth verifies the signature.
String _jwt(Map<String, Object?> claims) =>
    '${_b64({'alg': 'RS256', 'typ': 'JWT'})}.${_b64(claims)}.signature';

/// The system's Sign in with Apple. Like AuthenticationServices, it puts the
/// nonce of the request, unchanged, into the ID token it issues.
class _FakeApple {
  final List<({List<AppleIDAuthorizationScopes> scopes, String nonce})>
      requests = [];
  Object? error;
  String? givenName = 'Given';
  String? familyName = 'Family';

  /// The ID token for the nonce of the request.
  String? Function(String nonce) token = (nonce) => _jwt({
        'iss': 'https://appleid.apple.com',
        'aud': 'com.nmodigital.brokerwallet',
        'sub': '001234.apple.subject',
        'nonce': nonce,
      });

  Future<AuthorizationCredentialAppleID> call({
    required List<AppleIDAuthorizationScopes> scopes,
    required String nonce,
  }) async {
    requests.add((scopes: scopes, nonce: nonce));
    if (error != null) throw error!;
    return AuthorizationCredentialAppleID(
      userIdentifier: '001234.apple.subject',
      givenName: givenName,
      familyName: familyName,
      authorizationCode: 'authorization-code',
      email: null,
      identityToken: token(nonce),
      state: null,
    );
  }
}

PluginAppleIdTokenSource _adapter(
  _FakeApple apple, {
  bool iosEnabled = true,
  TargetPlatform platform = TargetPlatform.iOS,
  AppleSignInNonce Function()? newNonce,
}) =>
    PluginAppleIdTokenSource(
      iosEnabled: iosEnabled,
      platform: platform,
      requestCredential: apple.call,
      newNonce: newNonce,
    );

String _sha256Hex(String value) =>
    crypto.sha256.convert(utf8.encode(value)).toString();

Future<AppleTokenFailure> _tokenFailureOf(
    Future<Object?> Function() body) async {
  try {
    await body();
  } on AppleTokenException catch (e) {
    return e.reason;
  }
  fail('expected an AppleTokenException');
}

// ---------------------------------------------------------------------------
// C. View model harness
// ---------------------------------------------------------------------------

/// An auth repository that can sign in with Apple and with Google. Publishing
/// the identity stands for the real repository's "the claim succeeded".
class _SocialAuth implements AuthRepository, AppleSignInCapability {
  final StreamController<UserModel?> _events =
      StreamController<UserModel?>.broadcast();
  UserModel? _current;

  UserModel user = _profile();
  Object? error;
  Completer<void>? gate;
  int appleCalls = 0;
  int googleCalls = 0;

  @override
  bool isAppleSignInAvailable = true;

  @override
  Stream<UserModel?> get authStateChanges async* {
    yield _current;
    yield* _events.stream;
  }

  @override
  UserModel? get currentUser => _current;

  @override
  String? get currentUserId => _current?.uid;

  Future<UserModel> _signIn() async {
    if (gate != null) await gate!.future;
    if (error != null) throw error!;
    _current = user;
    _events.add(user);
    return user;
  }

  @override
  Future<UserModel> signInWithApple() {
    appleCalls++;
    return _signIn();
  }

  @override
  Future<UserModel> signInWithGoogle() {
    googleCalls++;
    return _signIn();
  }

  Future<void> close() => _events.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An auth repository whose backend has no Sign in with Apple.
class _NoAppleAuth implements AuthRepository {
  @override
  Stream<UserModel?> get authStateChanges => const Stream<UserModel?>.empty();

  @override
  UserModel? get currentUser => null;

  @override
  String? get currentUserId => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _read(String path) => File(path).readAsStringSync();

Map<String, dynamic> _arb(String language) => json.decode(
      _read('lib/src/common/localization/app_$language.arb'),
    ) as Map<String, dynamic>;

Widget _withQuietAuth(Widget child) => ChangeNotifierProvider<AuthViewModel>(
      create: (_) => AuthViewModel(
        authRepository: QuietAuthRepository(),
        userRepository: QuietUserRepository(),
        autoInitialize: false,
      ),
      child: child,
    );

Finder _buttonWith(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(OutlinedButton),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await prepareResponsiveAssets();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await PasswordRecoveryStateStore.forget();
    OfflinePassLifecycle.debugShared =
        OfflinePassLifecycle(OfflineSessionLease(store: _MemoryStore()));
  });
  tearDown(() => OfflinePassLifecycle.debugShared = null);

  group('A. Repository', () {
    test('A1 an unconfigured build never opens Apple or the network', () async {
      final apple = _FakeTokens()..configured = false;
      final r = await _Repo.start(apple: apple);
      expect(r.repo.isAppleSignInAvailable, isFalse);
      final failure = await _failureOf(() => r.repo.signInWithApple());

      expect(failure.code, AuthFailureCode.providerUnavailable);
      expect(apple.calls, 0);
      expect(r.net.tokenRequests, isEmpty);
      await r.dispose();
    });

    test('A2 closing Apple\'s sheet is a cancel, not a sign-in', () async {
      final apple = _FakeTokens()..tokens = null;
      final r = await _Repo.start(apple: apple);
      final failure = await _failureOf(() => r.repo.signInWithApple());
      await pumpEventQueue(times: 40);

      expect(failure.code, AuthFailureCode.cancelled);
      expect(r.net.tokenRequests, isEmpty);
      expect(r.published, isEmpty);
      expect(r.client.auth.currentSession, isNull);
      await r.dispose();
    });

    test('A3 the ID token goes to Supabase and is claimed before any access',
        () async {
      final r = await _Repo.start();
      r.profiles.profile = _profile(name: 'Profile Name');
      expect(r.repo.isAppleSignInAvailable, isTrue);
      final user = await r.repo.signInWithApple();
      await pumpEventQueue(times: 40);

      final request = r.net.tokenRequests.single;
      expect(request.url.queryParameters['grant_type'], 'id_token');
      final body = jsonDecode(request.body) as Map<String, Object?>;
      expect(body['provider'], 'apple');
      expect(body['id_token'], 'apple-id-token');
      expect(body['nonce'], 'raw-nonce',
          reason: 'the raw nonce: Supabase hashes it and compares the token');
      expect(body['access_token'], isNull);

      final paths = r.net.paths.toList();
      final tokenAt = paths.indexWhere((p) => p.endsWith('/auth/v1/token'));
      final claimAt =
          paths.indexWhere((p) => p.endsWith('/rpc/claim_current_app_session'));
      expect(claimAt, greaterThan(tokenAt));

      expect(user.uid, _uid);
      expect(user.name, 'Profile Name',
          reason: 'an account that has a name keeps it');
      expect(r.net.profileWrites, isEmpty);
      expect(r.published.map((u) => u.uid), contains(_uid));
      expect(r.client.auth.currentSession, isNotNull);
      await r.dispose();
    });

    test('A4 the name Apple shares fills an empty profile after the claim',
        () async {
      final r = await _Repo.start();
      // A new account: the database made the profile from the ID token,
      // which carries no name.
      r.profiles.profile = _profile(name: '');
      final user = await r.repo.signInWithApple();

      final write = r.net.profileWrites.single;
      expect(jsonDecode(write.body), {'name': 'Given Family'});
      expect(write.url.queryParameters['id'], 'eq.$_uid',
          reason: 'only the account this sign-in authorized');
      final paths = r.net.paths.toList();
      expect(
          paths.indexWhere((p) => p.endsWith('/rest/v1/profiles')),
          greaterThan(paths
              .indexWhere((p) => p.endsWith('/rpc/claim_current_app_session'))),
          reason: 'nothing is written before the device check allows access');
      expect(user.name, 'Given Family');
      expect(user.email, _relayEmail,
          reason: 'the private relay address is the account email');
      await r.dispose();
    });

    test('A5 no name from Apple, or no readable profile, writes nothing',
        () async {
      final noName = _FakeTokens()
        ..tokens = const AppleIdTokens(idToken: 'apple-id-token', nonce: 'n');
      var r = await _Repo.start(apple: noName);
      r.profiles.profile = _profile(name: '');
      var user = await r.repo.signInWithApple();
      expect(r.net.profileWrites, isEmpty);
      expect(user.name, '');
      await r.dispose();

      // A profile that cannot be read is never overwritten blind.
      r = await _Repo.start();
      r.profiles.readFails = true;
      user = await r.repo.signInWithApple();
      expect(r.net.profileWrites, isEmpty);
      expect(user.uid, _uid);
      await r.dispose();
    });

    test('A6 a name that cannot be saved does not undo the sign-in', () async {
      final net = _Net()..profileWriteStatus = 500;
      final r = await _Repo.start(net: net);
      r.profiles.profile = _profile(name: '');
      final user = await r.repo.signInWithApple();
      await pumpEventQueue(times: 40);

      expect(r.net.profileWrites, hasLength(1));
      expect(user.uid, _uid);
      expect(user.name, '');
      expect(r.published.map((u) => u.uid), contains(_uid));
      expect(r.client.auth.currentSession, isNotNull);
      await r.dispose();
    });

    test(
        'A7 a refused claim ends the session, publishes nobody, writes '
        'nothing', () async {
      final net = _Net()
        ..claim = const _Reply(500, {'code': '500', 'message': 'boom'});
      final r = await _Repo.start(net: net);
      r.profiles.profile = _profile(name: '');
      final failure = await _failureOf(() => r.repo.signInWithApple());
      await pumpEventQueue(times: 40);

      expect(failure.code, AuthFailureCode.appSessionUnavailable);
      expect(r.published, isEmpty, reason: 'no access without the claim');
      expect(r.client.auth.currentSession, isNull);
      expect(r.net.profileWrites, isEmpty);
      await r.dispose();
    });

    test('A8 a superseded claim is reported as an expired session', () async {
      final net = _Net()
        ..claim = const _Reply(
            403, {'code': '42501', 'message': 'session_superseded'});
      final r = await _Repo.start(net: net);
      final failure = await _failureOf(() => r.repo.signInWithApple());
      await pumpEventQueue(times: 40);

      expect(failure.code, AuthFailureCode.sessionExpired);
      expect(r.published, isEmpty);
      await r.dispose();
    });

    test('A9 every Supabase refusal maps to a fixed outcome without its text',
        () async {
      final cases = <_Reply, AuthFailureCode>{
        _authError(400, 'provider_disabled'):
            AuthFailureCode.providerUnavailable,
        _authError(422, 'signup_disabled'): AuthFailureCode.operationNotAllowed,
        _authError(400, 'user_banned'): AuthFailureCode.userDisabled,
        _authError(429, 'over_request_rate_limit'):
            AuthFailureCode.tooManyRequests,
        _authError(400, 'captcha_failed'): AuthFailureCode.captchaFailed,
        // The bundle ID is not among the Apple provider's client IDs.
        const _Reply(400, {
          'error': 'invalid request',
          'error_description': 'raw-server-text Unacceptable audience',
        }): AuthFailureCode.unknown,
        // Supabase's nonce check refused the token (fails closed, no code).
        const _Reply(400, {
          'error': 'invalid nonce',
          'error_description': 'raw-server-text Nonces mismatch',
        }): AuthFailureCode.unknown,
        const _Reply(500, {
          'code': 500,
          'msg': 'raw-server-text Database error saving new user',
        }): AuthFailureCode.unknown,
      };
      for (final entry in cases.entries) {
        final net = _Net()..token = entry.key;
        final r = await _Repo.start(net: net);
        final failure = await _failureOf(() => r.repo.signInWithApple());
        await pumpEventQueue(times: 40);

        expect(failure.code, entry.value, reason: '${entry.key.body}');
        expect(failure.message, isNot(contains('raw-server-text')));
        expect(failure.message, isNot(contains('Google')));
        expect(failure.originalException, isNull);
        expect(r.published, isEmpty);
        expect(r.client.auth.currentSession, isNull);
        await r.dispose();
      }
    });

    test('A10 no connection to Supabase is a network failure', () async {
      final net = _Net()..tokenUnreachable = true;
      final r = await _Repo.start(net: net);
      final failure = await _failureOf(() => r.repo.signInWithApple());
      expect(failure.code, AuthFailureCode.network);
      await r.dispose();
    });

    test('A11 an answer without a session is never a sign-in', () async {
      final net = _Net()..token = _Reply(200, {'user': _appleUserJson()});
      final r = await _Repo.start(net: net);
      final failure = await _failureOf(() => r.repo.signInWithApple());
      await pumpEventQueue(times: 40);

      expect(failure.code, AuthFailureCode.unknown);
      expect(r.published, isEmpty);
      expect(r.net.paths.where((p) => p.endsWith('claim_current_app_session')),
          isEmpty);
      await r.dispose();
    });

    test('A12 an Apple failure maps to its outcome and reaches no server',
        () async {
      final cases = <Object, AuthFailureCode>{
        const AppleTokenException(AppleTokenFailure.failed):
            AuthFailureCode.unknown,
        const AppleTokenException(AppleTokenFailure.notConfigured):
            AuthFailureCode.providerUnavailable,
        StateError('test: unexpected'): AuthFailureCode.unknown,
      };
      for (final entry in cases.entries) {
        final apple = _FakeTokens()..error = entry.key;
        final r = await _Repo.start(apple: apple);
        final failure = await _failureOf(() => r.repo.signInWithApple());
        expect(failure.code, entry.value, reason: '${entry.key}');
        expect(r.net.tokenRequests, isEmpty);
        await r.dispose();
      }
    });

    test('A13 the default Apple source stays off outside an iOS build',
        () async {
      // No APPLE_SIGN_IN_IOS in a test build, and the host is not iOS: the
      // real adapter is created and refuses before touching the plugin.
      final repo = SupabaseAuthRepository(
        userRepository: _Profiles(),
        client: _client(_Net()),
      );
      expect(repo.isAppleSignInAvailable, isFalse);
      expect(appleSignInOf(repo), same(repo));
      final failure = await _failureOf(() => repo.signInWithApple());
      expect(failure.code, AuthFailureCode.providerUnavailable);
      await repo.dispose();
    });

    test('A14 the shared mapping still names Google for Google', () {
      final failure = AuthFailure.fromSupabaseGoogleSignIn(
          const sb.AuthException('x', code: 'provider_disabled'));
      expect(failure.code, AuthFailureCode.providerUnavailable);
      expect(failure.message, 'Google sign-in is not enabled.');
      final apple = AuthFailure.fromSupabaseAppleSignIn(
          const sb.AuthException('x', code: 'provider_disabled'));
      expect(apple.message, 'Apple sign-in is not enabled.');
    });
  });

  group('B. sign_in_with_apple adapter', () {
    test('B1 only an iOS build with the flag is configured', () async {
      final apple = _FakeApple();
      for (final source in [
        _adapter(apple, iosEnabled: false),
        _adapter(apple, platform: TargetPlatform.android),
        _adapter(apple, platform: TargetPlatform.macOS),
        _adapter(apple, platform: TargetPlatform.windows),
      ]) {
        expect(source.isConfigured, isFalse);
        expect(await _tokenFailureOf(source.obtain),
            AppleTokenFailure.notConfigured);
      }
      expect(apple.requests, isEmpty, reason: 'Apple is never asked');
      expect(_adapter(apple).isConfigured, isTrue);
    });

    test('B2 asks for email and name with the hash of a fresh nonce', () async {
      final apple = _FakeApple();
      final tokens = (await _adapter(apple).obtain())!;

      final request = apple.requests.single;
      expect(request.scopes, [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ]);
      expect(request.nonce, _sha256Hex(tokens.nonce),
          reason: 'Apple gets the hash; the raw value is kept for Supabase');
      expect(request.nonce, isNot(tokens.nonce));
      expect(
          PluginAppleIdTokenSource.nonceClaimOf(tokens.idToken), request.nonce);
      expect(tokens.fullName, 'Given Family');
    });

    test('B3 every attempt has its own nonce', () async {
      final apple = _FakeApple();
      final source = _adapter(apple);
      final first = (await source.obtain())!;
      final second = (await source.obtain())!;

      expect(first.nonce, isNot(second.nonce));
      expect(apple.requests[0].nonce, isNot(apple.requests[1].nonce));
      // 32 random bytes, base64url without padding.
      expect(first.nonce, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
    });

    test('B4 closing the sheet returns null', () async {
      final apple = _FakeApple()
        ..error = const SignInWithAppleAuthorizationException(
          code: AuthorizationErrorCode.canceled,
          message: 'raw-plugin-text',
        );
      expect(await _adapter(apple).obtain(), isNull);
    });

    test('B5 every other plugin error is a failure', () async {
      final cases = <Object, AppleTokenFailure>{
        for (final code in AuthorizationErrorCode.values)
          if (code != AuthorizationErrorCode.canceled)
            SignInWithAppleAuthorizationException(
              code: code,
              message: 'raw-plugin-text',
            ): AppleTokenFailure.failed,
        const SignInWithAppleCredentialsException(message: 'raw'):
            AppleTokenFailure.failed,
        const SignInWithAppleNotSupportedException(message: 'raw'):
            AppleTokenFailure.notConfigured,
        StateError('raw'): AppleTokenFailure.failed,
      };
      for (final entry in cases.entries) {
        final apple = _FakeApple()..error = entry.key;
        expect(await _tokenFailureOf(_adapter(apple).obtain), entry.value,
            reason: '${entry.key}');
      }
    });

    test('B6 a token without this attempt\'s nonce never leaves the adapter',
        () async {
      final tokens = <String? Function(String)>[
        (_) => null,
        (_) => '',
        (_) => 'not-a-jwt',
        (_) => _jwt({'sub': 'apple-1'}),
        (nonce) => _jwt({'sub': 'apple-1', 'nonce': '${nonce}x'}),
        // The raw nonce instead of its hash.
        (_) => _jwt({'sub': 'apple-1', 'nonce': 'raw'}),
        (_) => 'a.${base64Url.encode(utf8.encode('{not json'))}.c',
      ];
      for (final token in tokens) {
        final apple = _FakeApple()..token = token;
        final source = _adapter(apple, newNonce: _fixedNonce);
        expect(await _tokenFailureOf(source.obtain), AppleTokenFailure.failed);
      }
    });

    test('B7 the nonce hash is the one Supabase Auth computes', () {
      final nonce = AppleSignInNonce.generate();
      expect(nonce.hashed, _sha256Hex(nonce.raw));
      expect(nonce.hashed, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(AppleSignInNonce.hash('abc'),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect('$nonce', isNot(contains(nonce.raw)));
      expect('$nonce', isNot(contains(nonce.hashed)));
    });

    test('B8 the shared name: trimmed parts, nothing when Apple sent none', () {
      AppleIdTokens t(String? given, String? family) => AppleIdTokens(
          idToken: 'id', nonce: 'n', givenName: given, familyName: family);
      expect(t(' Sara ', ' Al Mansoori ').fullName, 'Sara Al Mansoori');
      expect(t('Sara', null).fullName, 'Sara');
      expect(t(null, 'Ali').fullName, 'Ali');
      expect(t('  ', '').fullName, isNull);
      expect(t(null, null).fullName, isNull);
      expect('${t('Sara', 'Ali')}', 'AppleIdTokens(redacted)');
    });
  });

  group('C. Screen flow', () {
    Future<(AuthViewModel, _SocialAuth)> start() async {
      final auth = _SocialAuth();
      final authVM =
          AuthViewModel(authRepository: auth, userRepository: _Profiles());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return (authVM, auth);
    }

    test('C1 a verified account goes Home and the operation ends', () async {
      final (authVM, auth) = await start();
      expect(authVM.isAppleSignInAvailable, isTrue);
      final result = await AppleSignInFlow.run(authVM);

      expect(result.outcome, AppleSignInOutcome.home);
      expect(auth.appleCalls, 1);
      expect(authVM.isLoading, isFalse);
      authVM.dispose();
      await auth.close();
    });

    test('C2 an unconfirmed email goes to email verification', () async {
      final (authVM, auth) = await start();
      auth.user = _profile(verified: false);
      final result = await AppleSignInFlow.run(authVM);

      expect(result.outcome, AppleSignInOutcome.emailVerification);
      expect(result.email, _relayEmail);
      authVM.dispose();
      await auth.close();
    });

    test('C3 a cancel says nothing; failures name a localized message',
        () async {
      final (authVM, auth) = await start();
      final cases = <AuthFailureCode, String?>{
        AuthFailureCode.cancelled: null,
        AuthFailureCode.providerUnavailable: 'appleSignInUnavailable',
        AuthFailureCode.network: 'appleSignInNetworkError',
        AuthFailureCode.tooManyRequests: 'authTooManyRequests',
        AuthFailureCode.appSessionUnavailable: 'appSessionCheckFailed',
        AuthFailureCode.sessionExpired: 'authSessionExpired',
        AuthFailureCode.userDisabled: 'appleSignInFailed',
        AuthFailureCode.operationNotAllowed: 'appleSignInFailed',
        AuthFailureCode.unknown: 'appleSignInFailed',
      };
      for (final entry in cases.entries) {
        auth.error = AuthFailure(code: entry.key, message: 'raw');
        final result = await AppleSignInFlow.run(authVM);
        expect(
          result.outcome,
          entry.value == null
              ? AppleSignInOutcome.silent
              : AppleSignInOutcome.failed,
          reason: entry.key.name,
        );
        expect(result.errorKey, entry.value, reason: entry.key.name);
        expect(authVM.isLoading, isFalse);
      }
      // Anything that is not an AuthFailure is a plain failure too.
      auth.error = StateError('raw-plugin-text');
      final result = await AppleSignInFlow.run(authVM);
      expect(result.errorKey, 'appleSignInFailed');
      expect(authVM.isLoading, isFalse);
      authVM.dispose();
      await auth.close();
    });

    test('C4 a backend without Sign in with Apple reports it unavailable',
        () async {
      final authVM = AuthViewModel(
        authRepository: _NoAppleAuth(),
        userRepository: _Profiles(),
        autoInitialize: false,
      );
      expect(authVM.isAppleSignInAvailable, isFalse);
      final result = await AppleSignInFlow.run(authVM);
      expect(result.outcome, AppleSignInOutcome.failed);
      expect(result.errorKey, 'appleSignInUnavailable');
      authVM.dispose();
    });

    Future<(AuthViewModel, _SocialAuth, BuildContext)> pumpAuth(
        WidgetTester tester) async {
      final auth = _SocialAuth()
        ..gate = Completer<void>()
        ..error =
            const AuthFailure(code: AuthFailureCode.cancelled, message: 'x');
      final authVM = AuthViewModel(
        authRepository: auth,
        userRepository: _Profiles(),
        autoInitialize: false,
      );
      late BuildContext context;
      await tester.pumpWidget(ChangeNotifierProvider<AuthViewModel>.value(
        value: authVM,
        child: Builder(builder: (c) {
          context = c;
          return const SizedBox();
        }),
      ));
      return (authVM, auth, context);
    }

    testWidgets('C5 Login: while Apple runs, nothing else starts',
        (tester) async {
      final (authVM, auth, context) = await pumpAuth(tester);
      final vm =
          SignInViewModel(phoneAuthEnabled: false, appleSignInAvailable: true);

      final first = vm.signInWithApple(context);
      await tester.pump();
      expect(vm.isAppleSignInInProgress, isTrue);

      // Second taps, not awaited: without the guard they would wait on the
      // same gate, so the counts below are what prove they were refused.
      final again = vm.signInWithApple(context);
      final google = vm.signInWithGoogle(context);
      await vm.signIn(context); // the email button
      await tester.pump();
      expect(auth.appleCalls, 1);
      expect(auth.googleCalls, 0);
      expect(vm.emailError, isNull,
          reason: 'the email sign-in did not start while Apple runs');

      auth.gate!.complete();
      await first;
      await again;
      await google;
      await tester.pump();
      expect(vm.isAppleSignInInProgress, isFalse);
      expect(vm.isLoading, isFalse);

      vm.dispose();
      authVM.dispose();
      await auth.close();
    });

    testWidgets('C6 Login: while Google runs, Apple does not start',
        (tester) async {
      final (authVM, auth, context) = await pumpAuth(tester);
      final vm =
          SignInViewModel(phoneAuthEnabled: false, appleSignInAvailable: true);

      final google = vm.signInWithGoogle(context);
      await tester.pump();
      expect(vm.isGoogleSignInInProgress, isTrue);
      final apple = vm.signInWithApple(context);
      await tester.pump();
      expect(auth.googleCalls, 1);
      expect(auth.appleCalls, 0);
      expect(vm.isAppleSignInInProgress, isFalse);

      auth.gate!.complete();
      await google;
      await apple;
      vm.dispose();
      authVM.dispose();
      await auth.close();
    });

    testWidgets('C7 Sign-up: one sign-in at a time, and the same Apple flow',
        (tester) async {
      final (authVM, auth, context) = await pumpAuth(tester);
      final vm =
          SignUpViewModel(phoneAuthEnabled: false, appleSignInAvailable: true)
            ..setTermsAccepted(true);

      final first = vm.signUpWithApple(context);
      await tester.pump();
      expect(vm.isAppleSignInInProgress, isTrue);
      final again = vm.signUpWithApple(context);
      final google = vm.signUpWithGoogle(context);
      await tester.pump();
      expect(auth.appleCalls, 1);
      expect(auth.googleCalls, 0);

      auth.gate!.complete();
      await first;
      await again;
      await google;
      await tester.pump();
      expect(vm.isAppleSignInInProgress, isFalse);

      vm.dispose();
      authVM.dispose();
      await auth.close();
    });

    testWidgets('C8 a screen that does not offer Apple never starts it',
        (tester) async {
      final (authVM, auth, context) = await pumpAuth(tester);
      final login =
          SignInViewModel(phoneAuthEnabled: false, appleSignInAvailable: false);
      final signUp =
          SignUpViewModel(phoneAuthEnabled: false, appleSignInAvailable: false);
      await login.signInWithApple(context);
      await signUp.signUpWithApple(context);
      expect(auth.appleCalls, 0);
      expect(login.isAppleSignInAvailable, isFalse);
      final byDefault = SignInViewModel(phoneAuthEnabled: false);
      expect(byDefault.isAppleSignInAvailable, isFalse,
          reason: 'off by default: no APPLE_SIGN_IN_IOS in a test build');
      byDefault.dispose();

      login.dispose();
      signUp.dispose();
      authVM.dispose();
      auth.gate!.complete();
      await auth.close();
    });
  });

  group('D. Screens', () {
    const light = ResponsiveCase(Size(393, 852));
    const dark = ResponsiveCase(Size(393, 852), dark: true);
    const arabicNarrow = ResponsiveCase(Size(280, 600),
        locale: Locale('ar'), dark: true, textScale: 2);

    testWidgets('D1 no Apple button unless the build offers it',
        (tester) async {
      await pumpResponsive(tester, light,
          home: _withQuietAuth(const SignInView()));
      expect(find.text('Continue with Apple'), findsNothing);
      expect(
          find.byType(CustomPaint).evaluate().where((e) {
            final painter = (e.widget as CustomPaint).painter;
            return painter is AppleLogoPainter;
          }),
          isEmpty);

      await pumpResponsive(tester, light,
          home: _withQuietAuth(const SignUpView()));
      expect(find.text('Continue with Apple'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final (name, screen) in [
      ('Login', const SignInView(appleSignInAvailable: true)),
      ('Sign-up', const SignUpView(appleSignInAvailable: true)),
    ]) {
      for (final scenario in [light, dark]) {
        testWidgets(
            'D2 $name: Apple below Google, same size, one colour '
            '$scenario', (tester) async {
          await pumpResponsive(tester, scenario, home: _withQuietAuth(screen));
          final google = _buttonWith('Continue with Google');
          final apple = _buttonWith('Continue with Apple');
          expect(google, findsOneWidget);
          expect(apple, findsOneWidget);

          final googleRect = tester.getRect(google);
          final appleRect = tester.getRect(apple);
          expect(appleRect.size, within(distance: 0.01, from: googleRect.size));
          expect(appleRect.top, greaterThan(googleRect.bottom));

          final context = tester.element(apple);
          final onSurface = Theme.of(context).colorScheme.onSurface;
          final button = tester.widget<OutlinedButton>(apple);
          expect(button.onPressed, isNotNull);
          expect(button.style!.foregroundColor!.resolve(<WidgetState>{}),
              onSurface);
          final logo = tester
              .widgetList<CustomPaint>(find.descendant(
                of: apple,
                matching: find.byType(CustomPaint),
              ))
              .map((w) => w.painter)
              .whereType<AppleLogoPainter>()
              .single;
          expect(logo.color, onSurface,
              reason: 'the logo and the title share one colour');
          expectNoLayoutException(tester, scenario);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }

      testWidgets('D3 $name: Arabic, dark, narrow, large text', (tester) async {
        await pumpResponsive(tester, arabicNarrow,
            home: _withQuietAuth(screen));
        final apple = _buttonWith('المتابعة باستخدام Apple');
        expect(apple, findsOneWidget);
        await tester.ensureVisible(apple);
        await tester.pump();
        final rect = tester.getRect(apple);
        expect(rect.width, greaterThan(0));
        expect(rect.right, lessThanOrEqualTo(arabicNarrow.size.width + 0.5));
        expectNoLayoutException(tester, arabicNarrow);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });

  group('E. Guards', () {
    test('E1 every Apple message exists in English and Arabic', () {
      final en = _arb('en');
      final ar = _arb('ar');
      final keys = <String>{
        for (final code in AuthFailureCode.values)
          AppleSignInFlow.errorKeyFor(code),
        'appleSignInFailed',
        'continueWithApple',
      };
      for (final key in keys) {
        expect(en[key], isA<String>(), reason: 'en: $key');
        expect(ar[key], isA<String>(), reason: 'ar: $key');
        expect(ar[key], isNot(en[key]), reason: 'ar: $key must be translated');
      }
      expect(en['continueWithApple'], 'Continue with Apple',
          reason: 'one of the titles Apple\'s guidelines allow');
    });

    test('E2 no token, nonce, name, email or plugin text is ever logged', () {
      for (final path in [
        'lib/src/services/apple_id_token_source.dart',
        'lib/src/repositories/supabase_auth_repository.dart',
      ]) {
        final source = _read(path);
        final logs = RegExp(r'(debugPrint|print)\(([^;]*);', dotAll: true)
            .allMatches(source)
            .map((m) => m.group(2)!)
            .where((log) => log.contains('apple'))
            .toList();
        expect(logs, isNotEmpty, reason: path);
        for (final log in logs) {
          for (final secret in [
            'idToken',
            'identityToken',
            'authorizationCode',
            'credential',
            'email',
            'givenName',
            'familyName',
            'fullName',
            'name\'',
            'trimmed',
            'message',
            'nonce.',
            'raw',
            'hashed',
            r'$error',
            '{error}',
            r'$e',
          ]) {
            expect(log, isNot(contains(secret)), reason: '$path: $log');
          }
        }
      }
      final repository =
          _read('lib/src/repositories/supabase_auth_repository.dart');
      expect(repository, isNot(contains(r'$tokens')));
      expect(repository, isNot(contains('tokens.idToken}')));
      expect(repository, isNot(contains('tokens.nonce}')));
    });

    test('E3 sign_in_with_apple is on 8.2.x', () {
      expect(_read('pubspec.yaml'), contains('sign_in_with_apple: ^8.2.0'));
      final lock = _read('pubspec.lock');
      final entry = RegExp(
        r'  sign_in_with_apple:\n(?:    .*\n)*?    version: "([^"]+)"',
      ).firstMatch(lock.replaceAll('\r\n', '\n'));
      expect(entry?.group(1), startsWith('8.2.'));
    });

    test('E4 the app carries the Sign in with Apple entitlement', () {
      final entitlements = _read('ios/Runner/Runner.entitlements');
      final key = RegExp(
        r'<key>com\.apple\.developer\.applesignin</key>\s*<array>\s*'
        r'<string>Default</string>\s*</array>',
      );
      expect(key.hasMatch(entitlements), isTrue);
      expect(entitlements, contains('<key>aps-environment</key>'),
          reason: 'push stays');
      final project = _read('ios/Runner.xcodeproj/project.pbxproj');
      expect(
        'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;'
            .allMatches(project)
            .length,
        3,
        reason: 'Debug, Release and Profile all sign with it',
      );
    });

    test('E5 the build switch is off by default', () {
      expect(SupabaseConfig.appleSignInIos, isFalse);
      expect(appleSignInOfferedOnThisBuild, isFalse);
      expect(PluginAppleIdTokenSource().isConfigured, isFalse);
    });

    test('E6 the Apple sign-in sends the raw nonce with the token, once', () {
      final repository =
          _read('lib/src/repositories/supabase_auth_repository.dart');
      expect('OAuthProvider.apple'.allMatches(repository).length, 1);
      final call = RegExp(
        r'signInWithIdToken\(\s*provider: OAuthProvider\.apple,\s*'
        r'idToken: tokens\.idToken,\s*nonce: tokens\.nonce,\s*\)',
      );
      expect(call.hasMatch(repository), isTrue);
    });
  });
}

AppleSignInNonce _fixedNonce() => _fixedNonceValue;
final AppleSignInNonce _fixedNonceValue = AppleSignInNonce.generate();
