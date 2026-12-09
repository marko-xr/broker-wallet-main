import 'package:broker_wallet/src/views/Widgets/loading_label.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/utils/rtl_utils.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/repositories/auth_repository.dart';
import 'package:broker_wallet/src/viewmodels/email_code_entry_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/password_reset_request_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/email_code_entry.dart';
import 'package:broker_wallet/src/views/Widgets/app_input_decoration.dart';
import 'package:broker_wallet/src/views/Widgets/password_form_field.dart';
import 'package:flutter/material.dart';

/// Asks for the address a password-reset link should go to.
///
/// The confirmation is deliberately the same sentence whether or not an account
/// exists for the address. Saying "no account found" here would turn this sheet
/// into an account-discovery tool for anyone who can open the app.
class PasswordResetRequestSheet extends StatefulWidget {
  const PasswordResetRequestSheet({
    super.key,
    required this.viewModel,
    this.initialEmail = '',
    this.emailCodes,
  });

  final PasswordResetRequestViewModel viewModel;
  final String initialEmail;

  /// Takes the emailed recovery code here when given and switched on.
  ///
  /// A verified code opens a RECOVERY session: the router then shows only
  /// the reset screen, exactly as after the link, and this sheet closes.
  final EmailOtpCapability? emailCodes;

  @override
  State<PasswordResetRequestSheet> createState() =>
      _PasswordResetRequestSheetState();
}

class _PasswordResetRequestSheetState extends State<PasswordResetRequestSheet> {
  late final TextEditingController _emailController =
      TextEditingController(text: widget.initialEmail);

  /// The code entry for the address the request went to, once it went.
  EmailCodeEntryViewModel? _code;
  String _sentTo = '';

  @override
  void dispose() {
    _emailController.dispose();
    _code?.dispose();
    super.dispose();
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
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Material(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.outlineVariant,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    if (vm.hasSent)
                      ..._sentContent(context, colors, texts, loc)
                    else
                      ..._formContent(context, vm, colors, texts, loc),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _formContent(
    BuildContext context,
    PasswordResetRequestViewModel vm,
    ColorScheme colors,
    TextTheme texts,
    AppLocalizations loc,
  ) {
    return [
      Text(
        loc.translate('forgotPasswordTitle'),
        style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        loc.translate('forgotPasswordDescription'),
        style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      ),
      const SizedBox(height: 16),
      Text(loc.translate('email'), style: texts.labelLarge),
      const SizedBox(height: 6),
      TextField(
        // An address reads left to right.
        textDirection: TextDirection.ltr,
        textAlign: screenStartAlign(context),
        controller: _emailController,
        enabled: !vm.isSubmitting,
        autofocus: true,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.done,
        autocorrect: false,
        autofillHints: const [AutofillHints.username, AutofillHints.email],
        style: AppTextStyles.bodyText,
        decoration: AppInputDecoration.material(
          colors,
          hintText: loc.translate('enterEmail'),
          prefixIcon: const Icon(Icons.alternate_email),
        ),
        onSubmitted: vm.isSubmitting ? null : (_) => _submit(),
      ),
      if (vm.errorKey != null) ...[
        const SizedBox(height: 12),
        PasswordErrorLine(messageKey: vm.errorKey!),
      ],
      const SizedBox(height: 18),
      FilledButton(
        onPressed: vm.isSubmitting ? null : _submit,
        child: vm.isSubmitting
            ? SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Text(loc.translate('sendResetLink')),
      ),
      const SizedBox(height: 4),
      TextButton(
        onPressed:
            vm.isSubmitting ? null : () => Navigator.of(context).pop(false),
        child: Text(loc.translate('cancel')),
      ),
    ];
  }

  List<Widget> _sentContent(
    BuildContext context,
    ColorScheme colors,
    TextTheme texts,
    AppLocalizations loc,
  ) {
    return [
      Icon(Icons.mark_email_read_outlined, size: 40, color: colors.primary),
      const SizedBox(height: 12),
      Text(
        loc.translate('passwordResetSentTitle'),
        textAlign: TextAlign.center,
        style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(
        loc.translate('passwordResetGenericSuccess'),
        textAlign: TextAlign.center,
        style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      ),
      if (_code != null) ...[
        const SizedBox(height: 18),
        EmailCodeEntry(
          viewModel: _code!,
          // The same words whether or not the address has an account.
          instructions: loc.translate('passwordResetCodeInstructions'),
          address: _sentTo,
          autofocus: true,
        ),
      ],
      const SizedBox(height: 18),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(loc.translate('done')),
      ),
    ];
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final address = _emailController.text.trim().toLowerCase();
    final sent = await widget.viewModel.submit(address);
    final codes = usableEmailCodes(widget.emailCodes);
    if (!sent || !mounted || codes == null) return;
    _code?.dispose();
    setState(() {
      _sentTo = address;
      _code = EmailCodeEntryViewModel(
        settings: codes.emailOtpSettings,
        verify: (code) async {
          await codes.verifyEmailCode(
            purpose: EmailOtpPurpose.passwordRecovery,
            email: address,
            code: code,
          );
          // The recovery session is latched; the router now allows only the
          // reset screen. This sheet has nothing left to do.
          if (mounted) Navigator.of(context).maybePop(true);
        },
        resend: () => codes.requestEmailCode(
          purpose: EmailOtpPurpose.passwordRecovery,
          email: address,
        ),
      );
    });
  }
}
