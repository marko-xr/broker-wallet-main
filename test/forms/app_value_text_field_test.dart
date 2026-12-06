// AppValueTextField: the `value:` / `onChanged:` form the Add screens use.
// Typing is echoed back by the screen on every keystroke and must leave the
// caret and the keyboard's composing region alone; only a value that changes
// from outside replaces the text, and it keeps the caret.
//
// Arabic text is written with \u escapes so this file reads the same in any
// editor. Widget tests: drive the keyboard with `tester.pump()`, never
// `pumpEventQueue()`.

import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String _arabicSentence = 'مرحبا بك'; // "hello you"

/// A screen the way the Add forms work: a ViewModel-like holder that stores
/// what was typed and rebuilds everything on every keystroke.
class _Screen extends StatefulWidget {
  const _Screen({super.key, this.initial = ''});

  final String initial;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  late String vmValue = widget.initial;
  int notifications = 0;

  /// What a draft restore or a reset does: the holder changes by itself.
  void setFromOutside(String value) => setState(() => vmValue = value);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          AppValueTextField(
            value: vmValue,
            hint: 'name',
            onChanged: (value) => setState(() {
              vmValue = value;
              notifications++;
            }),
          ),
          Text('vm:$vmValue'),
        ],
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
  testWidgets('the first build shows the value the screen already holds',
      (tester) async {
    await tester.pumpWidget(_app(const _Screen(initial: 'Marina Tower')));

    expect(_inner(tester).controller!.text, 'Marina Tower');
  });

  testWidgets('typing, echoed on every keystroke, keeps caret and composing',
      (tester) async {
    await tester.pumpWidget(_app(const _Screen()));
    await tester.showKeyboard(find.byType(AppValueTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: _arabicSentence,
      selection: TextSelection.collapsed(offset: 8),
      composing: TextRange(start: 6, end: 8),
    ));
    await tester.pump();
    expect(find.text('vm:$_arabicSentence'), findsOneWidget);
    expect(
      _inner(tester).controller!.value.composing,
      const TextRange(start: 6, end: 8),
      reason: 'the echo must not clear the composing region',
    );

    // A delete in the middle of the text.
    const afterDelete = 'مرحب بك';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: afterDelete,
      selection: TextSelection.collapsed(offset: 3),
    ));
    await tester.pump();

    final controller = _inner(tester).controller!;
    expect(controller.text, afterDelete);
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
  });

  testWidgets('a value changed from outside replaces the text', (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key, initial: 'Old name')));

    key.currentState!.setFromOutside('Restored draft');
    await tester.pump();

    final controller = _inner(tester).controller!;
    expect(controller.text, 'Restored draft');
    expect(controller.selection.isValid, isTrue);
    expect(controller.selection, const TextSelection.collapsed(offset: 14));
  });

  testWidgets('a value changed from outside keeps a caret in the middle',
      (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key, initial: 'Old name')));
    await tester.showKeyboard(find.byType(AppValueTextField));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'Old name',
      selection: TextSelection.collapsed(offset: 3),
    ));
    await tester.pump();

    key.currentState!.setFromOutside('Another longer name');
    await tester.pump();

    final controller = _inner(tester).controller!;
    expect(controller.text, 'Another longer name');
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
  });

  testWidgets('the screen is told about typing only, not about its own change',
      (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key)));
    await tester.showKeyboard(find.byType(AppValueTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'abc',
      selection: TextSelection.collapsed(offset: 3),
    ));
    await tester.pump();
    expect(key.currentState!.notifications, 1);

    key.currentState!.setFromOutside('xyz');
    await tester.pump();
    expect(key.currentState!.notifications, 1);
  });

  testWidgets('a rebuild with an unchanged value writes nothing',
      (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key)));
    await tester.showKeyboard(find.byType(AppValueTextField));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'abcdef',
      // The caret sits inside the word being composed, as it does while typing
      // (Flutter itself drops a composing region the selection is outside of).
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 4, end: 6),
    ));
    await tester.pump();

    key.currentState!.setFromOutside('abcdef'); // same text, forced rebuild
    await tester.pump();

    final value = _inner(tester).controller!.value;
    expect(value.selection, const TextSelection.collapsed(offset: 5));
    expect(value.composing, const TextRange(start: 4, end: 6));
  });
}
