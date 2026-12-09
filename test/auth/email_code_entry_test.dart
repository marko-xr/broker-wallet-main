import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/data/models/user_model.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/viewmodels/change_password_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/email_code_entry_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/email_code_entry.dart';
import 'package:broker_wallet/src/views/Widgets/otp_code_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _validPassword = 'Passw0rdd';

const _settings = EmailOtpSettings(
  length: 6,
  expiry: Duration(minutes: 10),
  resendCooldown: Duration(seconds: 60),
  maxAttempts: 3,
);

String _arabic(String ascii) =>
    String.fromCharCodes(ascii.codeUnits.map((c) => 0x660 + (c - 0x30)));

String _persian(String ascii) =>
    String.fromCharCodes(ascii.codeUnits.map((c) => 0x6F0 + (c - 0x30)));

/// A clock the test moves, and a ticker that never fires on its own.
class _Clock {
  DateTime now = DateTime.utc(2026, 12, 9, 10);
  void advance(Duration by) => now = now.add(by);
}

/// A ticker that is never scheduled, so no timer outlives a widget test.
class _IdleTimer implements Timer {
  @override
  bool get isActive => false;
  @override
  int get tick => 0;
  @override
  void cancel() {}
}

Timer _noTicker(Duration period, void Function(Timer) callback) => _IdleTimer();

AuthFailure _failure(AuthFailureCode code) =>
    AuthFailure(code: code, message: 'test');

EmailCodeEntryViewModel _entry(
  _Clock clock, {
  required Future<void> Function(String code) verify,
  Future<void> Function()? resend,
  EmailOtpSettings settings = _settings,
}) =>
    EmailCodeEntryViewModel(
      settings: settings,
      verify: verify,
      resend: resend,
      now: () => clock.now,
      timerFactory: _noTicker,
    );

UserModel _user({String email = 'owner@example.test'}) => UserModel(
      uid: _uid,
      name: 'Owner',
      email: email,
      createdAt: DateTime(2026, 11, 30),
      isEmailVerified: email.isNotEmpty,
      isPhoneVerified: false,
      subscription:
          UserSubscription(plan: 'test', isActive: false, features: const []),
      preferences: const {},
    );

