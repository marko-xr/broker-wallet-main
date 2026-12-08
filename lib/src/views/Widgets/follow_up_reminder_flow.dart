import 'dart:async';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/repositories/follow_up_reminder_repository.dart';
import 'package:broker_wallet/src/services/push/push_messaging_service.dart';
import 'package:broker_wallet/src/viewmodels/follow_up_reminder_draft.dart';
import 'package:broker_wallet/src/views/Screens/ViewDetails/widgets/reminder_time_sheet.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

// What the Details screens and the Add forms share about a follow-up reminder,
// so a time is picked, shown and announced the same way in both.

/// Asks for a date and then a time. Null when either is dismissed.
Future<DateTime?> pickFollowUpTime(
  BuildContext context, {
  required DateTime? current,
  required DateTime earliest,
  required DateTime latest,
}) async {
  final local = current?.toLocal();
  final initial =
      local != null && local.isAfter(earliest) && !local.isAfter(latest)
          ? local
          : earliest.add(const Duration(hours: 1));
  final date = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateUtils.dateOnly(earliest),
    lastDate: latest,
    helpText: AppLocalizations.of(context).translate('followUpPickDate'),
  );
  if (date == null || !context.mounted) return null;
  final time = await showReminderTimeSheet(
    context,
    initial: TimeOfDay.fromDateTime(initial),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

String formatFollowUpTime(BuildContext context, DateTime time) {
  final locale = AppLocalizations.of(context).locale.toString();
  final known = DateFormat.localeExists(locale) ? locale : 'en_US';
  return DateFormat.yMMMEd(known).add_jm().format(time.toLocal());
}

/// Said once per app run, not after every reminder.
bool _pushDeniedNoticeShown = false;

/// The contextual moment to ask for the notification permission: the user has
/// just asked to be reminded. A refusal is respected; the reminder still
/// appears in the in-app inbox.
Future<void> askForReminderNotifications(
  ScaffoldMessengerState? messenger,
  AppLocalizations loc,
) async {
  final push = PushMessagingService.current;
  if (push == null || !push.isActive) return;
  final permission = await push.requestPermissionAndRegister();
  if (permission != PushPermission.denied || _pushDeniedNoticeShown) return;
  if (messenger == null || !messenger.mounted) return;
  _pushDeniedNoticeShown = true;
  messenger.showSnackBar(
    SnackBar(content: Text(loc.translate('followUpPushDenied'))),
  );
}

/// After an Add form saved its record: says when the reminder could not be set,
/// otherwise asks to be allowed to notify. Call it before leaving the form;
/// the message stays on the screen that follows.
void reportFollowUpOutcome(
  BuildContext context,
  FollowUpReminderDraft draft,
  FollowUpFailureCode? failure,
) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final loc = AppLocalizations.of(context);
  if (failure != null) {
    messenger?.showSnackBar(SnackBar(
      content: Text(loc.translate('followUpNotSetAfterSave')),
      duration: const Duration(seconds: 6),
    ));
    return;
  }
  if (draft.remindAt == null) return;
  // Not awaited: the form leaves at once, and a failure to ask changes
  // nothing about the saved reminder.
  unawaited(askForReminderNotifications(messenger, loc).catchError((_) {}));
}
