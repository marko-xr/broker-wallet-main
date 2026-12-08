// The three boxes of the shared text field (AppFieldStyle): the Add screens'
// outlined field, the Quotation form's flat field and its table cell. These
// tests pin their sizes, and which is outlined and which is filled; behaviour
// (caret, direction) is covered by app_text_field_test.dart.
//
// Widget tests: drive with `tester.pump()`, never `pumpEventQueue()`.

import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
      builder: (context, c) =>
          Directionality(textDirection: TextDirection.rtl, child: c!),
      home: Scaffold(body: Center(child: SizedBox(width: 300, child: child))),
    );

TextField _inner(WidgetTester tester) => tester.widget<TextField>(
      find.descendant(
        of: find.byType(AppValueTextField),
        matching: find.byType(TextField),
      ),
    );

Border? _outline(WidgetTester tester) =>
    (_box(tester).foregroundDecoration as BoxDecoration?)?.border as Border?;

Container _box(WidgetTester tester) => tester.widget<Container>(
      find
          .descendant(
            of: find.byType(AppValueTextField),
            matching: find.byType(Container),
          )
          .first,
    );

void main() {
  group('outlined', () {
    testWidgets('is exactly 52 high and draws an outline', (tester) async {
      await tester.pumpWidget(_app(
        AppValueTextField(value: '', hint: 'name', onChanged: (_) {}),
      ));

      expect(tester.getSize(find.byType(AppValueTextField)).height, 52);
      expect(_box(tester).foregroundDecoration, isNotNull);
    });
  });

  group('flat', () {
    testWidgets('is at least 52 high, filled, and outlined only when focused',
        (tester) async {
      await tester.pumpWidget(_app(
        AppValueTextField(
          style: AppFieldStyle.flat,
          value: '',
          hint: 'name',
          onChanged: (_) {},
        ),
      ));

      expect(
        tester.getSize(find.byType(AppValueTextField)).height,
        greaterThanOrEqualTo(52),
      );
      expect(_outline(tester), isNull);
      final before = tester.state(find.byType(EditableText));

      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(_outline(tester), isNotNull);
      expect(
        tester.state(find.byType(EditableText)),
        same(before),
        reason: 'focusing must not recreate the field: it would drop the '
            'keyboard',
      );
    });

    testWidgets('the notes box is at least 84 high and grows with its text',
        (tester) async {
      final long = List.filled(12, 'line').join('\n');

      await tester.pumpWidget(_app(
        AppValueTextField(
          style: AppFieldStyle.flat,
          minLines: 3,
          maxLines: 7,
          value: '',
          hint: 'notes',
          onChanged: (_) {},
        ),
      ));
      final empty = tester.getSize(find.byType(AppValueTextField)).height;
      expect(empty, greaterThanOrEqualTo(84));

      await tester.pumpWidget(_app(
        AppValueTextField(
          style: AppFieldStyle.flat,
          minLines: 3,
          maxLines: 7,
          value: long,
          hint: 'notes',
          onChanged: (_) {},
        ),
      ));
      await tester.pump();
      final full = tester.getSize(find.byType(AppValueTextField)).height;
      expect(full, greaterThan(empty));
    });
  });

  group('compact', () {
    testWidgets('is a filled, dense cell of at least 52 with no border',
        (tester) async {
      await tester.pumpWidget(_app(
        AppValueTextField(
          style: AppFieldStyle.compact,
          value: '',
          hint: 'qty',
          onChanged: (_) {},
        ),
      ));

      final decoration = _inner(tester).decoration!;
      expect(decoration.isDense, isTrue);
      expect(decoration.border, InputBorder.none);
      expect((_box(tester).decoration! as BoxDecoration).color, isNotNull);
      expect(_outline(tester), isNull);
      expect(
        tester.getSize(find.byType(AppValueTextField)).height,
        greaterThanOrEqualTo(52),
      );
      expect(_inner(tester).scrollPadding, EdgeInsets.zero);
    });

    testWidgets('textAlign overrides the direction rules (number columns)',
        (tester) async {
      await tester.pumpWidget(_app(
        AppValueTextField(
          style: AppFieldStyle.compact,
          textAlign: TextAlign.end,
          keyboardType: TextInputType.number,
          value: '',
          hint: 'qty',
          onChanged: (_) {},
        ),
      ));

      expect(_inner(tester).textAlign, TextAlign.end);
    });

    testWidgets('typing in a cell reaches the screen and keeps the caret',
        (tester) async {
      var value = '';
      late StateSetter set;
      await tester.pumpWidget(_app(
        StatefulBuilder(builder: (context, setState) {
          set = setState;
          return AppValueTextField(
            style: AppFieldStyle.compact,
            value: value,
            hint: 'item',
            onChanged: (v) => set(() => value = v),
          );
        }),
      ));
      await tester.showKeyboard(find.byType(AppValueTextField));

      tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'Cable',
        selection: TextSelection.collapsed(offset: 2),
      ));
      await tester.pump();

      expect(value, 'Cable');
      expect(
        _inner(tester).controller!.selection,
        const TextSelection.collapsed(offset: 2),
        reason: 'the echo of the typed value must not move the caret',
      );
    });
  });

  testWidgets('every style builds one text field without errors',
      (tester) async {
    for (final style in AppFieldStyle.values) {
      await tester.pumpWidget(_app(
        AppValueTextField(
          style: style,
          icon: Icons.person,
          value: 'x',
          onChanged: (_) {},
        ),
      ));
      expect(find.byType(TextField), findsOneWidget, reason: '$style');
      expect(tester.takeException(), isNull, reason: '$style');
    }
  });
}
