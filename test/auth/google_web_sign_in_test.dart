// Google sign-in / sign-up in a browser (task 02A.3): Supabase Auth's Google
// OAuth flow with PKCE, a dedicated return address, and the same Single
// Active Device claim as every sign-in.
//
// A. Ownership of the return address: decided by the address alone; neither
//    Supabase's automatic exchange, the deep-link coordinator nor the web
//    start route may take it.
// B. What a return brings back: a one-time code (taken once), Google's own
//    refusal (silent), any other error (a fixed failure); the start screen;
//    the router decision (hold, divert, drop).
// C. The repository on a real SupabaseClient behind a recorded HTTP layer and
//    an in-memory PKCE store: the authorize address it opens, the verifier
//    kept in this browser, the code exchange, the claim before any access,
//    and every failure as a fixed outcome. No real network.
// D. The view model and the screen flow: start, finish once at startup, the
//    outcome recorded before the hold ends, the notice shown once.
// E. Guards on the wiring that tests cannot drive.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/app.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/data/models/user_model.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/supabase_auth_repository.dart';
import 'package:broker_wallet/src/repositories/user_repository.dart';
import 'package:broker_wallet/src/services/auth_callback_coordinator.dart';
import 'package:broker_wallet/src/services/google_web_sign_in.dart';
import 'package:broker_wallet/src/services/offline_pass_lifecycle.dart';
import 'package:broker_wallet/src/services/offline_session_lease.dart';
import 'package:broker_wallet/src/services/password_recovery_state_store.dart';
import 'package:broker_wallet/src/services/web_start_route.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/google_sign_in_flow.dart';
import 'package:broker_wallet/src/viewmodels/password_recovery_viewmodel.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _s1 = '11111111-1111-4111-8111-111111111111';
const _email = 'owner@example.com';
const _verifierKey = 'supabase.auth.token-code-verifier';
const _page = 'https://app.example.test:8443';

Uri _return(String query, {String? fragment}) =>
    Uri.parse('$_page${SupabaseConfig.googleWebCallbackPath}?$query'
        '${fragment == null ? '' : '#$fragment'}');

// ---------------------------------------------------------------------------
// C. Repository harness
// ---------------------------------------------------------------------------

String _b64(Map<String, Object?> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

Map<String, Object?> _googleUserJson() => {
      'id': _uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': _email,
      'email_confirmed_at': '2026-11-30T10:00:00Z',
      'phone': '',
      'app_metadata': {
        'provider': 'google',
        'providers': ['google'],
      },
      'user_metadata': {
        'full_name': 'Google Name',
        'name': 'Google Name',
        'email': _email,
        'email_verified': true,
        'iss': 'https://accounts.google.com',
      },
      'created_at': '2026-11-30T09:59:00Z',
    };

Map<String, Object?> _sessionJson() {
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
        })}.sig',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': now + 3600,
    'refresh_token': 'refresh-secret',
    'user': _googleUserJson(),
  };
}

class _Reply {
  const _Reply(this.status, this.body);
  final int status;
  final Object? body;
}

/// Records every request; each endpoint answers what the test sets.
class _Net extends http.BaseClient {
  _Reply token = _Reply(200, _sessionJson());
  _Reply claim = const _Reply(200, true);
  bool tokenUnreachable = false;
  final List<http.Request> requests = [];

  Iterable<String> get paths => requests.map((r) => r.url.path);

  Iterable<http.Request> get tokenRequests =>
      requests.where((r) => r.url.path.endsWith('/auth/v1/token'));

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

/// This browser's PKCE store (the app uses SharedPreferences, i.e. the
/// browser's local storage).
class _Pkce extends sb.GotrueAsyncStorage {
  final Map<String, String> items = {};

  @override
  Future<String?> getItem({required String key}) async => items[key];

  @override
  Future<void> setItem({required String key, required String value}) async =>
      items[key] = value;

  @override
  Future<void> removeItem({required String key}) async => items.remove(key);
}

UserModel _profile() => UserModel(
      uid: _uid,
      name: 'Profile Name',
      email: _email,
      createdAt: DateTime(2026, 11, 30),
      isEmailVerified: true,
      isPhoneVerified: false,
      subscription:
          UserSubscription(plan: 'test', isActive: false, features: const []),
      preferences: const {},
    );

class _Profiles implements UserRepository {
  UserModel? profile;

