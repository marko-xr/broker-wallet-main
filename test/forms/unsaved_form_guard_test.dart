// Leaving a form with something unsaved asks first; with nothing unsaved it
// leaves at once; while a save runs it stays. Local widget tests of the shared
// guard with a stand-in form; the real forms use the same two calls. They do
// not prove the Android back gesture or the iOS swipe on a device.

import 'dart:convert';
import 'dart:io';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/viewmodels/form_draft.dart';
import 'package:broker_wallet/src/views/Widgets/unsaved_form_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Form extends ChangeNotifier {
  String name = '';
  bool saving = false;

  // No account, so nothing is stored and no timer runs.
  late final FormDraft draft = FormDraft(
    form: 'broker',
    changes: this,
    account: () => null,
    fields: () => {'name': name},
    restore: (fields, kept) async => true,
    reset: (fields) async {},
  );

  void change({String? name, bool? saving}) {
    this.name = name ?? this.name;
    this.saving = saving ?? this.saving;
    notifyListeners();
  }
}

final Map<String, dynamic> _en = jsonDecode(
  File('lib/src/common/localization/app_en.arb').readAsStringSync(),
) as Map<String, dynamic>;

Future<void> _openForm(WidgetTester tester, _Form form) async {
  final router = GoRouter(
    initialLocation: '/list',
    routes: [
      GoRoute(
        path: '/list',
        builder: (_, __) => const Scaffold(body: Text('LIST')),
      ),
      GoRoute(
        path: '/form',
        builder: (_, __) => ListenableBuilder(
          listenable: form,
          builder: (context, _) {
            void leave() =>
                leaveUnsavedForm(context, form.draft, saving: form.saving);
            return Scaffold(
              body: UnsavedFormGuard(
                draft: form.draft,
                saving: form.saving,
                onLeave: leave,
                child: Text('FORM ${form.name}'),
              ),
            );
          },
        ),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
  ));
  await tester.pumpAndSettle();
  router.push('/form');
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('nothing typed: back leaves at once', (tester) async {
    final form = _Form();
    await form.draft.start();
    await _openForm(tester, form);

    await _back(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('LIST'), findsOneWidget);
  });

  testWidgets('something typed: back asks, and keeping stays', (tester) async {
    final form = _Form();
    await form.draft.start();
    await _openForm(tester, form);
    form.change(name: 'Sami');
    await tester.pumpAndSettle();

    await _back(tester);
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text(_en['keepEditing'] as String));
    await tester.pumpAndSettle();
    expect(find.text('FORM Sami'), findsOneWidget);
  });

  testWidgets('something typed: discarding leaves', (tester) async {
    final form = _Form();
    await form.draft.start();
    await _openForm(tester, form);
    form.change(name: 'Sami');
    await tester.pumpAndSettle();

    await _back(tester);
    await tester.tap(find.text(_en['discard'] as String));
    await tester.pumpAndSettle();

    expect(find.text('LIST'), findsOneWidget);
    expect(form.draft.isUnsaved, isFalse);
  });

  for (final width in [360.0, 300.0]) {
    testWidgets('the two answers are equally wide at $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final form = _Form();
      await form.draft.start();
      await _openForm(tester, form);
      form.change(name: 'Sami');
      await tester.pumpAndSettle();

      await _back(tester);

      final keep =
          tester.getRect(find.byKey(const ValueKey('discard-confirm-keep')));
      final discard =
          tester.getRect(find.byKey(const ValueKey('discard-confirm-discard')));
      expect(keep.width, moreOrLessEquals(discard.width));
      if (width >= 340) {
        expect(keep.top, discard.top, reason: 'side by side');
        expect(discard.left - keep.right, moreOrLessEquals(12));
      } else {
        expect(discard.top, greaterThan(keep.bottom), reason: 'stacked');
      }
    });
  }

  testWidgets('while saving, back does nothing', (tester) async {
    final form = _Form();
    await form.draft.start();
    await _openForm(tester, form);
    form.change(name: 'Sami', saving: true);
    await tester.pumpAndSettle();

    await _back(tester);

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('FORM Sami'), findsOneWidget);
  });

  testWidgets('a record still loading can be left', (tester) async {
    final form = _Form()..saving = true; // The loading spinner; not started.
    await _openForm(tester, form);

    await _back(tester);

    expect(find.text('LIST'), findsOneWidget);
  });
}
