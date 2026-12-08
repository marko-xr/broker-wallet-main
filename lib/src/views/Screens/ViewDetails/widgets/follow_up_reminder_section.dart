import 'package:broker_wallet/src/views/Widgets/loading_label.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/data/models/follow_up_reminder.dart';
import 'package:broker_wallet/src/repositories/follow_up_reminder_repository.dart';
import 'package:broker_wallet/src/viewmodels/follow_up_reminder_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/follow_up_reminder_flow.dart';
import 'package:flutter/material.dart';

import 'details_section.dart';

/// "Follow-up reminder" on a Request or Offer Details screen: the user picks
/// a date and time; the server creates the inbox notification (and the push)
/// when it is due. Create, change and cancel all go through the server.
class FollowUpReminderSection extends StatefulWidget {
  const FollowUpReminderSection({
    super.key,
    required this.target,
    required this.targetId,
    this.repository,
  });

  final FollowUpTarget target;
  final String targetId;

  /// Test seam; the app uses the Supabase repository.
  final FollowUpReminderRepository? repository;

  @override
  State<FollowUpReminderSection> createState() =>
      _FollowUpReminderSectionState();
}

class _FollowUpReminderSectionState extends State<FollowUpReminderSection> {
  late final FollowUpReminderViewModel _vm = FollowUpReminderViewModel(
    repository: widget.repository ?? SupabaseFollowUpReminderRepository(),
    target: widget.target,
    targetId: widget.targetId,
  )..load();

  @override
  void dispose() {
    _vm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _vm,
      builder: (context, _) => DetailsSection(
        key: const ValueKey('follow-up-reminder-section'),
        title: loc.translate('followUpReminder'),
        icon: Icons.alarm_outlined,
        child: ConstrainedBox(
          // One height for every state, so loading never makes the screen jump.
          constraints:
              const BoxConstraints(minHeight: kMinInteractiveDimension),
          child: _content(context, loc),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, AppLocalizations loc) {
    final theme = Theme.of(context);
    switch (_vm.state) {
      case FollowUpLoadState.loading:
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context), strokeWidth: 2),
          ),
        );
      case FollowUpLoadState.offline:
        return _line(theme, loc.translate('followUpOffline'), muted: true);
      case FollowUpLoadState.failed:
        return _row(
          _line(theme, loc.translate('followUpLoadFailed'), muted: true),
          [
            TextButton(onPressed: _vm.load, child: Text(loc.translate('retry')))
          ],
        );
      case FollowUpLoadState.ready:
        final scheduled = _vm.scheduled;
        final busy = _vm.isBusy;
        if (scheduled == null) {
          return _row(
            _line(theme, loc.translate('followUpNone'), muted: true),
            [
              FilledButton.tonal(
                key: const ValueKey('follow-up-set'),
                onPressed: busy ? null : () => _pick(null),
                child: Text(loc.translate('followUpSet')),
              ),
            ],
          );
        }
        return _row(
          _line(theme, formatFollowUpTime(context, scheduled.remindAt)),
          [
            TextButton(
              key: const ValueKey('follow-up-change'),
              onPressed: busy ? null : () => _pick(scheduled.remindAt),
              child: Text(loc.translate('followUpChange')),
            ),
            TextButton(
              key: const ValueKey('follow-up-cancel'),
              onPressed: busy ? null : _cancel,
              child: Text(loc.translate('followUpCancel')),
            ),
          ],
        );
    }
  }

  Widget _line(ThemeData theme, String text, {bool muted = false}) => Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: muted ? theme.colorScheme.onSurfaceVariant : null,
        ),
      );

  /// Text and actions on one line when they fit, stacked when they do not
  /// (narrow phones, large text, Arabic).
  Widget _row(Widget text, List<Widget> actions) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      children: [text, Wrap(spacing: 4, children: actions)],
    );
  }

  Future<void> _pick(DateTime? current) async {
    final chosen = await pickFollowUpTime(
      context,
      current: current,
      earliest: _vm.earliest,
      latest: _vm.latest,
    );
    if (chosen == null || !mounted) return;
    final failure = await _vm.schedule(chosen);
    if (!mounted) return;
    if (failure != null) {
      _message(_failureKey(failure));
      return;
    }
    await askForReminderNotifications(
      ScaffoldMessenger.maybeOf(context),
      AppLocalizations.of(context),
    );
  }

  Future<void> _cancel() async {
    final failure = await _vm.cancel();
    if (!mounted || failure == null) return;
    _message(_failureKey(failure));
  }

  void _message(String key) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(AppLocalizations.of(context).translate(key)),
    ));
  }

  static String _failureKey(FollowUpFailureCode code) => switch (code) {
        FollowUpFailureCode.inPast => 'followUpInPast',
        FollowUpFailureCode.tooFar => 'followUpTooFar',
        FollowUpFailureCode.offline => 'followUpOffline',
        FollowUpFailureCode.notFound => 'followUpRecordGone',
        FollowUpFailureCode.tooMany => 'followUpTooMany',
        FollowUpFailureCode.sessionSuperseded ||
        FollowUpFailureCode.unavailable =>
          'followUpSaveFailed',
      };
}
