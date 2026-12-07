// UI polish audit U9: the screens, dialogs and sheets the audit changed are
// laid out on a small phone and at a doubled system font, in English and
// Arabic. A RenderFlex overflow or any other layout exception fails the case.
// This proves the layout does not break; it does not prove how it looks.

import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/email_change_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/locale_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/login_view.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/signup_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/contact_us_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/edit_profile_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/feedback_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/language_view.dart';
import 'package:broker_wallet/src/views/Screens/home/Profile/profile_view.dart';
import 'package:broker_wallet/src/views/Widgets/email_addition_dialog.dart';
import 'package:broker_wallet/src/views/Widgets/email_change_sheet.dart';
import 'package:broker_wallet/src/views/Widgets/list_state_views.dart';
import 'package:broker_wallet/src/views/Widgets/phone_addition_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'r2_test_fakes.dart';
import 'r3_test_fakes.dart';
import 'responsive_harness.dart';

class _Gateway implements EmailChangeCapability {
  @override
  EmailChangeState? get currentEmailChange => const EmailChangeState(
        ownerUid: 'u',
        confirmedEmail: 'someone.with.a.long.address@example.com',
      );
  @override
  Stream<EmailChangeState?> get emailChangeChanges => const Stream.empty();
  @override
  Future<EmailChangeState> requestEmailChange(String newEmail) async =>
      currentEmailChange!;
  @override
  Future<EmailChangeState> resendEmailChange() async => currentEmailChange!;
  @override
  Future<EmailChangeState?> refreshEmailChange() async => currentEmailChange;
}

typedef _Show = Future<void> Function(WidgetTester tester, ResponsiveCase c);

Future<void> _page(WidgetTester tester, ResponsiveCase c, Widget home) =>
    pumpResponsive(tester, c, home: home);

Future<void> _overlay(
  WidgetTester tester,
  ResponsiveCase c,
  Future<void> Function(BuildContext context) open,
) async {
  await pumpResponsive(tester, c,
      home: const Scaffold(body: SizedBox.expand()));
  final context = tester.element(find.byType(Scaffold));
  // ignore: unawaited_futures
  open(context);
  await tester.pumpAndSettle();
  expectNoLayoutException(tester, c);
}

void main() {
  setUpAll(prepareResponsiveAssets);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final screens = <String, _Show>{
    'edit profile': (t, c) => _page(
          t,
          c,
          withR3ScreenProviders(EditProfileView(
            userRepository: QuietUserRepository(),
            authRepository: QuietAuthRepository(),
          )),
        ),
    'login': (t, c) => _page(t, c, const SignInView()),
    'signup': (t, c) => _page(
          t,
          c,
          ChangeNotifierProvider<AuthViewModel>(
            create: (_) => AuthViewModel(
              authRepository: QuietAuthRepository(),
              userRepository: QuietUserRepository(),
              autoInitialize: false,
            ),
            child: const SignUpView(),
          ),
        ),
    'language': (t, c) {
      final vm = LocaleViewModel();
      addTearDown(vm.dispose);
      return _page(
        t,
        c,
        ChangeNotifierProvider.value(value: vm, child: const LanguageView()),
      );
    },
    'profile': (t, c) => _page(
          t,
          c,
          withR3ScreenProviders(
            ProfileView(userRepository: QuietUserRepository()),
          ),
        ),
    'feedback': (t, c) =>
        _page(t, c, withR3ScreenProviders(const FeedbackView())),
    'contact us': (t, c) =>
        _page(t, c, withR3ScreenProviders(const ContactUsView())),
    'list empty state': (t, c) => _page(
          t,
          c,
          const Scaffold(
            body: ListEmptyState(
              iconAsset: 'assets/icons/brokers-svg.svg',
              title: 'There are no brokers yet in this account',
              message: 'Add your first broker to see it here in the list',
            ),
          ),
        ),
    'list error state': (t, c) => _page(
          t,
          c,
          const Scaffold(
            body: ListErrorState(
              title: 'Could not load the list right now',
              message: 'Check the connection and pull down to try again',
            ),
          ),
        ),
    'phone dialog': (t, c) => _overlay(
          t,
          c,
          (context) => showDialog<void>(
            context: context,
            builder: (_) => PhoneAdditionDialog(onSubmit: (_) async {}),
          ),
        ),
    'email addition': (t, c) => _overlay(
          t,
          c,
          (context) => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.transparent,
            builder: (_) => EmailAdditionDialog(onSubmit: (_, __, ___) {}),
          ),
        ),
    'email change sheet': (t, c) {
      final vm = EmailChangeViewModel(
        gateway: _Gateway(),
        observeLifecycle: false,
      );
      return _overlay(
        t,
        c,
        (context) => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => EmailChangeSheet(viewModel: vm),
        ),
      );
    },
  };

  for (final size in const [Size(320, 568), Size(360, 740)]) {
    for (final scale in const [1.0, 2.0]) {
      for (final lang in const ['en', 'ar']) {
        final c = ResponsiveCase(
          size,
          locale: Locale(lang),
          textScale: scale,
          safeArea: const EdgeInsets.only(top: 24, bottom: 16),
        );
        screens.forEach((name, show) {
          testWidgets('$name: $c', (tester) async {
            await show(tester, c);
            expectNoLayoutException(tester, c);
          });
        });
      }
    }
  }
}
