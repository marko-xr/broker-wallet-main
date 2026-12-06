import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Tells the fields of one screen that the person pressed Save / Update.
///
/// A field that validates "late" (when it loses focus) has no blur to react to
/// when the person goes straight from typing to the Save button, because a
/// button never takes focus. The shared Save button calls [fire]; a field that
/// wants to show its error on submit listens to [listenable].
///
/// The signal is scoped to the screen's route, so one screen's Save never
/// reveals errors on another screen that is still on the stack. It carries no
/// data and changes no logic: it only says "a submit was attempted".
abstract final class FormSubmitSignal {
  static final Expando<ValueNotifier<int>> _byRoute =
      Expando<ValueNotifier<int>>('FormSubmitSignal');

  /// Used when there is no route (a widget pumped without a Navigator).
  static final ValueNotifier<int> _routeless = ValueNotifier<int>(0);

  static ValueNotifier<int> _notifierFor(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route == null) return _routeless;
    return _byRoute[route] ??= ValueNotifier<int>(0);
  }

  /// The signal of the screen [context] belongs to. Call it from
  /// `didChangeDependencies` (it depends on the route).
  static ValueListenable<int> listenable(BuildContext context) =>
      _notifierFor(context);

  /// A submit was attempted on this screen: closes the keyboard, then tells
  /// every listening field. Safe to call from a button callback.
  static void fire(BuildContext context) {
    FocusManager.instance.primaryFocus?.unfocus();
    final notifier = _notifierFor(context);
    notifier.value = notifier.value + 1;
  }
}
