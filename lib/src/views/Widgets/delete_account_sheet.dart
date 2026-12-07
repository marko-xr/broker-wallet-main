import 'package:broker_wallet/src/views/Widgets/loading_label.dart';
import 'package:broker_wallet/src/constants/app_button_styles.dart';
import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:provider/provider.dart';

import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:broker_wallet/src/common/utils/rtl_utils.dart';
import 'package:broker_wallet/src/services/account_deletion_service.dart';
import 'package:broker_wallet/src/services/apple_id_token_source.dart';
import 'package:broker_wallet/src/services/google_id_token_source.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:broker_wallet/src/viewmodels/delete_account_viewmodel.dart';
import 'package:broker_wallet/src/views/Widgets/password_form_field.dart';

import 'otp_code_field.dart';

/// Opens the Delete Account flow for the signed-in account.
///
/// The flow is a sheet over the Profile tab. When the server has deleted the
/// account, `AuthViewModel` ends the session and GoRouter's existing redirect
/// moves the app to the logged-out entry, which also removes this sheet.
Future<void> showDeleteAccountFlow(
  BuildContext context, {
  AccountDeletionGateway? gateway,
  GoogleIdTokenSource? googleTokens,
  AppleReauthenticationSource? appleReauthentication,
}) async {
  final authViewModel = context.read<AuthViewModel>();
  final localization = AppLocalizations.of(context);
  final deletedMessage = localization.translate('deleteAccountDeletedToast');
  final unconfirmedMessage =
      localization.translate('deleteAccountUnconfirmedToast');
  // A phone account confirms with a code sent to its own sign-in number; a
  // phone account that also has an email may use its password instead. A
  // Google account without a password confirms with Google, and any account
  // with an Apple identity with Apple (task 02D).
  final signInPhone = authViewModel.signInPhoneE164;
  final providers = authViewModel.signInProviders;
  final hasEmail = (authViewModel.currentUser?.email ?? '').trim().isNotEmpty;
  final viewModel = DeleteAccountViewModel(
    gateway: gateway ?? WorkerAccountDeletionGateway(),
    session: authViewModel,
    signInPhoneE164: signInPhone,
    canUsePassword: hasEmail && (providers.isEmpty || providers.contains('email')),
    signInProviders: providers,
    googleTokens: googleTokens ?? PluginGoogleIdTokenSource(),
    appleReauthentication: appleReauthentication ?? PluginAppleIdTokenSource(),
  );

  try {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      // Drag-to-dismiss bypasses PopScope, so it is off. The barrier still
      // closes the sheet, through PopScope, whenever no deletion is running.
      enableDrag: false,
      builder: (_) => DeleteAccountSheet(
        viewModel: viewModel,
        email: authViewModel.currentUser?.email ?? '',
      ),
    );
    await viewModel.whenSettled();
    if (viewModel.isCompleted) {
      Fluttertoast.showToast(msg: deletedMessage);
    } else if (viewModel.endedUnconfirmed) {
      Fluttertoast.showToast(msg: unconfirmedMessage);
    }
  } finally {
    viewModel.dispose();
  }
}

/// Two deliberate steps: what will be deleted, then password plus an explicit
/// acknowledgement. No single tap can delete an account.
class DeleteAccountSheet extends StatefulWidget {
  const DeleteAccountSheet({
    super.key,
    required this.viewModel,
    required this.email,
  });

  final DeleteAccountViewModel viewModel;
  final String email;

