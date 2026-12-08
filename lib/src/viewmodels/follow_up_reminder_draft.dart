import 'package:broker_wallet/src/data/models/follow_up_reminder.dart';
import 'package:broker_wallet/src/repositories/follow_up_reminder_repository.dart';

/// The follow-up reminder chosen on an Add form, before its record exists.
///
/// The server only holds the reminder of a saved record, so the form keeps the
/// time and [commit] sends it once the save has succeeded. The save itself
/// never depends on it.
class FollowUpReminderDraft {
  FollowUpReminderDraft({
    required this.target,
    FollowUpReminderRepository? repository,
    DateTime Function()? now,
  })  : _repository = repository ?? SupabaseFollowUpReminderRepository(),
        _now = now ?? DateTime.now;

  final FollowUpTarget target;
  final FollowUpReminderRepository _repository;
  final DateTime Function() _now;

  DateTime? _remindAt;

  /// What the server holds for this form's record, once something was sent.
  DateTime? _sent;
  bool _tooSoon = false;

  /// The chosen local time, or null for no reminder.
  DateTime? get remindAt => _remindAt;

  /// Whether the chosen time is no longer far enough ahead to be set.
  bool get isTooSoon => _tooSoon;

  DateTime get earliest => _now().add(FollowUpWindow.lead);
  DateTime get latest => _now().add(FollowUpWindow.reach);

  void choose(DateTime? time) {
    _remindAt = time;
    check();
  }

  /// Whether Save may go on. False when the chosen time has passed, perhaps
  /// while the rest of the form was being filled.
  bool check() {
    final time = _remindAt;
    _tooSoon = time != null && time != _sent && time.isBefore(earliest);
    return !_tooSoon;
  }

  /// Brings the saved record's reminder in line with the form. Never throws:
  /// null means there is nothing wrong, otherwise the reason, and a later call
  /// tries again.
  ///
  /// A form that stays open after saving (a file that failed to queue) can be
  /// saved again: an unchanged time is not sent twice, and a removed one is
  /// cancelled.
  Future<FollowUpFailureCode?> commit(String recordId) async {
    final chosen = _remindAt;
    if (chosen == _sent) return null;
    try {
      if (chosen == null) {
        await _repository.cancel(target, recordId);
      } else {
        await _repository.schedule(target, recordId, chosen);
      }
      _sent = chosen;
      return null;
    } on FollowUpFailure catch (failure) {
      return failure.code;
    } catch (_) {
      return FollowUpFailureCode.unavailable;
    }
  }
}
