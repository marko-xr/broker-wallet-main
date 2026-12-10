// LOCAL ACCEPTANCE ONLY. Copy into `integration_test/` of an ISOLATED export
// build (synthetic Firebase config, push off, fail-closed endpoint defaults;
// see tool/acceptance/email_otp/README.md) and run with run_simulator_ui.sh.
// Never run from a normal checkout: the app's defaults point at production.
//
// Drives the real app on a throwaway simulator against the LOCAL Supabase
// stack: Welcome -> language -> Sign Up (email) -> code screen -> wrong code
// -> real code (read from local Mailpit) -> leaves the code screen with a
// confirmed account. Prints "BW-STEP <name>" markers so the host-side
// screenshot loop can be matched to each state. Synthetic @example.test only.
import 'dart:convert';
import 'dart:math';

import 'package:broker_wallet/main.dart' as app;
import 'package:broker_wallet/src/views/Widgets/otp_code_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _lang = String.fromEnvironment('BW_UI_LANG', defaultValue: 'en');
const _mailpit = 'http://127.0.0.1:54324';
const _isolated = bool.fromEnvironment('BW_ACCEPTANCE_ISOLATED');
final _password = 'Bw-${Random.secure().nextInt(1 << 32).toRadixString(36)}'
    '-${Random.secure().nextInt(1 << 32).toRadixString(36)}';
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');

const _t = {
  'en': {
    'language': 'English',
    'getStarted': 'Get Started',
    'email': 'Email',
    'enterName': 'Enter your name',
    'enterEmail': 'Enter your email',
    'enterPassword': 'Enter your password',
    'enterConfirmPassword': 'Enter your confirm password',
    'signUp': 'Sign Up',
  },
  'ar': {
    'language': 'العربية',
    'getStarted': 'ابدأ الآن',
    'email': 'البريد الإلكتروني',
    'enterName': 'أدخل اسمك',
    'enterEmail': 'أدخل بريدك الإلكتروني',
    'enterPassword': 'أدخل كلمة المرور',
    'enterConfirmPassword': 'أدخل تأكيد كلمة المرور',
    'signUp': 'التسجيل',
  },
};

String t(String k) => _t[_lang]![k]!;

void step(String name) => debugPrint('BW-STEP $_lang $name');

