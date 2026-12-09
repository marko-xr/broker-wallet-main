import 'dart:convert';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/supabase_auth_repository.dart';
import 'package:broker_wallet/src/repositories/user_repository.dart';
import 'package:broker_wallet/src/services/offline_pass_lifecycle.dart';
import 'package:broker_wallet/src/services/offline_session_lease.dart';
import 'package:broker_wallet/src/services/password_recovery_state_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _otherUid = '550e8400-e29b-41d4-a716-4466554400ff';
const _email = 'owner@example.test';
const _newEmail = 'new@example.test';

/// The provider text a failure must never carry to a screen or a log.
const _providerSecret = 'secret-provider-text';

/// GoTrue's real answer to the first code of a secure email change: HTTP 200,
/// a message, and neither a user nor a session.
const _firstHalfAccepted = {
  'msg': 'Confirmation link accepted. Please proceed to confirm link sent to '
      'the other email',
  'code': '200',
};

/// Six Arabic-Indic digits, one to six.
final String _arabicDigits =
    String.fromCharCodes(const [0x661, 0x662, 0x663, 0x664, 0x665, 0x666]);

var _sessions = 0;

/// A token for a NEW server session each time: the app's Single Active
/// Device check identifies a session by the token's `session_id` claim.
String _fakeJwt(String uid) {
  String part(Map<String, dynamic> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1));
  _sessions++;
  final sid = '00000000-0000-4000-8000-${_sessions.toString().padLeft(12, '0')}';
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({
        'sub': uid,
        'session_id': sid,
        'role': 'authenticated',
        'exp': exp.millisecondsSinceEpoch ~/ 1000,
      })}.sig';
}

Map<String, dynamic> _userJson({
  String uid = _uid,
  String email = _email,
  String? newEmail,
  bool emailConfirmed = true,
  String? phone,
}) =>
    {
      'id': uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': email,
      if (emailConfirmed && email.isNotEmpty)
        'email_confirmed_at': '2026-12-01T10:00:00Z',
      if (newEmail != null) 'new_email': newEmail,
      if (newEmail != null) 'email_change_sent_at': '2026-12-09T10:00:00Z',
      if (phone != null) 'phone': phone,
      if (phone != null) 'phone_confirmed_at': '2026-12-01T10:00:00Z',
      'app_metadata': {'provider': phone != null ? 'phone' : 'email'},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-12-01T10:00:00Z',
    };

/// A phone-primary account that has asked to add [_newEmail].
Map<String, dynamic> _phoneAccountAddingEmail() => _userJson(
      email: '',
      newEmail: _newEmail,
      emailConfirmed: false,
      phone: '971500000000',
    );

Map<String, dynamic> _sessionJson({Map<String, dynamic>? user}) {
  final account = user ?? _userJson();
  return {
    'access_token': _fakeJwt(account['id'] as String),
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at':
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000,
    'refresh_token': 'refresh',
    'user': account,
  };
}

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _authError(int status, String code) => _json(
      {'code': status, 'error_code': code, 'msg': _providerSecret},
      status,
    );

bool _isSessionCheck(http.Request request) =>
    request.url.path.endsWith('/rpc/is_current_app_session') ||
    request.url.path.endsWith('/rpc/claim_current_app_session');

class _NoSocket {
  Never call(String url, Map<String, String> headers) =>
      throw StateError('test transport: no WebSocket is opened');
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

class _Backend {
  /// [handler] answers the Auth requests (null means an empty 200); the
  /// Single Active Device checks answer [sessionIsCurrent].
  _Backend(this.handler, {this.sessionIsCurrent = true});

  final http.Response? Function(http.Request request) handler;
  final bool sessionIsCurrent;
  final List<http.Request> requests = [];

  late final sb.SupabaseClient client = sb.SupabaseClient(
    'https://unit-test.supabase.co',
    'unit-test-publishable-key',
    httpClient: MockClient((request) async {
      requests.add(request);
      final reply = _isSessionCheck(request)
          ? _json(sessionIsCurrent, 200)
          : handler(request) ?? _json({}, 200);
      // PostgREST reads the request back from the response.
      return http.Response(reply.body, reply.statusCode,
          headers: reply.headers, request: request);
    }),
    authOptions: const sb.AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: sb.AuthFlowType.implicit,
    ),
    realtimeClientOptions:
        sb.RealtimeClientOptions(transport: _NoSocket().call),
  );

