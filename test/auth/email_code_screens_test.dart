// The screens in code mode: what each one asks for, in which order, and when
// it is allowed to call the operation finished.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/data/models/user_model.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/services/auth_callback_coordinator.dart';
import 'package:broker_wallet/src/viewmodels/change_password_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/email_change_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/password_reset_request_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/change_password_sheet.dart';
import 'package:broker_wallet/src/views/Widgets/email_change_pending_sheet.dart';
import 'package:broker_wallet/src/views/Widgets/otp_code_field.dart';
import 'package:broker_wallet/src/views/Widgets/password_reset_request_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _uid = '550e8400-e29b-41d4-a716-446655440000';
const _current = 'owner@example.test';
const _next = 'new@example.test';
const _validPassword = 'Passw0rdd';

const _settings = EmailOtpSettings(
  length: 6,
  expiry: Duration(minutes: 10),
  resendCooldown: Duration(seconds: 60),
);

late final Map<String, dynamic> en;

String _en(String key) => en[key] as String;

Timer _noTicker(Duration period, void Function(Timer) callback) => _IdleTimer();

class _IdleTimer implements Timer {
  @override
  bool get isActive => false;
  @override
  int get tick => 0;
  @override
  void cancel() {}
}

typedef _Verified = ({EmailOtpPurpose purpose, String email, String code});

/// The account, as Supabase would report it: an email change in flight, and
/// the two emailed codes that settle it.
class _Account implements EmailChangeCapability, EmailOtpCapability {
  /// Secure email change, as the app assumes it is configured (the hosted
  /// default): both addresses must confirm.

  EmailChangeState? state = EmailChangeState(
    ownerUid: _uid,
    confirmedEmail: _current,
    pendingEmail: _next,
    requestedAt: DateTime.now().toUtc(),
  );
  final _changes = StreamController<EmailChangeState?>.broadcast();
  final List<_Verified> verified = [];
  final Set<EmailOtpPurpose> _accepted = {};
  int resends = 0;
  int resets = 0;
  AuthFailure? failure;

  @override
  bool get isEmailOtpEnabled => true;
  @override
  EmailOtpSettings get emailOtpSettings => _settings;
  @override
  EmailChangeState? get currentEmailChange => state;
  @override
  Stream<EmailChangeState?> get emailChangeChanges => _changes.stream;
  @override
  Future<EmailChangeState?> refreshEmailChange() async => state;
  @override
  Future<EmailChangeState> resendEmailChange() async {
    resends++;
    _accepted.clear();
    return state!;
  }

  @override
  Future<void> requestEmailCode({
    required EmailOtpPurpose purpose,
    required String email,
  }) async =>
      resends++;

  @override
  Future<EmailOtpOutcome> verifyEmailCode({
    required EmailOtpPurpose purpose,
    required String email,
    required String code,
  }) async {
    verified.add((purpose: purpose, email: email, code: code));
    if (failure != null) throw failure!;
    if (purpose == EmailOtpPurpose.passwordRecovery) {
      return EmailOtpOutcome(
        purpose: purpose,
        signedIn: false,
        completed: true,
        secondCodeOwed: false,
        ownerUid: _uid,
      );
    }
    _accepted.add(purpose);
    final done = _accepted.length == 2;
    if (done) {
      // What the repository publishes after reading the account back.
      state = EmailChangeState(ownerUid: _uid, confirmedEmail: _next);
      _changes.add(state);
    }
    return EmailOtpOutcome(
      purpose: purpose,
      signedIn: done,
      completed: done,
      secondCodeOwed: !done,
      ownerUid: _uid,
    );
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Opens [sheet] the way the app does, and keeps what it closed with.
class _Opener extends StatefulWidget {
  const _Opener(this.sheet);
  final Widget sheet;
  @override
  State<_Opener> createState() => _OpenerState();
}

class _OpenerState extends State<_Opener> {
  bool? result;
  bool closed = false;

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: () async {
            final value = await showModalBottomSheet<bool>(
              context: context,
              isScrollControlled: true,
              builder: (_) => widget.sheet,
            );
            setState(() {
              closed = true;
              result = value;
            });
          },
          child: const Text('open'),
        ),
      );
}

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: child),
    );

Future<_OpenerState> _open(WidgetTester tester, Widget sheet,
    {Locale locale = const Locale('en')}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(_Opener(sheet), locale: locale));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return tester.state<_OpenerState>(find.byType(_Opener));
}

Future<void> _type(WidgetTester tester, Finder field, String code) async {
  await tester.ensureVisible(field);
  await tester.enterText(field, code);
  await tester.pumpAndSettle();
}

