import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:broker_wallet/src/common/input/form_submit_signal.dart';
import 'package:broker_wallet/src/common/input/text_controller_selection.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/common/utils/uae_phone_input.dart';
import 'package:broker_wallet/src/services/phone_input_service.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:broker_wallet/src/common/localization/localization_delegate.dart';

/// Fixed-prefix UAE phone field.
///
/// Always paints `[ +971 | 5X XXX XXXX ]` left to right, in Arabic and English,
/// while the surrounding screen keeps its own direction. The field shows only
/// the 9-digit national number; [value] and [onChanged] keep the established
/// local trunk form (`05XXXXXXXX`), so callers are unaffected.
///
/// **When an error shows (internal validation).** Never while the person is
/// still typing the number for the first time: the error appears once the field
/// has lost focus, or when Save was pressed ([FormSubmitSignal]). From then on
/// it follows the text live, so it disappears the moment the number becomes
/// valid. An empty field never shows an error (the phone is optional). With
/// `validateInternally: false` the caller's [phoneError] is shown as given (the
/// Login and Signup screens decide that themselves on their action).
class PhoneInputWidget extends StatefulWidget {
  final String countryCode;
  final String value;
  final ValueChanged<String> onChanged;
  final AppLocalizations localization;
  final String? phoneError; // Pass error from ViewModel (optional)
  final bool showError; // Control when to show error
  final bool validateInternally; // Whether to validate internally

  /// Opt-in Login/Signup styling: one [AuthInputStyle] outline painted over the
  /// existing box and the auth hint color. Off by default, so every other
  /// screen keeps its current look.
  final bool outlined;

  /// The Add forms' filled field: no outline until focused or in error.
  final bool filled;

  const PhoneInputWidget({
    Key? key,
    required this.countryCode,
    required this.value,
    required this.onChanged,
    required this.localization,
    this.phoneError,
    this.showError = false,
    this.validateInternally = true,
    this.outlined = false,
    this.filled = false,
  }) : super(key: key);

  @override
  State<PhoneInputWidget> createState() => _PhoneInputWidgetState();
}

class _PhoneInputWidgetState extends State<PhoneInputWidget> {
  late TextEditingController _controller;
  String? _internalError;
  final FocusNode _focusNode = FocusNode();

  /// The field has lost focus at least once.
  bool _touched = false;

  /// Save / Update was pressed on this screen.
  bool _submitAttempted = false;
  ValueListenable<int>? _submitSignal;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    _controller = TextEditingController(
      text: UaePhoneInput.displayFor(widget.value),
    );
    if (widget.validateInternally) {
      _validatePhone(widget.value);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final signal = FormSubmitSignal.listenable(context);
    if (!identical(signal, _submitSignal)) {
      _submitSignal?.removeListener(_onSubmitAttempt);
      _submitSignal = signal;
      signal.addListener(_onSubmitAttempt);
    }
  }

  void _onSubmitAttempt() {
    if (mounted && !_submitAttempted) setState(() => _submitAttempted = true);
  }

  @override
  void didUpdateWidget(PhoneInputWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final formatted = UaePhoneInput.displayFor(widget.value);
      if (_controller.text != formatted) {
        // Keeps the caret where the user is typing; `.text =` would drop it.
        _controller.replaceTextKeepingSelection(formatted);
      }
      if (widget.validateInternally) {
        _validatePhone(widget.value);
      }
    }
  }

  // Repaints the outlined border and marks the field as visited once focus
  // leaves it; focus behaviour itself is untouched.
  void _onFocusChanged() {
    if (!mounted) return;
    final left = !_focusNode.hasFocus && !_touched;
    if (left || widget.outlined || widget.filled) {
      setState(() {
        if (left) _touched = true;
      });
    }
  }

  @override
  void dispose() {
    _submitSignal?.removeListener(_onSubmitAttempt);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged(String value) {
    final localPhone = UaePhoneInput.toLocalTrunk(value);
    if (widget.validateInternally) {
      _validatePhone(localPhone);
    }
    widget.onChanged(localPhone);
  }

  void _validatePhone(String phone) {
    if (!widget.validateInternally) return;
    setState(() {
      _internalError = PhoneInputService.getValidationError(
        UaePhoneInput.toLocalTrunk(UaePhoneInput.displayFor(phone)),
        widget.localization.translate,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final countryDigits = widget.countryCode.replaceAll(RegExp(r'[^0-9]'), '');

    final errorToShow =
        widget.validateInternally ? _internalError : widget.phoneError;
    // Internal validation is "late": nothing before the field was left or
    // Save was pressed. A caller-provided error is shown as the caller says.
    final errorRevealed =
        !widget.validateInternally || _touched || _submitAttempted;
    final hasError = widget.showError && errorRevealed && errorToShow != null;

    final ringed = widget.filled
        ? _focusNode.hasFocus || hasError
        : widget.outlined;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: AppControlSizes.fieldHeight,
          decoration: BoxDecoration(
            color: widget.filled ? AppInputStyle.fill(colors) : colors.surface,
            borderRadius: BorderRadius.circular(10),
            border: !widget.outlined && !widget.filled && hasError
                ? Border.all(color: colors.error, width: 1.5)
                : null,
          ),
          foregroundDecoration: ringed
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AuthInputStyle.border(
                      colors,
                      focused: _focusNode.hasFocus,
                      hasError: hasError,
                    ),
                    width: AuthInputStyle.borderWidth,
                  ),
                )
              // Not null: removing the decoration would recreate the TextField.
              : const BoxDecoration(),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          // Only this row is forced LTR; the screen and its label keep the
          // app direction.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                // Country Code (fixed, not editable)
                Text(
                  '+$countryDigits',
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.left,
                  style: AppTextStyles.bodyText.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                    height: 1.25, // avoid clipping
                  ),
                  strutStyle:
                      const StrutStyle(height: 1.25, forceStrutHeight: true),
                ),
                const SizedBox(width: 8),

                // Divider
                Container(
                  width: 1.2,
                  height: 32,
                  color: colors.outline.withValues(alpha: 0.3),
                ),
                const SizedBox(width: 12),

                // Phone Input
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [UaeNationalPhoneInputFormatter()],
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.left,
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: widget.localization.translate('phoneHint'),
                      hintStyle: AppTextStyles.hintText.copyWith(
                        color: widget.filled
                            ? AppInputStyle.filledHint(colors)
                            : widget.outlined
                                ? AuthInputStyle.hint(colors)
                                : null,
                        height: 1.3,
                      ),
                      counterText: '',
                      isCollapsed: true, // tighter, relies on container height
                      contentPadding: EdgeInsets.zero,
                    ),
                    style: AppTextStyles.bodyText.copyWith(height: 1.3),
                    strutStyle:
                        const StrutStyle(height: 1.3, forceStrutHeight: true),
                    onChanged: _onTextChanged,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (hasError) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 12),
            child: Row(
              children: [
                Icon(Icons.error_outline, size: 16, color: colors.error),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    errorToShow,
                    style: AppTextStyles.bodyText.copyWith(
                      color: colors.error,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      height: 1.25,
                    ),
                    strutStyle:
                        const StrutStyle(height: 1.25, forceStrutHeight: true),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