  Future<void> signIn([Map<String, dynamic>? user]) =>
      client.auth.setInitialSession(jsonEncode(_sessionJson(user: user)));

  /// The Auth requests, without the Single Active Device checks.
  List<http.Request> get calls =>
      requests.where((r) => !_isSessionCheck(r)).toList();

  /// The Single Active Device CLAIMS (not mere checks) that were made.
  int get claims => requests
      .where((r) => r.url.path.endsWith('/rpc/claim_current_app_session'))
      .length;

  Map<String, dynamic> bodyOf(int index) =>
      jsonDecode(calls[index].body) as Map<String, dynamic>;

  String pathOf(int index) => calls[index].url.path;
}

class _NoProfiles implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SupabaseAuthRepository _repository(_Backend backend) => SupabaseAuthRepository(
      userRepository: _NoProfiles(),
      client: backend.client,
    );

/// A repository whose identity pipeline is running, as in the app, with
/// [user]'s restored session already through its session check (or signed
/// out when [user] is null). Requests made getting there are forgotten.
Future<SupabaseAuthRepository> _running(
  _Backend backend, {
  Map<String, dynamic>? user,
}) async {
  if (user != null) await backend.signIn(user);
  final repository = _repository(backend);
  final subscription =
      repository.authStateChanges.listen((_) {}, onError: (Object _) {});
  addTearDown(() async {
    await subscription.cancel();
    await repository.dispose();
  });
  await pumpEventQueue(times: 40);
  backend.requests.clear();
  return repository;
}

