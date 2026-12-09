// Real-server acceptance for emailed codes, against a LOCAL Supabase stack.
//
// The mock-HTTP tests in test/auth assume how GoTrue answers. These tests ask
// a real GoTrue, through the real SDK, and read the real emails from the
// stack's Mailpit, so each assumption is either confirmed or caught.
//
// They run only when pointed at a local stack, and refuse anything else:
//
//   supabase start            (from the repository root; see
//                              docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md)
//   supabase status           (prints the local API URL and anon key)
//   set BW_LOCAL_SUPABASE_URL=http://127.0.0.1:54321
//   set BW_LOCAL_SUPABASE_ANON_KEY=<the local anon key from `supabase status`>
//   flutter test test/integration_local
//
// Every account is synthetic (`bw-otp-...@example.test`) and is created by the
// test itself. Nothing here can reach a hosted project or a real mailbox.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

final String? _url = Platform.environment['BW_LOCAL_SUPABASE_URL'];
final String? _anonKey = Platform.environment['BW_LOCAL_SUPABASE_ANON_KEY'];
final String _mailpit =
    Platform.environment['BW_LOCAL_MAILPIT_URL'] ?? 'http://127.0.0.1:54324';

const _password = 'Local-Test-Passw0rd';

bool _isLocal(String url) =>
    const {'127.0.0.1', 'localhost', '::1'}.contains(Uri.parse(url).host);

/// Why these tests do not run here, or null when they may.
String? get _notHere {
  final url = _url;
  if (url == null || _anonKey == null) {
    return 'No local Supabase stack configured (BW_LOCAL_SUPABASE_URL, '
        'BW_LOCAL_SUPABASE_ANON_KEY).';
  }
  return null;
}

var _serial = 0;

String _address(String label) => 'bw-otp-$label-'
    '${DateTime.now().microsecondsSinceEpoch}-${_serial++}@example.test';

SupabaseClient _client() => SupabaseClient(
      _url!,
      _anonKey!,
      authOptions: const AuthClientOptions(
        authFlowType: AuthFlowType.implicit,
        autoRefreshToken: false,
      ),
    );

/// The messages Mailpit holds for [address], newest first.
Future<List<Map<String, dynamic>>> _messages(String address) async {
  final uri = Uri.parse('$_mailpit/api/v1/search')
      .replace(queryParameters: {'query': 'to:"$address"'});
  final response = await http.get(uri);
  expect(response.statusCode, 200, reason: 'Mailpit search failed');
  final body = jsonDecode(response.body) as Map<String, dynamic>;
  return ((body['messages'] as List?) ?? const []).cast<Map<String, dynamic>>();
}

