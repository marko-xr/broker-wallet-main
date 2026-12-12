// Each ARB file defines every key once.
//
// The app decodes an ARB file with `json.decode`, which silently keeps the
// LAST copy of a repeated key. A second copy therefore hides the first: an edit
// to the earlier copy changes nothing on screen. `json.decode` cannot see the
// repeats, so this test scans the raw text.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The top-level keys of the JSON object in [source], in order, repeats
/// included.
List<String> _topLevelKeys(String source) {
  final keys = <String>[];
  var depth = 0;
  var expectKey = false;
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    if (c == '"') {
      final start = i;
      i++;
      while (source[i] != '"') {
        if (source[i] == r'\') i++;
        i++;
      }
      if (depth == 1 && expectKey) {
        keys.add(json.decode(source.substring(start, i + 1)) as String);
        expectKey = false;
      }
    } else if (c == '{' || c == '[') {
      depth++;
      if (depth == 1) expectKey = true;
    } else if (c == '}' || c == ']') {
      depth--;
    } else if (c == ',' && depth == 1) {
      expectKey = true;
    }
    i++;
  }
  return keys;
}

void main() {
  for (final language in const ['en', 'ar']) {
    final path = 'lib/src/common/localization/app_$language.arb';

    test('$path defines every key once', () {
      final source = File(path).readAsStringSync();
      final keys = _topLevelKeys(source);
      final decoded = json.decode(source) as Map<String, dynamic>;
      expect(keys.toSet(), decoded.keys.toSet(),
          reason: 'the scan finds exactly the keys the app reads');

      final seen = <String>{};
      final repeated = <String>{
        for (final key in keys)
          if (!seen.add(key)) key,
      };
      expect(repeated, isEmpty,
          reason: '$path repeats ${repeated.length} keys; the app shows only '
              'the last copy of each');
    });
  }

  test('the scan sees a repeat that json.decode hides', () {
    const source = '{\n  "a": "x, \\"quoted\\"",\n  "b": {"a": 1},\n'
        '  "a": "y"\n}';
    expect(_topLevelKeys(source), ['a', 'b', 'a']);
    expect((json.decode(source) as Map)['a'], 'y');
  });
}
