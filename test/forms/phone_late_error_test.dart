// The phone field's error shows "late": not while the number is first being
// typed, but once the field was left or Save was pressed, and from then on it
// follows the text and clears the moment the number is valid.
//
// Widget tests: drive the keyboard with `tester.pump()`, never
// `pumpEventQueue()`.

import 'package:broker_wallet/src/common/input/form_submit_signal.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/views/Widgets/input_phone_validation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Loc extends AppLocalizations {
  _Loc() : super(const Locale('en'));

  @override
  String translate(String key) => key;
}

class _Screen extends StatefulWidget {
  const _Screen({
    this.validateInternally = true,
    this.phoneError,
  });

  final bool validateInternally;
  final String? phoneError;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  String phone = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          PhoneInputWidget(
            countryCode: '+971',
            value: phone,
            onChanged: (v) => setState(() => phone = v),
            localization: _Loc(),
            showError: phone.isNotEmpty || widget.phoneError != null,
            validateInternally: widget.validateInternally,
            phoneError: widget.phoneError,
            outlined: true,
          ),
          const TextField(key: Key('other')),
          Builder(
            builder: (ctx) => ElevatedButton(
              key: const Key('save'),
              onPressed: () => FormSubmitSignal.fire(ctx),
              child: const Text('save'),
            ),
          ),
        ],
      ),
    );
  }
}

Finder get _phoneField => find.byType(TextField).first;
final _error = find.text('phoneNumberTooShort');

void main() {
  testWidgets('no error while the first digits are typed', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Screen()));

    await tester.enterText(_phoneField, '5');
    await tester.pump();
    expect(_error, findsNothing);

    await tester.enterText(_phoneField, '5528851');
    await tester.pump();
    expect(_error, findsNothing);
  });

  testWidgets('the error appears when the field is left', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Screen()));

    await tester.enterText(_phoneField, '5528851');
    await tester.pump();
    expect(_error, findsNothing);

    await tester.tap(find.byKey(const Key('other')));
    await tester.pump();
    expect(_error, findsOneWidget);
  });

  testWidgets('after it shows, the error clears as soon as the number is valid',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Screen()));

    await tester.enterText(_phoneField, '5528851');
    await tester.tap(find.byKey(const Key('other')));
    await tester.pump();
    expect(_error, findsOneWidget);

    await tester.enterText(_phoneField, '552885142');
    await tester.pump();
    expect(_error, findsNothing);
  });

  testWidgets('Save reveals the error without the field being left',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Screen()));

    await tester.enterText(_phoneField, '5528851');
    await tester.pump();
    expect(_error, findsNothing);

    await tester.tap(find.byKey(const Key('save')));
    await tester.pump();
    expect(_error, findsOneWidget);
  });

  testWidgets('an empty field never shows an error', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Screen()));

    await tester.tap(_phoneField);
    await tester.pump();
    await tester.tap(find.byKey(const Key('save')));
    await tester.pump();
    expect(_error, findsNothing);
  });

  testWidgets('a caller-provided error is shown at once (Login, Signup)',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: _Screen(validateInternally: false, phoneError: 'callerError'),
    ));
    await tester.pump();

    expect(find.text('callerError'), findsOneWidget);
  });
}
