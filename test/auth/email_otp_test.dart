import 'dart:convert';

import 'package:broker_wallet/src/config/supabase_config.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/supabase_auth_repository.dart';
import 'package:broker_wallet/src/repositories/user_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _otherUid = '550e8400-e29b-41d4-a716-4466554400ff';
const _email = 'owner@example.test';
const _newEmail = 'new@example.test';

/// The provider text a failure must never carry to a screen or a log.
const _providerSecret = 'secret-provider-text';

String _fakeJwt(String uid) {
  String part(Map<String, dynamic> value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1));
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'sub': uid, 'exp': exp.millisecondsSinceEpoch ~/ 1000})}.sig';
}

Map<String, dynamic> _userJson({String uid = _uid, String email = _email}) => {
      'id': uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': email,
      'email_confirmed_at': '2026-12-01T10:00:00Z',
      'app_metadata': {'provider': 'email'},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-12-01T10:00:00Z',
    };

Map<String, dynamic> _sessionJson({Map<String, dynamic>? user}) => {
      'access_token': _fakeJwt(_uid),
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at':
          DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
      'refresh_token': 'refresh',
      'user': user ?? _userJson(),
    };

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _authError(int status, String code) => _json(
      {'code': status, 'error_code': code, 'msg': _providerSecret},
      status,
    );

class _Backend {
  _Backend(this.handler);

  final http.Response Function(http.Request request) handler;
  final List<http.Request> requests = [];
  final List<String> bodies = [];

  late final sb.SupabaseClient client = sb.SupabaseClient(
    'https://unit-test.supabase.co',
    'unit-test-publishable-key',
    httpClient: MockClient((request) async {
      requests.add(request);
      bodies.add(request.body);
      return handler(request);
    }),
    authOptions: const sb.AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: sb.AuthFlowType.implicit,
    ),
  );

  Future<void> signIn() =>
      client.auth.setInitialSession(jsonEncode(_sessionJson()));

  /// The requests made after a sign-in, which itself makes none.
  List<http.Request> get calls => requests;

  Map<String, dynamic> bodyOf(int index) =>
      jsonDecode(bodies[index]) as Map<String, dynamic>;

  String pathOf(int index) => requests[index].url.path;
}

class _NoProfiles implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SupabaseAuthRepository _repository(_Backend backend) => SupabaseAuthRepository(
      userRepository: _NoProfiles(),
      client: backend.client,
    );

const _settings = EmailOtpSettings(
  length: 6,
  expiry: Duration(hours: 1),
  resendCooldown: Duration(seconds: 60),
);

