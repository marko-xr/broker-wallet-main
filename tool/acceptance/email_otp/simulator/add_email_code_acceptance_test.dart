// LOCAL ACCEPTANCE ONLY. Copy into `integration_test/` of an ISOLATED export
// build (synthetic Firebase config, push off, fail-closed endpoint defaults;
// see tool/acceptance/email_otp/README.md) and run with run_simulator_ui.sh.
// Never run from a normal checkout: the app's defaults point at production.
//
// Add Email by emailed code, driven through the real UI against the LOCAL
// Supabase stack. The host prepares an email-less account in the local DB
// and passes its refresh token (local, synthetic) as BW_ADD_REFRESH.
import 'dart:convert';
import 'dart:math';

import 'package:broker_wallet/main.dart' as app;
import 'package:broker_wallet/src/views/Widgets/otp_code_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _mailpit = 'http://127.0.0.1:54324';
const _isolated = bool.fromEnvironment('BW_ACCEPTANCE_ISOLATED');
final _password = 'Bw-${Random.secure().nextInt(1 << 32).toRadixString(36)}'
    '-${Random.secure().nextInt(1 << 32).toRadixString(36)}';
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _refresh = String.fromEnvironment('BW_ADD_REFRESH');
const _newEmail = String.fromEnvironment('BW_ADD_EMAIL');

void step(String name) => debugPrint('BW-STEP add $name');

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

Finder field(String hint) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == hint);

Finder codeInput() => find.descendant(
    of: find.byType(OtpCodeField), matching: find.byType(EditableText));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('add email by emailed code', (tester) async {
    expect(_isolated, isTrue, reason: 'isolated export build only');
    expect(Uri.parse(_supabaseUrl).host, '127.0.0.1', reason: 'local only');
    expect(_refresh, isNotEmpty);

    app.main();
    await waitFor(tester, find.text('Get Started'), seconds: 60);
    await settle(tester, 10);
    await Supabase.instance.client.auth.setSession(_refresh);
    await settle(tester, 8);
    final before = Supabase.instance.client.auth.currentUser;
    debugPrint('BW-NOTE add signedIn=${before != null} '
        'emailBefore=${before?.email == null || before!.email!.isEmpty ? 'none' : 'present'}');
    step('signed-in');

    GoRouter.of(tester.element(find.byType(Scaffold).first))
        .push('/edit-profile');
    await waitFor(tester, find.text('Add Email'), seconds: 20);
    await settle(tester, 2);
    step('edit-profile');
    await tester.ensureVisible(find.text('Add Email').first);
    await tester.tap(find.text('Add Email').first);
    await settle(tester, 2);
    step('sheet');

    await waitFor(tester, field('Enter your email'));
    await tester.enterText(field('Enter your email'), _newEmail);
    await tester.enterText(field('Enter your password'), _password);
    await tester.enterText(field('Confirm password'), _password);
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester, 1);
    step('sheet-filled');
    final submit = find.text('Verify Your Email').last;
    await tester.ensureVisible(submit);
    await tester.tap(submit);

    await waitFor(tester, find.byType(OtpCodeField), seconds: 40);
    await settle(tester, 2);
    step('code-dialog');

    await tester.enterText(codeInput(), '000000');
    await settle(tester, 4);
    step('wrong-code');
    final wrongStayed = find.byType(OtpCodeField).evaluate().isNotEmpty;

    final code = await codeFor(_newEmail);
    await tester.tap(find.byType(OtpCodeField));
    await settle(tester, 1);
    await tester.enterText(codeInput(), code);
    await settle(tester, 2);
    step('code-entered');
    final verify = find.text('Verify code');
    if (find.byType(OtpCodeField).evaluate().isNotEmpty &&
        verify.evaluate().isNotEmpty) {
      await tester.tap(verify.first);
    }
    final end = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(end) &&
        find.byType(OtpCodeField).evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await settle(tester, 4);
    step('after-confirm');

    await Supabase.instance.client.auth.refreshSession();
    final user = Supabase.instance.client.auth.currentUser;
    final added = user?.email == _newEmail && user?.emailConfirmedAt != null;
    final toast =
        find.textContaining('Email successfully added').evaluate().isNotEmpty;
    debugPrint('BW-RESULT add wrongCodeStayed=$wrongStayed '
        'leftCodeDialog=${find.byType(OtpCodeField).evaluate().isEmpty} '
        'emailAddedConfirmed=$added sameUser=${user?.id == before?.id} '
        'successToastSeen=$toast');
    expect(wrongStayed, isTrue);
    expect(added, isTrue);
    expect(user?.id, before?.id);
  });
}
