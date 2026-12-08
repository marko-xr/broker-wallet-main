import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The key/value store a [FormDraftStore] keeps its drafts in.
abstract interface class FormDraftStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<Iterable<String>> keys();
}

/// Encrypted on the phone: a draft holds client names, phone numbers and notes.
class SecureFormDraftStorage implements FormDraftStorage {
  const SecureFormDraftStorage([
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(),
      iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
    ),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<Iterable<String>> keys() async => (await _storage.readAll()).keys;
}

/// What was typed into a form and not yet saved, kept so that closing the app,
/// being signed out or any other sudden exit loses nothing.
///
/// A draft belongs to one account, one form and, when editing, one record. It
/// is removed when that form is saved or discarded, when its account is
/// deleted, and after [keepFor] without a change. Nothing here ever throws: a
/// phone that cannot keep a draft still saves records as before.
class FormDraftStore {
  FormDraftStore({FormDraftStorage? storage, DateTime Function()? now})
      : _storage = storage ?? const SecureFormDraftStorage(),
        _now = now ?? DateTime.now;

  /// The app's own. One queue, so a form that closes and opens again reads
  /// what was just written.
  static final FormDraftStore shared = FormDraftStore();

  static const prefix = 'form_draft.v1.';
  static const keepFor = Duration(days: 7);

  final FormDraftStorage _storage;
  final DateTime Function() _now;
  Future<void>? _tail;

  static String keyFor(String account, String form, String? recordId) =>
      '$prefix$account.$form.${recordId ?? 'new'}';

  Future<Map<String, dynamic>?> read(String key) => _queued(() async {
        try {
          final raw = await _storage.read(key);
          if (raw == null) return null;
          final data = jsonDecode(raw);
          if (data is Map<String, dynamic>) {
            final savedAt = DateTime.tryParse('${data['savedAt']}');
            if (savedAt != null && _now().difference(savedAt) <= keepFor) {
              return data;
            }
          }
          await _storage.delete(key);
          return null;
        } catch (_) {
          return null;
        }
      });

  /// Takes [data] as it is now, however much later the write happens.
  Future<void> write(String key, Map<String, Object?> data) {
    final String encoded;
    try {
      encoded = jsonEncode({...data, 'savedAt': _now().toIso8601String()});
    } catch (_) {
      return Future<void>.value();
    }
    return _queued(() async {
      try {
        await _storage.write(key, encoded);
      } catch (_) {}
    });
  }

  Future<void> delete(String key) => _queued(() async {
        try {
          await _storage.delete(key);
        } catch (_) {}
      });

  /// Every draft of a deleted account.
  Future<void> forgetAccount(String account) => _queued(() async {
        try {
          final keys = (await _storage.keys())
              .where((key) => key.startsWith('$prefix$account.'))
              .toList();
          for (final key in keys) {
            await _storage.delete(key);
          }
        } catch (_) {}
      });

  /// One operation after another, in the order they were asked for. An idle
  /// queue holds nothing.
  Future<T> _queued<T>(Future<T> Function() operation) {
    final tail = _tail;
    final result = tail == null ? operation() : tail.then((_) => operation());
    late final Future<void> mine;
    mine = result.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_tail, mine)) _tail = null;
    });
    _tail = mine;
    return result;
  }
}
