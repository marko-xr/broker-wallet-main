// The shared text input (AppTextField): the caret and the keyboard's composing
// region survive a parent that echoes every keystroke, the direction follows
// the typed text, and the field never writes to its controller.
//
// What flutter_test cannot show and the owner checks on the phone: a real
// Samsung or Gboard keyboard, the shaping of mixed Arabic and Latin runs, and
// where the caret is drawn inside them.
//
// Arabic text is written with \u escapes so this file reads the same in any
// editor. Widget tests: drive the keyboard with `tester.pump()`, never
// `pumpEventQueue()` (it hangs inside the fake-async zone).

import 'package:broker_wallet/src/common/input/input_formatters.dart';
import 'package:broker_wallet/src/common/input/text_controller_selection.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const String _arabicWord = 'مرحبا'; // "hello"
const String _arabicSentence = 'مرحبا بك'; // "hello you"
const String _arabicDigits = '١٢٣'; // 123

/// Counts the calls to the `text` setter, the call that drops the caret.
class _CountingController extends TextEditingController {
  int textWrites = 0;

  @override
  set text(String newText) {
    textWrites++;
    super.text = newText;
  }
}

/// A screen the way the real ones work: it keeps a copy of what was typed and
/// rebuilds on every keystroke, as `notifyListeners()` on a ViewModel does.
class _EchoScreen extends StatefulWidget {
  const _EchoScreen({
    required this.controller,
    this.direction = AppTextDirection.auto,
    this.onFocusLost,
    this.formatters,
    this.onChangedProbe,
  });

  final TextEditingController controller;
  final AppTextDirection direction;
  final VoidCallback? onFocusLost;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChangedProbe;

  @override
  State<_EchoScreen> createState() => _EchoScreenState();
}

class _EchoScreenState extends State<_EchoScreen> {
  String mirror = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          AppTextField(
            controller: widget.controller,
            hint: 'hint',
            direction: widget.direction,
            inputFormatters: widget.formatters,
            onFocusLost: widget.onFocusLost,
            onChanged: (value) {
              widget.onChangedProbe?.call(value);
              setState(() => mirror = value);
            },
          ),
          Text('mirror:$mirror'),
          const TextField(key: Key('other')),
        ],
      ),
    );
  }
}

Widget _app(Widget home, {TextDirection screen = TextDirection.rtl}) {
  return MaterialApp(
    builder: (context, child) =>
        Directionality(textDirection: screen, child: child!),
    home: home,
  );
}

TextField _inner(WidgetTester tester) =>
    tester.widget<TextField>(find.descendant(
      of: find.byType(AppTextField),
      matching: find.byType(TextField),
    ));