const _settings = EmailOtpSettings(
  length: 6,
  expiry: Duration(hours: 1),
  resendCooldown: Duration(seconds: 60),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await PasswordRecoveryStateStore.forget();
    OfflinePassLifecycle.debugShared =
        OfflinePassLifecycle(OfflineSessionLease(store: _MemoryStore()));
  });
  tearDown(() => OfflinePassLifecycle.debugShared = null);

  group('a typed code becomes what GoTrue will accept, or nothing', () {
    test('Arabic-Indic digits are the same code', () {
      // An Arabic keyboard produces these. GoTrue would reject them as a
      // wrong code, spending one of the account's attempts on a code the
      // user typed correctly.
      expect(
        normalizeEmailOtpCode('\u0666\u0665\u0664\u0663\u0662\u0661',
            length: 6),
        '654321',
      );
    });

    test('Extended Arabic-Indic digits are the same code', () {
      expect(
        normalizeEmailOtpCode('\u06F1\u06F2\u06F3\u06F4\u06F5\u06F6',
            length: 6),
        '123456',
      );
    });

    test('a pasted code keeps only its digits', () {
      // Copying out of a mail client brings spaces, a bidi mark and often the
      // sentence around the code.
      expect(
        normalizeEmailOtpCode('\u200F Your code is 123 456. ', length: 6),
        '123456',
      );
    });

    test('a longer paste is refused, never truncated to the first digits', () {
      // Submitting the first six of twelve would spend an attempt on a value
      // the user never meant to send.
      expect(normalizeEmailOtpCode('123456789012', length: 6), isNull);
    });

    test('a shorter code is refused', () {
      expect(normalizeEmailOtpCode('12345', length: 6), isNull);
      expect(normalizeEmailOtpCode('', length: 6), isNull);
    });

    test('a non-six length is honoured, because GoTrue allows 6 to 10', () {
      expect(normalizeEmailOtpCode('12345678', length: 8), '12345678');
      expect(normalizeEmailOtpCode('123456', length: 8), isNull);
    });

    test('letters alone are not a code', () {
      expect(normalizeEmailOtpCode('ABCDEF', length: 6), isNull);
    });
  });

  group('the mirrored settings refuse what GoTrue cannot be configured to', () {
    void bad(EmailOtpSettings settings) =>
        expect(settings.assertMirrorsHostedSettings, throwsArgumentError);

    test('a length outside 6 to 10 digits', () {
      bad(const EmailOtpSettings(
          length: 5,
          expiry: Duration(hours: 1),
          resendCooldown: Duration(seconds: 60)));
      bad(const EmailOtpSettings(
          length: 11,
          expiry: Duration(hours: 1),
          resendCooldown: Duration(seconds: 60)));
    });

    test('an expiry that is zero, negative or longer than a day', () {
      bad(const EmailOtpSettings(
          length: 6, expiry: Duration.zero, resendCooldown: Duration.zero));
      bad(const EmailOtpSettings(
          length: 6,
          expiry: Duration(hours: 25),
          resendCooldown: Duration(seconds: 60)));
    });

    test('a resend gap longer than the expiry, which would strand the user',
        () {
      bad(const EmailOtpSettings(
          length: 6,
          expiry: Duration(minutes: 5),
          resendCooldown: Duration(minutes: 6)));
    });

    test('the values this build actually uses are a possible configuration',
        () {
      // Guards the --dart-define defaults themselves.
      expect(
        EmailOtpSettings(
          length: SupabaseConfig.emailOtpLength,
          expiry: Duration(seconds: SupabaseConfig.emailOtpExpirySeconds),
          resendCooldown:
              Duration(seconds: SupabaseConfig.emailOtpResendCooldownSeconds),
        ).assertMirrorsHostedSettings,
        returnsNormally,
      );
    });
  });

  group('the entry guard spends attempts and time exactly', () {
    final sentAt = DateTime.utc(2026, 12, 9, 12);
    EmailOtpEntryGuard guard() =>
        EmailOtpEntryGuard(settings: _settings, sentAt: sentAt);

    test('a code is prepared, and the normalized value is what is sent', () {
      final result = guard().prepare('\u0661\u0662\u0663 456',
          now: sentAt.add(const Duration(seconds: 5)));
      expect(result.code, '123456');
      expect(result.refusal, isNull);
    });

    test('expiry is the instant itself, not a moment later', () {
      final g = guard();
      expect(g.isExpired(sentAt.add(const Duration(minutes: 59, seconds: 59))),
          isFalse);
      expect(g.isExpired(sentAt.add(const Duration(hours: 1))), isTrue);
      expect(g.prepare('123456', now: sentAt.add(const Duration(hours: 1))),
          (code: null, refusal: EmailOtpRefusal.expired));
    });

    test('resubmitting a refused code costs no second attempt', () {
      final g = guard();
      final first = g.prepare('123456', now: sentAt);
      g.onRefused(first.code!);
      expect(g.attemptsUsed, 1);
      expect(g.prepare('123456', now: sentAt),
          (code: null, refusal: EmailOtpRefusal.alreadyTried));
      expect(g.attemptsUsed, 1, reason: 'a known-wrong code is not resent');
    });

    test('the attempt budget closes the screen', () {
      final g = guard();
      for (var i = 0; i < _settings.maxAttempts; i++) {
        g.onRefused('00000$i');
      }
      expect(g.attemptsLeft, 0);
      expect(g.prepare('123456', now: sentAt),
          (code: null, refusal: EmailOtpRefusal.tooManyAttempts));
    });

    test('a resend restarts the clock but never refills the budget', () {
      final g = guard();
      g.onRefused(g.prepare('123456', now: sentAt).code!);
      final again = sentAt.add(const Duration(minutes: 2));
      g.onCodeResent(again);
      expect(g.attemptsUsed, 1, reason: 'resending is not a way around it');
      expect(g.expiresAt, again.add(_settings.expiry));
      // The old refusals say nothing about the new code.
      expect(g.prepare('123456', now: again).code, '123456');
    });

    test('the cooldown is reported, and never as a negative wait', () {
      final g = guard();
      expect(g.canResend(sentAt), isFalse);
      expect(g.resendIn(sentAt), const Duration(seconds: 60));
      expect(g.canResend(sentAt.add(const Duration(seconds: 60))), isTrue);
      expect(g.resendIn(sentAt.add(const Duration(minutes: 5))), Duration.zero);
    });

    test('an accepted code ends the screen for good', () {
      final g = guard();
      g.onAccepted();
      expect(g.prepare('123456', now: sentAt),
          (code: null, refusal: EmailOtpRefusal.tooManyAttempts));
    });
  });

  group('every purpose maps to one official verification type', () {
    test('the names are GoTrue\'s own', () {
      expect(EmailOtpPurpose.signUpConfirmation.gotrueTypeName, 'signup');
      expect(EmailOtpPurpose.passwordRecovery.gotrueTypeName, 'recovery');
      expect(EmailOtpPurpose.emailChangeCurrent.gotrueTypeName, 'email_change');
      expect(EmailOtpPurpose.emailChangeNew.gotrueTypeName, 'email_change');
      expect(EmailOtpPurpose.addEmail.gotrueTypeName, 'email_change');
    });

    test('only sign-up and recovery sign anybody in', () {
      final signing =
          EmailOtpPurpose.values.where((p) => p.establishesSession).toSet();
      expect(signing, {
        EmailOtpPurpose.signUpConfirmation,
        EmailOtpPurpose.passwordRecovery,
      });
    });

    test('an email change is half of a pair; nothing else is', () {
      expect(
        EmailOtpPurpose.values.where((p) => p.isHalfOfAPair).toSet(),
        {EmailOtpPurpose.emailChangeCurrent, EmailOtpPurpose.emailChangeNew},
      );
    });
  });

  group('the repository asks Supabase, and only Supabase', () {
    test('a sign-up code is GoTrue resend, with the address lowercased',
        () async {
      final backend = _Backend((_) => null);
      await _repository(backend).requestEmailCode(
        purpose: EmailOtpPurpose.signUpConfirmation,
        email: '  OWNER@Example.Test ',
      );
      expect(backend.pathOf(0), '/auth/v1/resend');
      expect(backend.bodyOf(0)['type'], 'signup');
      expect(backend.bodyOf(0)['email'], _email);
    });

    test('a recovery code is GoTrue recover, and keeps the recovery redirect',
        () async {
      // The templates are migrated in stages: while a message still carries a
      // link, dropping this redirect would send the user to the Site URL and
      // break the expiry handling already in production.
      final backend = _Backend((_) => null);
      await _repository(backend).requestEmailCode(
        purpose: EmailOtpPurpose.passwordRecovery,
        email: _email,
      );
      expect(backend.pathOf(0), '/auth/v1/recover');
      expect(backend.calls[0].url.queryParameters['redirect_to'],
          SupabaseConfig.passwordRecoveryCallbackUri);
    });

    test('either half of a change is re-sent through the CONFIRMED address',
        () async {
      // GoTrue finds the account by users.email; the pending address matches
      // nothing there, and a resend to it silently sends nothing.
      for (final purpose in [
        EmailOtpPurpose.emailChangeCurrent,
        EmailOtpPurpose.emailChangeNew,
      ]) {
        final backend = _Backend((_) => null);
        final repository = _repository(backend);
        await backend.signIn(_userJson(newEmail: _newEmail));
        await repository.requestEmailCode(
          purpose: purpose,
          email: purpose == EmailOtpPurpose.emailChangeCurrent
              ? _email
              : _newEmail,
        );
        expect(backend.pathOf(0), '/auth/v1/resend');
        expect(backend.bodyOf(0)['type'], 'email_change');
        expect(backend.bodyOf(0)['email'], _email, reason: '$purpose');
      }
    });

    test('a change code is never re-sent when nothing is pending', () async {
      final backend = _Backend((_) => null);
      final repository = _repository(backend);
      await backend.signIn();
      await expectLater(
        repository.requestEmailCode(
          purpose: EmailOtpPurpose.emailChangeNew,
          email: _newEmail,
        ),
        throwsA(isA<AuthFailure>().having(
            (f) => f.code, 'code', AuthFailureCode.noPendingEmailChange)),
      );
      expect(backend.calls, isEmpty);
    });

    test('an Add Email code is re-sent by requesting the same address again',
        () async {
      // The account has no confirmed address for /resend to find.
      final backend = _Backend((_) => null);
      final repository =
          await _running(backend, user: _phoneAccountAddingEmail());
      await repository.requestEmailCode(
        purpose: EmailOtpPurpose.addEmail,
        email: _newEmail,
      );
      expect(backend.pathOf(0), '/auth/v1/user');
      expect(backend.calls[0].method, 'PUT');
      expect(backend.bodyOf(0)['email'], _newEmail);
    });

    test('a verified sign-up code signs in only through the device claim',
        () async {
      final backend = _Backend((request) =>
          request.url.path == '/auth/v1/verify'
              ? _json(_sessionJson(), 200)
              : null);
      final repository = await _running(backend);
      final outcome = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.signUpConfirmation,
        email: _email,
        code: '123456',
      );
      expect(backend.bodyOf(0)['type'], 'signup',
          reason: 'never `email`, which accepts a recovery code as a sign-in');
      expect(backend.bodyOf(0)['token'], '123456');
      expect(outcome.signedIn, isTrue);
      expect(outcome.completed, isTrue);
      expect(outcome.secondCodeOwed, isFalse);
      expect(outcome.ownerUid, _uid);
      expect(backend.claims, greaterThan(0));
    });

    test('a sign-up session the device may not keep is not a sign-in',
        () async {
      final backend = _Backend(
        (request) => request.url.path == '/auth/v1/verify'
            ? _json(_sessionJson(), 200)
            : null,
        sessionIsCurrent: false,
      );
      final repository = await _running(backend);
      await expectLater(
        repository.verifyEmailCode(
          purpose: EmailOtpPurpose.signUpConfirmation,
          email: _email,
          code: '123456',
        ),
        throwsA(isA<AuthFailure>()),
      );
    });

    test('a sign-up session for another address is never kept', () async {
      final backend = _Backend((request) =>
          request.url.path == '/auth/v1/verify'
              ? _json(_sessionJson(user: _userJson(email: _newEmail)), 200)
              : null);
      final repository = await _running(backend);
      await expectLater(
        repository.verifyEmailCode(
          purpose: EmailOtpPurpose.signUpConfirmation,
          email: _email,
          code: '123456',
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(backend.client.auth.currentSession, isNull);
      await pumpEventQueue();
      expect(repository.currentUser, isNull,
          reason: 'no identity is left published for it');
    });

    test('a recovery code opens a recovery-only session, never Home',
        () async {
      final backend = _Backend((request) =>
          request.url.path == '/auth/v1/verify'
              ? _json(_sessionJson(), 200)
              : null);
      final repository = await _running(backend);
      final outcome = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.passwordRecovery,
        email: _email,
        code: '123456',
      );
      expect(backend.bodyOf(0)['type'], 'recovery');
      expect(outcome.signedIn, isTrue);
      expect(outcome.ownerUid, _uid);
      expect(repository.isPasswordRecoveryActive, isTrue,
          reason: 'the router allows only the reset screen');
      expect(backend.claims, 0,
          reason: 'a recovery session is never claimed as the device session');
    });

    test('a recovery session for another address is ended, not kept',
        () async {
      final backend = _Backend((request) =>
          request.url.path == '/auth/v1/verify'
              ? _json(_sessionJson(user: _userJson(email: _newEmail)), 200)
              : null);
      final repository = await _running(backend);
      await expectLater(
        repository.verifyEmailCode(
          purpose: EmailOtpPurpose.passwordRecovery,
          email: _email,
          code: '123456',
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(backend.client.auth.currentSession, isNull);
    });

    test('Arabic digits reach the server as ASCII', () async {
      final backend = _Backend((request) =>
          request.url.path == '/auth/v1/verify'
              ? _json(_sessionJson(), 200)
              : null);
      final repository = await _running(backend);
      await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.signUpConfirmation,
        email: _email,
        code: _arabicDigits,
      );
      expect(backend.bodyOf(0)['token'], '123456');
    });

    test('a code of the wrong length never reaches the server', () async {
      final backend = _Backend((_) => _json(_sessionJson(), 200));
      await expectLater(
        _repository(backend).verifyEmailCode(
          purpose: EmailOtpPurpose.signUpConfirmation,
          email: _email,
          code: '12345',
        ),
        throwsA(isA<AuthFailure>().having(
            (f) => f.code, 'code', AuthFailureCode.otpInvalidOrExpired)),
      );
      expect(backend.calls, isEmpty,
          reason: "it would spend one of the account's attempts");
    });

    test('a secure email change is finished only when the server says so',
        () async {
      var verifications = 0;
      var changed = false;
      final backend = _Backend((request) {
        if (request.url.path == '/auth/v1/verify') {
          verifications++;
          if (verifications == 1) return _json(_firstHalfAccepted, 200);
          changed = true;
          return _json(_sessionJson(user: _userJson(email: _newEmail)), 200);
        }
        if (request.url.path == '/auth/v1/user' && request.method == 'GET') {
          return _json(
            changed
                ? _userJson(email: _newEmail)
                : _userJson(newEmail: _newEmail),
            200,
          );
        }
        return null;
      });
      final repository =
          await _running(backend, user: _userJson(newEmail: _newEmail));

      final first = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.emailChangeCurrent,
        email: _email,
        code: '111111',
      );
      expect(first.completed, isFalse);
      expect(first.secondCodeOwed, isTrue);
      expect(first.signedIn, isFalse);
      expect(
        backend.calls.where((r) => r.method == 'GET').length,
        1,
        reason: 'the outcome is read back from the server',
      );

      final second = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.emailChangeNew,
        email: _newEmail,
        code: '222222',
      );
      expect(second.completed, isTrue);
      expect(second.secondCodeOwed, isFalse);
      expect(second.signedIn, isTrue,
          reason: 'completing a change issues a session, as the link does');
      expect(backend.claims, greaterThan(0));
      expect(repository.currentEmailChange?.confirmedEmail, _newEmail);
      expect(repository.currentEmailChange?.isPending, isFalse);
    });

    test('an accepted code is not a finished change if nothing is pending',
        () async {
      // The change was cancelled or replaced elsewhere: the server's account
      // state, not the 200, decides what the screen says.
      final backend = _Backend((request) {
        if (request.url.path == '/auth/v1/verify') {
          return _json(_firstHalfAccepted, 200);
        }
        if (request.url.path == '/auth/v1/user') return _json(_userJson(), 200);
        return null;
      });
      final repository =
          await _running(backend, user: _userJson(newEmail: _newEmail));
      await expectLater(
        repository.verifyEmailCode(
          purpose: EmailOtpPurpose.emailChangeCurrent,
          email: _email,
          code: '111111',
        ),
        throwsA(isA<AuthFailure>().having(
            (f) => f.code, 'code', AuthFailureCode.noPendingEmailChange)),
      );
    });

    test('a change code is only checked against its own mailbox', () async {
      final backend = _Backend((_) => null);
      final repository =
          await _running(backend, user: _userJson(newEmail: _newEmail));
      for (final attempt in [
        (EmailOtpPurpose.emailChangeCurrent, _newEmail),
        (EmailOtpPurpose.emailChangeNew, _email),
        (EmailOtpPurpose.emailChangeNew, 'someone-else@example.test'),
      ]) {
        await expectLater(
          repository.verifyEmailCode(
            purpose: attempt.$1,
            email: attempt.$2,
            code: '123456',
          ),
          throwsA(isA<AuthFailure>().having(
              (f) => f.code, 'code', AuthFailureCode.noPendingEmailChange)),
        );
      }
      expect(backend.calls, isEmpty);
    });

    test('a verify answer for another account is refused', () async {
      final backend = _Backend((request) =>
          request.url.path == '/auth/v1/verify'
              ? _json(
                  _sessionJson(
                      user: _userJson(uid: _otherUid, email: _newEmail)),
                  200)
              : null);
      final repository =
          await _running(backend, user: _userJson(newEmail: _newEmail));
      await expectLater(
        repository.verifyEmailCode(
          purpose: EmailOtpPurpose.emailChangeNew,
          email: _newEmail,
          code: '123456',
        ),
        throwsA(isA<AuthFailure>()
            .having((f) => f.code, 'code', AuthFailureCode.accountChanged)),
      );
    });

    test('Add Email completes on its one code, confirmed by the server',
        () async {
      final added = _userJson(email: _newEmail, phone: '971500000000');
      final backend = _Backend((request) {
        if (request.url.path == '/auth/v1/verify') {
          return _json(_sessionJson(user: added), 200);
        }
        if (request.url.path == '/auth/v1/user') return _json(added, 200);
        return null;
      });
      final repository =
          await _running(backend, user: _phoneAccountAddingEmail());
      final outcome = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.addEmail,
        email: _newEmail,
        code: '123456',
      );
      expect(backend.bodyOf(0)['type'], 'email_change');
      expect(backend.bodyOf(0)['email'], _newEmail);
      expect(outcome.completed, isTrue);
      expect(outcome.secondCodeOwed, isFalse);
    });
  });

  group('a refusal says nothing an attacker could use', () {
    Future<AuthFailure> failureFor(String errorCode, {int status = 403}) async {
      final backend = _Backend((_) => _authError(status, errorCode));
      try {
        await _repository(backend).verifyEmailCode(
          purpose: EmailOtpPurpose.signUpConfirmation,
          email: _email,
          code: '123456',
        );
      } on AuthFailure catch (failure) {
        return failure;
      }
      fail('expected an AuthFailure');
    }

    test('an address with no account is the same answer as a wrong code',
        () async {
      // This is the one GoTrue answer that would otherwise confirm whether an
      // address is registered.
      final unknown = await failureFor('user_not_found', status: 404);
      final wrong = await failureFor('otp_expired');
      expect(unknown.code, AuthFailureCode.otpInvalidOrExpired);
      expect(wrong.code, unknown.code);
    });

    test('the provider text never travels', () async {
      final failure = await failureFor('otp_expired');
      expect(failure.message, isNot(contains(_providerSecret)));
      expect(failure.toString(), isNot(contains(_providerSecret)));
    });

    test('rate limiting is reported as itself, so the user can be told to wait',
        () async {
      expect((await failureFor('over_email_send_rate_limit', status: 429)).code,
          AuthFailureCode.tooManyRequests);
      expect((await failureFor('unmapped_code', status: 429)).code,
          AuthFailureCode.tooManyRequests);
    });

    test('a disabled email provider is not reported as a bad code', () async {
      expect((await failureFor('email_provider_disabled', status: 422)).code,
          AuthFailureCode.providerUnavailable);
    });
  });

  group("reauthentication is Supabase's own, not a second recovery mail", () {
    test('it needs a live session, and makes no request without one', () async {
      final backend = _Backend((_) => null);
      await expectLater(
        _repository(backend).requestReauthenticationCode(),
        throwsA(isA<AuthFailure>()
            .having((f) => f.code, 'code', AuthFailureCode.sessionExpired)),
      );
      expect(backend.calls, isEmpty);
    });

    test('it calls GoTrue reauthenticate', () async {
      final backend = _Backend((_) => null);
      final repository = _repository(backend);
      await backend.signIn();
      await repository.requestReauthenticationCode();
      expect(backend.pathOf(0), '/auth/v1/reauthenticate');
      expect(backend.calls[0].method, 'GET');
    });

    test('an account without a confirmed email is never sent an SMS instead',
        () async {
      // GoTrue sends the nonce to the phone when there is no email; these
      // screens promise an email.
      final backend = _Backend((_) => null);
      final repository = _repository(backend);
      await backend.signIn(_phoneAccountAddingEmail());
      await expectLater(
        repository.requestReauthenticationCode(),
        throwsA(isA<AuthFailure>().having(
            (f) => f.code, 'code', AuthFailureCode.operationNotAllowed)),
      );
      await expectLater(
        repository.changePasswordWithEmailCode(
          newPassword: 'a-long-enough-new-password',
          code: '123456',
        ),
        throwsA(isA<AuthFailure>().having(
            (f) => f.code, 'code', AuthFailureCode.operationNotAllowed)),
      );
      expect(backend.calls, isEmpty);
    });

    test('the code is the update nonce, normalized and never checked here',
        () async {
      final backend = _Backend((_) => _json(_userJson(), 200));
      final repository = _repository(backend);
      await backend.signIn();
      await repository.changePasswordWithEmailCode(
        newPassword: 'a-long-enough-new-password',
        code: _arabicDigits,
      );
      expect(backend.pathOf(0), '/auth/v1/user');
      final body = backend.bodyOf(0);
      expect(body['nonce'], '123456');
      expect(body['password'], 'a-long-enough-new-password');
    });

    test('the code never replaces the current password', () async {
      // GoTrue checks reauthentication and "require current password" as two
      // independent conditions. Whatever this build sends as the current
      // password without a code, it sends with one too.
      final backend = _Backend((_) => _json(_userJson(), 200));
      final repository = _repository(backend);
      await backend.signIn();
      await repository.changePassword(
        newPassword: 'a-long-enough-new-password',
        currentPassword: 'the-current-password',
      );
      await repository.changePasswordWithEmailCode(
        newPassword: 'a-long-enough-new-password',
        code: '123456',
        currentPassword: 'the-current-password',
      );
      final plain = backend.bodyOf(0);
      final withCode = backend.bodyOf(1);
      expect(withCode.containsKey('current_password'),
          plain.containsKey('current_password'));
      expect(withCode['current_password'], plain['current_password']);
      expect(
        plain.containsKey('current_password'),
        repository.verifiesCurrentPassword,
        reason: 'sent exactly when the project requires it',
      );
      expect(plain.containsKey('nonce'), isFalse);
    });

    test('a response for another account is refused', () async {
      final backend = _Backend((_) => _json(_userJson(uid: _otherUid), 200));
      final repository = _repository(backend);
      await backend.signIn();
      await expectLater(
        repository.changePasswordWithEmailCode(
          newPassword: 'a-long-enough-new-password',
          code: '123456',
        ),
        throwsA(isA<AuthFailure>()
            .having((f) => f.code, 'code', AuthFailureCode.accountChanged)),
      );
    });

    Future<AuthFailureCode> codeFor(String errorCode, int status,
        {bool withCode = true}) async {
      final backend = _Backend((_) => _authError(status, errorCode));
      final repository = _repository(backend);
      await backend.signIn();
      try {
        if (withCode) {
          await repository.changePasswordWithEmailCode(
            newPassword: 'a-long-enough-new-password',
            code: '123456',
          );
        } else {
          await repository.changePassword(
            newPassword: 'a-long-enough-new-password',
          );
        }
      } on AuthFailure catch (failure) {
        expect(failure.message, isNot(contains(_providerSecret)));
        return failure.code;
      }
      fail('expected an AuthFailure');
    }

    test('a wrong, used or expired code is a bad code', () async {
      expect(await codeFor('reauthentication_not_valid', 422),
          AuthFailureCode.otpInvalidOrExpired);
    });

    test('the password answers keep their own meaning with a code', () async {
      expect(await codeFor('same_password', 422), AuthFailureCode.samePassword);
      expect(await codeFor('weak_password', 422), AuthFailureCode.weakPassword);
      expect(await codeFor('over_request_rate_limit', 429),
          AuthFailureCode.tooManyRequests);
    });

    test("GoTrue's current-password codes are a wrong current password",
        () async {
      for (final withCode in [true, false]) {
        expect(await codeFor('current_password_invalid', 400, withCode: withCode),
            AuthFailureCode.invalidCurrentPassword);
        expect(
            await codeFor('current_password_required', 400, withCode: withCode),
            AuthFailureCode.invalidCurrentPassword);
      }
    });
  });

  group('the link flows are left alone', () {
    test('codes are off in the repository, so no build changes by accident',
        () {
      // The hosted templates still send a link. A build that asked for a code
      // would show an empty box.
      expect(SupabaseConfig.emailOtpEnabled, isFalse);
    });

    test('the repository reports the mirrored settings, not its own guess', () {
      final backend = _Backend((_) => null);
      final settings = _repository(backend).emailOtpSettings;
      expect(settings.length, SupabaseConfig.emailOtpLength);
      expect(settings.expiry.inSeconds, SupabaseConfig.emailOtpExpirySeconds);
      expect(settings.resendCooldown.inSeconds,
          SupabaseConfig.emailOtpResendCooldownSeconds);
      expect(settings.assertMirrorsHostedSettings, returnsNormally);
    });

    test('the repository still offers the link flow unchanged', () async {
      final backend = _Backend((_) => null);
      await _repository(backend).requestPasswordReset(_email);
      expect(backend.pathOf(0), '/auth/v1/recover');
      expect(backend.requests[0].url.queryParameters['redirect_to'],
          SupabaseConfig.passwordRecoveryCallbackUri);
    });

    test('the capability is discovered the way the others are', () {
      final backend = _Backend((_) => null);
      final AuthRepository repository = _repository(backend);
      expect(emailOtpOf(repository), isNotNull);
      expect(emailOtpOf(null), isNull);
    });
  });
}
