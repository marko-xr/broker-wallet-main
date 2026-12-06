import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

extension TextControllerSelection on TextEditingController {
  /// Replaces the text from OUTSIDE the field (a restored draft, a "did you
  /// mean" suggestion, a server prefill) without losing the caret.
  ///
  /// `controller.text = value` is not safe for this: Flutter's setter resets the
  /// selection to an invalid offset and clears the keyboard's composing region
  /// (`editable_text.dart`, `TextEditingController.text`), which makes the caret
  /// jump and can make a Samsung or Gboard keyboard repeat or scramble letters.
  ///
  /// - Identical text is a no-op, so an echo of what the user just typed
  ///   changes nothing (selection and composing stay exactly as the keyboard
  ///   left them).
  /// - A caret that sat at the end stays at the end of the new text; any other
  ///   selection keeps its offsets, clamped to the new length.
  /// - Composing is cleared only when the text really changed.
  ///
  /// Never call this from `onChanged`: text typed by the user already is the
  /// controller's text.
  void replaceTextKeepingSelection(String newText) {
    final current = value;
    if (current.text == newText) return;

    final selection = current.selection;
    final TextSelection next;
    if (!selection.isValid ||
        (selection.isCollapsed &&
            selection.extentOffset >= current.text.length)) {
      next = TextSelection.collapsed(offset: newText.length);
    } else {
      int clamp(int offset) => offset.clamp(0, newText.length);
      next = selection.copyWith(
        baseOffset: clamp(selection.baseOffset),
        extentOffset: clamp(selection.extentOffset),
      );
    }

    value = TextEditingValue(
      text: newText,
      selection: next,
      composing: TextRange.empty,
    );
  }
}
