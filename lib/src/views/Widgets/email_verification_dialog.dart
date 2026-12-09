import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/constants/app_button_styles.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/repositories/repository_provider.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:broker_wallet/src/viewmodels/email_code_entry_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/email_code_entry.dart';

class EmailVerificationDialog extends StatefulWidget {
  final String email;
  final String password;

  /// Takes the emailed code here when given and switched on. The address is
  /// added by Supabase when the code is accepted; the chosen password is set
  /// only after that, by the same completion as the link flow.
  final EmailOtpCapability? emailCodes;

  const EmailVerificationDialog({
    super.key,
    required this.email,
    required this.password,
    this.emailCodes,
  });

  @override
  State<EmailVerificationDialog> createState() =>
      _EmailVerificationDialogState();
}

class _EmailVerificationDialogState extends State<EmailVerificationDialog> {
  bool _isVerifying = false;
  EmailCodeEntryViewModel? _code;

  @override
  void initState() {
    super.initState();
    final codes = usableEmailCodes(widget.emailCodes);
    if (codes == null) return;
    _code = EmailCodeEntryViewModel(
      settings: codes.emailOtpSettings,
      verify: (code) async {
        await codes.verifyEmailCode(
          purpose: EmailOtpPurpose.addEmail,
          email: widget.email,
          code: code,
        );
        if (mounted) await _handleVerificationCheck();
      },
      // An account being given its first address cannot use /resend; the
      // repository requests the same address again instead.
      resend: () => codes.requestEmailCode(
        purpose: EmailOtpPurpose.addEmail,
        email: widget.email,
      ),
    );
  }

  @override
  void dispose() {
    _code?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final texts = Theme.of(context).textTheme;
    final loc = AppLocalizations.of(context);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.8,
          maxWidth: MediaQuery.of(context).size.width * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Title
            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                children: [
                  Icon(Icons.mark_email_read_outlined, color: colors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      loc.translate('verifyYourEmail'),
                      style: texts.titleLarge
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
            // Content
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Success message
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppStatusColors.success(colors).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: AppStatusColors.success(colors).withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.check_circle_outline,
                                  color: AppStatusColors.success(colors), size: 20),
                              const SizedBox(width: 4),
                              Text(
                                loc.translate('verificationEmailSent'),
                                style: texts.labelMedium?.copyWith(
                                  color: AppStatusColors.success(colors),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            loc.translate('verificationEmailSentTo'),
                            style: texts.bodySmall?.copyWith(
                              color: AppStatusColors.success(colors),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.email,
                            style: texts.bodyMedium?.copyWith(
                              color: AppStatusColors.success(colors),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    if (_code != null) ...[
                      EmailCodeEntry(
                        viewModel: _code!,
                        instructions:
                            loc.translate('addEmailCodeInstructions'),
                        // Shown in full: the user typed it moments ago.
                        address: widget.email,
                        autofocus: true,
                      ),
                      const SizedBox(height: 20),
                    ],

                    // Instructions (the link flow)
                    if (_code == null)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: colors.primary.withValues(alpha: 0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.translate('verificationSteps'),
                            style: texts.labelMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 12),
                          _buildStep('1', loc.translate('checkYourEmail'),
                              colors.primary),
                          const SizedBox(height: 8),
                          _buildStep(
                              '2',
                              loc.translate('clickVerificationLink'),
                              colors.primary),
                          const SizedBox(height: 8),
                          _buildStep(
                              '3',
                              loc.translate('clickToConfirmVerification'),
                              colors.primary),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Security notice
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppStatusColors.warning(colors).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: AppStatusColors.warning(colors).withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.security,
                              color: AppStatusColors.warning(colors), size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              loc.translate('emailNotAddedUntilVerified'),
                              style: texts.bodySmall?.copyWith(
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Actions
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _isVerifying
                        ? null
                        : () => Navigator.of(context).pop(false),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(
                        0,
                        AppControlSizes.minTouchTarget,
                      ),
                    ),
                    child: Text(loc.translate('cancel')),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: AppControlSizes.standardButtonHeight,
                    child: ElevatedButton(
                      onPressed: _isVerifying ? null : _handleVerificationCheck,
                      style: AppButtonStyles.primaryElevated(colors).copyWith(
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 20),
                        ),
                      ),
                      child: _isVerifying
                          ? const AppButtonSpinner()
                          : Text(
                              loc.translate('emailVerified'),
                              style: AppButtonStyles.filledLabel,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep(String number, String text, Color color) {
    final colors = Theme.of(context).colorScheme;
    final texts = Theme.of(context).textTheme;

    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.2),
            shape: BoxShape.circle,
            border: Border.all(color: color),
          ),
          child: Center(
            child: Text(
              number,
              style: texts.bodySmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: texts.bodySmall?.copyWith(
              color: colors.primary,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _handleVerificationCheck() async {
    setState(() => _isVerifying = true);

    try {
      // Check if the email has been verified with the auth backend. Where
      // supported, this also sets the chosen password, only now that the
      // address is confirmed (AddEmailCapability).
      final authRepo = RepositoryProvider.instance.authRepository;
      final Object outcome = authRepo is AddEmailCapability
          ? await (authRepo as AddEmailCapability).completeAddEmail()
          : await authRepo.checkEmailVerificationAndUpdate();
      final success = outcome == true ||
          outcome == AddEmailCompletion.completed ||
          outcome == AddEmailCompletion.passwordNotSet;

      if (mounted) {
        if (success) {
          Navigator.of(context).pop(outcome);
        } else {
          // Show error message via toast
          Fluttertoast.showToast(
            msg: AppLocalizations.of(context)
                .translate('emailVerificationIncomplete'),
            toastLength: Toast.LENGTH_SHORT,
            gravity: ToastGravity.BOTTOM,
            backgroundColor: Colors.orange,
            textColor: Colors.white,
            fontSize: 14.0,
          );
        }
      }
    } catch (_) {
      if (mounted) {
        // A fixed localized message: raw exception text never reaches the
        // screen.
        Fluttertoast.showToast(
          msg:
              AppLocalizations.of(context).translate('emailChangeNetworkError'),
          toastLength: Toast.LENGTH_SHORT,
          gravity: ToastGravity.BOTTOM,
          backgroundColor: Colors.red,
          textColor: Colors.white,
          fontSize: 14.0,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isVerifying = false);
      }
    }
  }
}
