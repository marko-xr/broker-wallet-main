import 'package:broker_wallet/src/viewmodels/Signup-Login/signup_viewmodel.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';
import 'package:flutter/material.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:go_router/go_router.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/viewmodels/Signup-Login/auth_viewmodel.dart';
import 'package:provider/provider.dart';
import 'dart:async';
import 'package:broker_wallet/src/viewmodels/Signup-Login/email_verification_completion.dart';
import 'package:broker_wallet/src/views/Widgets/back_arrow_button.dart';

class EmailVerificationView extends StatefulWidget {
  final String email;

  const EmailVerificationView({
    super.key,
    required this.email,
  });

  @override
  State<EmailVerificationView> createState() => _EmailVerificationViewState();
}

class _EmailVerificationViewState extends State<EmailVerificationView> {
  Timer? _timer;
  bool _isCheckingVerification = false;

// Call this in initState:
  @override
  void initState() {
    super.initState();
    _startEmailVerificationCheck();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startEmailVerificationCheck() {
    _timer = Timer.periodic(const Duration(seconds: 5), (timer) async {
      await _checkEmailVerificationSilently();
    });
  }

  final _completion = EmailVerificationCompletion();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _completeIfVerified(Provider.of<AuthViewModel>(context));
  }

  void _completeIfVerified(AuthViewModel auth) {
    if (!mounted || !_completion.tryClaim(auth)) return;
    _timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showToast(AppLocalizations.of(context).translate('emailVerifiedSuccess'),
          Colors.green);
      context.go('/home');
    });
  }

  Future<void> _checkEmailVerificationSilently() =>
      _checkEmailVerification(silent: true);

  Future<void> _checkEmailVerification({bool silent = false}) async {
    if (_isCheckingVerification || _completion.isClaimed) return;
    _isCheckingVerification = true;
    try {
      final auth = context.read<AuthViewModel>();
      await auth.checkEmailVerificationStatus();
      if (!mounted) return;
      _completeIfVerified(auth);
      if (!silent && !_completion.isClaimed) {
        _showToast(
          AppLocalizations.of(context).translate('emailNotVerifiedYet'),
          Colors.orange,
        );
      }
    } catch (e) {
      if (!silent && mounted && !_completion.isClaimed) {
        // The raw error is English and technical; a localized message only.
        _showToast(
            AppLocalizations.of(context)
                .translate('emailVerificationCheckFailed'),
            Colors.red);
      }
    } finally {
      _isCheckingVerification = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final loc = AppLocalizations.of(context);

    return ChangeNotifierProvider(
      create: (_) => SignUpViewModel(),
      child: Consumer<SignUpViewModel>(
        builder: (context, vm, _) {
          return Scaffold(
            backgroundColor: colors.surface,
            appBar: AppBar(
              leading: const BackArrowButton(),
              elevation: 0,
              backgroundColor: colors.surface,
            ),
            body: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 40),

                  // Email verification icon
                  Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      color: colors.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.email_outlined,
                      size: 60,
                      color: colors.primary,
                    ),
                  ),

                  const SizedBox(height: 32),

                  // Title
                  Text(
                    loc.translate('verifyEmail'),
                    style: AppTextStyles.appBarTitle.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 16),

                  // Description
                  Text(
                    loc.translate('emailVerificationSentTo'),
                    style: AppTextStyles.bodyText.copyWith(
                      color: colors.onSurface.withValues(alpha: 0.7),
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 8),

                  Text(
                    widget.email,
                    style: AppTextStyles.bodyText.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                    textAlign: TextAlign.center,
                    // An email address always reads left to right.
                    textDirection: TextDirection.ltr,
                  ),

                  const SizedBox(height: 16),

                  Text(
                    loc.translate('emailVerificationInstructions'),
                    style: AppTextStyles.bodyText.copyWith(
                      color: colors.onSurface.withValues(alpha: 0.7),
                    ),
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 40),

                  // Checking verification status
                  if (_isCheckingVerification) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          loc.translate('checkingVerification'),
                          style: AppTextStyles.bodyText.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Resend email button
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: OutlinedButton(
                      onPressed: vm.isResendingEmail
                          ? null
                          : () => vm.resendVerificationEmail(context,
                              onAlreadyVerified: () => _completeIfVerified(
                                  context.read<AuthViewModel>())),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: colors.primary),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28),
                        ),
                      ),
                      child: vm.isResendingEmail
                          ? SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primary,
                              ),
                            )
                          : Text(
                              loc.translate('resendVerificationEmail'),
                              style: AppTextStyles.buttonText.copyWith(
                                color: colors.primary,
                                fontSize: 16,
                              ),
                            ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Manual check button
                  TextButton(
                    onPressed: _checkEmailVerification,
                    child: Text(
                      loc.translate('emailVerifiedAlt'),
                      style: AppTextStyles.bodyText.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),

                  const Spacer(),

                  // Help text
                  Text(
                    loc.translate('verificationHelp'),
                    style: AppTextStyles.bodyText.copyWith(
                      color: colors.onSurface.withValues(alpha: 0.6),
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showToast(String message, Color backgroundColor) {
    Fluttertoast.showToast(
      msg: message,
      toastLength: Toast.LENGTH_LONG,
      gravity: ToastGravity.BOTTOM,
      backgroundColor: backgroundColor,
      textColor: Colors.white,
      fontSize: 16.0,
    );
  }
}
