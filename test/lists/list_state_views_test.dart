// Every list says "nothing here" and "could not load" in one look: the six
// list screens use the shared state widgets instead of drawing their own.

import 'dart:io';

import 'package:broker_wallet/src/views/Widgets/list_state_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  testWidgets('the empty state shows its icon, title, message and action', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListEmptyState(
            icon: Icons.home_outlined,
            title: 'Nothing yet',
            message: 'Add the first one',
            action: TextButton(onPressed: () {}, child: const Text('Show all')),
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.text('Nothing yet'), findsOneWidget);
    expect(find.text('Add the first one'), findsOneWidget);
    expect(find.text('Show all'), findsOneWidget);
  });

  testWidgets('the error state is drawn in the theme error colour', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ListErrorState(title: 'Could not load', message: 'Try again'),
        ),
      ),
    );

    final colors = Theme.of(tester.element(find.byType(ListErrorState)))
        .colorScheme;
    final icon = tester.widget<Icon>(find.byIcon(Icons.wifi_off_rounded));
    expect(icon.color, colors.error);
    expect(find.text('Could not load'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('a large text size scrolls instead of overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 480),
            textScaler: TextScaler.linear(2),
          ),
          child: const Scaffold(
            body: ListEmptyState(
              icon: Icons.sell_outlined,
              title: 'There is nothing to show for this filter yet',
              message: 'Change the filter or add the first one to see it here',
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  test('the six list screens use the shared state widgets', () {
    for (final name in [
      'brokers',
      'offices',
      'owners',
      'watchmen',
      'offers',
      'requests',
    ]) {
      final source = _read('lib/src/views/Screens/ViewLists/${name}_list_view.dart');
      expect(source, contains('ListEmptyState('), reason: name);
      if (['brokers', 'offices', 'owners', 'watchmen'].contains(name)) {
        expect(source, contains('ListErrorState('), reason: name);
        expect(source, isNot(contains('Icons.wifi_off_rounded')), reason: name);
      }
      expect(source, isNot(contains('Color(0xFFFFE6E6)')), reason: name);
    }
  });
}