Future<void> settle(WidgetTester tester, [int seconds = 3]) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> waitFor(WidgetTester tester, Finder f, {int seconds = 30}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (f.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $f');
}

Future<String> codeFor(String address) async {
  final end = DateTime.now().add(const Duration(seconds: 30));
  while (DateTime.now().isBefore(end)) {
    final search = await http.get(Uri.parse(
        '$_mailpit/api/v1/search?query=${Uri.encodeQueryComponent('to:"$address"')}'));
    final list = (jsonDecode(search.body)['messages'] as List?) ?? const [];
    if (list.isNotEmpty) {
      final id = list.first['ID'];
      final full = jsonDecode(
          (await http.get(Uri.parse('$_mailpit/api/v1/message/$id'))).body);
      final m = RegExp(r'direction:ltr;">(\d{6,10})</td>')
          .firstMatch(full['HTML'] as String);
      if (m != null) return m.group(1)!;
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  throw TestFailure('No code in Mailpit');
}

String toArabicIndic(String digits) => digits
    .split('')
    .map((d) => String.fromCharCode(0x0660 + int.parse(d)))
    .join();

Finder field(String hint) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == hint);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign-up by emailed code ($_lang)', (tester) async {
    expect(_isolated, isTrue, reason: 'isolated export build only');
    expect(Uri.parse(_supabaseUrl).host, '127.0.0.1',
        reason: 'local stack only');
    final address =
        'bw-ui-$_lang-${DateTime.now().millisecondsSinceEpoch}-local-acceptance@outlook.com';

    app.main();
    await waitFor(tester,
        find.byWidgetPredicate((w) => w is Text && (w.data == 'Get Started' || w.data == 'ابدأ الآن')),
        seconds: 60);
    await settle(tester, 10); // let the animated splash finish
    await tester.tap(find.text(t('language')));
    await settle(tester, 2);
    await waitFor(tester, find.text(t('getStarted')), seconds: 15);
    step('welcome');
    await tester.tap(find.byWidgetPredicate((w) => w is Text && (w.data == 'Get Started' || w.data == 'ابدأ الآن')).first);
    await settle(tester);

    if (field(t('enterEmail')).evaluate().isEmpty &&
        find.text(t('email')).evaluate().isNotEmpty) {
      await tester.tap(find.text(t('email')).first);
      await settle(tester, 1);
    }
    await settle(tester, 2);
    await waitFor(tester, field(t('enterEmail')));
    await tester.enterText(field(t('enterName')).first, 'BW UI Test');
    await tester.enterText(field(t('enterEmail')), address);
    await tester.enterText(field(t('enterPassword')), _password);
    await tester.enterText(
        field(t('enterConfirmPassword')), _password);
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester, 1);
    final terms = find.byType(Checkbox);
    await tester.ensureVisible(terms);
    await tester.tap(terms);
    await settle(tester, 1);
    step('signup-filled');
    final submit = find.widgetWithText(ElevatedButton, t('signUp'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    step('signup-submitted');

    await waitFor(tester, find.byType(OtpCodeField), seconds: 40);
    await settle(tester, 2);
    step('code-screen');

    final input = find.descendant(
        of: find.byType(OtpCodeField), matching: find.byType(EditableText));
    await tester.enterText(input, '000000');
    await settle(tester, 4);
    step('wrong-code');
    final wrongShown = find.byType(OtpCodeField).evaluate().isNotEmpty;

    var code = await codeFor(address);
    var oldCodeRefused = true;
    if (const bool.fromEnvironment('BW_UI_RESEND')) {
      final resend = find.text(_lang == 'ar' ? 'إعادة إرسال الرمز' : 'Resend code');
      await waitFor(tester, resend, seconds: 75);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester, 1);
      step('resend-enabled');
      await tester.ensureVisible(resend);
      await tester.tap(resend);
      await settle(tester, 4);
      step('resent');
      final first = code;
      final end2 = DateTime.now().add(const Duration(seconds: 30));
      while (code == first && DateTime.now().isBefore(end2)) {
        code = await codeFor(address);
        if (code == first) await Future<void>.delayed(const Duration(seconds: 1));
      }
      debugPrint('BW-NOTE $_lang newCodeDiffers=${code != first}');
      await tester.enterText(
          find.descendant(of: find.byType(OtpCodeField), matching: find.byType(EditableText)),
          first);
      await settle(tester, 4);
      step('old-code');
      oldCodeRefused = find.byType(OtpCodeField).evaluate().isNotEmpty &&
          Supabase.instance.client.auth.currentUser?.emailConfirmedAt == null;
      debugPrint('BW-NOTE $_lang oldCodeRefused=$oldCodeRefused');
    }
    // Arabic run: paste the code in Arabic-Indic digits (foldLocalDigits).
    await tester.tap(find.byType(OtpCodeField));
    await settle(tester, 1);
    await tester.enterText(
        find.descendant(
            of: find.byType(OtpCodeField), matching: find.byType(EditableText)),
        _lang == 'ar' ? toArabicIndic(code) : code);
    await settle(tester, 2);
    step('code-entered');
    final verify = find.text(_lang == 'ar' ? 'تحقّق من الرمز' : 'Verify code');
    if (find.byType(OtpCodeField).evaluate().isNotEmpty &&
        verify.evaluate().isNotEmpty) {
      debugPrint('BW-NOTE $_lang pressing Verify code');
      await tester.tap(verify);
    }

    final end = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(end) &&
        find.byType(OtpCodeField).evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester, 3);
    step('after-confirm');

    final user = Supabase.instance.client.auth.currentUser;
    debugPrint('BW-RESULT $_lang wrongCodeStayed=$wrongShown '
        'leftCodeScreen=${find.byType(OtpCodeField).evaluate().isEmpty} '
        'confirmed=${user?.emailConfirmedAt != null}');
    expect(wrongShown, isTrue);
    expect(oldCodeRefused, isTrue);
    expect(find.byType(OtpCodeField), findsNothing);
    expect(user?.emailConfirmedAt, isNotNull);
  });
}