  @override
  Future<UserModel?> getUserById(String uid) async =>
      profile?.uid == uid ? profile : null;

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

class _Repo {
  _Repo._(this.net, this.pkce, this.client, this.repo, this.opened,
      this.identities, this.sub);

  final _Net net;
  final _Pkce pkce;
  final sb.SupabaseClient client;
  final SupabaseAuthRepository repo;
  final List<Uri> opened;
  final List<UserModel?> identities;
  final StreamSubscription<UserModel?> sub;

  static Future<_Repo> start({
    _Net? net,
    bool available = true,
    String page = '$_page/sign-up?from=x#top',
    Future<bool> Function(Uri page)? open,
  }) async {
    final n = net ?? _Net();
    final pkce = _Pkce();
    final client = sb.SupabaseClient(
      'http://127.0.0.1:9',
      'publishable-test-key',
      httpClient: n,
      authOptions: sb.AuthClientOptions(
        autoRefreshToken: false,
        pkceAsyncStorage: pkce,
      ),
      realtimeClientOptions:
          sb.RealtimeClientOptions(transport: _NoSocket().call),
    );
    final opened = <Uri>[];
    final repo = SupabaseAuthRepository(
      userRepository: _Profiles(),
      client: client,
      googleRedirectSignIn: available,
      pageAddress: () => Uri.parse(page),
      openAuthPage: open ??
          (uri) async {
            opened.add(uri);
            return true;
          },
    );
    final identities = <UserModel?>[];
    final sub = repo.authStateChanges.listen(identities.add, onError: (_) {});
    await pumpEventQueue(times: 40);
    return _Repo._(n, pkce, client, repo, opened, identities, sub);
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
// D. View model harness
// ---------------------------------------------------------------------------

/// A browser build's repository. Publishing the identity stands for the real
/// repository's "the exchange and the claim succeeded".
class _WebGoogle implements AuthRepository, GoogleRedirectSignInCapability {
  final StreamController<UserModel?> _events =
      StreamController<UserModel?>.broadcast();
  UserModel? _current;

  bool available = true;
  Object? startError;
  Object? completeError;
  Completer<void>? completeGate;
  int starts = 0;
  final List<String> codes = [];

  @override
  Stream<UserModel?> get authStateChanges async* {
    yield _current;
    yield* _events.stream;
  }

  @override
  UserModel? get currentUser => _current;

  @override
  String? get currentUserId => _current?.uid;

  @override
  bool get isGoogleRedirectSignInAvailable => available;

  @override
  Future<void> startGoogleRedirectSignIn() async {
    starts++;
    if (startError != null) throw startError!;
  }

  @override
  Future<UserModel> completeGoogleRedirectSignIn(String code) async {
    codes.add(code);
    if (completeGate != null) await completeGate!.future;
    if (completeError != null) throw completeError!;
    final user = _profile();
    _current = user;
    _events.add(user);
    return user;
  }

  /// What a browser build without `GOOGLE_SIGN_IN_WEB` answers.
  @override
  Future<UserModel> signInWithGoogle() async =>
      throw AuthFailure.providerUnavailable('Google');

  Future<void> close() => _events.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

Map<String, dynamic> _arb(String language) => json.decode(
      _read('lib/src/common/localization/app_$language.arb'),
    ) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLocalizations.preloadAllLanguages();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await PasswordRecoveryStateStore.forget();
    OfflinePassLifecycle.debugShared =
        OfflinePassLifecycle(OfflineSessionLease(store: _MemoryStore()));
    GoogleWebSignInReturn.debugReset();
    WebStartRoute.debugReset();
  });
  tearDown(() {
    OfflinePassLifecycle.debugShared = null;
    GoogleWebSignInReturn.debugReset();
    WebStartRoute.debugReset();
  });