  @override
  State<DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<DeleteAccountSheet> {
  final _passwordController = TextEditingController();
  final _codeController = TextEditingController();

  @override
  void dispose() {
    _passwordController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return AnimatedBuilder(
      animation: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        return PopScope(
          canPop: !vm.isDeleting && !vm.isSendingCode,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Material(
              color: colors.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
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
                      if (vm.step == DeleteAccountStep.review)
                        _ReviewStep(viewModel: vm)
                      else if (vm.isProviderProof)
                        _providerConfirmStep(context, vm)
                      else if (vm.proof == DeleteAccountProof.phoneCode)
                        _codeConfirmStep(context, vm)
                      else
                        _confirmStep(context, vm),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _confirmStep(BuildContext context, DeleteAccountViewModel vm) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texts = theme.textTheme;
    final loc = AppLocalizations.of(context);
    final canSubmit = !vm.isDeleting &&
        vm.acknowledged &&
        _passwordController.text.isNotEmpty;

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            loc.translate('deleteAccountConfirmTitle'),
            style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            loc.translate('deleteAccountConfirmDescription'),
            style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          if (widget.email.isNotEmpty) ...[
            const SizedBox(height: 4),
            ForceDirectionality(
              direction: TextDirection.ltr,
              child: Text(
                widget.email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: Directionality.of(context) == TextDirection.rtl
                    ? TextAlign.right
                    : TextAlign.left,
                style: texts.bodySmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          PasswordFormField(
            controller: _passwordController,
            label: loc.translate('password'),
            hint: loc.translate('enterPassword'),
            autofillHints: const [AutofillHints.password],
            enabled: !vm.isDeleting,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              vm.clearError();
              setState(() {});
            },
            onSubmitted: canSubmit ? (_) => _submit() : null,
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: vm.acknowledged,
            onChanged:
                vm.isDeleting ? null : (value) => vm.setAcknowledged(value!),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
            activeColor: colors.error,
            title: Text(
              loc.translate('deleteAccountAcknowledge'),
              style: texts.bodySmall?.copyWith(color: colors.onSurface),
            ),
          ),
          if (vm.errorKey != null) ...[
            const SizedBox(height: 4),
            PasswordErrorLine(messageKey: vm.errorKey!),
          ],
          if (vm.isDeleting) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox.square(
                  dimension: 14,
                  child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                    strokeWidth: 2,
                    color: colors.error,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    loc.translate('deleteAccountDeleting'),
                    style: texts.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            style: AppButtonStyles.destructiveFilled(colors),
            onPressed: canSubmit ? _submit : null,
            child: vm.isDeleting
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                      strokeWidth: 2,
                      color: colors.onError,
                    ),
                  )
                : Text(loc.translate('deleteAccountConfirmButton')),
          ),
          if (vm.canSwitchProof)
            TextButton(
              onPressed: vm.isDeleting
                  ? null
                  : () => vm.useProof(DeleteAccountProof.phoneCode),
              child: Text(loc.translate('deleteAccountUseCode')),
            ),
          const SizedBox(height: 4),
          TextButton(
            onPressed: vm.isDeleting ? null : vm.backToReview,
            child: Text(loc.translate('deleteAccountBack')),
          ),
        ],
      ),
    );
  }

  /// The confirm step for a phone account: the code sent to its own sign-in
  /// number replaces the password. Same acknowledgement, same buttons.
  Widget _codeConfirmStep(BuildContext context, DeleteAccountViewModel vm) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texts = theme.textTheme;
    final loc = AppLocalizations.of(context);
    final busy = vm.isDeleting || vm.isSendingCode;
    final canSubmit = !busy &&
        vm.acknowledged &&
        vm.codeSent &&
        _codeController.text.length == 6;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          loc.translate('deleteAccountConfirmTitle'),
          style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          loc.translate('deleteAccountCodeDescription'),
          style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        ForceDirectionality(
          direction: TextDirection.ltr,
          child: Text(
            vm.signInPhoneE164 ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: Directionality.of(context) == TextDirection.rtl
                ? TextAlign.right
                : TextAlign.left,
            style: texts.bodySmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (!vm.codeSent)
          OutlinedButton(
            onPressed: busy ? null : _requestCode,
            child: vm.isSendingCode
                ? SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                      strokeWidth: 2,
                      color: colors.primary,
                    ),
                  )
                : Text(loc.translate('deleteAccountSendCode')),
          )
        else ...[
          // Never submitted by itself: deleting needs the acknowledgement
          // and the explicit button.
          OtpCodeField(
            controller: _codeController,
            semanticLabel: loc.translate('enterOTP'),
            autofocus: true,
            enabled: !vm.isDeleting,
            verifying: vm.isDeleting,
            hasError: vm.errorKey == 'deleteAccountErrorCode' ||
                vm.errorKey == 'deleteAccountErrorCodeExpired',
            smsAutofill: true,
            // Pinput also reports programmatic changes: clearing a wrong
            // code must not clear its explanation; typing does.
            onChanged: (value) {
              if (value.isNotEmpty) vm.clearError();
              setState(() {});
            },
          ),
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: busy ? null : _requestCode,
              child: Text(
                  loc.translate(vm.isSendingCode ? 'resending' : 'resendCode')),
            ),
          ),
        ],
        const SizedBox(height: 8),
        CheckboxListTile(
          value: vm.acknowledged,
          onChanged:
              vm.isDeleting ? null : (value) => vm.setAcknowledged(value!),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeColor: colors.error,
          title: Text(
            loc.translate('deleteAccountAcknowledge'),
            style: texts.bodySmall?.copyWith(color: colors.onSurface),
          ),
        ),
        if (vm.errorKey != null) ...[
          const SizedBox(height: 4),
          PasswordErrorLine(messageKey: vm.errorKey!),
        ],
        if (vm.isDeleting) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                  strokeWidth: 2,
                  color: colors.error,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  loc.translate('deleteAccountDeleting'),
                  style: texts.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        FilledButton(
          style: AppButtonStyles.destructiveFilled(colors),
          onPressed: canSubmit ? _submitCode : null,
          child: vm.isDeleting
              ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                    strokeWidth: 2,
                    color: colors.onError,
                  ),
                )
              : Text(loc.translate('deleteAccountConfirmButton')),
        ),
        if (vm.canSwitchProof)
          TextButton(
            onPressed:
                busy ? null : () => vm.useProof(DeleteAccountProof.password),
            child: Text(loc.translate('deleteAccountUsePassword')),
          ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : vm.backToReview,
          child: Text(loc.translate('deleteAccountBack')),
        ),
      ],
    );
  }

  /// The confirm step for a Google or Apple account: signing in again with
  /// the provider replaces the password. Same acknowledgement, same buttons.
  Widget _providerConfirmStep(BuildContext context, DeleteAccountViewModel vm) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texts = theme.textTheme;
    final loc = AppLocalizations.of(context);
    final apple = vm.proof == DeleteAccountProof.apple;
    final busy = vm.isDeleting || vm.isSendingCode;
    final available = vm.providerProofAvailableHere;
    final canSubmit = !busy && vm.acknowledged && available;
    // Shown when this device cannot show the provider's sheet, unless a
    // request already explained something more specific.
    final errorKey = vm.errorKey ??
        (available
            ? null
            : apple
                ? 'deleteAccountErrorAppleRequired'
                : 'deleteAccountErrorProviderUnavailableHere');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          loc.translate('deleteAccountConfirmTitle'),
          style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          loc.translate(apple
              ? 'deleteAccountAppleDescription'
              : 'deleteAccountGoogleDescription'),
          style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        if (widget.email.isNotEmpty) ...[
          const SizedBox(height: 4),
          ForceDirectionality(
            direction: TextDirection.ltr,
            child: Text(
              widget.email,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: Directionality.of(context) == TextDirection.rtl
                  ? TextAlign.right
                  : TextAlign.left,
              style: texts.bodySmall?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        CheckboxListTile(
          value: vm.acknowledged,
          onChanged: busy ? null : (value) => vm.setAcknowledged(value!),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          activeColor: colors.error,
          title: Text(
            loc.translate('deleteAccountAcknowledge'),
            style: texts.bodySmall?.copyWith(color: colors.onSurface),
          ),
        ),
        if (errorKey != null) ...[
          const SizedBox(height: 4),
          PasswordErrorLine(messageKey: errorKey),
        ],
        if (vm.isDeleting) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                  strokeWidth: 2,
                  color: colors.error,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  loc.translate('deleteAccountDeleting'),
                  style: texts.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        FilledButton(
          style: AppButtonStyles.destructiveFilled(colors),
          onPressed: canSubmit ? _submitProvider : null,
          child: busy
              ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(semanticsLabel: loadingSemanticsLabel(context),
                    strokeWidth: 2,
                    color: colors.onError,
                  ),
                )
              : Text(loc.translate(apple
                  ? 'deleteAccountConfirmWithApple'
                  : 'deleteAccountConfirmWithGoogle')),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy ? null : vm.backToReview,
          child: Text(loc.translate('deleteAccountBack')),
        ),
      ],
    );
  }

  Future<void> _submitProvider() async {
    FocusScope.of(context).unfocus();
    final deleted = await widget.viewModel.submitProvider();
    if (!mounted) return;
    if (deleted) Navigator.of(context).pop(true);
  }

  Future<void> _requestCode() async {
    FocusScope.of(context).unfocus();
    final sent = await widget.viewModel.requestCode();
    if (!mounted) return;
    if (sent) {
      _codeController.clear();
      setState(() {});
    }
  }

  Future<void> _submitCode() async {
    FocusScope.of(context).unfocus();
    final deleted =
        await widget.viewModel.submitCode(code: _codeController.text);
    if (!mounted) return;
    if (deleted) {
      Navigator.of(context).pop(true);
      return;
    }
    final key = widget.viewModel.errorKey;
    if (key == 'deleteAccountErrorCode' ||
        key == 'deleteAccountErrorCodeExpired') {
      _codeController.clear();
      setState(() {});
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final password = _passwordController.text;
    final deleted = await widget.viewModel.submit(password: password);
    if (!mounted) return;
    if (deleted) {
      Navigator.of(context).pop(true);
      return;
    }
    if (widget.viewModel.errorKey == 'deleteAccountErrorPassword') {
      _passwordController.clear();
      setState(() {});
    }
  }
}

