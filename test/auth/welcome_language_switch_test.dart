import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/viewmodels/locale_viewmodel.dart';
import 'package:broker_wallet/src/views/Screens/Sign-Up-Log-In/welcome_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../responsive/responsive_harness.dart';

/// The app root as `lib/app.dart` builds it, as far as language goes.
Widget _app(LocaleViewModel locales) => ChangeNotifierProvider.value(
      value: locales,
      child: Consumer<LocaleViewModel>(
        builder: (_, vm, __) => MaterialApp(
          locale: vm.locale,
          supportedLocales: const [Locale('en'), Locale('ar')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => Directionality(
            textDirection: vm.locale.languageCode == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: child!,
          ),
          home: const WelcomeView(),
        ),
      ),
    );

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'languageCode': 'en'});
    await prepareResponsiveAssets();
  });

  for (final size in const [Size(360, 740), Size(393, 852), Size(800, 1280)]) {
    testWidgets('switching the language moves nothing on Welcome, $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(LocaleViewModel()));
      await tester.pumpAndSettle();

      // Where everything that is not a word sits.
      List<Rect> frame() => [
            tester.getRect(find.byType(SvgPicture)),
            tester.getRect(find.byType(ElevatedButton)),
            tester.getRect(find.byType(OutlinedButton)),
            tester.getRect(find.text('English')),
            tester.getRect(find.text('العربية')),
          ];
      final before = frame();
      expect(find.text('Get Started'), findsOneWidget);

      for (final (tap, words) in const [
        ('العربية', 'ابدأ الآن'),
        ('English', 'Get Started'),
      ]) {
        await tester.tap(find.text(tap));
        // The very first frame already has the new words and direction.
        await tester.pump();
        expect(find.text(words), findsOneWidget);
        expect(frame(), before);
        await tester.pumpAndSettle();
        expect(frame(), before);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the four Welcome buttons share one height and width of edges',
      (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(LocaleViewModel()));
    await tester.pumpAndSettle();

    Rect picker(String label) => tester.getRect(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)));
    final english = picker('English');
    final arabic = picker('العربية');
    final primary = tester.getRect(find.byType(ElevatedButton));

    expect(english.left, primary.left);
    expect(arabic.right, primary.right);
    expect(english.height, arabic.height);
    expect(english.height, greaterThanOrEqualTo(48));
  });
}