  group('A. The return address', () {
    test('A1 only an http(s) page at the exact path is a Google return', () {
      for (final uri in [
        _return('code=abc'),
        Uri.parse('$_page/auth/google-callback/'),
        Uri.parse('http://localhost:5000/auth/google-callback?error=x'),
      ]) {
        expect(isGoogleWebSignInCallback(uri), isTrue, reason: '$uri');
      }
      for (final uri in [
        Uri.parse('$_page/auth/google-callback/x?code=abc'),
        Uri.parse('$_page/auth/google?code=abc'),
        Uri.parse('$_page/sign-in?code=abc'),
        Uri.parse('brokerwallet://auth/google-callback?code=abc'),
        Uri.parse(SupabaseConfig.authCallbackUri),
        Uri.parse(SupabaseConfig.passwordRecoveryCallbackUri),
      ]) {
        expect(isGoogleWebSignInCallback(uri), isFalse, reason: '$uri');
      }
    });

    test('A2 Supabase never exchanges it; every other callback is unchanged',
        () {
      expect(supabaseShouldExchangeAuthCallback(_return('code=abc')), isFalse);
      expect(
          supabaseShouldExchangeAuthCallback(
              Uri.parse('brokerwallet://auth/callback?code=abc')),
          isTrue);
      expect(
          supabaseShouldExchangeAuthCallback(
              Uri.parse('$_page/other?code=abc')),
          isTrue);
      expect(
          supabaseShouldExchangeAuthCallback(
              Uri.parse('brokerwallet://auth/callback?error=access_denied')),
          isFalse);
    });

    test('A3 the deep-link coordinator never publishes it', () async {
      final links = StreamController<Uri>();
      final coordinator = AuthCallbackCoordinator.forTesting(links.stream);
      await coordinator.start();
      final events = <AuthCallbackEvent>[];
      final sub = coordinator.events.listen(events.add);

      links.add(_return('error=access_denied&error_description=raw'));
      links.add(_return('error=server_error&error_code=unexpected_failure'));
      await pumpEventQueue();
      expect(events, isEmpty);

      links.add(Uri.parse(
          'brokerwallet://auth/callback?error=access_denied&error_code=otp_expired'));
      await pumpEventQueue();
      expect(events.single.errorCode, 'otp_expired');

      await sub.cancel();
      await coordinator.dispose();
      await links.close();
    });

    test('A4 a browser start route never keeps it (nor its code)', () {
      WebStartRoute.capture(_return('code=one-time-code'));
      expect(WebStartRoute.pending, isNull);
      WebStartRoute.capture(Uri.parse('$_page/auth/google-callback/?code=x'));
      expect(WebStartRoute.pending, isNull);
      WebStartRoute.capture(Uri.parse('$_page/offers-list?q=1'));
      expect(WebStartRoute.pending, '/offers-list?q=1');
    });
  });

