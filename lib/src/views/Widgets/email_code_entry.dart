import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/viewmodels/email_code_entry_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/loading_label.dart';
import 'package:broker_wallet/src/views/Widgets/otp_code_field.dart';
import 'package:flutter/material.dart';

/// Entering ONE emailed code: what it is for, where it went, how long it is
/// valid, the field, Verify, and Resend.
///
/// The same block on every screen that takes an emailed code, so the user
/// meets one behaviour everywhere. It reuses [OtpCodeField] (paste, platform
/// one-time-code autofill, left-to-right digits in Arabic too) with Arabic-
/// Indic and Persian digits accepted as typed.
///
/// The code exists only in this widget's text field. It is cleared after
/// Supabase refuses it, and it is never copied, logged or stored.
class EmailCodeEntry extends StatefulWidget {
  const EmailCodeEntry({
    super.key,
    required this.viewModel,
    required this.instructions,
    required this.address,
    this.autofocus = false,
  });

  final EmailCodeEntryViewModel viewModel;

  /// What this code confirms, in the user's language, e.g. "Enter the code we
  /// emailed to confirm your address:".
  final String instructions;

  /// The mailbox the code went to, already masked where the screen calls for
  /// it. Always shown left to right.
  final String address;

  final bool autofocus;

  @override
  State<EmailCodeEntry> createState() => _EmailCodeEntryState();
}

class _EmailCodeEntryState extends State<EmailCodeEntry> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final vm = widget.viewModel;
    final accepted = await vm.submit(_controller.text);
    if (!mounted || accepted) return;
    if (vm.errorKey == 'emailCodeInvalid' ||
        vm.errorKey == 'emailCodeAlreadyTried') {
      _controller.clear();
    }
  }

  Future<void> _resend() async {
    if (await widget.viewModel.resendCode() && mounted) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texts = theme.textTheme;
    final loc = AppLocalizations.of(context);

    return AnimatedBuilder(
      animation: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final error = vm.errorKey == null ? null : loc.translate(vm.errorKey!);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.instructions,
              style: texts.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            Text(
              widget.address,
              textDirection: TextDirection.ltr,
              style: texts.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 14),
            if (vm.isAccepted)
              Row(
                children: [
                  Icon(Icons.check_circle, color: colors.primary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      loc.translate('emailCodeConfirmed'),
                      style: texts.bodyMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            else ...[
              OtpCodeField(
                controller: _controller,
                semanticLabel: loc.translate('emailCodeFieldLabel'),
                length: vm.codeLength,
                enabled: vm.acceptsInput || vm.isVerifying,
                verifying: vm.isVerifying,
                errorText: error,
                autofocus: widget.autofocus,
                foldLocalDigits: true,
                // Only the user's own typing clears the message: clearing the
                // field after a refused code must not erase the reason.
                onChanged: (value) {
                  if (value.isNotEmpty) vm.clearError();
                },
                onCompleted: (_) => _submit(),
              ),
              const SizedBox(height: 8),
              Text(
                vm.isExpired
                    ? loc.translate('emailCodeExpiredRequestNew')
                    : loc
                        .translate('emailCodeValidFor')
                        .replaceAll('{minutes}', '${vm.validityMinutes}'),
                style: texts.bodySmall?.copyWith(
                  color: vm.isExpired ? colors.error : colors.onSurfaceVariant,
                ),
              ),
              if (vm.attemptsLeft > 0 && vm.attemptsLeft <= 2) ...[
                const SizedBox(height: 4),
                Text(
                  loc
                      .translate('emailCodeAttemptsLeft')
                      .replaceAll('{count}', '${vm.attemptsLeft}'),
                  style: texts.bodySmall?.copyWith(color: colors.error),
                ),
              ],
              if (vm.noticeKey != null) ...[
                const SizedBox(height: 4),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    loc.translate(vm.noticeKey!),
                    style: texts.bodySmall?.copyWith(color: colors.primary),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: vm.acceptsInput ? _submit : null,
                child: vm.isVerifying
                    ? SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          semanticsLabel: loadingSemanticsLabel(context),
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(loc.translate('emailCodeVerify')),
              ),
              if (vm.offersResend)
                TextButton(
                  onPressed: vm.canResend ? _resend : null,
                  child: Text(_resendLabel(loc, vm)),
                ),
            ],
          ],
        );
      },
    );
  }

  String _resendLabel(AppLocalizations loc, EmailCodeEntryViewModel vm) {
    if (vm.isResending) return loc.translate('resending');
    final seconds = vm.resendSecondsRemaining;
    if (seconds > 0) {
      return loc.translate('resendCodeIn').replaceAll('{seconds}', '$seconds');
    }
    return loc.translate('resendCode');
  }
}
