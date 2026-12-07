// The Login and Signup field on the shared widget (AppFieldStyle.auth): the
// same 52 high outlined box they always had, email and password pinned to the
// screen's start side, and the view model's echo of every keystroke leaving the
// caret and the keyboard's composing region alone (what scrambled Arabic and
// Samsung keyboards before).
//
// Widget tests: drive the keyboard with `tester.pump()`, never
// `pumpEventQueue()`.

import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// A screen like Login: the "view model" keeps its own text and gives it back
/// as `value` on every rebuild.
class _Screen extends StatefulWidget {
  const _Screen({super.key, this.direction = AppTextDirection.auto});

  final AppTextDirection direction;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  String vmText = '';
  int focusLost = 0;

  void setFromOutside(String value) => setState(() => vmText = value);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SizedBox(
          width: 320,
          child: AppValueTextField(
            style: AppFieldStyle.auth,
            direction: widget.direction,
            hint: 'email',
            value: vmText,
            onChanged: (v) => setState(() => vmText = v),
            onFocusLost: () => focusLost++,
          ),
        ),
      ),
    );
  }
}

Widget _app(Widget home) => MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: home,
    );

TextField _inner(WidgetTester tester) => tester.widget<TextField>(
      find.descendant(
        of: find.byType(AppValueTextField),
        matching: find.byType(TextField),
      ),
    );

void main() {
  testWidgets('the auth box is 52 high, outlined, with the 1.3 line height',
      (tester) async {
    await tester.pumpWidget(_app(const _Screen()));

    expect(tester.getSize(find.byType(AppValueTextField)).height, 52);
    final field = _inner(tester);
    expect(field.style!.height, 1.3);
    expect(field.strutStyle, isNotNull);
    expect(field.textAlignVertical, TextAlignVertical.center);
    expect(field.decoration!.isCollapsed, isTrue);
    final container = tester.widget<Container>(
      find
          .descendant(
            of: find.byType(AppValueTextField),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(container.foregroundDecoration, isNotNull);
  });

  testWidgets(
      'a left-to-right field sits on the start side of an Arabic screen',
      (tester) async {
    await tester.pumpWidget(
      _app(const _Screen(direction: AppTextDirection.ltr)),
    );

    final field = _inner(tester);
    expect(field.textDirection, TextDirection.ltr);
    expect(field.textAlign, TextAlign.right);
  });

  for (final screen in TextDirection.values) {
    testWidgets('the hint of a left-to-right field sits on the start side, '
        '${screen.name} screen', (tester) async {
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) =>
            Directionality(textDirection: screen, child: child!),
        home: const _Screen(direction: AppTextDirection.ltr),
      ));

      final box = tester.getRect(find.byType(AppValueTextField));
      // The painted words of the hint, not the room the hint is given.
      final hint = tester.renderObject<RenderParagraph>(find.text('email'));
      final words = hint
          .getBoxesForSelection(
              const TextSelection(baseOffset: 0, extentOffset: 5))
          .first
          .toRect()
          .shift(hint.localToGlobal(Offset.zero));
      if (screen == TextDirection.rtl) {
        expect(box.right - words.right, lessThan(16));
      } else {
        expect(words.left - box.left, lessThan(16));
      }
    });
  }

  testWidgets('the echo of typing keeps the caret and the composing region',
      (tester) async {
    await tester.pumpWidget(_app(const _Screen()));
    await tester.showKeyboard(find.byType(AppValueTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'ali@exa',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 4, end: 7),
    ));
    await tester.pump();

    final value = _inner(tester).controller!.value;
    expect(value.text, 'ali@exa');
    expect(value.selection, const TextSelection.collapsed(offset: 6));
    expect(value.composing, const TextRange(start: 4, end: 7));
  });

  testWidgets('a value the view model changes by itself replaces the text',
      (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key)));

    key.currentState!.setFromOutside('ali@gmail.com');
    await tester.pump();

    expect(_inner(tester).controller!.text, 'ali@gmail.com');
  });

  testWidgets('onFocusLost fires once when the user leaves the field',
      (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key)));

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(key.currentState!.focusLost, 0);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    expect(key.currentState!.focusLost, 1);
  });

  testWidgets('a hidden (password) field stays hidden and left to right',
      (tester) async {
    await tester.pumpWidget(_app(Scaffold(
      body: AppValueTextField(
        style: AppFieldStyle.auth,
        direction: AppTextDirection.ltr,
        obscureText: true,
        value: 'secret',
        onChanged: (_) {},
      ),
    )));

    final field = _inner(tester);
    expect(field.obscureText, isTrue);
    expect(field.textDirection, TextDirection.ltr);
    expect(field.enableSuggestions, isFalse);
  });
}
