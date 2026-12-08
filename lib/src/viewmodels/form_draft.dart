import 'dart:async';
import 'dart:convert';

import 'package:broker_wallet/src/services/form_draft_store.dart';
import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What a form says when it opens with something the person had not saved.
enum FormDraftNotice {
  /// What was typed is back.
  restored,

  /// What was typed is back, but a chosen file is no longer on the phone.
  filesMissing,

  /// The record itself is saved; files it should have are still waiting.
  savedWithoutFiles,
}

/// The unsaved side of one Add or Edit form.
///
/// It answers [isUnsaved] (whether leaving would lose something), and keeps a
/// copy of the form on the phone while that is so, so that a sudden exit loses
/// nothing: the next time the same form is opened it is filled in again, with
/// [notice] saying so.
///
/// The form describes itself with `fields` (what the person typed or chose, as
/// JSON values) and `kept` (what must travel with them: the id a new record is
/// created under, chosen files). It must notify its listeners on every change.
class FormDraft extends ChangeNotifier with WidgetsBindingObserver {
  FormDraft({
    required this.form,
    required Listenable changes,
    required Map<String, Object?> Function() fields,
    required Future<bool> Function(
      Map<String, dynamic> fields,
      Map<String, dynamic> kept,
    ) restore,
    required Future<void> Function(Map<String, dynamic> fields) reset,
    Map<String, Object?> Function()? kept,
    bool Function()? hasPendingFiles,
    FormDraftStore? store,
    String? Function()? account,
  })  : _changes = changes,
        _fields = fields,
        _restore = restore,
        _reset = reset,
        _kept = kept ?? (() => const <String, Object?>{}),
        _hasPendingFiles = hasPendingFiles ?? (() => false),
        _store = store ?? FormDraftStore.shared,
        _account = account ?? _signedInAccount;

  /// Which form this is: `offer`, `request`, …
  final String form;

  final Listenable _changes;
  final Map<String, Object?> Function() _fields;

  /// Puts a kept form back; false when a chosen file could not come back.
  final Future<bool> Function(
    Map<String, dynamic> fields,
    Map<String, dynamic> kept,
  ) _restore;

  /// Puts the form back to `fields` and drops every chosen file.
  final Future<void> Function(Map<String, dynamic> fields) _reset;
  final Map<String, Object?> Function() _kept;
  final bool Function() _hasPendingFiles;
  final FormDraftStore _store;
  final String? Function() _account;

  static const _writeAfter = Duration(milliseconds: 400);

  String? _key;
  Timer? _timer;
  String _initial = '';

  /// The form as the record holds it: anything else is unsaved.
  String _clean = '';
  bool _editing = false;
  bool _started = false;
  bool _ready = false;
  bool _closed = false;
  bool _disposed = false;
  bool _stored = false;
  bool _holding = false;
  bool _recordSaved = false;
  bool _keptOnDispose = false;
  FormDraftNotice? _notice;