  group('B. What a return brings back', () {
    test('B1 a code is taken once and leaves no notice', () {
      GoogleWebSignInReturn.capture(_return('code=one-time-code'));
      expect(GoogleWebSignInReturn.returned, isTrue);
      expect(GoogleWebSignInReturn.notice, isNull);
      expect(GoogleWebSignInReturn.takeCode(), 'one-time-code');
      expect(GoogleWebSignInReturn.takeCode(), isNull);
      expect(GoogleWebSignInReturn.hasCode, isFalse);
    });

    test('B2 Google turned down (access_denied, no error_code) is silent', () {
      // GoTrue sends the provider's error in the query and the fragment.
      GoogleWebSignInReturn.capture(_return(
        'error=access_denied&error_description=The+user+denied',
        fragment: 'error=access_denied&error_description=x&sb=',
      ));
      expect(GoogleWebSignInReturn.hasCode, isFalse);
      final notice = GoogleWebSignInReturn.notice!;
      expect(notice.failure, isNull);
      expect(notice.screen, GoogleWebSignInScreen.signIn);
    });

    test('B3 every GoTrue failure carries error_code and is a failure', () {
      final cases = <String, AuthFailureCode>{
        // HTTPError always sets the key, even when its code is empty.
        'error=access_denied&error_code=': AuthFailureCode.unknown,
        'error=access_denied&error_code=signup_disabled':
            AuthFailureCode.unknown,
        'error=access_denied&error_code=user_banned': AuthFailureCode.unknown,
        'error=server_error&error_code=unexpected_failure':
            AuthFailureCode.unknown,
        'error=invalid_request&error_code=provider_disabled':
            AuthFailureCode.providerUnavailable,
        'error=temporarily_unavailable&error_code=over_request_rate_limit':
            AuthFailureCode.tooManyRequests,
        'error=server_error': AuthFailureCode.unknown,
      };
      for (final entry in cases.entries) {
        GoogleWebSignInReturn.debugReset();
        GoogleWebSignInReturn.capture(_return(entry.key));
        expect(GoogleWebSignInReturn.notice?.failure, entry.value,
            reason: entry.key);
        expect(GoogleWebSignInReturn.hasCode, isFalse, reason: entry.key);
      }
    });

    test('B4 tokens in the address are never used: a failure, no code', () {
      GoogleWebSignInReturn.capture(
          Uri.parse('$_page${SupabaseConfig.googleWebCallbackPath}'
              '#access_token=leaked&refresh_token=leaked&token_type=bearer'));
      expect(GoogleWebSignInReturn.hasCode, isFalse);
      expect(GoogleWebSignInReturn.notice?.failure, AuthFailureCode.unknown);
    });

    test('B5 the bare address or any other page is nothing to finish', () {
      GoogleWebSignInReturn.capture(
          Uri.parse('$_page${SupabaseConfig.googleWebCallbackPath}'));
      expect(GoogleWebSignInReturn.returned, isTrue);
      expect(GoogleWebSignInReturn.notice, isNull);
      expect(GoogleWebSignInReturn.hasCode, isFalse);

      GoogleWebSignInReturn.debugReset();
      GoogleWebSignInReturn.capture(Uri.parse('$_page/sign-in?code=abc'));
      expect(GoogleWebSignInReturn.returned, isFalse);
      expect(GoogleWebSignInReturn.hasCode, isFalse);
    });

    test('B6 the start screen is remembered, read once after a return',
        () async {
      await GoogleWebSignInReturn.rememberScreen(GoogleWebSignInScreen.signUp);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('google_web_sign_in_screen'), 'signUp');

      // Not a return: nothing is read or forgotten.
      await GoogleWebSignInReturn.restoreScreen();
      expect(preferences.getString('google_web_sign_in_screen'), 'signUp');

      GoogleWebSignInReturn.capture(_return('error=access_denied'));
      await GoogleWebSignInReturn.restoreScreen();
      expect(
          GoogleWebSignInReturn.notice?.screen, GoogleWebSignInScreen.signUp);
      expect(preferences.getString('google_web_sign_in_screen'), isNull);

      // Unknown or missing: Sign-in.
      GoogleWebSignInReturn.debugReset();
      await preferences.setString('google_web_sign_in_screen', 'elsewhere');
      GoogleWebSignInReturn.capture(_return('error=server_error'));
      await GoogleWebSignInReturn.restoreScreen();
      expect(
          GoogleWebSignInReturn.notice?.screen, GoogleWebSignInScreen.signIn);
    });

    test('B7 the router holds while finishing, then diverts once signed out',
        () {
      String? redirect(
        String path,
        String? target, {
        bool recovering = false,
        bool completing = false,
        bool signedIn = false,
        bool superseded = false,
      }) =>
          GoogleWebSignInReturn.redirectFor(
            path,
            target,
            recovering: recovering,
            completing: completing,
            signedIn: signedIn,
            sessionSupersededNotice: superseded,
          );

      // Nothing pending: the auth rules decide alone.
      for (final target in ['/welcome', '/home', '/', null]) {
        expect(redirect('/x', target), target);
      }

      // Finishing a code: the start gate, never Welcome or Home.
      expect(redirect('/', '/welcome', completing: true), isNull);
      expect(redirect('/', '/home', completing: true), isNull);
      expect(redirect('/sign-in', null, completing: true), '/');
      // A recovery always wins.
      expect(
          redirect('/home', '/reset-password',
              completing: true, recovering: true),
          '/reset-password');

      GoogleWebSignInReturn.capture(_return('error=server_error'));
      GoogleWebSignInReturn.finish(failure: AuthFailureCode.unknown);
      expect(redirect('/', '/welcome'), '/sign-in');
      expect(redirect('/sign-in', null), isNull);
      expect(redirect('/x', '/'), '/');
      expect(GoogleWebSignInReturn.notice, isNotNull,
          reason: 'only the screen takes it');
      expect(redirect('/', '/welcome', recovering: true), '/welcome');

      // Welcome's own "signed in elsewhere" notice owns the outcome.
      expect(redirect('/', '/welcome', superseded: true), '/welcome');
      expect(GoogleWebSignInReturn.notice, isNull);

      // Signed in another way: the Google notice is stale.
      GoogleWebSignInReturn.finish(failure: AuthFailureCode.unknown);
      expect(redirect('/', '/home', signedIn: true), '/home');
      expect(GoogleWebSignInReturn.notice, isNull);
    });

    test('B8 a session leaves no notice; a silent end leaves an empty one', () {
      GoogleWebSignInReturn.capture(_return('code=c'));
      GoogleWebSignInReturn.finish();
      expect(GoogleWebSignInReturn.notice, isNull);
      GoogleWebSignInReturn.finish(
          failure: AuthFailureCode.sessionExpired, silent: true);
      expect(GoogleWebSignInReturn.notice?.failure, isNull);
      expect('${GoogleWebSignInReturn.notice}', isNot(contains('c=')));
    });
  });

