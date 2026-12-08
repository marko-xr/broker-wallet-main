// What was typed into an Add or Edit form and not saved is kept on the phone,
// comes back when the same form is opened again, and is gone once the form is
// saved or discarded. Local unit tests over an in-memory store; "a sudden
// exit" is a second FormDraft over what the first one wrote. They do not prove
// the encrypted storage or the app lifecycle on a device.

import 'package:broker_wallet/src/services/form_draft_store.dart';
import 'package:broker_wallet/src/viewmodels/form_draft.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

class _Memory implements FormDraftStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<Iterable<String>> keys() async => values.keys.toList();
}

/// A form with one typed field, one chosen file and an id kept for retries.
class _Form extends ChangeNotifier {
  _Form(FormDraftStore store, {String account = 'alice', this.name = ''}) {
    draft = FormDraft(
      form: 'broker',
      changes: this,
      store: store,
      account: () => account,
      fields: () => {'name': name},
      kept: () => {'id': id, 'file': file},
      hasPendingFiles: () => file != null,
      restore: (fields, kept) async {
        name = fields['name'] as String;
        id = kept['id'] as String?;
        if (kept['file'] == 'gone') return false;
        file = kept['file'] as String?;
        return true;
      },
      reset: (fields) async {
        name = fields['name'] as String;
        id = null;
        file = null;
      },
    );
  }

  String name;
  String? id;
  String? file;
  late final FormDraft draft;

  void type(String value) {
    name = value;
    notifyListeners();
  }
}

