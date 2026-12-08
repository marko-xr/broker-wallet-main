# UI polish audit and plan

## Implementation status (2026-12-07; batch 1 committed on `fix/ui-polish-audit`; the owner's `flutter analyze` and `flutter test test/forms test/auth test/profile test/responsive` (2850 tests) passed; device checks still pending)

Owner decisions (2026-12-07, "use the skills to decide the best, follow the app identity"): D1 A (one grey icon colour), D2 52 dp,
D3 pill 48 dp, D5 yes, D6 yes (later), D7 yes, D8 route-scoped signal. D4 (white label on brand green, 3.75:1) is NOT changed: it is a
brand colour. The grey square in the Edit Profile screenshot was the phone's own screenshot button (Q1 closed).

| Checkpoint | State | What changed |
|---|---|---|
| U1 phone error late | CODE | `input_phone_validation.dart` (touched/submit gate), new `common/input/form_submit_signal.dart`, `save_cancel_buttons.dart` fires the signal, ARB copy (9 digits after +971), test `test/forms/phone_late_error_test.dart` |
| U0 tokens/theme | CODE | `AppControlSizes.fieldHeight = 52` (used by `AppTextField` and the phone field), `scrolledUnderElevation: 0` + transparent surface tint in both themes |
| U2 Edit Profile | CODE | Name = `AppTextField`; Email/Phone/Password = one `_ProfileRow` (Add-form box, 24 dp neutral icon, 20 dp chevron/lock); Save = `AppButtonStyles`; section label = `sectionLabel`; padding 16; "Change photo" 48 dp; test `test/forms/edit_profile_one_look_test.dart` |
| U5/U7 (part) | CODE | Login "Forgot password" is a 48 dp `TextButton` at the end side; count boxes (bedrooms etc.) keep their look but the whole 48 dp slot is tappable, directional margin, approved border colour; match details action margin directional |
| U3 fields | CODE (not yet run by the owner) | new `Widgets/app_input_decoration.dart` (`AppInputDecoration.material`: 52 dp, radius 10, border 1, approved border/hint/icon colours) used by `password_form_field`, `email_change_sheet`, `password_reset_request_sheet`, `email_addition_dialog` (green icons became the neutral field-icon colour, focus ring 2 dp became 1 dp); feedback comment = `AppTextField` (4-6 lines, outlined); dead `profile_text_field.dart` deleted; test `test/forms/shared_field_look_test.dart`. D5 done: flat-style hint and icon now use the approved input colours. Not done in U3: search/map/PDF-settings fields (own sizes) |
| U4 large actions (part) | CODE (not yet run by the owner) | Feedback Submit (C4), Info placeholder OK (C4), Share app (C5; also the second green `0xFF009982` is now `colors.primary`), Contact us (C6), Language Save (C6), e-mail addition Verify (C3) now use `AppButtonStyles` + 48 dp; test `test/forms/large_action_look_test.dart`. NOT done: welcome white pills (C3, designed for the gradient), document_view (C4), subscription (C8, payments), PDF/signature (C9), dialogs (C10), profile "Edit profile" tinted button (C7) |
| U4/U5 dialogs and sheets (C10, E3) | CODE, analyze clean, tests passed (forms, account, plan_attachment, profile, notifications, responsive) | After the owner's screenshots of Add Phone and Change Email: phone dialog field was the only `PhoneInputWidget` without `outlined: true` (no box); its Cancel was the loud button and the confirm a white 11 sp label at 40 dp, now outlined cancel + filled confirm at 48 dp pill; banner words use the theme text colour (orange 800 text was ~3:1); Change Email's read-only current-email row was a dark `outlineVariant` box of radius 12, now the field box (52, radius 10, approved border, 24 dp icon), drag handle neutral; e-mail verification dialog confirm; delete-account sheet uses `AppButtonStyles.destructiveFilled`; delete confirmation / share options / plan attachment buttons are pills and >= 48 dp; test `test/forms/dialog_actions_look_test.dart`. Found by reading code, NOT by seeing the screens: the lesson is that the audit has to look at rendered screens too (U9) |
| U9 first rendered pass | CODE, analyze clean, tests passed | Screens rendered to PNG by a temporary widget test (Edit Profile, Login, Signup, Language, Profile, Feedback, Contact, Add Phone, Add/Change Email; en + ar, light + dark; not committed, fonts are stand-ins so only sizes, spacing and colours are trustworthy). Found and fixed: Add Phone confirm label wrapping in a half-width button (actions stacked), Add Email header Cancel overflowing, Edit Profile chevron/lock in text colour next to a grey leading icon, Login/Signup eye toggle green next to a grey lock, Feedback 50/50/140 spacers pushing Submit half off screen, Contact Us card without border/with 20 dp extra inset, Language 32 dp side margin vs 16 elsewhere |
| U5 touch targets and tooltips | CODE, NOT run (owner asked to hold analyze/test until U8/U9 are done; only a parse check was done) | 48 dp: toolkit grid toggle, combine/image/scanner/signature icon buttons and TextButton.icons (compact density removed), Add Broker/Office/Watchman banner close (default IconButton + `close` tooltip), settings Switch (scale/shrink hack removed), pickup-location map button, media-grid remove badge (28 dp visual, 48 dp hit), signature pen and stamp colour swatches (hit area padded to 48), signature zoom buttons 36 -> 48. Tooltips on icon-only buttons: back, close, clear, delete, show/hide password, map type, my location, list/grid toggle, using Material's own back/close/delete strings and existing ARB keys (no new ARB keys). NOT changed: map overlay buttons (40 dp; `map_*` tests lock the layout strings, owner decision), `offer_media_upload_status` compact retry on a thumbnail, signature zoom tooltips (needs new ARB keys). Test: `test/forms/touch_targets_and_status_colors_test.dart` |
| U6 colours (light theme only) | CODE, NOT run | new `AppStatusColors.success/warning/info` in `constants/app_colors.dart` (4.5:1 on white, lighter on dark); used by the phone/email dialogs, the e-mail verification panel, the quotation PDF-ready chip and the combine note; Login/Signup error words `colors.error`; Edit Profile photo-source dialog, Match Details rent/sale chips, quotation info box, logo clear and fee delete use scheme colours. Toasts keep `Colors.red/green/orange` (tests lock them). Left: popup-menu action icons (blue share, green download, red delete) in the three tool screens, PDF red tile, 8-11 sp labels. Dark mode: deferred by the owner |
| U8 empty/error states (J1) | CODE, NOT run (analyze/tests held until U9) | new `Widgets/list_state_views.dart` (`ListEmptyState`, `ListErrorState`): one circle + 48 dp icon, `titleLarge` title, muted message, optional action, centred in half the screen height, scrolls under a large font. Used by Brokers, Offices, Owners, Watchmen (their four copies and Brokers' literal `0xFFFFE6E6`/`0xFFE53E3E` colours are gone) and by the Offers/Requests filtered-empty states. Favorites/Search keep the shared illustration `EmptyState` on purpose. Not changed: the error message still shows `vm.loadError.toString()` (view-model text, logic); the plain page loader has no TalkBack label (needs `AppLocalizations`, tests without the delegate would throw). Test: `test/lists/list_state_views_test.dart` |
| Filter chips (owner request) | CODE, analyzer clean, tests for home/search/favorites/responsive passed | Search had its own copy of the chip row: the check mark appeared in one frame and the chosen label turned bold, so the chips after it jumped; Home and Favorites used the smooth version, which in turn borrowed its sizes from Search's class. Now one widget, `Widgets/filter_chip_row.dart` (`FilterChipRow`: sizes, touch target, smooth selection), used by Home, Favorites and Search. Deleted `home_filter_chips.dart`, `favorites_filter_chips.dart`, `search_filter_chips.dart`. Tests renamed to it; the Home-against-Search comparison tests were removed because there is one widget now |
| U9 layout sweep | CODE, analyze clean (0 errors, 0 warnings; infos are old deprecations), full suite run | new permanent `test/responsive/u9_polish_sweep_test.dart`: 12 audited screens/dialogs/sheets x 320x568 and 360x740 x text 1x and 2x x en/ar (96 cases). It found two real overflows, both fixed: Add Phone dialog (content did not scroll: `scrollable: true`) and the e-mail addition notice header (`Expanded`). Full suite: 8923 passed, 4 failed at first run. 2 were mine/flaky (list-state source guard too strict: fixed; `image_pdf_viewmodel_test` passes alone, a load flake in code I did not touch); 2 are in code this branch does not touch and fail on their own: `offer_media_cache_identity_test` (gallery widget built without the localization delegate) and `scanner_source_guards_test` (iOS deployment target string). Device check (real phone, real fonts, dark mode) is still the owner's |

### Second pass (2026-12-07, owner: fix every leftover; dark mode after everything else)

| Item | State |
|---|---|
| Margins | Login and Sign Up share the top margin; Reset password uses the auth side margin (24) |
| Large actions | Signature, scanner, images-to-PDF, PDF settings, media viewer, Welcome, subscription and Profile "Edit profile" use the pill corner and at least 48 dp. Colours kept, except signature Save (theme primary) and the signature red buttons (darker red) |
| Fields and map | Map back/layers/location and the card's WhatsApp/Call are 48 dp; map, place picker and UAE Links search boxes use the Search pill; PDF settings and signature name fields use `AppInputDecoration` |
| Tool colours | Menu share/download/rename neutral, delete and destructive dialogs use the theme error colour. Tool accents and toasts unchanged |
| Spoken names | Every progress indicator is announced as "Loading"; the signature zoom buttons have tooltips |
| Contrast (D4) | `AppColors.primaryFill` `#027F6B` under white words (4.9:1). Brand green kept for icons, links, logo, gradients |
| Settings rows | One icon style; the SVG paths that were never drawn are gone (commit `9c7b5973` explains why Material icons) |

Still open (dark mode: see the fourth pass): white labels on the tools' own accents (images-to-PDF green `#4CAF50`, combine orange `#FF9800`)
are below 4.5:1; the owner's device check.

### Third pass (2026-12-07, owner screenshots: Welcome shakes, Arabic hints, terms checkbox)

| Item | State |
|---|---|
| Welcome shake | Two causes, shown by a frame-by-frame test: the preloaded language arrived one frame after the new direction (`AppLocalizations` returned a real `Future`), then the centred column re-centred on the new text heights. The delegate now returns a `SynchronousFuture`; Welcome texts keep the height of their tallest translation; the language buttons keep one order, one border width and each language's own name |
| Welcome buttons | All four are pills, at least 48 dp, on the same edges; label in the darker green on white; no letter spacing (it breaks Arabic joins); the entry motion no longer bounces |
| Arabic hints | Left-to-right fields (email, password) used `TextAlign.end`, which the typed text and the hint resolve by different directions. They now use a physical side (`screenStartAlign`), also in the password, reset and email-change sheets |
| Agreement | Sign up needs the Terms & Conditions / Privacy Policy box for email, phone, Google and Apple; Login states it beside the social buttons. The documents open signed out (pushed directly; the routes stay protected) |
| Tabs | The selected Phone / Email tab uses `primaryFill` |

Not done, needs the owner: the agreement is not recorded on the server (no time or version is stored with the
account). The phone sign-up and country-code row stays left to right in Arabic, on purpose.

### Fourth pass: dark mode (2026-12-08)

**Rules for new UI** (light looks as before; only dark differs):

| Need | Use |
|---|---|
| `Scaffold` / `AppBar` background | `colors.page` (dark: `#0F1413`, one step below cards) |
| Card, field, sheet | `colors.surface` (dark: `#1B2321`) |
| Words and icons | `onSurface` `#E6EDEB`, `onSurfaceVariant` `#AFBCB8`, never pure white |
| Brand words, icons, links | `colors.primary` (dark: `#4CC3AE`, 7.4:1 on cards) |
| Green fill under white words | `colors.brandFill` or `AppColors.primaryFill`; white on `#4CC3AE` is 2.2:1 |
| A colour the light theme names itself | `colors.adaptive(light, dark)`, `colors.wash(lightTint, accent)`, `colors.lifted(accent)` |
| Google map / avatar artwork | `mapStyleOf(context)` / `avatarColorsOf(context)` |

The dark `ColorScheme` names every role: a missing one falls back to a neighbour (borders and secondary text became
full white before). The palette is derived from the brand green, not taken from a generic blue dark theme.

**Behaviour:** with no saved choice the app now follows the phone (`ThemeMode.system`); the Profile switch still saves
Light or Dark. The status and navigation bars follow the theme on screens without an app bar.

**Kept light on purpose:** the paper in the signature screens and its pen preview (it is the document), and the
generated PDFs.

**Not done at this pass** (both done in the sixth pass below): a dark launch splash, and a way back to "follow the
phone".

**Checked:** analyzer (0 errors, 0 warnings), the full test suite (8934 passed, 13 skipped), a debug APK build, and screens rendered to PNG in dark by temporary test hooks (not
committed). Stand-in fonts, no Arabic glyphs and no map tiles in those pictures: the real phone check is the owner's.

### Fifth pass: field visibility (2026-12-08, owner screenshots)

The owner chose, for the Quotation form: fields filled and without a border, on white section cards
(`AppInputStyle.fill` / `filledHint`, `AppFieldStyle.flat` and `compact`; an outline only on focus or error). Date
text is centred (the calendar mark is outside the decoration). An administrative fee is one column with delete on the
first label's line, and table numbers start where their labels do. The location field and the UAE Links search gained
the standard outline.

**Open:** the Add screens still use outlined fields; whether they move to the filled look is the owner's decision.

**Checked:** analyzer with no errors or warnings and the owner's own run. The tests were not run after this pass.

### Sixth pass: one form look and Details repeats (2026-12-08)

- **Add forms** use the Quotation field: filled, outlined only on focus or error. Their page is white in light
  (`ColorScheme.formPage`), because the fill cannot be seen on the grey page. This closes the "Open" line above.
- **Selectors** are one pill chip (`SelectableChip`), including property type, the rooms and bathrooms numbers and the
  Quotation payment chips.
- **Location names:** "Location description" and "Location on map".
- **Dates in Arabic** use 0-9, like prices, areas and phone numbers (one line in `main.dart`).
- **Offer details:** rent or sale is said once, beside the price; the badge says the status. The room and area figures
  sit on the same card as the sections.
- **Appearance:** Profile offers "Same as phone", Light and Dark.
- **Launch splash:** the animated splash follows the app's appearance. On Android 12 and later the app also hands its
  choice to the system (`LaunchAppearance`, `MainActivity`), so the native launch screen matches from the next start.
  Older Android and iOS follow the phone there. Not built or checked on a device after this change.

Showing a field outline only on focus (fifth pass) had recreated the text field on focus, which can drop the
keyboard; the outline is now always present and only changes colour.

**Checked:** analyzer with no errors or warnings. Full test run: 8933 passed, 13 skipped, 1 failed
(`quotation_list_type_aware_refresh_test`, passes alone). Screens checked as rendered pictures. No device run and no
Android or iOS build after this pass.

### Seventh pass: header spacing and Export Data (2026-12-08)

- **Home and Favorites** leave the same room between the header and the filter chips
  (`UserScreenHeader.gapBelow`).
- **Export Data** has no Profile row until the export works; it only opened a disabled button. The screen, route and
  strings stay, so showing it again is one `SettingsTile` in `profile_view.dart`.

Not checked: no analyzer, test run or build after this pass.

### Follow-up reminder while adding (2026-12-08)

- **Add Offer and Add Request** end with an optional "Follow-up reminder" field that opens the same date and time
  pickers as Details. Edit does not show it: a saved record's reminder is changed on Details.
- The record is saved first, then the reminder is set with the existing `set_follow_up_reminder` function. No server
  change. A reminder that fails never undoes the save; a message says to set it from Details.
- A time that is no longer two minutes ahead stops Save and is explained under the field.

Not checked: no analyzer, test run, build or device run.

### Unsaved forms: ask before leaving, keep a draft (2026-12-08)

Covers the seven forms (Offer, Request, Owner, Broker, Office, Watchman, Quotation), new and edit.

- **Leaving** by the back arrow, Cancel or the phone's back asks "Discard changes?" only when something differs from
  what the form opened with. While a save runs the form stays; a record still loading can be left. iOS swipe-back is
  off while there is something to lose.
- **Sudden exit** (app closed or killed, sent to the background, signed out, replaced by another screen): the form is
  written to the phone, encrypted (`FormDraftStore`), and filled in again the next time **the same form** is opened,
  with a banner and "Start over". The app still starts at Home.
- A draft belongs to one account (and one record when editing), is removed on save, discard, Start over or account
  deletion, and expires after 7 days. An edit draft is dropped if the record changed meanwhile.
- Chosen photos, plans and the logo come back while their files are still on the phone; otherwise the banner says so.
  A photo Android hands back after closing the app mid-pick now returns to the restored new form.
- A retry after a lost answer does not create a second record: the draft keeps the new record's id.

Not covered: Edit Profile and the one-field dialogs and sheets.

Not checked: no analyzer, test run, build or device run (new `test/forms/form_draft_test.dart` and
`unsaved_form_guard_test.dart` have never run).

Everything below is the plan as approved in principle; ids refer to it.


Read 2026-12-07 on branch `fix/shared-text-input-rtl` at `0cc352c`. Base documents read first: `AGENTS.md`, `CLAUDE.md`,
`docs/CURRENT_CHECKPOINT.md` (first 426 of 646 lines; the rest is NOW/NEXT history, not needed here), `docs/README.md`,
`docs/TEXT_INPUT_RTL.md`, and the sibling note `text-input-rtl-audit-and-plan.md`.
Scope: UI only. No view model, repository, backend or colour/layout redesign. Equivalent things are made equal.

## 0. How this audit was done, and what it does NOT prove

- **Evidence level.** Every number below comes from source (file:line) or from a script over all 219 `.dart` files under
  `lib/src/views/` (147 under `Screens/`, 72 under `Widgets/`). Nothing was rendered, no device or emulator was used, no
  `flutter analyze/test/build` was run (owner runs them). So each finding is **CODE-level**, not DEVICE_VERIFIED.
- **Status per file** (section 6): *FINDINGS* = a specific defect with an id; *read/checked* = opened and conforms;
  *swept* = only the automated token sweep (fixed heights, radii, icon sizes, literal colours, `left/right`, tap-target
  constraints, tooltips, font sizes) found nothing; *not UI* = view model, service, model, data file living under `views/`.
  "Swept" is **not** "visually inspected". Every checkpoint below therefore ends with the owner's device check.
- Contrast numbers were computed (WCAG relative luminance) from the repo's own hex values.

## 1. Sources used (current official rules)

| Topic | Rule used | Source |
|---|---|---|
| Android touch target | 48 x 48 dp minimum; the drawn icon may be smaller if padding forms the 48 dp area | [Google accessibility help, Touch target size](https://support.google.com/accessibility/android/answer/7101858), [Android Compose API defaults](https://developer.android.com/develop/ui/compose/accessibility/api-defaults), [Material density](https://material.io/design/layout/applying-density.html) |
| iOS touch target | 44 x 44 pt default hit target for buttons and every interactive element (minimum control 28 pt) | [Apple HIG, Buttons](https://developer-mdn.apple.com/design/human-interface-guidelines/components/menus-and-actions/buttons), [HIG Accessibility](https://developer-rno.apple.com/design/human-interface-guidelines/foundations/accessibility) |
| WCAG | 2.5.8 target >= 24 px (AA); 1.4.3 text 4.5:1 (3:1 for large text); 1.4.11 controls and borders >= 3:1 | [WCAG 2.2 target size](https://w3c.github.io/wcag21/understanding/target-size.html) (the 2.2 page family), [Flutter accessibility docs](https://docs.flutter.dev/ui/accessibility) (Flutter's own test guideline checks 48 dp Android / 44 pt iOS) |
| Text fields (M3) | container 56 dp default; error text replaces helper text under the field and explains how to fix it; do not flag a field before the user entered anything | [Material text fields (M1/M2 pages, M3 height via Compose defaults)](https://m1.material.io/components/text-fields.html), [Material errors pattern](https://m1.material.io/patterns/errors.html), [Compose M3 TextField](https://developer.android.com/reference/kotlin/androidx/compose/material3/TextField.composable). **I could not open the current M3 spec page itself**; the 56 dp figure is from Compose defaults and a spec mirror. The app's de-facto 52 dp is a design decision, see D2 |
| Form validation timing | validate on blur and on submit; while typing only to clear an error already shown | the project's `ui-ux-behaves:ui-ux-form` skill (`field.invalid`, "Timing", "Default: the submit button stays enabled") |
| Dynamic Type / larger text | layouts must hold at large text; Apple suggests supporting at least 200 % enlargement | [Apple HIG Typography](https://developer-mdn.apple.com/design/human-interface-guidelines/foundations/typography), [HIG Layout](https://developer.apple.com/design/human-interface-guidelines/layout.md) |
| RTL | mirror the interface for Arabic; align a paragraph by its language, not by the layout context | [Apple HIG Right to left](https://developer.apple.com/design/human-interface-guidelines/right-to-left.md) |
| Dark mode | check minimum contrast in BOTH appearances; separate assets only when one asset fails in a mode | [Apple HIG Dark Mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode.md) |
| Android edge-to-edge | targetSdk 35+ draws edge-to-edge on Android 15+, content must handle insets; the opt-out is temporary. The app already targets 36 | [Android 15 behaviour changes](https://d.android.com/about/versions/15/behavior-changes-15), [Flutter default SystemUiMode edge-to-edge](https://docs.flutter.dev/release/breaking-changes/default-systemuimode-edge-to-edge.html) |
| Play target level | existing apps must target API 35+ by 31 Aug 2026; new apps/updates API 36 (the repo is on 36) | [Play Console target API help](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en) |
| App Store | Guideline 5.1.1(v): in-app account deletion, easy to find in account settings (Delete Account exists, task 02D) | [Apple: Offering account deletion](https://developer.apple.com/support/offering-account-deletion-in-your-app) |

**Not verified by search** (stated so you do not rely on it): Apple's current Text Fields HIG page, the exact M3 text-field
spec page, Play's accessibility policy text, Android 16 large-screen resizability. None of these changes a finding below.
Neither store *rejects* an app for 48/44 pt targets or contrast by itself; they are accessibility expectations (Apple App
Review also tests Dynamic Type and VoiceOver informally; Play's pre-launch report flags small targets and low contrast).

## 2. The two problems you reported

### 2.1 Phone error shows after the first digit (A1-A5)

Root cause, in one place: `lib/src/views/Widgets/input_phone_validation.dart`.
- `_onTextChanged` (line 88-95, validation call at 92) calls `_validatePhone` on EVERY keystroke; `_validatePhone` (97-104) stores the error;
  `build` (112-114) shows it as soon as the caller allows: `hasError = widget.showError && errorToShow != null`.
- Six Add screens pass `showError: vm.phone.isNotEmpty` (add_brokers_view.dart:145, add_offers_view.dart:270,
  add_offices_view.dart:154, add_owners_view.dart:115, add_requested_view.dart:210, add_watchmen_view.dart:145), i.e.
  "show as soon as there is any digit". `validateInternally` defaults to true, so the localized error is the widget's own.
- Login/Signup/phone dialog pass `validateInternally: false` and show only the caller's error after the user presses the
  action; they are already "late" and stay untouched.
- Also found: `initState` (line 58) and `didUpdateWidget` (72) validate a prefilled value, so an Edit screen with an old
  invalid number would show the error on open if `showError` allows it. Under the new rule it must wait for blur/Save too.

**Design (decided here, awaiting your approval).** The widget owns the rule, so no screen can drift again:
1. New private state `_touched` (the field lost focus at least once) and `_submitAttempted`.
2. `visibleError = (_touched || _submitAttempted) ? currentError : null`, where `currentError` is the live validation
   result. Consequences: typing the first digit shows nothing; leaving the field shows the error; **after** that the error
   follows the text live and clears the instant the number becomes valid ("report close", an already-shown error may clear
   while typing). Empty field = never an error (the phone is optional on these screens).
3. The caller's `showError` keeps its meaning as an extra gate ("the screen allows errors"); the six callers keep
   `vm.phone.isNotEmpty` unchanged, so there is **no change to the six screens and no view model change**. Login, Signup and
   the phone dialog (`validateInternally: false`) are not affected: their error is the caller's and is shown immediately,
   exactly as today.
4. **Save/Update press** must also reveal it (the form guideline: submit shows the errors). The Save button never takes
   focus, so no blur happens. One shared hook: `SaveCancelButtons` (save_cancel_buttons.dart:160, used by all six forms)
   calls a tiny route-scoped signal before invoking `onSave`; `PhoneInputWidget` listens and sets `_submitAttempted`.
   It also dismisses the keyboard (standard on submit). Alternative B (rejected as less safe): add a `submitted:` parameter to
   the six callers. **Decision D8.**
5. `Container(height: 52)` (line 120) grows to the shared field height token if D2 is approved; the error row (icon 16,
   12 sp text) stays but sits 6 dp under the box, the same gap as every other field error (see D1/D3).
6. **Copy defect that makes the error feel wrong** (A2): the message says "Phone number must be 10 digits"
   (`phoneNumberTooShort`, en/ar) but the field shows `+971` and then a 9-digit national number (`55 288 514`, your
   screenshot). A user who typed 8 digits and sees "10" is confused. Proposed text: "Enter the 9 digits after +971" /
   "أدخل 9 أرقام بعد +971" (ARB text only, both languages; **Decision D7**). Not a logic change.
7. Tests the owner will run (written with the checkpoint): typing 1..8 digits shows no error; blur shows it; typing the
   missing digit clears it; empty never errors; Save press with an invalid, never-blurred number shows it; Login/Signup
   behaviour unchanged (existing `test/auth`, `test/forms/phone_input_caret_test.dart` stay green).

### 2.2 Edit Profile: four rows, four looks (B1-B12)

`lib/src/views/Screens/home/Profile/edit_profile_view.dart` (EP) and `lib/src/views/Widgets/profile_text_field.dart` (PTF).

| Row | Box | Leading icon | Trailing | Source |
|---|---|---|---|---|
| Name | radius 12, border `outline` 30 %, vertical padding 16 | plain SVG 20 dp at `onSurface` 60 % (no tile) | none | PTF:41-50, 98-105 |
| Email (has address) | radius 12, same 30 % border, padding 14/12/8/12 | tile 32 dp (7 padding) with Material icon 18, neutral grey | compact `TextButton` (shorter than 48 dp) **or** lock icon 16 | EP:1222-1290 |
| Email (none) | **different decoration**: primary 5 % fill, primary 30 % border, padding 16 | tile 36 dp (8 padding) with icon **20**, primary tint | `arrow_forward_ios` 16, primary | EP:1130-1205 |
| Phone (none) | shared card, padding 14/12/12/12 | tile 32 dp, icon 18, **primary** tint | `chevron_right_rounded` 20, primary | EP:1380-1440 |
| Phone (has number) | shared card | tile 32 dp, icon 18, neutral | text button + chevron **16** (+ icon 18 at 1483) | EP:1442-1500 |
| Password | shared card | tile 32 dp, icon 18, primary tint | `chevron_right_rounded` 20, primary | EP:1515-1570 |

So heights range roughly 52-61 dp, glyphs 16/18/20, icon colours grey/primary, chevrons two styles and two sizes. The Name
field is not even on the shared `AppTextField` (that field is 52 dp, radius 10, `AppInputStyle` border, glyph 24).

Also on this screen:
- B6 Save (EP:236-256): padding 16, radius **14**, `labelLarge`; every other large action is the pill (radius 32, 48 dp,
  `AppButtonStyles`). While saving, a full-screen black 50 % overlay (EP:276) is used instead of the in-button spinner.
- B7 Section labels (EP:1700-1721): upper-case `labelSmall` 11 sp, bold, `letterSpacing: 0.8`. Letter-spacing on connected
  Arabic script can pull the letters apart and 11 sp is below the 12 sp the rest of the app treats as the floor
  (the screenshots look joined, so this is "verify on device", not a confirmed bug). Add screens use `sectionLabel` 16 sp/500.
- B8 Page padding 20 (EP:199); every other Profile sub-page uses 16 (profile_view:81, security_view:40, help_support:29).
- B9 Camera badge on the avatar: `GestureDetector` around a 15 dp icon in 7 dp padding = 29 dp target (EP:359-376); the
  "Change photo" `TextButton.icon` is `VisualDensity.compact` (EP:411).
- B10 Photo-source dialog (EP:430-580): `Colors.blue` / `Colors.green` literal tiles, literal sizes 18/16/14,
  `Colors.grey[600]` text (4.27:1 on the surface: just under AA for normal text).
- B11 Scrolled app bar tint (your 2nd screenshot): `app_theme.dart:20-26` and `:44-50` set no `scrolledUnderElevation` /
  `surfaceTintColor`, so Material 3 tints the bar when the list scrolls beneath it. Only favorites_view:127,
  search_view:83 and profile_view:67 switch it off one by one. One theme line fixes every screen. (Also the bar's own
  background `AppColors.background` differs from the `colors.surface` that 20+ screens force.)
- B12 In your 2nd screenshot a grey square with a picture icon sits at the top left over the header. I found no widget
  in `lib/` that draws such a tile there (`CurrentUserAvatar` is a circle). It looks like a phone system overlay (a
  screenshot/Lens button). **Question for you (Q1): is it visible on screen with no screenshot being taken?** If yes it is
  the profile image placeholder and needs a device look.

**Target look for the four rows (needs D1 approved).** One shared private widget `_ProfileRow` in EP (not a new design,
it reuses the Add-form field):
- Box = the Add-form field box: radius `AppInputStyle.fieldRadius` (10), 1 dp `AppInputStyle` border (inputBorder), fill
  `colors.surface`, minimum height = the field height token (D2), horizontal padding 12 (same as `AppTextField`).
- Leading glyph = 24 dp (the `AppTextField` icon size), colour `AppInputStyle.icon` (inputIcon grey) for every row, active
  or not; the Name field keeps its focus colour. No tinted tile, no green/grey difference (D1 recommended A).
- Trailing = either nothing, a 20 dp chevron (`Icons.chevron_right`, mirrors in RTL by itself) in `onSurfaceVariant`, or a
  text action ("Change") with a 48 dp-high tap area. One style for all.
- Title/value type: label `bodySmall` 12, value `bodyMedium` 14 w600 (already used by the email/phone rows).
- Name field = `AppTextField(style: outlined)` instead of `ProfileTextField` (same controller, same text, same icon asset).
- Save = `AppButtonStyles.primaryElevated`, 48 dp, pill; the busy overlay stays as is (logic untouched).
- Section labels = `AppTextStyles.sectionLabel` without upper-casing or letter spacing; page padding 16; app bar as theme.

## 3. Inconsistencies found across the app (id, where, what)

Reference looks that already exist and are the targets: **field** = `AppTextField` outlined (52 dp, radius 10, 1 dp
`inputBorder`, icon 24, hint `inputHint`); **large action** = `AppButtonStyles` (48 dp, radius 32, `buttonText`, white label,
20 dp spinner); **chip** = `AppControlSizes` chip tokens; **row** = `SettingsTile` (48 dp icon tile radius 14, glyph 24, min
72 dp). The recent commits (`fc89444`, `2d6e0d0`) already moved Login/Signup/OTP/verification/reset/Save-Cancel/logout/feedback
sheet to the large-action look.

### C. Large actions that are NOT the reference look
| Id | File:line | Today |
|---|---|---|
| C2 | edit_profile_view.dart:236-256 | radius 14, padding 16 |
| C3 | welcome_view.dart:324-376 (white pills on the gradient), email_addition_dialog.dart:228 | radius 16, min 56 / radius 14 |
| C4 | feedback_view.dart:157 (radius 24, 50), info_placeholder_view.dart:61 (24, 48), signature/document_view.dart:569,595 (24, 48, padding 12) | pill-ish but not 32 |
| C5 | share_app_view.dart:410 | radius 28, 50 |
| C6 | contact_us_view.dart:153 (padding 14, min 48), language_view.dart:62 (min 50) | different heights |
| C7 | profile_view.dart:104-115 "Edit profile" tinted `TextButton` radius 20 | secondary action, default height; tap area to check |
| C8 | subscription_widgets.dart:421-454 | radius 14, min 52 / min 48 |
| C9 | image_to_pdf_view.dart:1086-1120 (radius 8, padding 12), signature_pad_view.dart:385-404, signature_preview_screen.dart:288-306 (radius 12, padding 14), signature_stamp_dialogs.dart:270, image_pdf_settings_sheet.dart:341-361 (padding 16), media_gallery_widget.dart:852,914 (radius 12, padding 12) | six different recipes |
| C10 | dialogs: phone_addition_dialog.dart:135-156 (radius 10, min 40), delete_confirmation_dialog.dart:122-142, share_options_dialog.dart:318-343 (radius 12, 48), plan_attachment_details_card.dart:215-244 (44), plan_attachment_section.dart:484 (36) | compact family, 36-48 |

### D. Text fields that are not the reference field
| Id | File:line | Today |
|---|---|---|
| D1 | feedback_view.dart:107-120 comment box; profile_text_field.dart | no border, fill only, radius 12 / radius 12 with `outline` 30 % |
| D2 | add_quotation_view (flat style 52/84), add_offers/requested price and area boxes, `AppFieldStyle.flat` (app_text_field.dart:24,267) | hint `AppTextStyles.hintText` BDBDBD = **1.74:1** on the field, icon 8B959A = ~2.8:1 (below 3:1 for UI components); field heights in the app: 48 (Search field, documented token `searchFieldHeight`), 52 (AppTextField, phone, quotation, Add boxes), 36 (map filter boxes, map_view.dart:1268,1319), and the Edit Profile rows 52-61 |
| D3 | password_form_field.dart, email_addition_dialog.dart, email_change_sheet, password_reset_request_sheet, reset_password_view | Material `OutlineInputBorder` radius 12, themed colours (deliberately left alone in T4b) |
| D4 | search_bar.dart (48), map_filter_bar.dart, map_view.dart:534, map_picker_view.dart:390, uae_links_view search | own heights/radii; map_view min height 36 (1268, 1319) |
| D5 | image_pdf_settings_sheet.dart fields | own filter and size |

### E. Touch targets below 48 dp (Android) / 44 pt (iOS)
| Id | File:line | Size |
|---|---|---|
| E3 | map_view.dart:344,397,459 (back/map type/locate), toolkit_view.dart:227 (grid toggle), phone_addition_dialog.dart:139,156 | 40 |
| E4 | combine_pages_screen.dart:140,149; combine_pdfs_view.dart:1276,1785,1796,1839; image_to_pdf_view.dart:1496; scanner_view.dart:1200; signature_view.dart:449 | `VisualDensity.compact` icon buttons (~32-40) |
| E5 | login_view.dart:240-250 "Forgot password" | bare `GestureDetector` around a text line (about 20 dp) |
| E6 | add_brokers_view.dart:121-124, add_offices_view.dart:123, add_watchmen_view.dart:122 | error-banner close: 18 dp icon, `BoxConstraints()` zero padding |
| E7 | add_offers_view.dart:663-667, add_requested_view.dart:633-637 bedrooms/bathrooms boxes | 48 x 40 |
| E9 | settings_tile.dart:79-86 | `Switch` scaled 0.9 with `shrinkWrap` (about 44 x 28) |
| E10 | pickup_location_widget.dart:117,148; plan_attachment_section.dart:484-485 | 36 / `Size.zero` |
| B9 | edit_profile_view.dart:359-376, 411 | 29 / compact |
Already conforming: back arrow (IconButton 48), details_section.dart:409 and offers_view_details.dart:1138 links (48 minimum), Save/Cancel (48).
Semantics: 89 `IconButton(` vs 64 `tooltip:` in `views/` (about 25 icon buttons have no spoken name; only 35 files use `Semantics`/`semanticLabel`). To list exactly in U5.

### F. Icon size and colour
- Icon sizes literally used with `size:` in views (count): 18 (93), 20 (91), 16 (73), 24 (28), 14 (23), 28, 22, 21, 13, 15, 12, 10 and
  odd values 25, 26, 30, 42, 44. Equivalent controls (row leading glyph, field leading glyph, chevron, close) use 16/18/20/24 depending on
  the screen. Proposed token set `AppIconSizes`: `leading = 24` (field glyph, row glyph, same as `SettingsTile`), `action = 20`
  (chevrons, trailing, toolbar), `inline = 16` (status/error line), everything else left alone (illustrations 48/64/120).
- F1 Profile hub (profile_view.dart, settings_tile.dart:96-125): 48 dp tile, radius 14, glyph 24, accent = primary (error for
  destructive). This is the app's row standard; Edit Profile rows (B) are the odd ones.
- F2 Hard-coded named colours as icon/state colours: `Colors.red` 124, `grey` 84, `green` 67, `orange` 41, `blue` 27, `black` 75 across
  views (biggest: signature_view 17 red, image_to_pdf_view 17, combine_pdfs_view 17, scanner_view 12, signature_stamp_dialogs 12 grey,
  edit_profile_view 9 green + 4 blue, email_verification_dialog 7 green + 6 orange, match_details_view 4 blue, share_app_view,
  toolkit_view). They bypass the scheme (no dark variant). Plus raw `Color(0x..)` literals: combine_pdfs_view 45, search_result_card 21,
  favorites_card 21, filtered_tiles 20, toolkit_view 18, favorite_card 14.

### G. Screen edge padding and spacing
- Horizontal padding by screen family (source lines in section 6): content/settings/lists 16 (profile_view, security, help,
  legal, lists, search, uae_links, feedback) - **edit_profile 20, contact_us 20, reset_password 20** (sheets use 20 on purpose; toolkit_view/live_billing 20 are inner padding, not changed); auth 24 (login, signup, email_verification) vs reset_password **20**; welcome 32; filtered_items_view `fromLTRB(2,…)`.
- G2 proposed: one token set `AppSpacing`: screen 16, auth 24, sheet/dialog 20; move the 20-px content screens to 16 and
  reset_password to 24 (same family as login).
- G3 login top padding 2 (login_view.dart:70) vs signup 10 (signup_view.dart:71).
- Safe area: the app root applies a bottom `SafeArea` (app.dart, as noted in save_cancel_buttons.dart); 40 screen/widget files add their
  own. Keyboard: the six Add forms lift Save above the keyboard (checked in code); other forms/sheets use `viewInsets` ad hoc.
  Need a device pass (U9), nothing wrong found from source.

### H. RTL mirroring
- H1 login_view.dart:240 `Alignment.centerRight` for "Forgot password" (right in LTR, right (=start) in RTL: the link sits on
  the opposite side relative to the field's end edge in Arabic; use `AlignmentDirectional.centerEnd`).
- H2 add_offers_view.dart:667 / add_requested_view.dart:637 `margin: EdgeInsets.only(right: 10)` between count boxes;
  H3 match_details_view.dart:102 `EdgeInsets.only(right: 16)` on the app-bar action. All three should be `EdgeInsetsDirectional`.
- Physical `Alignment.topLeft/bottomRight` appear only as gradient directions (decorative, fine). Intentional, direction-aware
  uses (quotation alignment 1834, details_section 206, list_quotation 543, PDF generator) were checked and are fine.
- Back arrow: `isRTL ? arrow_back_ios_new : arrow_back_ios_new` (back_arrow_button.dart:34) is the same icon both ways; it mirrors by
  itself (`matchTextDirection`), so it works, but the ternary is dead code.

### I. Contrast and dark mode (computed)
| Pair | Ratio | Where | Verdict |
|---|---|---|---|
| **white label on brand primary `#02957D`** | **3.75:1** | every large action (14 sp, w600) and white-on-primary badges | **below 4.5:1** for normal text; passes only the 3:1 large-text / UI-component bar. D4 |
| primary on light surface `#F6F6F8` | 3.48:1 | links/TextButtons in primary (Forgot password, Change, Change photo) | below 4.5:1 for text (`primaryDeep` 6.6:1 exists for this and is used elsewhere) |
| hint `AppTextStyles.hintText` BDBDBD | 1.74:1 | 10 files, all `flat`/`compact` fields, map search, pickup, media, plan attachment | fails; the approved `inputHint` is 4.64:1 |
| `onSurface` at alpha 0.4 / 0.5 / 0.6 / 0.7 | light 2.5 / 3.3 / 4.56 / 6.35; dark 3.64 / 4.82 / 6.25 / 7.98 | 41 uses (map_view 8, subscription_widgets 5, add_quotation 3, offers_view_details 3 …) | alpha < 0.6 text fails in light mode |
| `Colors.red` F44336 on surface | 3.41:1 | 124 uses | below 4.5:1 for text; `colors.error` should be used |
| `Colors.orange` on surface | 2.0:1 | 41 uses (email/phone dialogs, quotation badges) | fails for text |
| `Colors.grey[600]` on surface | 4.27:1 | edit_profile 503/557/580 | just under |
| list error widgets `0xFFE53E3E` heading / `0xFFFF6B6B` icon on `0xFFFFE6E6` circle | 3.82 / 2.34 | brokers/offices/owners/watchmen list error (e.g. brokers_list_view.dart:300-320) | fixed light colours, no dark variant, fail |
White-on-primary and primary-on-surface are **brand colour questions**; per the rules I do not change colours, so they are decisions D4/D5.

### J. Loading, empty, error, disabled
- J1 The four entity lists (brokers, offices, owners, watchmen) draw their own empty/error states (gradient circle 64 dp icon,
  fixed `0.6 * height` container, literal colours: brokers_list_view.dart:290-390 and the three copies) while Offers/Requests/
  Favorites/Search/Notifications use the shared `EmptyState` (120 dp icon, `headlineSmall`). Same situation, two looks.
- J2 Disabled: Save/Update are tinted, still tappable (by design; matches the form guideline "button stays enabled"). The
  feedback submit uses 50 % alpha primary (feedback_view.dart:~160). Dialog buttons use `onPressed: null` correctly.
- Loading: 53 files draw a bare `CircularProgressIndicator`; only the large-action spinner is standardised
  (`AppButtonSpinner`). Plain page loaders have no label for TalkBack (to list in U8).

## 4. Proposed checkpoints (small, in this order; each = owner approval, then I implement, owner runs analyze/tests, owner checks the device)

| # | Checkpoint | Files (approx.) | Visible change |
|---|---|---|---|
| U1 | Phone error design A1-A5 + copy A2 | input_phone_validation.dart, save_cancel_buttons.dart, the two ARB files, tests | error appears on blur/Save only |
| U0 | Tokens and theme: `scrolledUnderElevation: 0` + `surfaceTintColor` transparent in both themes, `AppSpacing`, `AppIconSizes`, field-height token in `AppControlSizes` | constants/, app_theme.dart | scrolled app bar stops tinting |
| U2 | Edit Profile rows, Save, section labels, padding (B1-B11) | edit_profile_view.dart, profile_text_field.dart (replaced by `AppTextField` call) | the four rows become one look |
| U3 | Fields: feedback comment, remaining Material-themed fields (D1, D3, D5), field heights D2/D4 | feedback_view, password_form_field, email dialogs, ... | one field look |
| U4 | Large actions C2-C10 onto `AppButtonStyles` (dialogs per D3) | ~20 files | pill 48 dp everywhere |
| U5 | Touch targets E and tooltips/semantics | ~20 files | bigger tap areas, no visual change except the Add error close and rating boxes |
| U6 | Literal colours to the scheme, dark-mode fixes F2, I3 (not brand colours) | ~25 files, toolkit last | status colours follow the scheme |
| U7 | Padding tokens G, RTL H | ~15 files | edges aligned |
| U8 | Empty/error/loading unification J | 4 list files | one empty look |
| U9 | Text-scale and device sweep (checklist, no code unless it finds something) | - | - |

U1 first because you reported it; U0 second because U2 depends on its tokens. Toolkit screens (scanner, image to PDF, combine,
signature) are dark-overlay editors with their own control language; U4/U6 touch them last and only for equal-things-equal.

## 5. Decisions needed from you

| Id | Question | My recommendation |
|---|---|---|
| D1 | Edit Profile leading-icon colour: A) all grey (`inputIcon`), the action shown by title colour + chevron; B) green for invitation rows | A (you asked for "one colour") |
| D2 | One field height: 52 (what `AppTextField`, the phone field and Quotation already are). Only the Edit Profile rows (52-61) and the 36 dp map filter boxes differ; Search stays its documented 48 | 52 for every form field and the Edit Profile rows |
| D3 | Dialog/sheet buttons: same pill 48 dp as page actions, or a smaller dialog family | same pill 48 (store reviewers and Android both want 48) |
| D4 | White 14 sp label on `#02957D` is 3.75:1. Options: keep the brand colour (accept below-AA label), or fill buttons with `primaryDeep` (white 7:1), or raise label to 16 sp bold (still < 4.5, only "large" at 18.66 px bold) | your call; this is brand, I will not change it unasked |
| D5 | Hints in flat boxes (1.74:1) and `flat` icon (2.8:1): switch to the approved `inputHint`/`inputIcon` | yes, it is already your approved palette |
| D6 | Replace `Colors.red/green/orange/blue` status colours by `colors.error` and two new scheme tokens (success, warning) | yes, in U6 |
| D7 | Phone error text "9 digits after +971" (ar/en) | yes |
| D8 | Submit signal: route-scoped notifier (no caller change) vs explicit `submitted:` parameter on 6 callers | notifier |
| D9 | Branch name for the implementation (one task, one branch) | you choose; I will not commit before you do |
| Q1 | The grey square in screenshot 2 (B12) | tell me if it shows without a screenshot |

## 6. Per-file inventory (all 219 files under `lib/src/views/`)

Legend: ids refer to section 2/3. "swept" = automated token sweep only. Totals: Screens 147, Widgets 72.

### Screens (147 files)

| File | Lines | Status |
|---|---|---|
| `Screens/Sign-Up-Log-In/auth_wrapper.dart` | 63 | swept by script, no token finding |
| `Screens/Sign-Up-Log-In/email_verification_view.dart` | 286 | read/checked, conforms to the reference look (C) |
| `Screens/Sign-Up-Log-In/login_view.dart` | 652 | **FINDINGS**: E5 H1 G3 (buttons = reference look C1) |
| `Screens/Sign-Up-Log-In/phone_otp_view.dart` | 350 | read/checked, conforms to the reference look (C) |
| `Screens/Sign-Up-Log-In/reset_password_view.dart` | 286 | **FINDINGS**: G2 D3 (button = reference look) |
| `Screens/Sign-Up-Log-In/session_superseded_dialog_host.dart` | 102 | swept by script, no token finding |
| `Screens/Sign-Up-Log-In/signup_view.dart` | 698 | **FINDINGS**: G3 (buttons = reference look C1) |
| `Screens/Sign-Up-Log-In/splash_screen.dart` | 16 | swept by script, no token finding |
| `Screens/Sign-Up-Log-In/welcome_view.dart` | 458 | **FINDINGS**: C3 |
| `Screens/ViewAdd/add_brokers_view.dart` | 202 | **FINDINGS**: A1 E6 |
| `Screens/ViewAdd/add_offers_view.dart` | 802 | **FINDINGS**: A1 E7 H2 I2 |
| `Screens/ViewAdd/add_offices_view.dart` | 232 | **FINDINGS**: A1 E6 |
| `Screens/ViewAdd/add_owners_view.dart` | 267 | **FINDINGS**: A1 |
| `Screens/ViewAdd/add_requested_view.dart` | 747 | **FINDINGS**: A1 E7 H2 I2 |
| `Screens/ViewAdd/add_watchmen_view.dart` | 220 | **FINDINGS**: A1 E6 |
| `Screens/ViewDetails/brokers_view_details.dart` | 386 | swept by script, no token finding |
| `Screens/ViewDetails/offer_details_load_coordinator.dart` | 432 | not UI (logic/data/model) - out of scope |
| `Screens/ViewDetails/offers_view_details.dart` | 1835 | read/checked, conforms to the reference look (E (48dp link targets)) |
| `Screens/ViewDetails/offices_view_details.dart` | 504 | swept by script, no token finding |
| `Screens/ViewDetails/owners_view_details.dart` | 825 | swept by script, no token finding |
| `Screens/ViewDetails/private_media_gallery_loader.dart` | 221 | not UI (logic/data/model) - out of scope |
| `Screens/ViewDetails/requested_view_details.dart` | 1062 | swept by script, no token finding |
| `Screens/ViewDetails/watchmen_view_details.dart` | 507 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/action_decorations.dart` | 51 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/details_media_placeholder.dart` | 28 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/details_page.dart` | 307 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/details_section.dart` | 441 | read/checked, conforms to the reference look (E (48dp link targets)) |
| `Screens/ViewDetails/widgets/follow_up_reminder_section.dart` | 211 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/full_screen_media_viewer.dart` | 1015 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/media_cache_manager.dart` | 266 | not UI (logic/data/model) - out of scope |
| `Screens/ViewDetails/widgets/media_gallery_widget.dart` | 1792 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/media_loading_placeholder.dart` | 133 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/offer_details_style.dart` | 109 | swept by script, no token finding |
| `Screens/ViewDetails/widgets/reminder_time_sheet.dart` | 110 | swept by script, no token finding |
| `Screens/ViewLists/brokers_list_view.dart` | 792 | **FINDINGS**: J1 I3 |
| `Screens/ViewLists/offers_list_view.dart` | 1246 | **FINDINGS**: J1b |
| `Screens/ViewLists/offices_list_view.dart` | 831 | **FINDINGS**: J1 I3 |
| `Screens/ViewLists/owners_list_view.dart` | 834 | **FINDINGS**: J1 I3 |
| `Screens/ViewLists/requests_list_view.dart` | 1252 | **FINDINGS**: J1b |
| `Screens/ViewLists/watchmen_list_view.dart` | 836 | **FINDINGS**: J1 I3 |
| `Screens/home/Profile/SubscriptionPlan/cancellation_info_view.dart` | 73 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/how_limits_work_view.dart` | 140 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/ios_web_activation_preview.dart` | 55 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/live_billing_sections.dart` | 378 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/live_restore_view.dart` | 59 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/manage_subscription_view.dart` | 226 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/plan_compare_view.dart` | 194 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/play_checkout_view.dart` | 238 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/restore_purchases_view.dart` | 106 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/subscription_flow_state_view.dart` | 257 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/subscription_labels.dart` | 147 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/SubscriptionPlan/subscription_plan_sheet.dart` | 644 | **FINDINGS**: I1 |
| `Screens/home/Profile/SubscriptionPlan/subscription_platform_policy.dart` | 135 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/SubscriptionPlan/subscription_presentation.dart` | 227 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/SubscriptionPlan/subscription_preview_view.dart` | 418 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/subscription_routes.dart` | 100 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/SubscriptionPlan/subscription_scope.dart` | 30 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/SubscriptionPlan/subscription_view.dart` | 452 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/subscription_viewmodel.dart` | 78 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/SubscriptionPlan/subscription_widgets.dart` | 735 | **FINDINGS**: C8 I1 |
| `Screens/home/Profile/SubscriptionPlan/tap_checkout_view.dart` | 422 | swept by script, no token finding |
| `Screens/home/Profile/SubscriptionPlan/usage_details_view.dart` | 127 | swept by script, no token finding |
| `Screens/home/Profile/about_broker_wallet_view.dart` | 89 | swept by script, no token finding |
| `Screens/home/Profile/billing_payments_view.dart` | 160 | swept by script, no token finding |
| `Screens/home/Profile/contact_us_view.dart` | 189 | **FINDINGS**: C6 G2 |
| `Screens/home/Profile/edit_profile_view.dart` | 1755 | **FINDINGS**: B1-B12 C2 |
| `Screens/home/Profile/export_data_view.dart` | 37 | swept by script, no token finding |
| `Screens/home/Profile/feedback_view.dart` | 208 | **FINDINGS**: D1 C4 J2 |
| `Screens/home/Profile/help_support_view.dart` | 112 | swept by script, no token finding |
| `Screens/home/Profile/info_placeholder_view.dart` | 80 | **FINDINGS**: C4 |
| `Screens/home/Profile/language_view.dart` | 88 | **FINDINGS**: C6 |
| `Screens/home/Profile/legal_information_view.dart` | 194 | swept by script, no token finding |
| `Screens/home/Profile/my_plan_view.dart` | 383 | swept by script, no token finding |
| `Screens/home/Profile/notification_settings_view.dart` | 156 | swept by script, no token finding |
| `Screens/home/Profile/payment_selection_view.dart` | 14 | swept by script, no token finding |
| `Screens/home/Profile/profile_feature_widgets.dart` | 88 | swept by script, no token finding |
| `Screens/home/Profile/profile_view.dart` | 340 | **FINDINGS**: F1 C7 |
| `Screens/home/Profile/security_view.dart` | 96 | swept by script, no token finding |
| `Screens/home/Profile/share_app_view.dart` | 608 | **FINDINGS**: C5 F2 |
| `Screens/home/Profile/subscription_backend_scope.dart` | 50 | not UI (logic/data/model) - out of scope |
| `Screens/home/Profile/subscription_test_mode_section.dart` | 148 | swept by script, no token finding |
| `Screens/home/Toolkit/combine_pages_screen.dart` | 177 | **FINDINGS**: E4 |
| `Screens/home/Toolkit/combine_pdfs_view.dart` | 1899 | **FINDINGS**: F2 C9 I5 E4 |
| `Screens/home/Toolkit/image_pdf_settings_sheet.dart` | 724 | **FINDINGS**: C9 D5 |
| `Screens/home/Toolkit/image_to_pdf_view.dart` | 2031 | **FINDINGS**: C9 F2 I5 |
| `Screens/home/Toolkit/pdf_viewer_screen.dart` | 283 | swept by script, no token finding |
| `Screens/home/Toolkit/scanner_image_viewer.dart` | 54 | swept by script, no token finding |
| `Screens/home/Toolkit/scanner_review_screen.dart` | 461 | swept by script, no token finding |
| `Screens/home/Toolkit/scanner_view.dart` | 1560 | **FINDINGS**: F2 I5 |
| `Screens/home/Toolkit/signature/document_view.dart` | 862 | **FINDINGS**: C4 C9 |
| `Screens/home/Toolkit/signature/signature_pad_view.dart` | 429 | **FINDINGS**: C9 |
| `Screens/home/Toolkit/signature/signature_page_canvas.dart` | 549 | swept by script, no token finding |
| `Screens/home/Toolkit/signature/signature_preview_screen.dart` | 483 | **FINDINGS**: C9 |
| `Screens/home/Toolkit/signature/signature_stamp_dialogs.dart` | 589 | **FINDINGS**: C9 F2 |
| `Screens/home/Toolkit/signature/signature_ui_support.dart` | 105 | swept by script, no token finding |
| `Screens/home/Toolkit/signature/signature_view.dart` | 1246 | **FINDINGS**: F2 |
| `Screens/home/Toolkit/signature/signed_documents_storage.dart` | 104 | not UI (logic/data/model) - out of scope |
| `Screens/home/Toolkit/toolkit_view.dart` | 636 | **FINDINGS**: E3 F2 |
| `Screens/home/Toolkit/uae_links_view.dart` | 853 | **FINDINGS**: D4 |
| `Screens/home/analytics/analytics_view.dart` | 110 | swept by script, no token finding |
| `Screens/home/favorites/favorite_card_media.dart` | 113 | swept by script, no token finding |
| `Screens/home/favorites/favorites_card.dart` | 1387 | **FINDINGS**: I5 |
| `Screens/home/favorites/favorites_filter_chips.dart` | 35 | swept by script, no token finding |
| `Screens/home/favorites/favorites_item_model.dart` | 256 | not UI (logic/data/model) - out of scope |
| `Screens/home/favorites/favorites_item_model.g.dart` | 65 | not UI (logic/data/model) - out of scope |
| `Screens/home/favorites/favorites_service.dart` | 930 | not UI (logic/data/model) - out of scope |
| `Screens/home/favorites/favorites_view.dart` | 424 | swept by script, no token finding |
| `Screens/home/favorites/favorites_viewmodel.dart` | 1591 | not UI (logic/data/model) - out of scope |
| `Screens/home/map/map_filter_bar.dart` | 862 | **FINDINGS**: D4 |
| `Screens/home/map/map_filter_status_line.dart` | 164 | swept by script, no token finding |
| `Screens/home/map/map_opening.dart` | 206 | not UI (logic/data/model) - out of scope |
| `Screens/home/map/map_tallest_page_frame.dart` | 64 | not UI (logic/data/model) - out of scope |
| `Screens/home/map/map_view.dart` | 1366 | **FINDINGS**: E3 I2 I5 |
| `Screens/home/map/map_viewmodel.dart` | 923 | not UI (logic/data/model) - out of scope |
| `Screens/home/notifications/match_details_view.dart` | 799 | **FINDINGS**: H3 F2 |
| `Screens/home/notifications/notification_target_resolver.dart` | 167 | not UI (logic/data/model) - out of scope |
| `Screens/home/notifications/notifications_list_view.dart` | 583 | swept by script, no token finding |
| `Screens/home/quotation/add_quotation_view.dart` | 2224 | **FINDINGS**: D2 I2 I5 |
| `Screens/home/quotation/add_quotation_viewmodel.dart` | 2031 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/list_quotation_view.dart` | 979 | **FINDINGS**: I5 |
| `Screens/home/quotation/list_quotations_viewmodel.dart` | 169 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/quotation_model.dart` | 318 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/logo_background_removal_service.dart` | 236 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/logo_optimization_service.dart` | 73 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/pdf_generation_service.dart` | 996 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/quotation_media_publisher.dart` | 614 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/quotation_media_workflow.dart` | 231 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/quotation_pdf_cache.dart` | 103 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/quotation_pdf_files.dart` | 128 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/quotation_service.dart` | 508 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/quotation_supabase_mapper.dart` | 384 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/r2_quotation_media_service.dart` | 520 | not UI (logic/data/model) - out of scope |
| `Screens/home/quotation/services/supabase_quotation_service.dart` | 466 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/search_card_media.dart` | 340 | swept by script, no token finding |
| `Screens/home/search/search_card_media_source.dart` | 89 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/search_data_source.dart` | 310 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/search_engine.dart` | 543 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/search_result.dart` | 89 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/search_view.dart` | 425 | swept by script, no token finding |
| `Screens/home/search/search_viewmodel.dart` | 572 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/widgets/animated_search_hints.dart` | 134 | swept by script, no token finding |
| `Screens/home/search/widgets/highlited_search_text.dart` | 177 | swept by script, no token finding |
| `Screens/home/search/widgets/image_cache_manager.dart` | 106 | not UI (logic/data/model) - out of scope |
| `Screens/home/search/widgets/search_bar.dart` | 213 | swept by script, no token finding |
| `Screens/home/search/widgets/search_filter_chips.dart` | 181 | swept by script, no token finding |
| `Screens/home/search/widgets/search_result_card.dart` | 1422 | **FINDINGS**: I5 |
| `Screens/home_view.dart` | 58 | swept by script, no token finding |

### Widgets (72 files)

| File | Lines | Status |
|---|---|---|
| `Widgets/action_bottom_sheet.dart` | 392 | swept by script, no token finding |
| `Widgets/app_text_field.dart` | 421 | **FINDINGS**: D2 I2 |
| `Widgets/app_value_text_field.dart` | 142 | swept by script, no token finding |
| `Widgets/apple_logo_icon.dart` | 35 | not UI (logic/data/model) - out of scope |
| `Widgets/back_arrow_button.dart` | 77 | read/checked, conforms to the reference look (E) |
| `Widgets/bottom_nav_bar.dart` | 295 | swept by script, no token finding |
| `Widgets/change_password_sheet.dart` | 177 | swept by script, no token finding |
| `Widgets/change_phone_codes_dialog.dart` | 257 | swept by script, no token finding |
| `Widgets/current_user_avatar.dart` | 113 | swept by script, no token finding |
| `Widgets/custom_map_pin.dart` | 718 | swept by script, no token finding |
| `Widgets/delete_account_sheet.dart` | 749 | swept by script, no token finding |
| `Widgets/delete_confirmation_dialog.dart` | 157 | **FINDINGS**: C10 |
| `Widgets/email_addition_dialog.dart` | 410 | **FINDINGS**: D3 C3 |
| `Widgets/email_change_pending_sheet.dart` | 377 | swept by script, no token finding |
| `Widgets/email_change_sheet.dart` | 247 | swept by script, no token finding |
| `Widgets/email_suggestion_hint.dart` | 60 | swept by script, no token finding |
| `Widgets/email_verification_dialog.dart` | 312 | **FINDINGS**: F2 |
| `Widgets/empty_state.dart` | 42 | **FINDINGS**: J1 |
| `Widgets/entity_delete_progress.dart` | 49 | swept by script, no token finding |
| `Widgets/expandable_area_chips.dart` | 311 | swept by script, no token finding |
| `Widgets/fade_through_page.dart` | 89 | swept by script, no token finding |
| `Widgets/favorite_button.dart` | 241 | swept by script, no token finding |
| `Widgets/favorite_card.dart` | 287 | **FINDINGS**: I5 |
| `Widgets/feedback_success_bottom_sheet.dart` | 115 | swept by script, no token finding |
| `Widgets/field_icons.dart` | 64 | swept by script, no token finding |
| `Widgets/filtered_items_view.dart` | 282 | swept by script, no token finding |
| `Widgets/filtered_tiles.dart` | 2089 | **FINDINGS**: I5 |
| `Widgets/glowing_fab.dart` | 146 | swept by script, no token finding |
| `Widgets/grid_item_card.dart` | 140 | swept by script, no token finding |
| `Widgets/home_filter_chips.dart` | 232 | swept by script, no token finding |
| `Widgets/input_phone_validation.dart` | 232 | **FINDINGS**: A1 A2 A3 A4 |
| `Widgets/language_option_tile.dart` | 113 | swept by script, no token finding |
| `Widgets/list_loading_indicator.dart` | 80 | swept by script, no token finding |
| `Widgets/logout_confirmation_bottom_sheet.dart` | 117 | swept by script, no token finding |
| `Widgets/map_picker_view.dart` | 686 | **FINDINGS**: C10 I2 |
| `Widgets/media_picker_dialog.dart` | 228 | swept by script, no token finding |
| `Widgets/media_upload_widget.dart` | 297 | **FINDINGS**: I2 |
| `Widgets/notification_icon.dart` | 89 | swept by script, no token finding |
| `Widgets/offer_media_source_sheet.dart` | 345 | not UI (logic/data/model) - out of scope |
| `Widgets/offer_media_upload_status.dart` | 198 | swept by script, no token finding |
| `Widgets/offer_video_poster.dart` | 121 | swept by script, no token finding |
| `Widgets/otp_code_field.dart` | 390 | swept by script, no token finding |
| `Widgets/password_form_field.dart` | 208 | **FINDINGS**: D3 |
| `Widgets/password_reset_request_sheet.dart` | 188 | swept by script, no token finding |
| `Widgets/phone_addition_dialog.dart` | 289 | **FINDINGS**: C10 E3 |
| `Widgets/phone_otp_dialog.dart` | 196 | swept by script, no token finding |
| `Widgets/pickup_location_widget.dart` | 293 | **FINDINGS**: E10 |
| `Widgets/plan_attachment_actions.dart` | 224 | swept by script, no token finding |
| `Widgets/plan_attachment_details_card.dart` | 259 | **FINDINGS**: C10 |
| `Widgets/plan_attachment_section.dart` | 525 | **FINDINGS**: E10 I2 |
| `Widgets/plan_attachment_selection.dart` | 101 | swept by script, no token finding |
| `Widgets/private_card_media.dart` | 138 | swept by script, no token finding |
| `Widgets/private_media_image.dart` | 104 | swept by script, no token finding |
| `Widgets/profile_text_field.dart` | 101 | **FINDINGS**: B1 D1 |
| `Widgets/property_status_indicator.dart` | 265 | swept by script, no token finding |
| `Widgets/property_type_chips.dart` | 63 | swept by script, no token finding |
| `Widgets/rating_bar.dart` | 33 | swept by script, no token finding |
| `Widgets/save_cancel_buttons.dart` | 224 | **FINDINGS**: A5 (submit signal) |
| `Widgets/selectable_chip.dart` | 207 | swept by script, no token finding |
| `Widgets/settings_section_card.dart` | 43 | swept by script, no token finding |
| `Widgets/settings_section_header.dart` | 24 | swept by script, no token finding |
| `Widgets/settings_tile.dart` | 189 | **FINDINGS**: F1 E9 |
| `Widgets/share_media_picker.dart` | 365 | swept by script, no token finding |
| `Widgets/share_options_dialog.dart` | 825 | **FINDINGS**: C10 |
| `Widgets/tool_header_card.dart` | 99 | swept by script, no token finding |
| `Widgets/tool_progress_overlay.dart` | 79 | swept by script, no token finding |
| `Widgets/toolkit_cloud_status_line.dart` | 131 | swept by script, no token finding |
| `Widgets/toolkit_list_tile.dart` | 90 | swept by script, no token finding |
| `Widgets/uae_city_area_picker.dart` | 95 | swept by script, no token finding |
| `Widgets/unified_media_preview_grid.dart` | 837 | swept by script, no token finding |
| `Widgets/universal_media_viewer.dart` | 250 | swept by script, no token finding |
| `Widgets/user_screen_header.dart` | 90 | swept by script, no token finding |

## 7. Next step

Wait for the owner's approval of this plan and answers D1-D9 / Q1. Then implement checkpoint by checkpoint, U1 first.
Before the first commit, the owner names the branch (Work rules). On implementation the plan moves into
`docs/UI_POLISH_AUDIT.md` (+ one row in `docs/README.md`), and `docs/CURRENT_CHECKPOINT.md` gets a short status line per
landed checkpoint. Nothing in this plan has been run on a device.
