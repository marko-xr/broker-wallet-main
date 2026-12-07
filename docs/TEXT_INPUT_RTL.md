# Text input and Arabic (RTL) typing

Status: implemented on `ui-fixes` (uncommitted when written, 2026-12-07); owner analyze/test/device verification is recorded by the owner, not here.

## The bug and its cause

Arabic fields moved the caret and scrambled text after deleting a character (and duplicated characters on Samsung keyboards). Cause: screens kept their own copy of the typed text in a ViewModel, and each private field class copied it back with `controller.text = widget.value` (or rewrote the whole `controller.value`) on every keystroke. Flutter's `TextEditingController.text=` sets the selection to `-1` and clears the keyboard's composing region (`editable_text.dart`), so the caret and the IME state were destroyed even when the text was identical.

## The rule

The controller is the single source of truth and nothing writes it while the user types.

- New fields use `AppTextField` (you own the controller) or `AppValueTextField` (`value:` / `onChanged:`, owns its controller).
- Text changed from outside (a draft, a reset, a suggestion) goes through `controller.replaceTextKeepingSelection(text)`: a no-op when the text is identical, caret kept otherwise. Never from `onChanged`.
- Numeric fields use `AppInputFormatters.decimal()` / `.digits()` or at least `DigitNormalizingFormatter()`: Arabic-Indic digits and the Arabic decimal and thousands marks become `0-9 . ,`, one character for one, so caret and composing stay valid.
- Direction follows the first strong character (`FirstStrongDirection`); digits and punctuation never flip it. Email, phone and password use `AppTextDirection.ltr`, pinned to the screen's start side. Pin with the physical side (`screenStartAlign`), never `TextAlign.end`: the hint resolves it by the screen's direction and ends up opposite the typed text.

## Where things are

| Piece | File |
|---|---|
| Field and its styles (`outlined`, `flat`, `compact`, `auth`) | `lib/src/views/Widgets/app_text_field.dart` |
| `value`/`onChanged` bridge | `lib/src/views/Widgets/app_value_text_field.dart` |
| Direction, caret-keeping replace, digit formatters | `lib/src/common/input/` |

Each style reproduces a field the app already had (sizes, outline, colours, text metrics); the box did not change, only the behaviour.

## Migrated

Add Brokers / Offices / Owners / Watchmen / Offers / Requests, Quotation (text, notes, table cells), Login and Signup, the phone field's outside updates, Arabic digits on the map price filter, the profile phone-code field, PDF page ranges and signature go-to-page.

Left on purpose: fields that own a controller and never write it (password, email dialogs and sheets, profile, search, map, feedback, Toolkit names), OTP (Pinput), read-only tap fields (dates, pickup location), the PDF settings width/height (own digit handling). The search bar keeps its approved direction rule (ASCII only reads left to right, mixed text follows the UI), pinned by `test/search/search_bar_test.dart`.

## Guarded by

`test/forms/text_input_ratchet_test.dart` (no `.text = widget.` outside two read-only fields, no private field classes, no whole-value rewrite in `didUpdateWidget`, the shared fields never write the controller) and `test/forms/arabic_digits_wiring_test.dart`. Behaviour tests: `app_text_field_test`, `app_value_text_field_test`, `app_field_styles_test`, `app_field_number_test`, `app_field_auth_test`, `phone_input_caret_test`, `test/common/input_helpers_test.dart`.

## Traps

- `pumpEventQueue()` hangs in `testWidgets`: pump with `tester.pump()`.
- Flutter drops a composing region the selection is outside of; a test that sets both must keep the caret inside the composing range.
- An `AppFieldStyle` lives in `app_text_field.dart`; `AppValueTextField` does not re-export it, so a screen using a style imports both.

## Open product decision

In `auto` direction, English typed in an Arabic screen aligns to the left (its own side). `alignToScreenStart: true` keeps it on the screen's start side. Not changed since the owner approved the Add screens as they are.