EmailChangeViewModel _changeModel(_Account account) => EmailChangeViewModel(
      gateway: account,
      timerFactory: _noTicker,
      callbacks: const Stream<AuthCallbackEvent>.empty(),
      observeLifecycle: false,
    );

UserModel _user() => UserModel(
      uid: _uid,
      name: 'Owner',
      email: _current,
      createdAt: DateTime(2026, 11, 30),
      isEmailVerified: true,
      isPhoneVerified: false,
      subscription:
          UserSubscription(plan: 'test', isActive: false, features: const []),
      preferences: const {},
    );

class _Session implements AuthRepository {
  @override
  UserModel? get currentUser => _user();
  @override
  String? get currentUserId => _uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Passwords implements PasswordCapability {
  int changes = 0;
  int resets = 0;
  @override
  bool get verifiesCurrentPassword => true;
  @override
  Future<void> changePassword({
    required String newPassword,
    String? currentPassword,
  }) async {
    changes++;
    throw const AuthFailure(
      code: AuthFailureCode.reauthenticationRequired,
      message: 'test',
    );
  }

  @override
  Future<void> requestPasswordReset(String email) async => resets++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReauthCodes implements EmailOtpCapability {
  int requests = 0;
  final List<({String code, String? currentPassword})> changes = [];
  @override
  bool get isEmailOtpEnabled => true;
  @override
  EmailOtpSettings get emailOtpSettings => _settings;
  @override
  Future<void> requestReauthenticationCode() async => requests++;
  @override
  Future<void> changePasswordWithEmailCode({
    required String newPassword,
    required String code,
    String? currentPassword,
  }) async =>
      changes.add((code: code, currentPassword: currentPassword));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (ByteData? message) async {
        final file = File(utf8.decode(message!.buffer.asUint8List()));
        if (!file.existsSync()) return null;
        return ByteData.view(Uint8List.fromList(file.readAsBytesSync()).buffer);
      },
    );
    await AppLocalizations.preloadAllLanguages();
    en = json.decode(
      File('lib/src/common/localization/app_en.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
  });

  group('a secure email change asks for two codes, and says so', () {
    for (final currentFirst in [true, false]) {
      testWidgets(
          currentFirst
              ? 'current address first: one code is never "done"'
              : 'new address first: one code is never "done"', (tester) async {
        final account = _Account();
        addTearDown(account.close);
        final vm = _changeModel(account);
        addTearDown(vm.dispose);
        final opener = await _open(
          tester,
          EmailChangePendingSheet(viewModel: vm, emailCodes: account),
        );

        expect(find.text(_en('emailChangeBothCodes')), findsOneWidget);
        expect(find.byType(OtpCodeField), findsNWidgets(2));

        final first = find.byType(OtpCodeField).at(currentFirst ? 0 : 1);
        await _type(tester, first, '111111');
        expect(find.text(_en('emailChangeOneOfTwoConfirmed')), findsOneWidget);
        expect(find.text(_en('emailCodeConfirmed')), findsOneWidget);
        expect(opener.closed, isFalse,
            reason: 'one confirmation must never look like the whole change');

        await _type(tester, find.byType(OtpCodeField), '222222');
        expect(opener.closed, isTrue);
        expect(opener.result, isTrue);
        expect(account.verified.map((v) => (v.purpose, v.email)).toList(), [
          if (currentFirst) ...[
            (EmailOtpPurpose.emailChangeCurrent, _current),
            (EmailOtpPurpose.emailChangeNew, _next),
          ] else ...[
            (EmailOtpPurpose.emailChangeNew, _next),
            (EmailOtpPurpose.emailChangeCurrent, _current),
          ],
        ]);
      });
    }

    testWidgets('a refused code leaves the change pending, with one message',
        (tester) async {
      final account = _Account()
        ..failure = const AuthFailure(
          code: AuthFailureCode.otpInvalidOrExpired,
          message: 'test',
        );
      addTearDown(account.close);
      final vm = _changeModel(account);
      addTearDown(vm.dispose);
      final opener = await _open(
        tester,
        EmailChangePendingSheet(viewModel: vm, emailCodes: account),
      );
      await _type(tester, find.byType(OtpCodeField).first, '111111');
      expect(find.text(_en('emailCodeInvalid')), findsOneWidget);
      expect(find.text(_en('emailChangeOneOfTwoConfirmed')), findsNothing);
      expect(opener.closed, isFalse);
      expect(vm.isPending, isTrue);
    });

    testWidgets('without email codes the sheet is the link sheet it was',
        (tester) async {
      final account = _Account();
      addTearDown(account.close);
      final vm = _changeModel(account);
      addTearDown(vm.dispose);
      await _open(tester, EmailChangePendingSheet(viewModel: vm));
      expect(find.byType(OtpCodeField), findsNothing);
      expect(find.text(_en('emailChangeBothInboxes')), findsOneWidget);
    });

    testWidgets('Arabic and RTL render both code blocks without overflow',
        (tester) async {
      final account = _Account();
      addTearDown(account.close);
      final vm = _changeModel(account);
      addTearDown(vm.dispose);
      await _open(
        tester,
        EmailChangePendingSheet(viewModel: vm, emailCodes: account),
        locale: const Locale('ar'),
      );
      expect(find.byType(OtpCodeField), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  group('forgot password, by code', () {
    testWidgets(
        'the code step uses the same words whether or not the '
        'account exists, and closes only on an accepted code', (tester) async {
      final account = _Account();
      addTearDown(account.close);
      final passwords = _Passwords();
      final vm = PasswordResetRequestViewModel(gateway: passwords);
      addTearDown(vm.dispose);
      final opener = await _open(
        tester,
        PasswordResetRequestSheet(viewModel: vm, emailCodes: account),
      );

      await tester.enterText(find.byType(TextField), ' Person@Example.test ');
      await tester.tap(find.text(_en('sendResetLink')));
      // The code field takes focus, and a focused field's blinking cursor
      // never lets pumpAndSettle finish: fixed frames instead.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(passwords.resets, 1);
      expect(find.text(_en('passwordResetCodeInstructions')), findsOneWidget);
      expect(find.text('person@example.test'), findsOneWidget);

      await _type(tester, find.byType(OtpCodeField), '123456');
      expect(account.verified.single, (
        purpose: EmailOtpPurpose.passwordRecovery,
        email: 'person@example.test',
        code: '123456'
      ));
      expect(opener.result, isTrue);
    });
  });

  group('changing the password when Supabase asks to reauthenticate', () {
    testWidgets('the code step keeps the passwords and sends the current one',
        (tester) async {
      final passwords = _Passwords();
      final codes = _ReauthCodes();
      final vm = ChangePasswordViewModel(
        gateway: passwords,
        authRepository: _Session(),
        emailCodes: codes,
      );
      addTearDown(vm.dispose);
      final opener = await _open(tester, ChangePasswordSheet(viewModel: vm));

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Old-passw0rd');
      await tester.enterText(fields.at(1), _validPassword);
      await tester.enterText(fields.at(2), _validPassword);
      await tester.ensureVisible(find.text(_en('updatePassword')));
      await tester.tap(find.text(_en('updatePassword')));
      await tester.pumpAndSettle();

      expect(passwords.changes, 1);
      expect(find.text(_en('passwordChangeConfirmWithCode')), findsOneWidget);
      expect(find.text('o•••r@example.test'), findsOneWidget);
      expect(find.text(_en('passwordChangeReauthRequired')), findsNothing);
      for (final field in tester.widgetList<TextField>(fields)) {
        expect(field.enabled, isFalse,
            reason: 'the passwords are what the code confirms');
      }

      await tester.ensureVisible(find.text(_en('passwordChangeSendCode')));
      await tester.tap(find.text(_en('passwordChangeSendCode')));
      await tester.pumpAndSettle();
      expect(codes.requests, 1);

      await _type(tester, find.byType(OtpCodeField), '654321');
      expect(codes.changes.single,
          (code: '654321', currentPassword: 'Old-passw0rd'));
      expect(opener.result, isTrue);
    });

    testWidgets('"edit passwords" goes back without sending anything',
        (tester) async {
      final passwords = _Passwords();
      final codes = _ReauthCodes();
      final vm = ChangePasswordViewModel(
        gateway: passwords,
        authRepository: _Session(),
        emailCodes: codes,
      );
      addTearDown(vm.dispose);
      await _open(tester, ChangePasswordSheet(viewModel: vm));
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Old-passw0rd');
      await tester.enterText(fields.at(1), _validPassword);
      await tester.enterText(fields.at(2), _validPassword);
      await tester.ensureVisible(find.text(_en('updatePassword')));
      await tester.tap(find.text(_en('updatePassword')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text(_en('passwordChangeEditPasswords')));
      await tester.tap(find.text(_en('passwordChangeEditPasswords')));
      await tester.pumpAndSettle();
      expect(vm.needsEmailCode, isFalse);
      expect(find.text(_en('updatePassword')), findsOneWidget);
      expect(codes.requests, 0);
      expect(codes.changes, isEmpty);
    });
  });
}