  group('C. Repository', () {
    test('C1 a build without web Google never opens a page or the network',
        () async {
      final r = await _Repo.start(available: false);
      expect(r.repo.isGoogleRedirectSignInAvailable, isFalse);
      expect((await _failureOf(() => r.repo.startGoogleRedirectSignIn())).code,
          AuthFailureCode.providerUnavailable);
      expect(
          (await _failureOf(() => r.repo.completeGoogleRedirectSignIn('c')))
              .code,
          AuthFailureCode.providerUnavailable);
      expect(r.opened, isEmpty);
      expect(r.net.requests, isEmpty);
      expect(r.pkce.items, isEmpty);
      await r.dispose();
    });

    test(
        'C2 start opens Supabase Auth for Google with PKCE and the exact '
        'return address', () async {
      final r = await _Repo.start();
      await r.repo.startGoogleRedirectSignIn();

      final page = r.opened.single;
      expect(page.origin, 'http://127.0.0.1:9');
      expect(page.path, '/auth/v1/authorize');
      final query = page.queryParameters;
      expect(query['provider'], 'google');
      expect(
          query['redirect_to'], '$_page${SupabaseConfig.googleWebCallbackPath}',
          reason: 'the page origin and the return path, nothing of the page');
      expect(query['flow_type'], 'pkce');
      expect(query['code_challenge_method'], 's256');
      expect(query['prompt'], 'select_account');

      final verifier = r.pkce.items[_verifierKey];
      expect(verifier, isNotNull, reason: 'the verifier stays in this browser');
      expect(page.toString(), isNot(contains(verifier!)));
      final challenge = base64Url
          .encode(crypto.sha256.convert(ascii.encode(verifier)).bytes)
          .split('=')
          .first;
      expect(query['code_challenge'], challenge);

      expect(r.net.requests, isEmpty, reason: 'starting calls no server');
      expect(r.published, isEmpty);
      await r.dispose();
    });

    test('C3 a page that is not http(s) cannot start', () async {
      final r = await _Repo.start(page: 'file:///C:/app/index.html');
      expect((await _failureOf(() => r.repo.startGoogleRedirectSignIn())).code,
          AuthFailureCode.providerUnavailable);
      expect(r.opened, isEmpty);
      await r.dispose();
    });

    test('C4 a page that does not open is a failure', () async {
      for (final open in <Future<bool> Function(Uri)>[
        (_) async => false,
        (_) async => throw StateError('blocked'),
      ]) {
        final r = await _Repo.start(open: open);
        expect(
            (await _failureOf(() => r.repo.startGoogleRedirectSignIn())).code,
            AuthFailureCode.unknown);
        await r.dispose();
      }
    });

    test(
        'C5 the code is exchanged with this browser\'s verifier and claimed '
        'before any access', () async {
      final r = await _Repo.start();
      await r.repo.startGoogleRedirectSignIn();
      final verifier = r.pkce.items[_verifierKey];

      final user = await r.repo.completeGoogleRedirectSignIn('one-time-code');
      await pumpEventQueue(times: 40);

      final request = r.net.tokenRequests.single;
      expect(request.url.queryParameters['grant_type'], 'pkce');
      final body = jsonDecode(request.body) as Map<String, Object?>;
      expect(body['auth_code'], 'one-time-code');
      expect(body['code_verifier'], verifier);
      expect(r.pkce.items[_verifierKey], isNull, reason: 'used once');

      final paths = r.net.paths.toList();
      final tokenAt = paths.indexWhere((p) => p.endsWith('/auth/v1/token'));
      final claimAt =
          paths.indexWhere((p) => p.endsWith('/rpc/claim_current_app_session'));
      expect(claimAt, greaterThan(tokenAt));
      expect(paths.where((p) => p.endsWith('/rpc/is_current_app_session')),
          isEmpty,
          reason: 'a fresh sign-in claims; it is never only checked');

      expect(user.uid, _uid);
      expect(r.published.map((u) => u.uid), contains(_uid));
      expect(r.client.auth.currentSession, isNotNull);
      await r.dispose();
    });

    test('C6 a refused claim ends the session and publishes nobody', () async {
      final net = _Net()
        ..claim = const _Reply(500, {'code': '500', 'message': 'boom'});
      final r = await _Repo.start(net: net);
      await r.repo.startGoogleRedirectSignIn();
      final failure =
          await _failureOf(() => r.repo.completeGoogleRedirectSignIn('c'));
      await pumpEventQueue(times: 40);

      expect(failure.code, AuthFailureCode.appSessionUnavailable);
      expect(r.published, isEmpty, reason: 'no access without the claim');
      expect(r.client.auth.currentSession, isNull);
      await r.dispose();
    });

    test('C7 a superseded claim is reported as an expired session', () async {
      final net = _Net()
        ..claim = const _Reply(
            403, {'code': '42501', 'message': 'session_superseded'});
      final r = await _Repo.start(net: net);
      await r.repo.startGoogleRedirectSignIn();
      final failure =
          await _failureOf(() => r.repo.completeGoogleRedirectSignIn('c'));
      await pumpEventQueue(times: 40);

      expect(failure.code, AuthFailureCode.sessionExpired);
      expect(r.published, isEmpty);
      await r.dispose();
    });

    test('C8 without this browser\'s verifier nothing is sent', () async {
      final r = await _Repo.start();
      final failure =
          await _failureOf(() => r.repo.completeGoogleRedirectSignIn('c'));
      expect(failure.code, AuthFailureCode.unknown);
      expect(failure.originalException, isNull);
      expect(r.net.tokenRequests, isEmpty);
      expect(r.published, isEmpty);
      await r.dispose();
    });

    test('C9 a refused, used or expired code is a fixed failure', () async {
      for (final code in [
        'flow_state_not_found',
        'flow_state_expired',
        'bad_code_verifier',
      ]) {
        final net = _Net()
          ..token = _Reply(
              400, {'code': 400, 'error_code': code, 'msg': 'raw-server-text'});
        final r = await _Repo.start(net: net);
        await r.repo.startGoogleRedirectSignIn();
        final failure =
            await _failureOf(() => r.repo.completeGoogleRedirectSignIn('c'));
        await pumpEventQueue(times: 40);
        expect(failure.code, AuthFailureCode.unknown, reason: code);
        expect(failure.message, isNot(contains('raw-server-text')));
        expect(r.published, isEmpty, reason: code);
        expect(r.client.auth.currentSession, isNull, reason: code);
        await r.dispose();
      }
    });

    test('C10 no connection to Supabase is a network failure', () async {
      final net = _Net()..tokenUnreachable = true;
      final r = await _Repo.start(net: net);
      await r.repo.startGoogleRedirectSignIn();
      final failure =
          await _failureOf(() => r.repo.completeGoogleRedirectSignIn('c'));
      expect(failure.code, AuthFailureCode.network);
      await r.dispose();
    });
  });

