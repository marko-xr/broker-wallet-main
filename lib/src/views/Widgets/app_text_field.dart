import 'package:broker_wallet/src/common/input/first_strong_direction.dart';
import 'package:broker_wallet/src/common/utils/rtl_utils.dart';
import 'package:broker_wallet/src/constants/app_colors.dart';
import 'package:broker_wallet/src/constants/app_control_sizes.dart';
import 'package:broker_wallet/src/constants/constants.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// How an [AppTextField] decides which way its text reads.
enum AppTextDirection {
  /// By the first strong character typed, like a native field: Arabic reads
  /// right to left, English left to right, digits and punctuation never flip
  /// it. Empty text uses the screen direction. The default for names, titles,
  /// notes and searches.
  auto,

  /// Always left to right: email, URL, password, phone, codes. The text is
  /// pinned to the screen's start side (right in Arabic), as Login and Signup
  /// have always shown it. Icons and the box keep the screen direction.
  ltr,
}

/// The box an [AppTextField] is drawn in. Each style reproduces, unchanged, a
/// field the app already had; the behaviour is the same in all of them.
enum AppFieldStyle {
  /// The Add screens' field: 52 high (84 and up for notes), an outline that
  /// follows focus and error, icon and hint in the approved input colours.
  outlined,

  /// The Quotation form's field: filled, with an outline only while focused or
  /// in error; at least 52 high (84 for notes), so it grows with large text.
  flat,

  /// The Quotation tables' cell: filled like [flat], dense, 14 pt, no icon.
  compact,

  /// Login and Signup's field: the outlined box with their text metrics (line
  /// height 1.3 pinned by a strut, collapsed decoration, centred vertically).
  auth,
}

