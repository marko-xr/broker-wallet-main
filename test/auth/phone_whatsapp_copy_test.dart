// Task 02C: phone codes arrive through WhatsApp (Supabase Auth Send SMS hook
// → send-whatsapp-otp → Meta), so the phone screens must say WhatsApp, not
// SMS, in English and Arabic, and keep the number readable in RTL.
import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/data/models/phone_otp_args.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/login_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/signup_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/phone_otp_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/signup_view.dart';
import 'package:broker_wallet/src/views/Widgets/otp_code_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../responsive/r2_test_fakes.dart';
import '../responsive/responsive_harness.dart';

Map<String, dynamic> _arb(String code) => jsonDecode(
        File('lib/src/common/localization/app_$code.arb').readAsStringSync())
    as Map<String, dynamic>;

Widget _withQuietAuth(Widget child) => ChangeNotifierProvider<AuthViewModel>(
      create: (_) => AuthViewModel(
        authRepository: QuietAuthRepository(),
        userRepository: QuietUserRepository(),
        autoInitialize: false,
      ),
      child: child,
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await prepareResponsiveAssets();
  });

  test('W0 the WhatsApp copy exists in both languages and names WhatsApp', () {
    final en = _arb('en');
    final ar = _arb('ar');
    for (final key in const [
      'sendCodeViaWhatsApp',
      'whatsAppCodeHint',
      'otpSentToWhatsApp',
      'phoneWhatsAppUnavailable',
    ]) {
      expect(en[key], contains('WhatsApp'), reason: 'en $key');
      expect(ar[key], contains('واتساب'), reason: 'ar $key');
    }
    // The number is no longer embedded in the sentence: it has its own line.
    expect(en['otpSentToWhatsApp'], isNot(contains('{phone}')));
    expect(ar['otpSentToWhatsApp'], isNot(contains('{phone}')));
  });

  for (final scenario in const [
    ResponsiveCase(Size(393, 852)),
    ResponsiveCase(Size(393, 852), locale: Locale('ar')),
    ResponsiveCase(Size(320, 568), locale: Locale('ar'), textScale: 2),
    ResponsiveCase(Size(280, 600), dark: true, textScale: 2),
  ]) {
    testWidgets(
        'W1 [$scenario] the code screen says WhatsApp and shows the whole '
        'number on its own left-to-right line', (tester) async {
      final code = scenario.locale.languageCode;
      await pumpResponsive(
        tester,
        scenario,
        home: const PhoneOtpView(
          args: PhoneOtpArgs(phoneNumber: '+971501234567', isSignup: false),
        ),
      );
      const args = PhoneOtpArgs(phoneNumber: '+971501234567', isSignup: false);
      expect(args.formattedPhone, endsWith('+971 50 123 4567'));
      expect(find.text(_arb(code)['otpSentToWhatsApp'] as String),
          findsOneWidget);

      // Its own line: the complete number, never wrapped, ~20sp semibold,
      // laid out left to right even in Arabic, and inside the screen even
      // at twice the text size on a narrow phone.
      final number = find.byKey(PhoneOtpView.phoneNumberKey);
      final text = tester.widget<Text>(number);
      expect(text.data, args.formattedPhone);
      expect(text.maxLines, 1);
      expect(text.softWrap, isFalse);
      expect(text.style?.fontSize, 20);
      expect(text.style?.fontWeight, FontWeight.w600);
      expect(Directionality.of(tester.element(number)), TextDirection.ltr);
      final rect = tester.getRect(number);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(scenario.size.width));
      final description =
          tester.getRect(find.text(_arb(code)['otpSentToWhatsApp'] as String));
      expect(rect.top, greaterThanOrEqualTo(description.bottom),
          reason: 'the number sits below the description');
      expect(rect.center.dx, closeTo(scenario.size.width / 2, 1),
          reason: 'centered');
      expect(
        find.byWidgetPredicate(
            (w) => w is FaIcon && w.icon == FontAwesomeIcons.whatsapp.data),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.sms_rounded), findsNothing);
      final field = tester.widget<OtpCodeField>(find.byType(OtpCodeField));
      expect(field.smsAutofill, isFalse,
          reason: 'no SMS listener for a WhatsApp code');
      expectNoLayoutException(tester, scenario);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final code in const ['en', 'ar']) {
    testWidgets('W2 [$code] the phone tabs say the code comes through WhatsApp',
        (tester) async {
      final scenario =
          ResponsiveCase(const Size(393, 852), locale: Locale(code));
      final arb = _arb(code);

      await pumpResponsive(tester, scenario, home: const SignInView());
      Provider.of<SignInViewModel>(tester.element(find.byType(TextField).first),
              listen: false)
          .setLoginMethod(LoginMethod.phone);
      await tester.pump();
      expect(find.text(arb['whatsAppCodeHint'] as String), findsOneWidget);
      expect(find.text(arb['sendCodeViaWhatsApp'] as String), findsOneWidget);
      expect(find.text(arb['sendOTP'] as String), findsNothing);
      expectNoLayoutException(tester, scenario);

      await pumpResponsive(tester, scenario,
          home: _withQuietAuth(const SignUpView()));
      Provider.of<SignUpViewModel>(tester.element(find.byType(TextField).first),
              listen: false)
          .setSignupMethod(SignupMethod.phone);
      await tester.pump();
      expect(find.text(arb['whatsAppCodeHint'] as String), findsOneWidget);
      expect(find.text(arb['sendCodeViaWhatsApp'] as String), findsOneWidget);
      expectNoLayoutException(tester, scenario);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
