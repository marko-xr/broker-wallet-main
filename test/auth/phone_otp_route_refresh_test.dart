// Task 02C (Android acceptance, 2026-12-02): after a correct WhatsApp code the
// Sign in screen showed for a moment before Home.
//
// Root cause: GoRouter keeps a serialized copy of the route stack and, each
// time its refresh listenable fires, rebuilds the stack from that copy. In the
// app the listenable includes AuthViewModel, which notifies as soon as
// verification starts. A route `extra` with no JSON form is stored as null, so
// the pushed `/phone-otp` route came back without its PhoneOtpArgs and its
// builder fell back to Sign in until the session redirect reached Home.
import 'dart:async';
import 'dart:convert';

import 'package:broker_wallet/app.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/data/models/phone_otp_args.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/phone_otp_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../responsive/r2_test_fakes.dart';

/// A route extra without a JSON form, like PhoneOtpArgs before the fix.
class _NoJsonExtra {
  const _NoJsonExtra();
}

/// An auth backend whose code check is still running: verification has
/// started (AuthViewModel notified) but no session exists yet.
class _VerifyingRepository extends QuietAuthRepository
    implements PhoneSignInCapability {
  final verification = Completer<PhoneSignInResult>();

  @override
  Future<PhoneSignInResult> verifyPhoneSignInCode({
    required String phoneE164,
    required String code,
  }) =>
      verification.future;
}

const _phone = '+971501234567';
final _sentAt = DateTime.utc(2026, 1, 2, 9, 30, 15);

Future<GoRouter> _pumpRouter(
  WidgetTester tester,
  Listenable refresh,
  GoRouterWidgetBuilder otpBuilder,
) async {
  final router = GoRouter(
    initialLocation: '/sign-in',
    refreshListenable: refresh,
    routes: [
      GoRoute(
        path: '/sign-in',
        builder: (_, __) => const Scaffold(body: Text('PAGE /sign-in')),
      ),
      GoRoute(path: '/phone-otp', builder: otpBuilder),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    locale: const Locale('en'),
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
  ));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLocalizations.preloadAllLanguages();
  });

  final login =
      PhoneOtpArgs(phoneNumber: _phone, isSignup: false, codeSentAt: _sentAt);
  final signup = PhoneOtpArgs(
    phoneNumber: _phone,
    isSignup: true,
    displayName: 'Route Tester',
    codeSentAt: _sentAt,
  );

  group('R1 PhoneOtpArgs as a route extra', () {
    test('survives the JSON round trip GoRouter stores it through', () {
      for (final args in [login, signup]) {
        final copy =
            PhoneOtpArgs.fromRouteExtra(jsonDecode(jsonEncode(args)));
        expect(copy, isNotNull);
        expect(copy!.phoneNumber, args.phoneNumber);
        expect(copy.isSignup, args.isSignup);
        expect(copy.displayName, args.displayName);
        expect(copy.codeSentAt, args.codeSentAt);
      }
      expect(PhoneOtpArgs.fromRouteExtra(login), same(login));
    });

    test('no number means no pending code', () {
      for (final extra in <Object?>[
        null,
        'x',
        42,
        <String, dynamic>{},
        {'phoneNumber': ''},
        {'phoneNumber': 5},
        const PhoneOtpArgs(phoneNumber: '', isSignup: false),
      ]) {
        expect(PhoneOtpArgs.fromRouteExtra(extra), isNull, reason: '$extra');
      }
    });

    test('malformed optional fields are dropped, never trusted', () {
      final copy = PhoneOtpArgs.fromRouteExtra({
        'phoneNumber': _phone,
        'isSignup': 'yes',
        'displayName': 3,
        'codeSentAt': 'not a date',
      });
      expect(copy!.isSignup, isFalse);
      expect(copy.displayName, isNull);
      expect(copy.codeSentAt, isNull);
    });
  });

  testWidgets(
      'R2 cause: a refresh rebuilds a pushed route from its JSON copy, '
      'so an extra without a JSON form arrives as null', (tester) async {
    final refresh = ValueNotifier<int>(0);
    addTearDown(refresh.dispose);
    final seen = <Object?>[];
    final router = await _pumpRouter(tester, refresh, (_, state) {
      seen.add(state.extra);
      return const Scaffold(body: Text('PAGE /phone-otp'));
    });

    unawaited(router.push('/phone-otp', extra: const _NoJsonExtra()));
    await tester.pumpAndSettle();
    expect(seen.last, isA<_NoJsonExtra>());

    refresh.value++;
    await tester.pumpAndSettle();
    expect(seen.last, isNull,
        reason: 'what /phone-otp received before PhoneOtpArgs had toJson');
  });

  for (final args in [login, signup]) {
    testWidgets(
        'R3 [${args.isSignup ? 'sign-up' : 'sign-in'}] starting verification '
        'keeps the code screen; Sign in never replaces it', (tester) async {
      final repository = _VerifyingRepository();
      final auth = AuthViewModel(
        authRepository: repository,
        userRepository: QuietUserRepository(),
        autoInitialize: false,
      );
      addTearDown(auth.dispose);
      // The app router refreshes on AuthViewModel (merged with recovery).
      final router = await _pumpRouter(tester, auth, buildPhoneOtpRoute);

      unawaited(router.push('/phone-otp', extra: args));
      await tester.pumpAndSettle();
      final screen = find.byType(PhoneOtpView);
      expect(screen, findsOneWidget);
      final stateBefore = tester.state(screen);

      // The first thing a real verification does is notify.
      final verifying = auth
          .verifyPhoneSignIn(phoneE164: _phone, code: '123456')
          .then<void>((_) {}, onError: (Object _) {});
      await tester.pumpAndSettle();

      expect(find.byType(SignInView), findsNothing);
      expect(screen, findsOneWidget);
      expect(tester.state(screen), same(stateBefore),
          reason: 'the same screen keeps its in-flight verification');
      final shown = tester.widget<PhoneOtpView>(screen).args;
      expect(shown.phoneNumber, args.phoneNumber);
      expect(shown.isSignup, args.isSignup);
      expect(shown.displayName, args.displayName);
      expect(shown.codeSentAt, args.codeSentAt);

      repository.verification.completeError(const AuthFailure(
        code: AuthFailureCode.otpInvalidOrExpired,
        message: 'refused',
      ));
      await verifying;
      await tester.pumpAndSettle();
      expect(find.byType(SignInView), findsNothing,
          reason: 'a refused code also stays on the code screen');
      expect(screen, findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