class _Account implements AuthRepository {
  _Account(this.user);
  UserModel? user;
  @override
  UserModel? get currentUser => user;
  @override
  String? get currentUserId => user?.uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Gateway implements PasswordCapability {
  _Gateway({this.verifiesCurrentPassword = false, this.failure});
  @override
  final bool verifiesCurrentPassword;
  final AuthFailure? failure;
  int changes = 0;
  @override
  Future<void> changePassword({
    required String newPassword,
    String? currentPassword,
  }) async {
    changes++;
    if (failure != null) throw failure!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Codes implements EmailOtpCapability {
  _Codes({this.enabled = true, this.failure});
  final bool enabled;
  AuthFailure? failure;
  int requests = 0;
  final List<({String newPassword, String code, String? currentPassword})>
      changes = [];

  @override
  bool get isEmailOtpEnabled => enabled;
  @override
  EmailOtpSettings get emailOtpSettings => _settings;
  @override
  Future<void> requestReauthenticationCode() async => requests++;
  @override
  Future<void> changePasswordWithEmailCode({
    required String newPassword,
    required String code,
    String? currentPassword,
  }) async {
    changes.add((
      newPassword: newPassword,
      code: code,
      currentPassword: currentPassword,
    ));
    if (failure != null) throw failure!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // The real ARB files, from disk, so the screen shows its real strings.
    binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (ByteData? message) async {
        final file = File(utf8.decode(message!.buffer.asUint8List()));
        if (!file.existsSync()) return null;
        return ByteData.view(Uint8List.fromList(file.readAsBytesSync()).buffer);
      },
    );
    await AppLocalizations.preloadAllLanguages();
  });

  group('what the screens show', () {
    test('Arabic-Indic and Persian digits fold to ASCII, nothing else moves',
        () {
      expect(foldLocalDigits(_arabic('0123456789')), '0123456789');
      expect(foldLocalDigits(_persian('0123456789')), '0123456789');
      expect(foldLocalDigits('a${_arabic('12')}-3'), 'a12-3');
      expect(foldLocalDigits('').length, 0);
    });

    test('an existing address is masked, keeping the domain', () {
      expect(maskEmailAddress('owner@example.test'), 'o•••r@example.test');
      expect(maskEmailAddress('ab@example.test'), 'a•@example.test');
      expect(maskEmailAddress('a@example.test'), '•@example.test');
      expect(maskEmailAddress('not-an-address'), '•••');
      expect(maskEmailAddress(''), '');
    });

    test('validity is whole minutes, rounded up, never zero for a real code',
        () {
      expect(emailOtpValidityMinutes(const Duration(hours: 1)), 60);
      expect(emailOtpValidityMinutes(const Duration(seconds: 61)), 2);
      expect(emailOtpValidityMinutes(const Duration(seconds: 1)), 1);
      expect(emailOtpValidityMinutes(Duration.zero), 0);
    });
  });

  group('one emailed code on one screen', () {
    test('an accepted code is sent as ASCII once, and the entry closes',
        () async {
      final clock = _Clock();
      final sent = <String>[];
      final vm = _entry(clock, verify: (code) async => sent.add(code));
      expect(await vm.submit(_arabic('123456')), isTrue);
      expect(sent, ['123456']);
      expect(vm.isAccepted, isTrue);
      expect(vm.acceptsInput, isFalse);
      expect(await vm.submit('654321'), isFalse);
      expect(sent, hasLength(1));
    });

    test('a refused code spends one attempt and is never sent twice', () async {
      final clock = _Clock();
      var calls = 0;
      final vm = _entry(clock, verify: (_) async {
        calls++;
        throw _failure(AuthFailureCode.otpInvalidOrExpired);
      });
      expect(await vm.submit('111111'), isFalse);
      expect(vm.errorKey, 'emailCodeInvalid');
      expect(vm.attemptsLeft, 2);
      expect(await vm.submit('111111'), isFalse);
      expect(vm.errorKey, 'emailCodeAlreadyTried');
      expect(calls, 1);
    });

    test('a network failure or a rate limit says nothing about the code',
        () async {
      final clock = _Clock();
      var next = AuthFailureCode.network;
      final vm = _entry(clock, verify: (_) async => throw _failure(next));
      await vm.submit('111111');
      expect(vm.errorKey, 'emailCodeNetworkError');
      next = AuthFailureCode.tooManyRequests;
      await vm.submit('111111');
      expect(vm.errorKey, 'emailCodeRateLimited');
      expect(vm.attemptsLeft, _settings.maxAttempts);
    });

    test('the attempt budget closes the entry without another request',
        () async {
      final clock = _Clock();
      var calls = 0;
      final vm = _entry(clock, verify: (_) async {
        calls++;
        throw _failure(AuthFailureCode.otpInvalidOrExpired);
      });
      for (final code in ['111111', '222222', '333333']) {
        await vm.submit(code);
      }
      expect(vm.acceptsInput, isFalse);
      expect(await vm.submit('444444'), isFalse);
      expect(vm.errorKey, 'emailCodeTooManyAttempts');
      expect(calls, 3);
    });

    test('an expired code is not sent; the screen says to ask for a new one',
        () async {
      final clock = _Clock();
      var calls = 0;
      final vm = _entry(clock, verify: (_) async => calls++);
      clock.advance(_settings.expiry);
      expect(vm.isExpired, isTrue);
      expect(await vm.submit('123456'), isFalse);
      expect(vm.errorKey, 'emailCodeExpired');
      expect(calls, 0);
    });

    test('resend waits out the gap, restarts the clock, keeps the budget',
        () async {
      final clock = _Clock();
      var resends = 0;
      final vm = _entry(
        clock,
        verify: (_) async =>
            throw _failure(AuthFailureCode.otpInvalidOrExpired),
        resend: () async => resends++,
      );
      await vm.submit('111111');
      expect(vm.canResend, isFalse);
      expect(vm.resendSecondsRemaining, 60);
      expect(await vm.resendCode(), isFalse);
      clock.advance(const Duration(seconds: 60));
      expect(vm.canResend, isTrue);
      expect(await vm.resendCode(), isTrue);
      expect(resends, 1);
      expect(vm.noticeKey, 'emailCodeResent');
      expect(vm.attemptsLeft, 2, reason: 'a resend is not a fresh budget');
      expect(vm.resendSecondsRemaining, 60);
      clock.advance(const Duration(minutes: 9));
      expect(vm.isExpired, isFalse, reason: 'the new code has its own expiry');
    });

    test('a rate-limited resend waits a full gap before offering again',
        () async {
      final clock = _Clock();
      final vm = _entry(
        clock,
        verify: (_) async {},
        resend: () async => throw _failure(AuthFailureCode.tooManyRequests),
      );
      clock.advance(const Duration(seconds: 60));
      expect(await vm.resendCode(), isFalse);
      expect(vm.errorKey, 'emailCodeRateLimited');
      expect(vm.canResend, isFalse);
    });

    test('a second submit while the first is in flight is refused', () async {
      final clock = _Clock();
      final gate = Completer<void>();
      var calls = 0;
      final vm = _entry(clock, verify: (_) {
        calls++;
        return gate.future;
      });
      final first = vm.submit('123456');
      expect(await vm.submit('123456'), isFalse);
      gate.complete();
      expect(await first, isTrue);
      expect(calls, 1);
    });

    test('every refusal has its own message, and enumeration has none', () {
      expect(emailCodeErrorKey(AuthFailureCode.otpInvalidOrExpired),
          'emailCodeInvalid');
      expect(emailCodeErrorKey(AuthFailureCode.noPendingEmailChange),
          'emailCodeNothingPending');
      expect(emailCodeErrorKey(AuthFailureCode.invalidCurrentPassword),
          'passwordChangeWrongCurrent');
      expect(emailCodeErrorKey(AuthFailureCode.sessionExpired),
          'emailCodeSessionExpired');
      expect(emailCodeErrorKey(AuthFailureCode.unknown), 'emailCodeFailed');
    });
  });

  group('the code block on screen', () {
    Future<List<String>> typeInto(
      WidgetTester tester, {
      required Locale locale,
      required int length,
      required String typed,
    }) async {
      final sent = <String>[];
      final vm = EmailCodeEntryViewModel(
        settings: EmailOtpSettings(
          length: length,
          expiry: const Duration(hours: 1),
          resendCooldown: const Duration(seconds: 60),
        ),
        verify: (code) async => sent.add(code),
        resend: () async {},
        timerFactory: _noTicker,
      );
      addTearDown(vm.dispose);
      await tester.pumpWidget(_app(
        EmailCodeEntry(
          viewModel: vm,
          instructions: 'instructions',
          address: 'owner@example.test',
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      if (typed.isNotEmpty) {
        await tester.enterText(find.byType(OtpCodeField), typed);
        await tester.pumpAndSettle();
      }
      return sent;
    }

    testWidgets('Arabic digits typed in an RTL screen complete the code',
        (tester) async {
      final sent = await typeInto(tester,
          locale: const Locale('ar'), length: 6, typed: _arabic('123456'));
      expect(sent, ['123456']);
      expect(find.text('تم التأكيد'), findsOneWidget);
    });

    testWidgets('a longer hosted code length is honoured', (tester) async {
      final sent = await typeInto(tester,
          locale: const Locale('en'), length: 8, typed: _persian('12345678'));
      expect(sent, ['12345678']);
    });

    testWidgets('the validity shown is the mirrored hosted expiry',
        (tester) async {
      // Nothing typed: a half-typed code keeps a blinking cursor.
      await typeInto(tester, locale: const Locale('en'), length: 6, typed: '');
      expect(find.text('The code is valid for 60 minutes.'), findsOneWidget);
      expect(find.text('owner@example.test'), findsOneWidget);
    });
  });

  group('changing the password with an emailed code', () {
    ChangePasswordViewModel model({
      bool verifiesCurrentPassword = false,
      _Codes? codes,
      String email = 'owner@example.test',
    }) =>
        ChangePasswordViewModel(
          gateway: _Gateway(
            verifiesCurrentPassword: verifiesCurrentPassword,
            failure: _failure(AuthFailureCode.reauthenticationRequired),
          ),
          authRepository: _Account(_user(email: email)),
          emailCodes: codes,
        );

    Future<bool> submit(ChangePasswordViewModel vm) => vm.submit(
          currentPassword: 'Old-passw0rd',
          newPassword: _validPassword,
          confirmPassword: _validPassword,
        );

    test('reauthentication opens the code step, not an error', () async {
      final vm = model(codes: _Codes());
      expect(await submit(vm), isFalse);
      expect(vm.needsEmailCode, isTrue);
      expect(vm.errorKey, isNull);
      expect(vm.emailCodeAddress, 'o•••r@example.test');
    });

    test('without codes, or without an email, it stays "sign in again"',
        () async {
      for (final vm in [
        model(),
        model(codes: _Codes(enabled: false)),
        model(codes: _Codes(), email: ''),
      ]) {
        await submit(vm);
        expect(vm.needsEmailCode, isFalse);
        expect(vm.errorKey, 'passwordChangeReauthRequired');
      }
    });

    test('the current password still travels with the code when required',
        () async {
      for (final required in [true, false]) {
        final codes = _Codes();
        final vm = model(verifiesCurrentPassword: required, codes: codes);
        await submit(vm);
        await vm.requestEmailCode();
        await vm.changeWithEmailCode(
          code: '123456',
          currentPassword: 'Old-passw0rd',
          newPassword: _validPassword,
          confirmPassword: _validPassword,
        );
        expect(codes.requests, 1);
        expect(codes.changes.single.code, '123456');
        expect(codes.changes.single.currentPassword,
            required ? 'Old-passw0rd' : isNull);
        expect(vm.hasSucceeded, isTrue);
      }
    });

    test('a missing current password is refused before any request', () async {
      final codes = _Codes();
      final vm = model(verifiesCurrentPassword: true, codes: codes);
      await submit(vm);
      await expectLater(
        vm.changeWithEmailCode(
          code: '123456',
          currentPassword: '',
          newPassword: _validPassword,
          confirmPassword: _validPassword,
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(codes.changes, isEmpty);
    });

    test('a wrong current password goes back to the passwords', () async {
      // GoTrue spends the code before it checks the current password.
      final codes =
          _Codes(failure: _failure(AuthFailureCode.invalidCurrentPassword));
      final vm = model(verifiesCurrentPassword: true, codes: codes);
      await submit(vm);
      await expectLater(
        vm.changeWithEmailCode(
          code: '123456',
          currentPassword: 'Wrong-passw0rd',
          newPassword: _validPassword,
          confirmPassword: _validPassword,
        ),
        throwsA(isA<AuthFailure>()),
      );
      expect(vm.needsEmailCode, isFalse);
      expect(vm.errorKey, 'passwordChangeWrongCurrent');
      expect(vm.hasSucceeded, isFalse);
    });

    test('a refused code keeps the code step, with the code message', () async {
      final codes =
          _Codes(failure: _failure(AuthFailureCode.otpInvalidOrExpired));
      final vm = model(codes: codes);
      await submit(vm);
      final clock = _Clock();
      final entry = _entry(
        clock,
        verify: (code) => vm.changeWithEmailCode(
          code: code,
          currentPassword: '',
          newPassword: _validPassword,
          confirmPassword: _validPassword,
        ),
      );
      expect(await entry.submit('123456'), isFalse);
      expect(entry.errorKey, 'emailCodeInvalid');
      expect(vm.needsEmailCode, isTrue);
    });
  });
}
