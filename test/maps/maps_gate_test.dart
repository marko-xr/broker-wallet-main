// Every map in the app sits under MapsGate: a map is built only while this
// build may show one, and otherwise the person sees "Map not available" in
// their language, in either appearance, with the rest of the screen working.

import 'dart:async';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/themes/app_theme.dart';
import 'package:broker_wallet/src/config/maps_config.dart';
import 'package:broker_wallet/src/services/maps_runtime.dart';
import 'package:broker_wallet/src/services/web_maps_load_result.dart';
import 'package:broker_wallet/src/views/Widgets/maps_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../responsive/responsive_harness.dart';

const _mapKey = ValueKey('the-map');

Future<void> _pump(
  WidgetTester tester, {
  required MapsRuntime runtime,
  String language = 'en',
  bool dark = false,
  bool compact = false,
}) async {
  await tester.pumpWidget(MaterialApp(
    locale: Locale(language),
    supportedLocales: const [Locale('en'), Locale('ar')],
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    home: Scaffold(
      body: Column(children: [
        const Text('other content'),
        SizedBox(
          height: compact ? 140 : 400,
          child: MapsGate(
            runtime: runtime,
            compact: compact,
            mapBuilder: (_) => const SizedBox.expand(key: _mapKey),
          ),
        ),
      ]),
    ),
  ));
  await tester.pumpAndSettle();
}

/// A build without a selection: resolves to "not selected".
MapsRuntime _unselected() => MapsRuntime(
      selection: (environment: null, reason: MapsUnavailableReason.notSelected),
      isWeb: false,
    );

/// A phone build whose native answer never arrives.
MapsRuntime _undecided() => MapsRuntime(
      selection: (environment: MapsEnvironment.development, reason: null),
      nativeStatus: () => Completer<MapsNativeStatus?>().future,
      isWeb: false,
    );

void main() {
  setUpAll(prepareResponsiveAssets);
  tearDown(MapsRuntime.debugReset);

  testWidgets('builds the map when this build may show one', (tester) async {
    final runtime = MapsRuntime(
      selection: (environment: MapsEnvironment.development, reason: null),
      nativeStatus: () async => const MapsNativeStatus(
          environment: 'development', keyConfigured: true),
      isWeb: false,
    );
    await _pump(tester, runtime: runtime);

    expect(find.byKey(_mapKey), findsOneWidget);
    expect(find.byKey(const ValueKey('maps-unavailable')), findsNothing);
  });

  testWidgets('no map is ever built without a key, and the screen stays',
      (tester) async {
    final runtime = MapsRuntime(
      selection: (environment: MapsEnvironment.production, reason: null),
      nativeStatus: () async => const MapsNativeStatus(
          environment: 'production', keyConfigured: false),
      isWeb: false,
    );
    await _pump(tester, runtime: runtime);

    expect(find.byKey(_mapKey), findsNothing);
    expect(find.text('Map not available'), findsOneWidget);
    expect(find.text('other content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('while undecided, nothing of the map is built', (tester) async {
    final runtime = _undecided();
    await _pump(tester, runtime: runtime);
    expect(runtime.availability.value.pending, isTrue);
    expect(find.byKey(_mapKey), findsNothing);
    expect(find.byKey(const ValueKey('maps-unavailable')), findsNothing);
  });

  for (final language in ['en', 'ar']) {
    for (final dark in [false, true]) {
      for (final compact in [false, true]) {
        testWidgets(
            'unavailable notice: $language ${dark ? 'dark' : 'light'}'
            '${compact ? ' compact' : ''}', (tester) async {
          final runtime = _unselected();
          await _pump(tester,
              runtime: runtime,
              language: language,
              dark: dark,
              compact: compact);

          final expected =
              language == 'ar' ? 'الخريطة غير متاحة' : 'Map not available';
          expect(find.text(expected), findsOneWidget);
          expect(find.byKey(_mapKey), findsNothing);
          final direction = Directionality.of(
              tester.element(find.byKey(const ValueKey('maps-unavailable'))));
          expect(direction,
              language == 'ar' ? TextDirection.rtl : TextDirection.ltr);
          // The reason is never shown to the person.
          expect(find.textContaining('notSelected'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('a web key refused later replaces the map with the notice',
      (tester) async {
    void Function()? refuse;
    final runtime = MapsRuntime(
      selection: (environment: MapsEnvironment.development, reason: null),
      webLoader: ({onAuthFailure}) async {
        refuse = onAuthFailure;
        return WebMapsLoadResult.loaded;
      },
      isWeb: true,
    );
    await _pump(tester, runtime: runtime);
    expect(find.byKey(_mapKey), findsOneWidget);

    refuse!();
    await tester.pumpAndSettle();

    expect(find.byKey(_mapKey), findsNothing);
    expect(find.text('Map not available'), findsOneWidget);
  });

  testWidgets('without a selection the app-wide gate shows the notice',
      (tester) async {
    // The real instance of this test build: BW_MAPS_ENV is not passed.
    MapsRuntime.debugReset();
    await _pump(tester, runtime: MapsRuntime.instance);
    expect(find.byKey(_mapKey), findsNothing);
    expect(find.text('Map not available'), findsOneWidget);
  });
}