  static String? _signedInAccount() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null; // No backend: nothing is kept; leaving still asks.
    }
  }

  FormDraftNotice? get notice => _notice;

  /// Whether the form is showing what it starts with. Until then there is
  /// nothing to lose, so a record still loading can be left at once.
  bool get isStarted => _started;

  /// Whether leaving the form now would lose something.
  bool get isUnsaved =>
      _started &&
      !_closed &&
      (_encodedFields() != _clean || _hasPendingFiles());

  /// Whether [dispose] left a draft that still names the form's files, which
  /// must then stay on the phone.
  bool get keptOnDispose => _keptOnDispose;

  String _encodedFields() => jsonEncode(_fields());

  /// Call once the form shows what it starts with: empty for a new record, the
  /// record's values when editing [recordId].
  Future<void> start({String? recordId}) async {
    if (_started || _disposed) return;
    _started = true;
    _editing = recordId != null;
    _clean = _initial = _encodedFields();

    final account = _account();
    if (account == null || account.isEmpty) return;
    final key = _key = FormDraftStore.keyFor(account, form, recordId);
    _changes.addListener(_onChanged);
    WidgetsBinding.instance.addObserver(this);

    final stored = await _store.read(key);
    if (_disposed || _closed) return;
    _stored = stored != null;
    if (stored != null) await _restoreFrom(stored);
    if (_disposed || _closed) return;
    _ready = true;
    _onChanged();
  }

  Future<void> _restoreFrom(Map<String, dynamic> stored) async {
    final fields = stored['fields'];
    final kept = stored['kept'];
    final base = stored['base'];
    final recordSaved = stored['saved'] == true;
    if (fields is! Map<String, dynamic>) return;
    // Typed before the draft was read: what is on screen wins.
    if (_encodedFields() != _clean) return;
    // The record has changed since (another phone, another edit): an old draft
    // must not put old values back over it.
    if (_editing && base != _clean) return;

    final bool complete;
    try {
      complete = await _restore(
        fields,
        kept is Map<String, dynamic> ? kept : <String, dynamic>{},
      );
    } catch (_) {
      return; // An unreadable draft is not worth a broken form.
    }
    if (_disposed || _closed) return;
    if (recordSaved && base is String) {
      _clean = base;
      _recordSaved = true;
    }
    if (!complete) {
      _notice = FormDraftNotice.filesMissing;
    } else if (isUnsaved) {
      _notice = _recordSaved
          ? FormDraftNotice.savedWithoutFiles
          : FormDraftNotice.restored;
    }
    if (_notice != null) notifyListeners();
  }

  void _onChanged() {
    if (!_ready || _closed || _disposed) return;
    _timer?.cancel();
    _timer = Timer(_writeAfter, () => unawaited(flush()));
  }

  /// Writes the draft now rather than after the next pause: before a record is
  /// sent to the server, so its id survives whatever happens meanwhile.
  Future<void> flush() {
    _timer?.cancel();
    final key = _key;
    if (key == null || !_ready || _closed || _disposed) {
      return Future<void>.value();
    }
    if (!_holding && _encodedFields() == _clean && !_hasPendingFiles()) {
      if (!_stored) return Future<void>.value();
      _stored = false;
      return _store.delete(key);
    }
    _stored = true;
    return _store.write(key, {
      'fields': _fields(),
      'kept': _kept(),
      'base': _clean,
      'saved': _recordSaved,
    });
  }

  /// Before a picker or the camera opens, which Android may answer by closing
  /// the app: the draft is written even for a form with nothing typed yet, so
  /// the picked photo finds its way back.
  Future<void> hold() {
    _holding = true;
    return flush();
  }

  /// The picker returned.
  void release() {
    _holding = false;
    _onChanged();
  }

  /// The record is on the server but the form stays open for what is left (a
  /// file that could not be added).
  void markSaved() {
    if (!_started || _closed || _disposed) return;
    _clean = _encodedFields();
    _recordSaved = true;
    _notice = null;
    notifyListeners();
    unawaited(flush());
  }

  /// Saved in full, or discarded: nothing is kept and leaving asks nothing.
  Future<void> close() {
    _closed = true;
    _timer?.cancel();
    final key = _key;
    return key == null ? Future<void>.value() : _store.delete(key);
  }

  /// Drops what was brought back: an empty form again, or the record as saved.
  Future<void> startOver() async {
    if (!_started || _closed || _disposed) return;
    if (!_editing) _clean = _initial;
    _recordSaved = false;
    _notice = null;
    await _reset(jsonDecode(_clean) as Map<String, dynamic>);
    if (_disposed) return;
    notifyListeners();
    _onChanged();
  }

  void dismissNotice() {
    if (_notice == null || _disposed) return;
    _notice = null;
    notifyListeners();
  }

  /// Leaving the app, even for a moment, writes the draft: it may not return.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(flush());
  }

  /// The form is going away. Unless it was saved or discarded, what it holds is
  /// written one last time.
  @override
  void dispose() {
    if (_disposed) return;
    _holding = false;
    if (_ready && !_closed) {
      _keptOnDispose = isUnsaved;
      unawaited(flush());
    }
    _disposed = true;
    _timer?.cancel();
    if (_key != null) {
      _changes.removeListener(_onChanged);
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