class _ReviewStep extends StatelessWidget {
  const _ReviewStep({required this.viewModel});

  final DeleteAccountViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final texts = theme.textTheme;
    final loc = AppLocalizations.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.error.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.delete_outline_rounded, color: colors.error),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          loc.translate('deleteAccountTitle'),
          style: texts.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          loc.translate('deleteAccountIntro'),
          style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        _DeletedItem(
          icon: Icons.person_outline_rounded,
          text: loc.translate('deleteAccountItemProfile'),
        ),
        _DeletedItem(
          icon: Icons.home_work_outlined,
          text: loc.translate('deleteAccountItemListings'),
        ),
        _DeletedItem(
          icon: Icons.favorite_border_rounded,
          text: loc.translate('deleteAccountItemActivity'),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.error.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: colors.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  loc.translate('deleteAccountIrreversible'),
                  style: texts.bodySmall?.copyWith(
                    color: colors.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          loc.translate('deleteAccountSubscriptionNote'),
          style: texts.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        if (viewModel.errorKey != null) ...[
          const SizedBox(height: 12),
          PasswordErrorLine(messageKey: viewModel.errorKey!),
        ],
        const SizedBox(height: 18),
        FilledButton(
          style: AppButtonStyles.destructiveFilled(colors),
          onPressed: viewModel.continueToConfirmation,
          child: Text(loc.translate('deleteAccountContinue')),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(false),
          child: Text(loc.translate('cancel')),
        ),
      ],
    );
  }
}

class _DeletedItem extends StatelessWidget {
  const _DeletedItem({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
