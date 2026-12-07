// An account cannot be created from Sign up before the Terms & Conditions and
// Privacy Policy are agreed to, and both documents open while signed out.

import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/signup_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/signup_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/legal_information_view.dart';
import 'package:broker_wallet/src/views/Widgets/legal_consent.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../responsive/r2_test_fakes.dart';
import '../responsive/responsive_harness.dart';

Widget _withQuietAuth(Widget child) => ChangeNotifierProvider<AuthViewModel>(
      create: (_) => AuthViewModel(
        authRepository: QuietAuthRepository(),
        userRepository: QuietUserRepository(),
        autoInitialize: false,
      ),
      child: child,
    );

const _error = 'Tick the box to agree before creating your account.';
const _phone = ResponsiveCase(Size(393, 852));

/// Taps the linked words [text] inside the sentence that holds them.
void _tapLink(WidgetTester tester, String text) {
  TapGestureRecognizer? found;
  for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.text == text && span.recognizer != null) {
        found = span.recognizer as TapGestureRecognizer;
      }
      return true;
    });
  }
  expect(found, isNotNull, reason: 'no link "$text"');
  found!.onTap!();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

SignUpViewModel _vmOf(WidgetTester tester) =>
    tester.element(find.byType(TermsAgreementField)).read<SignUpViewModel>();

void main() {
  setUpAll(() async {
    await prepareResponsiveAssets();
  });

  testWidgets('nothing is created until the box is ticked', (tester) async {
    await pumpResponsive(tester, _phone,
        home: _withQuietAuth(const SignUpView(appleSignInAvailable: true)));
    expect(find.byType(Checkbox), findsOneWidget);
    expect(find.text(_error), findsNothing);

    for (final button in [
      find.widgetWithText(ElevatedButton, 'Sign Up'),
      find.widgetWithText(OutlinedButton, 'Continue with Google'),
      find.widgetWithText(OutlinedButton, 'Continue with Apple'),
    ]) {
      _vmOf(tester).setTermsAccepted(true);
      _vmOf(tester).setTermsAccepted(false);
      await _tapVisible(tester, button);
      expect(find.text(_error), findsOneWidget);
      expect(_vmOf(tester).isLoading, isFalse);
      expect(_vmOf(tester).isGoogleSignInInProgress, isFalse);
      expect(_vmOf(tester).isAppleSignInInProgress, isFalse);
    }

    // Ticking it clears the message.
    await _tapVisible(tester, find.byType(Checkbox));
    expect(_vmOf(tester).termsAccepted, isTrue);
    expect(find.text(_error), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both documents open from Sign up and back keeps the form',
      (tester) async {
    await pumpResponsive(tester, _phone,
        home: _withQuietAuth(const SignUpView()));
    await tester.enterText(find.byType(TextField).first, 'Sara');
    await tester.ensureVisible(find.byType(TermsAgreementField));
    await tester.pumpAndSettle();

    _tapLink(tester, 'Privacy Policy');
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPolicyView), findsOneWidget);
    Navigator.of(tester.element(find.byType(PrivacyPolicyView))).pop();
    await tester.pumpAndSettle();

    _tapLink(tester, 'Terms & Conditions');
    await tester.pumpAndSettle();
    expect(find.byType(TermsConditionsView), findsOneWidget);
    // The terms' own link to the policy, far down the page.
    await tester.scrollUntilVisible(
        find.textContaining('Broker Wallet Privacy Policy'), 400);
    await tester.pumpAndSettle();
    _tapLink(tester, 'Broker Wallet Privacy Policy');
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPolicyView), findsOneWidget);

    Navigator.of(tester.element(find.byType(PrivacyPolicyView))).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(TermsConditionsView))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Sara'), findsOneWidget);
  });

  testWidgets('Login states the agreement beside the social buttons',
      (tester) async {
    await pumpResponsive(tester, _phone,
        home: _withQuietAuth(const SignInView()));
    expect(find.byType(LegalLinksText), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final scenario in const [
    ResponsiveCase(Size(280, 600),
        locale: Locale('ar'), dark: true, textScale: 2),
    ResponsiveCase(Size(360, 640), locale: Locale('ar')),
  ]) {
    testWidgets('the agreement and its message fit: $scenario', (tester) async {
      await pumpResponsive(tester, scenario,
          home: _withQuietAuth(const SignUpView()));
      _vmOf(tester); // the field is built
      await _tapVisible(tester, find.byType(ElevatedButton));
      expect(_vmOf(tester).showTermsError, isTrue);
      expectNoLayoutException(tester, scenario);
    });
  }
}
