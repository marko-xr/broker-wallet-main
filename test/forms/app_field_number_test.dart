// The number boxes of the Offer and Request forms on the shared field: the
// leading widget and the spacing they always had, and Arabic digits typed on an
// Arabic keyboard becoming the Latin digits the app stores.
//
// Arabic text is written with \u escapes so this file reads the same in any
// editor. Widget tests: drive the keyboard with `tester.pump()`, never
// `pumpEventQueue()`.

import 'package:broker_wallet/src/common/input/input_formatters.dart';
import 'package:broker_wallet/src/views/Widgets/app_value_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// "٣٤٫٥" written with escapes: Arabic-Indic 3, 4, the Arabic decimal mark, 5.
const String _arabicDecimal = '٣٤٫٥';

class _Screen extends StatefulWidget {
  const _Screen({required this.builder});

  final Widget Function(String value, ValueChanged<String> onChanged) builder;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  String value = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SizedBox(
          width: 320,
          child: widget.builder(value, (v) => setState(() => value = v)),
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
  testWidgets('leadingBuilder gets the icon colour and the spacing is kept',
      (tester) async {
    Color? received;
    const leadingKey = Key('leading');
    await tester.pumpWidget(_app(_Screen(
      builder: (value, onChanged) => AppValueTextField(
        horizontalPadding: 16,
        leadingGap: 10,
        leadingBuilder: (color) {
          received = color;
          return const SizedBox(key: leadingKey, width: 22, height: 22);
        },
        value: value,
        onChanged: onChanged,
      ),
    )));

    expect(received, isNotNull);
    final box = tester.getRect(find.byType(AppValueTextField));
    final leading = tester.getRect(find.byKey(leadingKey));
    final field = tester.getRect(find.byType(TextField));
    // Right to left: the leading widget sits at the right end.
    expect(box.right - leading.right, 16);
    expect(leading.left - field.right, 10);
    expect(tester.getSize(find.byType(AppValueTextField)).height, 52);
  });

  testWidgets('a suffix sits at the far end of the box', (tester) async {
    const suffixKey = Key('suffix');
    await tester.pumpWidget(_app(_Screen(
      builder: (value, onChanged) => AppValueTextField(
        horizontalPadding: 16,
        suffix: const SizedBox(key: suffixKey, width: 30, height: 20),
        value: value,
        onChanged: onChanged,
      ),
    )));

    final box = tester.getRect(find.byType(AppValueTextField));
    final suffix = tester.getRect(find.byKey(suffixKey));
    expect(suffix.left - box.left, 16);
  });

  testWidgets('the decimal box turns Arabic digits into Latin ones',
      (tester) async {
    await tester.pumpWidget(_app(_Screen(
      builder: (value, onChanged) => AppValueTextField(
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: AppInputFormatters.decimal(),
        value: value,
        onChanged: onChanged,
      ),
    )));
    await tester.showKeyboard(find.byType(AppValueTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: _arabicDecimal,
      selection: TextSelection.collapsed(offset: 4),
    ));
    await tester.pump();

    expect(_inner(tester).controller!.text, '34.5');
    expect(
      _inner(tester).controller!.selection,
      const TextSelection.collapsed(offset: 4),
    );
  });

  testWidgets('the decimal box still refuses letters', (tester) async {
    await tester.pumpWidget(_app(_Screen(
      builder: (value, onChanged) => AppValueTextField(
        inputFormatters: AppInputFormatters.decimal(),
        value: value,
        onChanged: onChanged,
      ),
    )));
    await tester.showKeyboard(find.byType(AppValueTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '12a٣',
      selection: TextSelection.collapsed(offset: 4),
    ));
    await tester.pump();

    expect(_inner(tester).controller!.text, '123');
  });

  testWidgets('the price box converts digits and keeps the caret',
      (tester) async {
    String? reported;
    await tester.pumpWidget(_app(_Screen(
      builder: (value, onChanged) => AppValueTextField(
        keyboardType: TextInputType.number,
        inputFormatters: const [DigitNormalizingFormatter()],
        value: value,
        onChanged: (v) {
          reported = v;
          onChanged(v);
        },
      ),
    )));
    await tester.showKeyboard(find.byType(AppValueTextField));

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '١٢٣',
      selection: TextSelection.collapsed(offset: 2),
    ));
    await tester.pump();

    expect(reported, '123');
    expect(_inner(tester).controller!.text, '123');
    expect(
      _inner(tester).controller!.selection,
      const TextSelection.collapsed(offset: 2),
    );
  });
}
