import 'package:broker_wallet/src/common/input/text_controller_selection.dart';
import 'package:broker_wallet/src/views/Widgets/app_text_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// An [AppTextField] for a screen whose ViewModel keeps the text as a plain
/// `String` (`value:` in, `onChanged:` out), which is how every Add form was
/// written. It owns the controller, so the screen needs none.
///
/// What it does differently from the private copies it replaces: it follows a
/// [value] that changes from OUTSIDE (a draft restored, a form reset) through
/// `replaceTextKeepingSelection`, and only when the new value really differs
/// from what the field already shows. The echo of the user's own typing is
/// therefore a no-op, and the caret and the keyboard's composing region are
/// never touched while typing.
class AppValueTextField extends StatefulWidget {
  const AppValueTextField({
    super.key,
    required this.value,
    required this.onChanged,
    this.focusNode,
    this.style = AppFieldStyle.outlined,
    this.hint,
    this.iconAsset,
    this.icon,
    this.leadingBuilder,
    this.horizontalPadding = 10,
    this.leadingGap = 12,
    this.suffix,
    this.direction = AppTextDirection.auto,
    this.alignToScreenStart = false,
    this.textAlign,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.inputFormatters,
    this.obscureText = false,
    this.readOnly = false,
    this.enabled = true,
    this.autofocus = false,
    this.autofillHints,
    this.textCapitalization = TextCapitalization.none,
    this.hasError = false,
    this.onSubmitted,
    this.onFocusLost,
    this.onTap,
  });

  /// The text the screen holds. Compared with the field only when it changes.
  final String value;
  final ValueChanged<String> onChanged;

  final FocusNode? focusNode;
  final AppFieldStyle style;
  final String? hint;
  final String? iconAsset;
  final IconData? icon;
  final Widget Function(Color iconColor)? leadingBuilder;
  final double horizontalPadding;
  final double leadingGap;
  final Widget? suffix;
  final AppTextDirection direction;
  final bool alignToScreenStart;
  final TextAlign? textAlign;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final bool obscureText;
  final bool readOnly;
  final bool enabled;
  final bool autofocus;
  final Iterable<String>? autofillHints;
  final TextCapitalization textCapitalization;
  final bool hasError;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onFocusLost;
  final VoidCallback? onTap;

  @override
  State<AppValueTextField> createState() => _AppValueTextFieldState();
}

class _AppValueTextFieldState extends State<AppValueTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(AppValueTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && _controller.text != widget.value) {
      _controller.replaceTextKeepingSelection(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppTextField(
      controller: _controller,
      focusNode: widget.focusNode,
      style: widget.style,
      hint: widget.hint,
      iconAsset: widget.iconAsset,
      icon: widget.icon,
      leadingBuilder: widget.leadingBuilder,
      horizontalPadding: widget.horizontalPadding,
      leadingGap: widget.leadingGap,
      suffix: widget.suffix,
      direction: widget.direction,
      alignToScreenStart: widget.alignToScreenStart,
      textAlign: widget.textAlign,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      maxLines: widget.maxLines,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      inputFormatters: widget.inputFormatters,
      obscureText: widget.obscureText,
      readOnly: widget.readOnly,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      autofillHints: widget.autofillHints,
      textCapitalization: widget.textCapitalization,
      hasError: widget.hasError,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      onFocusLost: widget.onFocusLost,
      onTap: widget.onTap,
    );
  }
}
