import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/viewmodels/follow_up_reminder_draft.dart';
import 'package:flutter/material.dart';

import 'follow_up_reminder_flow.dart';

/// The optional follow-up reminder of an Add form: a filled field like the
/// others that opens the date and time pickers, with the chosen time and a
/// button to remove it. The line under it says what it does, or what is wrong.
class FollowUpReminderField extends StatelessWidget {
  const FollowUpReminderField({
    super.key,
    required this.draft,
    required this.onChanged,
  });

  final FollowUpReminderDraft draft;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loc = AppLocalizations.of(context);
    final time = draft.remindAt;
    final hasError = draft.isTooSoon;
    final iconColor =
        AppInputStyle.icon(colors, focused: false, hasError: hasError);
    final radius = BorderRadius.circular(AppInputStyle.fieldRadius);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          constraints:
              const BoxConstraints(minHeight: AppControlSizes.fieldHeight),
          decoration: BoxDecoration(
            color: AppInputStyle.fill(colors),
            borderRadius: radius,
          ),
          foregroundDecoration: hasError
              ? AppInputStyle.outline(colors, focused: false, hasError: true)
              : const BoxDecoration(),
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      key: const ValueKey('follow-up-form-pick'),
                      borderRadius: radius,
                      onTap: () => _pick(context),
                      child: Padding(
                        // 14 above and below the 24 dp icon makes the 52 dp
                        // field, all of it tappable.
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 14),
                        child: Row(
                          children: [
                            Icon(Icons.alarm_outlined,
                                size: 24, color: iconColor),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                time == null
                                    ? loc.translate('followUpAddHint')
                                    : formatFollowUpTime(context, time),
                                style: time == null
                                    ? AppTextStyles.hintText.copyWith(
                                        color: AppInputStyle.filledHint(colors))
                                    : AppTextStyles.bodyText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (time != null)
                  IconButton(
                    key: const ValueKey('follow-up-form-remove'),
                    tooltip: loc.translate('followUpRemove'),
                    onPressed: () => onChanged(null),
                    icon: Icon(Icons.close, size: 20, color: iconColor),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(top: 6, start: 2),
          child: Text(
            loc.translate(hasError ? 'followUpInPast' : 'followUpFormHelp'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: hasError ? colors.error : colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _pick(BuildContext context) async {
    // Or the keyboard of the last field comes back when the picker closes.
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await pickFollowUpTime(
      context,
      current: draft.remindAt,
      earliest: draft.earliest,
      latest: draft.latest,
    );
    if (chosen != null) onChanged(chosen);
  }
}
