// TASK 03A, Issue 02: Google and Apple button wording on Login and Signup.
//
// Root cause: the Google button showed the bare brand name "Google" (ARB key
// `google`), while the Apple button already correctly showed "Continue with
// Apple" (ARB key `continueWithApple`). Both screens call the same shared
// sign-in flow for existing and new users (LoginViewModel.signInWithGoogle
// and SignUpViewModel.signUpWithGoogle both delegate to
// AuthViewModel.signInWithGoogle through GoogleSignInFlow), so Google's
// branding guidelines and Apple's HIG both call for "Continue with Google" /
// "Continue with Apple" here. The fix only changes the `google` ARB value
// (en/ar); no authentication code, logo, color, size or tap behavior
// changed. Apple's wording was already correct and must stay unchanged.
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/signup_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../responsive/r2_test_fakes.dart';
import '../responsive/responsive_harness.dart';

Map<String, dynamic> _arb(String language) => json.decode(
      File('lib/src/common/localization/app_$language.arb').readAsStringSync(),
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

  test(
      'the google ARB key is the full-sentence title, not the bare brand '
      'name, and is translated in Arabic', () {
    final en = _arb('en');
    final ar = _arb('ar');
    expect(en['google'], 'Continue with Google',
        reason: 'matches Google\'s own branding guidance and the existing '
            'continueWithApple title style');
    expect(ar['google'], isA<String>());
    expect(ar['google'], isNot(en['google']), reason: 'must be translated');
    expect(ar['google'], contains('Google'),
        reason: 'the brand name itself is never translated');
  });

  for (final (name, screen) in [
    ('Login', const SignInView(appleSignInAvailable: true)),
    ('Sign-up', const SignUpView(appleSignInAvailable: true)),
  ]) {
    testWidgets(
        '$name: Google reads "Continue with Google", Apple '
        'unchanged, same size and order', (tester) async {
      const scenario = ResponsiveCase(Size(393, 852));
      await pumpResponsive(tester, scenario, home: _withQuietAuth(screen));

      final google = _buttonWith('Continue with Google');
      final apple = _buttonWith('Continue with Apple');
      expect(google, findsOneWidget,
          reason: 'the bare brand name "Google" must be gone');
      expect(find.text('Google'), findsNothing);
      expect(apple, findsOneWidget, reason: 'Apple\'s wording is unchanged');

      final googleRect = tester.getRect(google);
      final appleRect = tester.getRect(apple);
      expect(appleRect.size, within(distance: 0.01, from: googleRect.size),
          reason: 'consistent visual hierarchy between the two buttons');
      expect(appleRect.top, greaterThan(googleRect.bottom),
          reason: 'Apple stays below Google');

      final googleButton = tester.widget<OutlinedButton>(google);
      expect(googleButton.onPressed, isNotNull,
          reason: 'tap wiring to signIn/signUpWithGoogle is unchanged');
      expectNoLayoutException(tester, scenario);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        '$name: Arabic RTL, dark, narrow phone, large text: no '
        'overflow or clipping', (tester) async {
      const scenario = ResponsiveCase(Size(280, 600),
          locale: Locale('ar'), dark: true, textScale: 2);
      await pumpResponsive(tester, scenario, home: _withQuietAuth(screen));

      final google = _buttonWith('المتابعة باستخدام Google');
      expect(google, findsOneWidget);
      await tester.ensureVisible(google);
      await tester.pump();
      final rect = tester.getRect(google);
      expect(rect.width, greaterThan(0));
      expect(rect.right, lessThanOrEqualTo(scenario.size.width + 0.5),
          reason: 'the longer title scales down instead of clipping');
      expectNoLayoutException(tester, scenario);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'Login: with Apple unavailable, only Google shows the new wording',
      (tester) async {
    const scenario = ResponsiveCase(Size(393, 852));
    await pumpResponsive(tester, scenario,
        home: _withQuietAuth(const SignInView(appleSignInAvailable: false)));
    expect(_buttonWith('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsNothing,
        reason: 'the platform-specific Apple visibility gate is unchanged');
    expectNoLayoutException(tester, scenario);
  });
}