void main() {
  testWidgets(
      'a parent that echoes each keystroke leaves caret and composing alone',
      (tester) async {
    final controller = _CountingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(_EchoScreen(controller: controller)));
    await tester.showKeyboard(find.byType(AppTextField));

    // The keyboard types an Arabic sentence, still composing the last word.
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: _arabicSentence,
      selection: TextSelection.collapsed(offset: _arabicSentence.length),
      composing: TextRange(start: 6, end: _arabicSentence.length),
    ));
    await tester.pump();
    expect(find.text('mirror:$_arabicSentence'), findsOneWidget);

    // The user puts the caret in the middle and deletes one letter there.
    const afterDelete = 'مرحب بك';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: afterDelete,
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange.empty,
    ));
    await tester.pump();

    expect(controller.text, afterDelete);
    expect(controller.selection, const TextSelection.collapsed(offset: 3));
    expect(controller.textWrites, 0, reason: 'the field must never write text');
  });

  testWidgets(
      'the composing region sent by the keyboard is not cleared by the echo',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(_EchoScreen(controller: controller)));
    await tester.showKeyboard(find.byType(AppTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: _arabicWord,
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 0, end: 5),
    ));
    await tester.pump();

    expect(controller.value.composing, const TextRange(start: 0, end: 5));
  });

  testWidgets('onChanged reports edits only, not caret moves or outside writes',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final seen = <String>[];
    await tester.pumpWidget(_app(
      _EchoScreen(controller: controller, onChangedProbe: seen.add),
    ));
    await tester.showKeyboard(find.byType(AppTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'abc',
      selection: TextSelection.collapsed(offset: 3),
    ));
    await tester.pump();
    expect(seen, ['abc']);

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'abc',
      selection: TextSelection.collapsed(offset: 1),
    ));
    await tester.pump();
    expect(seen, ['abc'], reason: 'a caret move is not an edit');

    controller.replaceTextKeepingSelection('abcdef');
    await tester.pump();
    expect(seen, ['abc'], reason: 'text set from outside is not an edit');
    expect(controller.selection, const TextSelection.collapsed(offset: 1));
  });

  group('direction', () {
    testWidgets('auto follows the first strong character in an Arabic screen',
        (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(_EchoScreen(controller: controller)));

      expect(_inner(tester).textDirection, TextDirection.rtl);

      await tester.enterText(find.byType(AppTextField), 'Villa');
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.ltr);

      // An Arabic letter later in the text does not flip the paragraph.
      await tester.enterText(find.byType(AppTextField), 'Villa $_arabicWord');
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.ltr);

      // Digits after the word keep it.
      await tester.enterText(find.byType(AppTextField), 'Villa 12');
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.ltr);

      await tester.enterText(find.byType(AppTextField), _arabicWord);
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.rtl);
    });

    testWidgets('digits alone never flip the field, emptying it resets it',
        (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(_EchoScreen(controller: controller)));

      await tester.enterText(find.byType(AppTextField), '12');
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.rtl);

      await tester.enterText(find.byType(AppTextField), 'Villa');
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.ltr);

      await tester.enterText(find.byType(AppTextField), '');
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.rtl);
    });

    testWidgets('an English screen follows Arabic text as right to left',
        (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(_EchoScreen(controller: controller), screen: TextDirection.ltr),
      );

      expect(_inner(tester).textDirection, TextDirection.ltr);
      await tester.enterText(find.byType(AppTextField), _arabicWord);
      await tester.pump();
      expect(_inner(tester).textDirection, TextDirection.rtl);
    });

    testWidgets('typing a word letter by letter keeps one direction',
        (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(_EchoScreen(controller: controller)));
      await tester.showKeyboard(find.byType(AppTextField));

      final textDirections = <TextDirection?>[];
      for (final text in ['V', 'Vi', 'Vil', 'Vill', 'Villa']) {
        tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ));
        await tester.pump();
        textDirections.add(_inner(tester).textDirection);
      }
      expect(textDirections.toSet(), {TextDirection.ltr});
    });

    testWidgets('ltr mode keeps the text on the screen start side in Arabic',
        (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(
        _EchoScreen(controller: controller, direction: AppTextDirection.ltr),
      ));

      var field = _inner(tester);
      expect(field.textDirection, TextDirection.ltr);
      // `end` of a left-to-right field is its right edge: the Arabic start side.
      expect(field.textAlign, TextAlign.end);

      await tester.enterText(find.byType(AppTextField), _arabicWord);
      await tester.pump();
      field = _inner(tester);
      expect(field.textDirection, TextDirection.ltr, reason: 'ltr never flips');
    });

    testWidgets('ltr mode in an English screen is plain start alignment',
        (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(
        _EchoScreen(controller: controller, direction: AppTextDirection.ltr),
        screen: TextDirection.ltr,
      ));

      expect(_inner(tester).textAlign, TextAlign.start);
    });
  });

  testWidgets('Arabic digits are converted by the number formatters',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(
      _EchoScreen(
        controller: controller,
        formatters: AppInputFormatters.decimal(),
      ),
    ));

    await tester.enterText(find.byType(AppTextField), _arabicDigits);
    await tester.pump();

    expect(controller.text, '123');
    expect(find.text('mirror:123'), findsOneWidget);
  });

  testWidgets('onFocusLost fires once, when the user leaves the field',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    var lost = 0;
    await tester.pumpWidget(_app(
      _EchoScreen(controller: controller, onFocusLost: () => lost++),
    ));

    await tester.tap(find.byType(AppTextField));
    await tester.pump();
    expect(lost, 0);

    await tester.tap(find.byKey(const Key('other')));
    await tester.pump();
    expect(lost, 1);
  });

  testWidgets('a replaced controller is followed and the old one released',
      (tester) async {
    final first = TextEditingController(text: 'Villa');
    final second = TextEditingController(text: _arabicWord);
    addTearDown(first.dispose);
    addTearDown(second.dispose);

    Widget screen(TextEditingController controller) => _app(
          Scaffold(body: AppTextField(controller: controller)),
        );

    await tester.pumpWidget(screen(first));
    expect(_inner(tester).textDirection, TextDirection.ltr);

    await tester.pumpWidget(screen(second));
    expect(_inner(tester).textDirection, TextDirection.rtl);

    // The first controller is no longer listened to.
    first.text = 'Other';
    await tester.pump();
    expect(_inner(tester).textDirection, TextDirection.rtl);
  });

  testWidgets('the multi-line box and the single-line box both build',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_app(Scaffold(
      body: Column(
        children: [
          AppTextField(controller: controller, hint: 'one'),
          AppTextField(
            controller: TextEditingController(),
            hint: 'many',
            minLines: 3,
            maxLines: 7,
          ),
        ],
      ),
    )));

    expect(find.byType(AppTextField), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