/// Waits until [address] has more than [after] messages; returns the newest.
Future<Map<String, dynamic>> _nextMessage(String address,
    {required int after}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    final found = await _messages(address);
    if (found.length > after) {
      final id = found.first['ID'] as String;
      final full = await http.get(Uri.parse('$_mailpit/api/v1/message/$id'));
      return jsonDecode(full.body) as Map<String, dynamic>;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  fail('no new email reached $address');
}

/// The code in our template's code cell. Nothing else in the template is a
/// run of six to ten digits inside that cell.
final RegExp _codeCell = RegExp(r'direction:ltr;">(\d{6,10})</td>');

Future<String> _nextCode(String address, {required int after}) async {
  final message = await _nextMessage(address, after: after);
  final html = message['HTML'] as String? ?? '';
  final match = _codeCell.firstMatch(html);
  expect(match, isNotNull,
      reason: 'the email to $address carries no code: is the stack using '
          'the repository templates (supabase/config.toml)?');
  return match!.group(1)!;
}

/// A confirmed account with a session, made the way the app makes one.
Future<(SupabaseClient, String)> _confirmedAccount(String label) async {
  final client = _client();
  addTearDown(client.dispose);
  final address = _address(label);
  final signUp = await client.auth.signUp(email: address, password: _password);
  expect(signUp.session, isNull,
      reason: 'the local test profile requires confirmation');
  final code = await _nextCode(address, after: 0);
  final verified = await client.auth
      .verifyOTP(email: address, token: code, type: OtpType.signup);
  expect(verified.session, isNotNull);
  return (client, address);
}

Future<AuthException> _refusal(Future<Object?> call) async {
  try {
    await call;
  } on AuthException catch (error) {
    return error;
  }
  fail('the server accepted what it should have refused');
}

void main() {
  final url = _url;
  if (url != null && !_isLocal(url)) {
    test('refuses to run against anything but a local stack', () {
      fail('BW_LOCAL_SUPABASE_URL points at ${Uri.parse(url).host}. These '
          'tests create accounts and send email; they never run against a '
          'hosted project.');
    });
    return;
  }
  if (!_isLocal(_mailpit)) {
    test('refuses a Mailpit that is not local', () {
      fail('BW_LOCAL_MAILPIT_URL must be local.');
    });
    return;
  }

  group('sign-up', skip: _notHere, () {
    test('is confirmed by the code, with type signup, exactly once', () async {
      final client = _client();
      addTearDown(client.dispose);
      final address = _address('signup');
      await client.auth.signUp(email: address, password: _password);
      final message = await _nextMessage(address, after: 0);
      final code = _codeCell.firstMatch(message['HTML'] as String)!.group(1)!;
      expect(code.length, inInclusiveRange(6, 10));

      final verified = await client.auth
          .verifyOTP(email: address, token: code, type: OtpType.signup);
      expect(verified.session, isNotNull);
      expect(verified.user?.emailConfirmedAt, isNotNull);

      final replay = _client();
      addTearDown(replay.dispose);
      await _refusal(replay.auth
          .verifyOTP(email: address, token: code, type: OtpType.signup));
    });

    test('a resend inside the server gap is refused, whatever the client',
        () async {
      final client = _client();
      addTearDown(client.dispose);
      final address = _address('gap');
      await client.auth.signUp(email: address, password: _password);
      await _nextMessage(address, after: 0);
      // A second client stands for a restarted or reinstalled app: the gap
      // is the server's, not the device's.
      final restarted = _client();
      addTearDown(restarted.dispose);
      final refused = await _refusal(
          restarted.auth.resend(type: OtpType.signup, email: address));
      expect(refused.statusCode, '429');
      expect((await _messages(address)).length, 1);
    });

    test('a resend for an unknown address looks the same and sends nothing',
        () async {
      final client = _client();
      addTearDown(client.dispose);
      final unknown = _address('unknown');
      await client.auth.resend(type: OtpType.signup, email: unknown);
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(await _messages(unknown), isEmpty);
    });
  });

  group('password recovery', skip: _notHere, () {
    test('the code opens a recovery session (passwordRecovery event)',
        () async {
      final (_, address) = await _confirmedAccount('recovery');
      final client = _client();
      addTearDown(client.dispose);
      final before = (await _messages(address)).length;
      await client.auth.resetPasswordForEmail(address);
      final code = await _nextCode(address, after: before);

      final events = <AuthChangeEvent>[];
      final subscription = client.auth.onAuthStateChange.listen(
        (state) => events.add(state.event),
        onError: (_) {},
      );
      addTearDown(subscription.cancel);
      await client.auth
          .verifyOTP(email: address, token: code, type: OtpType.recovery);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(events, contains(AuthChangeEvent.passwordRecovery));
    });

    test('type email would turn a recovery code into a plain sign-in',
        () async {
      // Why the app never verifies with OtpType.email: the server accepts a
      // recovery code under it, and the session is not a recovery session.
      final (_, address) = await _confirmedAccount('email-type');
      final client = _client();
      addTearDown(client.dispose);
      final before = (await _messages(address)).length;
      await client.auth.resetPasswordForEmail(address);
      final code = await _nextCode(address, after: before);

      final events = <AuthChangeEvent>[];
      final subscription = client.auth.onAuthStateChange.listen(
        (state) => events.add(state.event),
        onError: (_) {},
      );
      addTearDown(subscription.cancel);
      final response = await client.auth
          .verifyOTP(email: address, token: code, type: OtpType.email);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(response.session, isNotNull);
      expect(events, isNot(contains(AuthChangeEvent.passwordRecovery)));
    });

    test('an unknown address and a wrong code get the same answer', () async {
      final (_, address) = await _confirmedAccount('enumeration');
      final client = _client();
      addTearDown(client.dispose);
      final unknown = _address('nobody');
      await client.auth.resetPasswordForEmail(unknown);
      final forUnknown = await _refusal(client.auth
          .verifyOTP(email: unknown, token: '000000', type: OtpType.recovery));
      final forKnown = await _refusal(client.auth
          .verifyOTP(email: address, token: '000000', type: OtpType.recovery));
      expect(forUnknown.statusCode, forKnown.statusCode);
      expect(forUnknown.code, forKnown.code);
      expect(await _messages(unknown), isEmpty);
    });
  });

  group('secure email change', skip: _notHere, () {
    for (final currentFirst in [true, false]) {
      test(
          currentFirst
              ? 'current first: one code leaves it pending, two complete it'
              : 'new first: one code leaves it pending, two complete it',
          () async {
        final (client, current) = await _confirmedAccount('change');
        final next = _address('next');
        final before = (await _messages(current)).length;
        await client.auth.updateUser(UserAttributes(email: next));
        final currentCode = await _nextCode(current, after: before);
        final nextCode = await _nextCode(next, after: 0);

        final firstAddress = currentFirst ? current : next;
        final firstCode = currentFirst ? currentCode : nextCode;
        final first = await client.auth.verifyOTP(
            email: firstAddress, token: firstCode, type: OtpType.emailChange);
        expect(first.session, isNull,
            reason: 'the first half returns a message, not a session');
        final halfway = (await client.auth.getUser()).user!;
        expect(halfway.email, current);
        expect(halfway.newEmail, next);

        // The same half again is refused.
        await _refusal(client.auth.verifyOTP(
            email: firstAddress, token: firstCode, type: OtpType.emailChange));

        final secondAddress = currentFirst ? next : current;
        final secondCode = currentFirst ? nextCode : currentCode;
        final second = await client.auth.verifyOTP(
            email: secondAddress, token: secondCode, type: OtpType.emailChange);
        expect(second.session, isNotNull);
        final done = (await client.auth.getUser()).user!;
        expect(done.email, next);
        expect(done.newEmail, anyOf(isNull, isEmpty));
      });
    }

    test('a wrong code changes nothing', () async {
      final (client, current) = await _confirmedAccount('wrong');
      final next = _address('wrong-next');
      await client.auth.updateUser(UserAttributes(email: next));
      await _nextCode(next, after: 0);
      await _refusal(client.auth
          .verifyOTP(email: next, token: '000000', type: OtpType.emailChange));
      final user = (await client.auth.getUser()).user!;
      expect(user.email, current);
      expect(user.newEmail, next);
    });

    test('a resend replaces both codes', () async {
      final (client, current) = await _confirmedAccount('resend');
      final next = _address('resend-next');
      final before = (await _messages(current)).length;
      await client.auth.updateUser(UserAttributes(email: next));
      final oldCurrent = await _nextCode(current, after: before);
      await _nextCode(next, after: 0);

      // The local test profile's gap is 60 s.
      await Future<void>.delayed(const Duration(seconds: 61));
      await client.auth.resend(type: OtpType.emailChange, email: current);
      final newCurrent = await _nextCode(current, after: before + 1);
      final newNext = await _nextCode(next, after: 1);

      await _refusal(client.auth.verifyOTP(
          email: current, token: oldCurrent, type: OtpType.emailChange));
      await client.auth.verifyOTP(
          email: current, token: newCurrent, type: OtpType.emailChange);
      final second = await client.auth
          .verifyOTP(email: next, token: newNext, type: OtpType.emailChange);
      expect(second.session, isNotNull);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('reauthentication', skip: _notHere, () {
    test('sends a code to the account email through our template', () async {
      final (client, address) = await _confirmedAccount('reauth');
      final before = (await _messages(address)).length;
      await client.auth.reauthenticate();
      final code = await _nextCode(address, after: before);
      expect(code.length, inInclusiveRange(6, 10));
      // GoTrue checks the nonce only for a session older than 24 hours, so a
      // fresh test session cannot show the refusal of a wrong one. That case
      // is the manual step in the implementation document.
    });
  });

  group('the message itself', skip: _notHere, () {
    test('records whether GoTrue sends a text/plain part', () async {
      final client = _client();
      addTearDown(client.dispose);
      final address = _address('mime');
      await client.auth.signUp(email: address, password: _password);
      await _nextMessage(address, after: 0);
      final id = (await _messages(address)).first['ID'] as String;
      final raw =
          (await http.get(Uri.parse('$_mailpit/api/v1/message/$id/raw'))).body;
      // Recorded, not asserted: this is the message as GoTrue hands it over.
      // A text part may still be added downstream by the email provider, so
      // production is judged only from a received message's raw source.
      // ignore: avoid_print
      print('GoTrue text/plain part present: '
          '${raw.toLowerCase().contains('content-type: text/plain')}');
      expect(raw.toLowerCase(), contains('content-type: text/html'));
      expect(raw, isNot(contains('60 minutes')));
    });
  });
}