void main() {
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
      final backend = _Backend((_) => _json({}, 200));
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
      final backend = _Backend((_) => _json({}, 200));
      await _repository(backend).requestEmailCode(
        purpose: EmailOtpPurpose.passwordRecovery,
        email: _email,
      );
      expect(backend.pathOf(0), '/auth/v1/recover');
      expect(backend.requests[0].url.queryParameters['redirect_to'],
          SupabaseConfig.passwordRecoveryCallbackUri);
    });

    test('every purpose can be requested, so none is left unmapped', () async {
      // Adding a purpose and forgetting the repository's switch would throw
      // an ArgumentError at the user, not a failure they could act on.
      for (final purpose in EmailOtpPurpose.values) {
        final backend = _Backend((_) => _json({}, 200));
        final repository = _repository(backend);
        await backend.signIn();
        await repository.requestEmailCode(purpose: purpose, email: _email);
        expect(backend.calls, isNotEmpty, reason: '$purpose sent nothing');
      }
    });

    test('a verified sign-up code signs the account in', () async {
      final backend = _Backend((request) {
        if (request.url.path == '/auth/v1/verify') {
          return _json(_sessionJson(), 200);
        }
        return _json({}, 200);
      });
      final outcome = await _repository(backend).verifyEmailCode(
        purpose: EmailOtpPurpose.signUpConfirmation,
        email: _email,
        code: '123456',
      );
      expect(backend.bodyOf(0)['type'], 'signup');
      expect(backend.bodyOf(0)['token'], '123456');
      expect(outcome.signedIn, isTrue);
      expect(outcome.secondCodeOwed, isFalse);
      expect(outcome.ownerUid, _uid);
    });

    test('Arabic digits reach the server as ASCII', () async {
      final backend = _Backend((_) => _json(_sessionJson(), 200));
      await _repository(backend).verifyEmailCode(
        purpose: EmailOtpPurpose.signUpConfirmation,
        email: _email,
        code: '\u0661\u0662\u0663\u0664\u0665\u0666',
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
          reason: 'it would spend one of the account\'s attempts');
    });

    test('a secure email change is not finished until the second code',
        () async {
      // GoTrue answers the first code with no session at all; that absence is
      // the only signal that the other address has still to confirm.
      var verifications = 0;
      final backend = _Backend((request) {
        if (request.url.path == '/auth/v1/verify') {
          verifications++;
          return verifications == 1
              ? _json({'user': null, 'session': null}, 200)
              : _json(_sessionJson(), 200);
        }
        return _json({}, 200);
      });
      final repository = _repository(backend);
      await backend.signIn();

      final first = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.emailChangeCurrent,
        email: _email,
        code: '111111',
      );
      expect(first.secondCodeOwed, isTrue);
      expect(first.signedIn, isFalse);

      final second = await repository.verifyEmailCode(
        purpose: EmailOtpPurpose.emailChangeNew,
        email: _newEmail,
        code: '222222',
      );
      expect(second.secondCodeOwed, isFalse);
      expect(second.signedIn, isFalse,
          reason: 'confirming a change is not a sign-in');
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

  group('reauthentication is Supabase\'s own, not a second recovery mail', () {
    test('it needs a live session, and makes no request without one', () async {
      final backend = _Backend((_) => _json({}, 200));
      await expectLater(
        _repository(backend).requestReauthenticationCode(),
        throwsA(isA<AuthFailure>()
            .having((f) => f.code, 'code', AuthFailureCode.sessionExpired)),
      );
      expect(backend.calls, isEmpty);
    });

    test('it calls GoTrue reauthenticate', () async {
      final backend = _Backend((_) => _json({}, 200));
      final repository = _repository(backend);
      await backend.signIn();
      await repository.requestReauthenticationCode();
      expect(backend.pathOf(0), '/auth/v1/reauthenticate');
    });

    test('the code is sent as the update nonce, with no current password',
        () async {
      final backend = _Backend((_) => _json(_userJson(), 200));
      final repository = _repository(backend);
      await backend.signIn();
      await repository.changePasswordWithEmailCode(
        newPassword: 'a-long-enough-new-password',
        code: '\u0661\u0662\u0663\u0664\u0665\u0666',
      );
      expect(backend.pathOf(0), '/auth/v1/user');
      final body = backend.bodyOf(0);
      expect(body['nonce'], '123456',
          reason: 'normalized, and checked by the server - never here');
      expect(body['password'], 'a-long-enough-new-password');
      expect(body.containsKey('current_password'), isFalse);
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

    test('a wrong nonce is a bad code, not a weak password', () async {
      final backend =
          _Backend((_) => _authError(401, 'reauthentication_not_valid'));
      final repository = _repository(backend);
      await backend.signIn();
      await expectLater(
        repository.changePasswordWithEmailCode(
          newPassword: 'a-long-enough-new-password',
          code: '123456',
        ),
        throwsA(isA<AuthFailure>().having(
            (f) => f.code, 'code', AuthFailureCode.otpInvalidOrExpired)),
      );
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
      final backend = _Backend((_) => _json({}, 200));
      final settings = _repository(backend).emailOtpSettings;
      expect(settings.length, SupabaseConfig.emailOtpLength);
      expect(settings.expiry.inSeconds, SupabaseConfig.emailOtpExpirySeconds);
      expect(settings.resendCooldown.inSeconds,
          SupabaseConfig.emailOtpResendCooldownSeconds);
      expect(settings.assertMirrorsHostedSettings, returnsNormally);
    });

    test('the repository still offers the link flow unchanged', () async {
      final backend = _Backend((_) => _json({}, 200));
      await _repository(backend).requestPasswordReset(_email);
      expect(backend.pathOf(0), '/auth/v1/recover');
      expect(backend.requests[0].url.queryParameters['redirect_to'],
          SupabaseConfig.passwordRecoveryCallbackUri);
    });

    test('the capability is discovered the way the others are', () {
      final backend = _Backend((_) => _json({}, 200));
      final AuthRepository repository = _repository(backend);
      expect(emailOtpOf(repository), isNotNull);
      expect(emailOtpOf(null), isNull);
    });
  });
}
