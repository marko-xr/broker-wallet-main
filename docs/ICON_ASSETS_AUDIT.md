# Icon assets audit (2026-12-07)

Source lists: `lib/src/common/utils/images.dart`, `lib/src/common/utils/svg_icon.dart`, `share_app_icons.dart`.
Icons were rendered at 3x in widget tests; nothing was checked on a device.

## Rule

- Single-colour and flat icons: SVG, tinted in code. Flat paths only: no effects (shadow, blur), no embedded images.
- Raster art that cannot be SVG: PNG at 3x the drawn size or larger.
- `Image.asset` never scales a PNG above its pixel size in dp, so a 24 px file stays 24 dp and is upscaled 3x on a
  3x screen. That is the blur.

## Done (2026-12-07, no Figma needed)

- The approved vector master was already in the repository (`lib/src/widgets/brand_splash/brand_logo_data.dart`).
  `assets/icons/app-logo.svg` is generated from it and is what the app draws (welcome, about, share app).
- Launcher icons re-rendered from it: iOS `AppIcon` set (no alpha channel), Android `launcher_icon` mipmaps and
  `assets/images/app-logo.png` (1024, the `flutter_launcher_icons` source). Same design and framing as before.
- Android adaptive icon added (`mipmap-anydpi-v26/launcher_icon.xml`): white background, vector foreground inside the
  safe zone, monochrome layer for themed icons.
- Bottom navigation uses the SVGs already in the repository, tinted: selected primary, unselected
  `AppColors.navIconInactive` (`#BFCCCE`, the old PNG grey).
- `google-icon.svg` uses Google's four brand colours.
- Correction: the flags were already round on screen (`LanguageOptionTile` clips them). Nothing to change.

## Still to export from Figma

The file is `Real Estate Full`; exporting needs a signed-in Figma session.

| Asset | Today | Export as |
|---|---|---|
| Notification bell (`notification.png`) | 24 px | SVG 24x24, filled bell only, `#02957D`, no circle |
| `sharing-feedback.svg` | uses `<filter>`; shadows and white cards disappear | SVG without effects, or PNG 750x600 |
| Share icons (`*-Share.png`) | 72 px drawn at 48 dp | SVG, or PNG 144x144 |
| `whatsapp.png` | 32 px drawn at 22 dp | SVG, or PNG 96x96 |
| `links.svg` (optional) | auto-traced thin lines, unlike the other Toolkit icons | SVG in the same style as the other Toolkit icons |

## Leave as is

Home category icons, list avatars, field and label icons, language radio icons, flags, upload and feedback icons,
`search.svg`, `confirm-logout.svg`, map marker PNGs (48 px, drawn at 46 px or less), `UAE_Dirham.png`,
`whatsApp-disabled.png` (always tinted).

## Other findings (owner decision)

- `profile_view.dart` passes `isSvg: false` to every `SettingsTile`, so its SVG paths are never drawn (including
  `subscription.svg`, which would render blank). `help_support_view` and `security_view` mix SVG and Material icons.
- `avatar-placeholder.jpg` is 1920x1920 for an avatar of about 48 dp.
- Paths that point to no file: `listdots.png`, `assets/icons/placeholder.png`.
- The old navigation PNGs, `MainApp-Icon.png` and many other assets have no use in `lib/` (among them the social SVGs
  with embedded rasters, up to 225 KB). Nothing was deleted; check tests before removing any.
- `Combine-PDFs-icon.svg` renders as a plain document without lines: confirm that is intended.
- macOS (not a shipped platform) still has the default Flutter app icon.