const _newKey = 'form_draft.v1.alice.broker.new';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Memory memory;
  late DateTime now;
  late FormDraftStore store;

  setUp(() {
    memory = _Memory();
    now = DateTime(2026, 12, 8, 10);
    store = FormDraftStore(storage: memory, now: () => now);
  });

  /// Opens the form, lets [fill] change it and ends it as a closed app would.
  Future<void> leaveBehind(void Function(_Form form) fill) async {
    final form = _Form(store);
    await form.draft.start();
    fill(form);
    form.draft.dispose();
    await store.read(_newKey); // After the last write.
  }

  group('what is unsaved', () {
    test('an untouched form has nothing to lose and writes nothing', () async {
      final form = _Form(store);
      await form.draft.start();

      expect(form.draft.isUnsaved, isFalse);
      await form.draft.flush();
      expect(memory.values, isEmpty);
    });

    test('typing makes it unsaved; typing it away again does not', () async {
      final form = _Form(store);
      await form.draft.start();

      form.type('Sami');
      expect(form.draft.isUnsaved, isTrue);
      await form.draft.flush();
      expect(memory.values.keys, [_newKey]);

      form.type('');
      expect(form.draft.isUnsaved, isFalse);
      await form.draft.flush();
      expect(memory.values, isEmpty);
    });

    test('a chosen file alone is something to lose', () async {
      final form = _Form(store);
      await form.draft.start();

      form.file = 'photo.jpg';

      expect(form.draft.isUnsaved, isTrue);
    });
  });

  group('after a sudden exit', () {
    test('the same form is filled in again and says so', () async {
      await leaveBehind((form) {
        form.type('Sami');
        form.id = 'record-1';
      });

      final again = _Form(store);
      await again.draft.start();

      expect(again.name, 'Sami');
      expect(again.id, 'record-1', reason: 'a retry names the same record');
      expect(again.draft.notice, FormDraftNotice.restored);
      expect(again.draft.isUnsaved, isTrue);
    });

    test('a file that is no longer on the phone is said', () async {
      await leaveBehind((form) {
        form.type('Sami');
        form.file = 'gone';
      });

      final again = _Form(store);
      await again.draft.start();

      expect(again.draft.notice, FormDraftNotice.filesMissing);
    });

    test('another account sees nothing of it', () async {
      await leaveBehind((form) => form.type('Sami'));

      final other = _Form(store, account: 'bob');
      await other.draft.start();

      expect(other.name, isEmpty);
      expect(other.draft.notice, isNull);
    });

    test('what was typed before the draft was read wins', () async {
      await leaveBehind((form) => form.type('Old'));

      final again = _Form(store);
      final started = again.draft.start();
      again.type('New');
      await started;

      expect(again.name, 'New');
      expect(again.draft.notice, isNull);
    });

    test('an edit is brought back only to the record it was made on', () async {
      final first = _Form(store, name: 'Saved name');
      await first.draft.start(recordId: 'record-1');
      first.type('Edited name');
      first.draft.dispose();

      final changedElsewhere = _Form(store, name: 'Newer name');
      await changedElsewhere.draft.start(recordId: 'record-1');
      expect(changedElsewhere.name, 'Newer name');
      expect(changedElsewhere.draft.notice, isNull);
    });

    test('an edit of an unchanged record comes back', () async {
      final first = _Form(store, name: 'Saved name');
      await first.draft.start(recordId: 'record-1');
      first.type('Edited name');
      first.draft.dispose();

      final again = _Form(store, name: 'Saved name');
      await again.draft.start(recordId: 'record-1');

      expect(again.name, 'Edited name');
      expect(again.draft.notice, FormDraftNotice.restored);
    });

    test('start over empties the form and the phone', () async {
      await leaveBehind((form) => form.type('Sami'));
      final again = _Form(store);
      await again.draft.start();

      await again.draft.startOver();
      await again.draft.flush();

      expect(again.name, isEmpty);
      expect(again.draft.notice, isNull);
      expect(again.draft.isUnsaved, isFalse);
      expect(memory.values, isEmpty);
    });
  });

  group('how a form ends', () {
    test('saved or discarded: nothing is kept, even by its disposal', () async {
      final form = _Form(store);
      await form.draft.start();
      form.type('Sami');
      await form.draft.flush();

      await form.draft.close();
      expect(form.draft.isUnsaved, isFalse);
      form.draft.dispose();
      await store.read(_newKey);

      expect(memory.values, isEmpty);
      expect(form.draft.keptOnDispose, isFalse);
    });

    test('left in any other way: the last keystroke is written', () async {
      final form = _Form(store);
      await form.draft.start();
      form.type('Sami');

      form.draft.dispose();
      final data = await store.read(_newKey);

      expect((data!['fields'] as Map)['name'], 'Sami');
      expect(form.draft.keptOnDispose, isTrue);
    });

    test('while a picker is open even an empty form is written', () async {
      final form = _Form(store);
      await form.draft.start();

      await form.draft.hold();
      expect(memory.values.keys, [_newKey]);

      form.draft.release();
      await form.draft.flush();
      expect(memory.values, isEmpty);
    });

    test('record saved, files still waiting: said as exactly that', () async {
      await leaveBehind((form) {
        form.type('Sami');
        form.file = 'photo.jpg';
        form.draft.markSaved();
      });

      final again = _Form(store);
      await again.draft.start();

      expect(again.draft.notice, FormDraftNotice.savedWithoutFiles);
      expect(again.file, 'photo.jpg');
    });
  });

  group('the store', () {
    test('a draft left for more than a week is dropped', () async {
      await leaveBehind((form) => form.type('Sami'));

      now = now.add(FormDraftStore.keepFor + const Duration(minutes: 1));

      expect(await store.read(_newKey), isNull);
      expect(memory.values, isEmpty);
    });

    test('deleting an account removes its drafts and no others', () async {
      await store.write(FormDraftStore.keyFor('alice', 'offer', null), {});
      await store.write(FormDraftStore.keyFor('alice', 'broker', 'r1'), {});
      await store.write(FormDraftStore.keyFor('bob', 'offer', null), {});
      memory.values['unrelated'] = 'kept';

      await store.forgetAccount('alice');

      expect(memory.values.keys,
          unorderedEquals(['unrelated', 'form_draft.v1.bob.offer.new']));
    });
  });
}
