// PhoneInputWidget keeps the caret when the screen echoes the number back or
// changes it from outside: the field used to write `controller.text`, which
// drops the caret.
//
// Widget tests: drive the keyboard with `tester.pump()`, never
// `pumpEventQueue()`.

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/utils/uae_phone_input.dart';
import 'package:broker_wallet/src/views/Widgets/input_phone_validation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Loc extends AppLocalizations {
  _Loc() : super(const Locale('en'));

  @override
  String translate(String key) => key;
}

class _Screen extends StatefulWidget {
  const _Screen({super.key});

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  String phone = '';

  void setFromOutside(String value) => setState(() => phone = value);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PhoneInputWidget(
        countryCode: '+971',
        value: phone,
        onChanged: (v) => setState(() => phone = v),
        localization: _Loc(),
        validateInternally: false,
      ),
    );
  }
}

Widget _app(Widget home) => MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: home,
    );

TextField _inner(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField));

void main() {
  testWidgets('typing in the middle keeps the caret through the echo',
      (tester) async {
    await tester.pumpWidget(_app(const _Screen()));
    await tester.showKeyboard(find.byType(TextField));

    final shown = UaePhoneInput.displayFor('0501234567');
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: shown,
      selection: const TextSelection.collapsed(offset: 3),
    ));
    await tester.pump();

    final controller = _inner(tester).controller!;
    expect(controller.text, shown);
    // The formatter decides the exact offset; what matters is that the echo
    // leaves the caret where the formatter put it, not dropped (-1).
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.baseOffset, greaterThan(0));
  });

  testWidgets('a number set from outside is shown and keeps a valid caret',
      (tester) async {
    final key = GlobalKey<_ScreenState>();
    await tester.pumpWidget(_app(_Screen(key: key)));

    key.currentState!.setFromOutside('0509876543');
    await tester.pump();

    final controller = _inner(tester).controller!;
    expect(controller.text, UaePhoneInput.displayFor('0509876543'));
    expect(controller.selection.isValid, isTrue);
  });
}
