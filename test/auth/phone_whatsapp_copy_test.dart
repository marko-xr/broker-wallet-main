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

  final lri = String.fromCharCode(0x2066);
  final pdi = String.fromCharCode(0x2069);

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
    expect(en['otpSentToWhatsApp'], contains('{phone}'));
    expect(ar['otpSentToWhatsApp'], contains('{phone}'));
  });

  for (final code in const ['en', 'ar']) {
    testWidgets(
        'W1 [$code] the code screen says WhatsApp and isolates the number',
        (tester) async {
      final scenario =
          ResponsiveCase(const Size(393, 852), locale: Locale(code));
      await pumpResponsive(
        tester,
        scenario,
        home: const PhoneOtpView(
          args: PhoneOtpArgs(phoneNumber: '+971501234567', isSignup: false),
        ),
      );
      // The display formatter already starts with a left-to-right mark; that
      // alone does not keep "50 123 4567" in order inside Arabic text, so
      // the whole number is wrapped in a left-to-right isolate.
      const args = PhoneOtpArgs(phoneNumber: '+971501234567', isSignup: false);
      expect(args.formattedPhone, endsWith('+971 50 123 4567'));
      final expected = (_arb(code)['otpSentToWhatsApp'] as String)
          .replaceFirst('{phone}', '$lri${args.formattedPhone}$pdi');
      expect(find.text(expected), findsOneWidget);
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