  group('D. View model and screens', () {
    Future<(AuthViewModel, _WebGoogle)> start(
        {void Function(_WebGoogle)? before}) async {
      final auth = _WebGoogle();
      before?.call(auth);
      final authVM =
          AuthViewModel(authRepository: auth, userRepository: _Profiles());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return (authVM, auth);
    }

    test('D1 "Continue with Google" remembers its screen and leaves the app',
        () async {
      final (authVM, auth) = await start();
      expect(authVM.usesGoogleWebRedirect, isTrue);

      final result = await GoogleSignInFlow.run(authVM,
          screen: GoogleWebSignInScreen.signUp);

      expect(result.outcome, GoogleSignInOutcome.redirecting);
      expect(auth.starts, 1);
      expect(authVM.isLoading, isFalse);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getString('google_web_sign_in_screen'), 'signUp');
      authVM.dispose();
      await auth.close();
    });

    test('D2 a start that fails names a localized message', () async {
      final (authVM, auth) = await start();
      final cases = <Object, String>{
        AuthFailure.providerUnavailable('Google'): 'googleSignInUnavailable',
        const AuthFailure(code: AuthFailureCode.unknown, message: 'raw'):
            'googleSignInFailed',
        StateError('raw'): 'googleSignInFailed',
      };
      for (final entry in cases.entries) {
        auth.startError = entry.key;
        final result = await GoogleSignInFlow.run(authVM);
        expect(result.outcome, GoogleSignInOutcome.failed);
        expect(result.errorKey, entry.value);
        expect(authVM.isLoading, isFalse);
      }
      authVM.dispose();
      await auth.close();
    });

    test('D3 web Google off keeps the "not available" answer', () async {
      final (authVM, auth) = await start(before: (a) => a.available = false);
      expect(authVM.usesGoogleWebRedirect, isFalse);
      final result = await GoogleSignInFlow.run(authVM);
      expect(result.errorKey, 'googleSignInUnavailable');
      expect(auth.starts, 0);
      authVM.dispose();
      await auth.close();
    });

    test('D4 a returned code is finished once, holding until it is done',
        () async {
      GoogleWebSignInReturn.capture(_return('code=one-time-code'));
      final gate = Completer<void>();
      final (authVM, auth) = await start(before: (a) => a.completeGate = gate);

      expect(authVM.isCompletingGoogleWebSignIn, isTrue);
      expect(authVM.isLoading, isTrue);
      expect(auth.codes, ['one-time-code']);

      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(authVM.isCompletingGoogleWebSignIn, isFalse);
      expect(authVM.status, AuthStatus.authenticated);
      expect(GoogleWebSignInReturn.notice, isNull);

      // A second view model (never in the app) finds nothing left to finish.
      final again =
          AuthViewModel(authRepository: auth, userRepository: _Profiles());
      expect(again.isCompletingGoogleWebSignIn, isFalse);
      expect(auth.codes, hasLength(1));
      again.dispose();
      authVM.dispose();
      await auth.close();
    });

    test('D5 a failure is recorded before the hold ends, in one notification',
        () async {
      GoogleWebSignInReturn.capture(_return('code=c'));
      final gate = Completer<void>();
      final (authVM, auth) = await start(before: (a) {
        a.completeGate = gate;
        a.completeError = const AuthFailure(
            code: AuthFailureCode.appSessionUnavailable, message: 'raw');
      });
      final seen = <(bool, GoogleWebSignInNotice?)>[];
      authVM.addListener(() => seen.add((
            authVM.isCompletingGoogleWebSignIn,
            GoogleWebSignInReturn.notice,
          )));

      gate.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final released = seen.firstWhere((s) => !s.$1);
      expect(released.$2?.failure, AuthFailureCode.appSessionUnavailable);
      expect(authVM.status, AuthStatus.unauthenticated);
      expect(
          GoogleSignInFlow.takeWebReturn()?.errorKey, 'appSessionCheckFailed');
      expect(GoogleSignInFlow.takeWebReturn(), isNull, reason: 'once');
      authVM.dispose();
      await auth.close();
    });

    testWidgets('D6 the start screen shows a failure once, a cancel never',
        (tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(builder: (c) {
          context = c;
          return const SizedBox();
        }),
      ));
      await tester.pumpAndSettle();
      final messages = <String>[];

      GoogleWebSignInReturn.capture(
          _return('error=server_error&error_code=unexpected_failure'
              '&error_description=raw-server-text'));
      GoogleSignInFlow.showWebReturn(context, showError: messages.add);
      GoogleSignInFlow.showWebReturn(context, showError: messages.add);
      expect(messages, [_arb('en')['googleSignInFailed']]);

      GoogleWebSignInReturn.debugReset();
      GoogleWebSignInReturn.capture(_return('error=access_denied'));
      GoogleSignInFlow.showWebReturn(context, showError: messages.add);
      expect(messages, hasLength(1), reason: 'a cancel says nothing');
      expect(GoogleWebSignInReturn.notice, isNull);
    });
  });

  group('E. Guards', () {
    test('E1 the real router declares the return as a redirect, never a page',
        () async {
      final auth = _WebGoogle();
      final authVM =
          AuthViewModel(authRepository: auth, userRepository: _Profiles());
      final recovery =
          PasswordRecoveryViewModel(gateway: null, authRepository: null);
      final router = createAppRouterForTesting(authVM, recovery);
      final route = router.configuration.routes
          .whereType<GoRoute>()
          .singleWhere((r) => r.path == SupabaseConfig.googleWebCallbackPath);
      expect(route.redirect, isNotNull);
      expect(route.builder, isNull);
      expect(route.pageBuilder, isNull);
      expect(routeAccessFor(SupabaseConfig.googleWebCallbackPath),
          RouteAccess.protected);
      router.dispose();
      recovery.dispose();
      authVM.dispose();
      await auth.close();
    });

    test('E2 the router and startup are wired to the return', () {
      final app = _read('lib/app.dart');
      expect(app, contains('GoogleWebSignInReturn.redirectFor('));
      expect(app,
          contains('completing: authViewModel.isCompletingGoogleWebSignIn'));
      expect(app, contains('recovering: recovering'));

      final main = _read('lib/main.dart');
      final capture = main.indexOf('GoogleWebSignInReturn.capture(Uri.base)');
      expect(capture, greaterThan(0));
      expect(capture, lessThan(main.indexOf('await initializeAppServices()')),
          reason: 'the code is read before Supabase starts');
      expect(
          main,
          contains('if (SupabaseConfig.googleSignInWeb) '
              'GoogleWebSignInReturn.capture(Uri.base)'));
    });

    test('E3 both screens start from their own screen and show the return', () {
      expect(_read('lib/src/viewmodels/Signup-Login/signup_viewmodel.dart'),
          contains('screen: GoogleWebSignInScreen.signUp'));
      for (final path in [
        'lib/src/views/Screens/Sign-Up-Log-In/login_view.dart',
        'lib/src/views/Screens/Sign-Up-Log-In/signup_view.dart',
      ]) {
        expect(_read(path), contains('vm.showGoogleWebReturn(context)'),
            reason: path);
      }
    });

    test('E4 nothing on the return path is ever logged', () {
      final store = _read('lib/src/services/google_web_sign_in.dart');
      expect(store, isNot(contains('print(')));
      expect(store, isNot(contains('debugPrint(')));
      final repository =
          _read('lib/src/repositories/supabase_auth_repository.dart');
      expect(repository, isNot(contains(r'$code')));
      expect(repository, isNot(contains(r'${code')));
    });

    test('E5 the client secret is never part of the app', () {
      for (final path in [
        'lib/src/config/supabase_config.dart',
        'lib/src/services/google_web_sign_in.dart',
        'lib/src/repositories/supabase_auth_repository.dart',
      ]) {
        expect(_read(path), isNot(contains('GOCSPX')), reason: path);
        expect(_read(path), isNot(contains('client_secret')), reason: path);
      }
    });
  });
}