/// Broker Wallet's one text input.
///
/// The box is one of the app's existing fields ([AppFieldStyle]: same size,
/// radius, outline, colours and text styles, from [AppInputStyle] and
/// [AppTextStyles]); what changes is the behaviour:
///
/// * The [controller] is the single source of truth. The caller creates and
///   disposes it, and this widget never writes to it. There is deliberately no
///   `value:` property to echo back: copying the parent's value into the
///   controller on every keystroke is what made the caret jump and scrambled
///   Arabic. To change the text from outside (a draft, a suggestion), use
///   `controller.replaceTextKeepingSelection` once, never from [onChanged].
/// * [onChanged] reports only edits made in the field, never a caret move.
/// * Direction follows the typed text ([AppTextDirection.auto]) and is only
///   rebuilt when it actually changes.
///
/// Not here yet, added with the first screen that needs it: validation text
/// under the field, the search and dialog boxes.
class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.controller,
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
    this.onChanged,
    this.onSubmitted,
    this.onFocusLost,
    this.onTap,
  });

  final TextEditingController controller;

  /// Optional; the field makes its own when none is given.
  final FocusNode? focusNode;

  final AppFieldStyle style;

  /// Overrides the alignment the direction rules give (for example a number
  /// column that ends at the trailing edge). `start` and `end` are relative to
  /// the field's own direction.
  final TextAlign? textAlign;

  final String? hint;

  /// A leading SVG asset, drawn 24 dp in the field's icon colour.
  final String? iconAsset;

  /// A leading Material icon, used when [iconAsset] is null.
  final IconData? icon;

  /// A leading widget of the screen's own (a size, an image), built with the
  /// colour the icon has in the current focus and error state. Wins over
  /// [iconAsset] and [icon].
  final Widget Function(Color iconColor)? leadingBuilder;

  /// Space at both ends of the single-line box, and between the leading widget
  /// and the text. The defaults are the Add screens' (10 and 12).
  final double horizontalPadding;
  final double leadingGap;

  /// A trailing widget, such as a unit label or a visibility toggle.
  final Widget? suffix;

  final AppTextDirection direction;

  /// With [AppTextDirection.auto], keep the text on the screen's start side
  /// even when it reads the other way (English words right-aligned in Arabic).
  /// Off by default: the text aligns to its own direction. Always on for
  /// [AppTextDirection.ltr].
  final bool alignToScreenStart;

  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;

  /// 1 makes the single-line box; anything else the multi-line notes box.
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

  /// Paints the outline and the icon in the error colour. The message itself
  /// is shown by the screen, as it is today.
  final bool hasError;

  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Called when the user leaves the field (the moment to validate).
  final VoidCallback? onFocusLost;
  final VoidCallback? onTap;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  /// The direction decided from the text so far; null until a strong character
  /// has been typed.
  TextDirection? _decided;
  String _lastText = '';
  bool _hadFocus = false;

  bool get _multiline => widget.maxLines != 1;

  @override
  void initState() {
    super.initState();
    _lastText = widget.controller.text;
    _decided = FirstStrongDirection.of(_lastText);
    widget.controller.addListener(_onController);
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(AppTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
      _lastText = widget.controller.text;
      _decided = FirstStrongDirection.of(_lastText);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _ownFocus)?.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    _focus.removeListener(_onFocus);
    _ownFocus?.dispose();
    super.dispose();
  }

  /// The controller also notifies when only the caret moves. Direction depends
  /// on the text alone, so everything else returns at once, and the field is
  /// rebuilt only when the decided direction really changes.
  void _onController() {
    final text = widget.controller.text;
    if (text == _lastText) return;
    _lastText = text;
    if (widget.direction != AppTextDirection.auto) return;
    final next = FirstStrongDirection.next(text, previous: _decided);
    if (next != _decided && mounted) {
      setState(() => _decided = next);
    }
  }

  void _onFocus() {
    final has = _focus.hasFocus;
    if (has == _hadFocus) return;
    _hadFocus = has;
    if (mounted) setState(() {});
    if (!has) widget.onFocusLost?.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final screenDirection = Directionality.of(context);
    final focused = _focus.hasFocus;

    final TextDirection fieldDirection;
    final bool pinned;
    switch (widget.direction) {
      case AppTextDirection.ltr:
        fieldDirection = TextDirection.ltr;
        pinned = true;
      case AppTextDirection.auto:
        fieldDirection = _decided ?? screenDirection;
        pinned = widget.alignToScreenStart;
    }
    // A field that reads the other way than the screen is pinned with a
    // physical side, so its hint and its typed text sit together.
    final textAlign = widget.textAlign ??
        (pinned && fieldDirection != screenDirection
            ? screenStartAlign(context)
            : TextAlign.start);

    final secret = widget.obscureText;
    final style = widget.style;
    final compact = style == AppFieldStyle.compact;
    final auth = style == AppFieldStyle.auth;
    final TextStyle hintStyle = switch (style) {
      AppFieldStyle.outlined =>
        AppTextStyles.hintText.copyWith(color: AppInputStyle.hint(colors)),
      AppFieldStyle.flat => AppTextStyles.hintText
          .copyWith(color: AppInputStyle.filledHint(colors)),
      AppFieldStyle.compact => AppTextStyles.hintText
          .copyWith(color: AppInputStyle.filledHint(colors), fontSize: 14),
      AppFieldStyle.auth => AppTextStyles.hintText.copyWith(
          color: AppInputStyle.hint(colors),
          height: 1.3,
        ),
    };
    final InputDecoration decoration;
    if (compact) {
      // 16 above and below one 14 pt line centres it in the 52 dp cell.
      decoration = InputDecoration(
        border: InputBorder.none,
        hintText: widget.hint,
        hintStyle: hintStyle,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
        isDense: true,
      );
    } else if (auth) {
      decoration = InputDecoration(
        border: InputBorder.none,
        hintText: widget.hint,
        hintStyle: hintStyle,
        isCollapsed: true,
        contentPadding: EdgeInsets.zero,
      );
    } else if (_multiline) {
      decoration = InputDecoration.collapsed(
        hintText: widget.hint,
        hintStyle: hintStyle,
      );
    } else {
      decoration = InputDecoration(
        border: InputBorder.none,
        hintText: widget.hint,
        hintStyle: hintStyle,
      );
    }

    final field = TextField(
      controller: widget.controller,
      focusNode: _focus,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      textDirection: fieldDirection,
      textAlign: textAlign,
      textCapitalization: widget.textCapitalization,
      maxLines: widget.maxLines,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      buildCounter: (
        context, {
        required currentLength,
        required isFocused,
        required maxLength,
      }) =>
          null,
      inputFormatters: widget.inputFormatters,
      obscureText: secret,
      autocorrect: !secret,
      enableSuggestions: !secret,
      readOnly: widget.readOnly,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      autofillHints: widget.enabled ? widget.autofillHints : null,
      textAlignVertical: auth ? TextAlignVertical.center : null,
      strutStyle:
          auth ? const StrutStyle(height: 1.3, forceStrutHeight: true) : null,
      style: compact
          ? AppTextStyles.bodyText.copyWith(fontSize: 14)
          : auth
              ? AppTextStyles.bodyText.copyWith(height: 1.3)
              : AppTextStyles.bodyText,
      scrollPadding: compact ? EdgeInsets.zero : const EdgeInsets.all(20),
      decoration: decoration,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      onTap: widget.onTap,
    );

    final iconColor = AppInputStyle.icon(
      colors,
      focused: focused,
      hasError: widget.hasError,
    );
    final Widget? leading = widget.leadingBuilder != null
        ? widget.leadingBuilder!(iconColor)
        : widget.iconAsset != null
            ? SvgPicture.asset(
                widget.iconAsset!,
                width: 24,
                height: 24,
                colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
              )
            : widget.icon != null
                ? Icon(widget.icon, size: 24, color: iconColor)
                : null;

    // A filled field is shown by its fill, and takes an outline only to say it
    // is focused or wrong. The others are the page's colour, so they are always
    // outlined.
    final filled = style == AppFieldStyle.flat || compact;
    // Never null: a Container with and without a foregroundDecoration builds a
    // different tree, so the TextField inside would be recreated on focus and
    // lose its keyboard.
    final outline = !filled || focused || widget.hasError
        ? AppInputStyle.outline(
            colors,
            focused: focused,
            hasError: widget.hasError,
          )
        : const BoxDecoration();
    final box = BoxDecoration(
      color: filled ? AppInputStyle.fill(colors) : colors.surface,
      borderRadius: BorderRadius.circular(AppInputStyle.fieldRadius),
    );

    if (compact) {
      return Container(
        constraints: const BoxConstraints(minHeight: AppControlSizes.fieldHeight),
        decoration: box,
        foregroundDecoration: outline,
        child: field,
      );
    }

    if (_multiline) {
      return Container(
        constraints: const BoxConstraints(minHeight: 84),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: box,
        foregroundDecoration: outline,
        child: field,
      );
    }

    final fixedHeight = style == AppFieldStyle.outlined || auth;
    return Container(
      height: fixedHeight ? AppControlSizes.fieldHeight : null,
      constraints: fixedHeight ? null : const BoxConstraints(minHeight: AppControlSizes.fieldHeight),
      padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
      decoration: box,
      foregroundDecoration: outline,
      child: Row(
        children: [
          if (leading != null) ...[
            leading,
            SizedBox(width: widget.leadingGap),
          ],
          Expanded(child: field),
          if (widget.suffix != null) widget.suffix!,
        ],
      ),
    );
  }
}
