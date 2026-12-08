import 'dart:async';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/routes/leave_form.dart';
import 'package:broker_wallet/src/constants/app_button_styles.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/viewmodels/form_draft.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Leaves an Add or Edit form by its back arrow, its Cancel button or the
/// phone's back: at once when nothing would be lost, otherwise only after the
/// person chose to discard. While a save is running it does nothing, so how
/// the save ended is never hidden; a record still loading can be left.
Future<void> leaveUnsavedForm(
  BuildContext context,
  FormDraft draft, {
  bool saving = false,
}) async {
  if (saving && draft.isStarted) return;
  if (!draft.isUnsaved) {
    leaveForm(GoRouter.of(context));
    return;
  }
  final discard = await showDialog<bool>(
    context: context,
    builder: (_) => const _DiscardChangesDialog(),
  );
  if (discard != true || !context.mounted) return;
  unawaited(draft.close());
  leaveForm(GoRouter.of(context));
}

/// The look of the app's delete confirmation: two equal buttons, the safe one
/// first, the same room on both sides. On a narrow screen or with large text
/// they stack, so a label is never broken inside a word.
class _DiscardChangesDialog extends StatelessWidget {
  const _DiscardChangesDialog();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final texts = Theme.of(context).textTheme;
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    // No LayoutBuilder: AlertDialog sizes itself with IntrinsicWidth.
    final stacked = MediaQuery.sizeOf(context).width / textScale < 340;

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppButtonStyles.radius),
    );
    const buttonSize = Size.fromHeight(AppControlSizes.standardButtonHeight);
    const buttonPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 8);
    final buttonText = texts.labelLarge?.copyWith(fontWeight: FontWeight.w600);

    final keep = OutlinedButton(
      key: const ValueKey('discard-confirm-keep'),
      onPressed: () => Navigator.of(context).pop(false),
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        foregroundColor: colors.onSurface,
        side: BorderSide(color: colors.outlineVariant),
        textStyle: buttonText,
      ),
      child: Text(loc.translate('keepEditing'), textAlign: TextAlign.center),
    );
    final discard = FilledButton(
      key: const ValueKey('discard-confirm-discard'),
      onPressed: () => Navigator.of(context).pop(true),
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: buttonShape,
        backgroundColor: colors.error,
        foregroundColor: colors.onError,
        textStyle: buttonText,
      ),
      child: Text(loc.translate('discard'), textAlign: TextAlign.center),
    );

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Text(
        loc.translate('discardChanges'),
        textAlign: TextAlign.center,
        style: texts.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      ),
      content: Text(
        loc.translate('areYouSureDiscard'),
        textAlign: TextAlign.center,
        style: texts.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
          height: 1.45,
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      actions: [
        if (stacked)
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [keep, const SizedBox(height: 8), discard],
          )
        else
          Row(
            children: [
              Expanded(child: keep),
              const SizedBox(width: 12),
              Expanded(child: discard),
            ],
          ),
      ],
    );
  }
}

/// Sends the phone's back button and gesture through [onLeave] while the form
/// has something to lose. With nothing to lose, back works as everywhere else.
class UnsavedFormGuard extends StatelessWidget {
  const UnsavedFormGuard({
    super.key,
    required this.draft,
    required this.saving,
    required this.onLeave,
    required this.child,
  });

  final FormDraft draft;
  final bool saving;
  final VoidCallback onLeave;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !(saving && draft.isStarted) && !draft.isUnsaved,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onLeave();
      },
      child: child,
    );
  }
}

/// Says that the form was filled in again with what had not been saved, and
/// offers to drop it. Takes no space otherwise.
class FormDraftNoticeBanner extends StatelessWidget {
  const FormDraftNoticeBanner(this.draft, {super.key});

  final FormDraft draft;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: draft,
      builder: (context, _) {
        final notice = draft.notice;
        if (notice == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final loc = AppLocalizations.of(context);
        final message = switch (notice) {
          FormDraftNotice.restored => 'formDraftRestored',
          FormDraftNotice.filesMissing => 'formDraftFilesMissing',
          FormDraftNotice.savedWithoutFiles => 'formDraftSavedWithoutFiles',
        };
        return Semantics(
          liveRegion: true,
          container: true,
          child: Container(
            key: const ValueKey('form-draft-notice'),
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 4),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.history, size: 20, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: Text(
                          loc.translate(message),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Wrap(
                    children: [
                      TextButton(
                        key: const ValueKey('form-draft-start-over'),
                        onPressed: () => unawaited(draft.startOver()),
                        child: Text(loc.translate('formDraftStartOver')),
                      ),
                      TextButton(
                        key: const ValueKey('form-draft-dismiss'),
                        onPressed: draft.dismissNotice,
                        child: Text(loc.translate('close')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
