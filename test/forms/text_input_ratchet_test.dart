// Ratchet for the shared text input (AppTextField / AppValueTextField).
//
// Arabic text broke because a field copied its parent's value into its own
// controller on every keystroke (`controller.text = widget.value` in
// didUpdateWidget): Flutter's `text` setter drops the caret and the keyboard's
// composing region. These source checks stop that pattern, and the copy-pasted
// private field classes that carried it, from coming back. Source guards, like
// the other files in test/forms.
//
// The two allow-lists below may only shrink. A new input uses AppTextField or
// AppValueTextField; text changed from outside goes through
// `replaceTextKeepingSelection`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

String _name(File f) => f.path.replaceAll('\\', '/');

void main() {
  test('no new field copies its parent value into a controller', () {
    // Read-only, tap-to-pick fields (a date picker, the map pickup location):
    // nobody types into them, so there is no caret to lose. Never add to this
    // list for an editable field.
    const allowed = <String, int>{
      'lib/src/views/Screens/home/quotation/add_quotation_view.dart': 4,
      'lib/src/views/Widgets/pickup_location_widget.dart': 1,
    };
    final pattern = RegExp(r'\.text = widget\.|\.text = widget\b');

    final found = <String, int>{};
    for (final file in _libFiles()) {
      final count = pattern.allMatches(file.readAsStringSync()).length;
      if (count > 0) found[_name(file)] = count;
    }

    for (final entry in found.entries) {
      expect(
        entry.value,
        lessThanOrEqualTo(allowed[entry.key] ?? 0),
        reason: '${entry.key} writes a controller from widget.* '
            '(use AppValueTextField or replaceTextKeepingSelection)',
      );
    }
  });

  test('the private copy-pasted field classes are gone', () {
    final pattern = RegExp(
      r'class _(TextFieldIcon|NotesBox|LocationInput|PriceBox|'
      r'SquareFootageBox)\w* extends StatefulWidget',
    );
    final offenders = [
      for (final file in _libFiles())
        if (pattern.hasMatch(file.readAsStringSync())) _name(file),
    ];
    expect(offenders, isEmpty,
        reason: 'use AppValueTextField (a private wrapper is fine, it must '
            'not own a TextEditingController)');
  });

  test('no field rewrites a whole TextEditingValue when its parent changes',
      () {
    // The Login and Signup rewrite that cleared the composing region.
    final pattern = RegExp(
      r'didUpdateWidget[\s\S]{0,300}?\.value = TextEditingValue\(',
    );
    final offenders = [
      for (final file in _libFiles())
        if (pattern.hasMatch(file.readAsStringSync())) _name(file),
    ];
    expect(offenders, isEmpty);
  });

  test('the shared fields never write the controller they are given', () {
    for (final path in const [
      'lib/src/views/Widgets/app_text_field.dart',
      'lib/src/views/Widgets/app_value_text_field.dart',
    ]) {
      final source = File(path).readAsStringSync();
      final writes = RegExp(r'\.(text|value|selection) = ')
          .allMatches(source)
          .map((m) => m.group(0))
          .toList();
      expect(writes, isEmpty, reason: path);
    }
  });

  test('the dead input helpers stay deleted', () {
    expect(File('lib/src/views/Widgets/rtl_inputs.dart').existsSync(), isFalse);
    final phone =
        File('lib/src/services/phone_input_service.dart').readAsStringSync();
    expect(phone.contains('UAEPhoneInputFormatter'), isFalse);
  });
}
