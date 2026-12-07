# Icon assets audit (2026-12-07)

Investigation only: no code or asset was changed or removed. Source lists: `lib/src/common/utils/images.dart`,
`lib/src/common/utils/svg_icon.dart`, `share_app_icons.dart`. Icons were rendered at 3x in a widget test; nothing was
checked on a device.

## Rule

- Single-colour and flat icons: SVG, tinted in code. Flat paths only: no effects (shadow, blur), no embedded images.
- Raster art that cannot be SVG: PNG at 3x the drawn size or larger.
- `Image.asset` never scales a PNG above its pixel size in dp, so a 24 px file stays 24 dp and is upscaled 3x on a
  3x screen. That is the blur.

## Export from Figma

| Asset | Today | Export as |
|---|---|---|
| App logo (`app-logo.png`, `MainApp-Icon.png`; also the launcher icon source) | 119x119 px; the 1024 App Store icon is visibly blurry | SVG, plus PNG 1024x1024 |
| Notification bell (`notification.png`) | 24 px | SVG 24x24, filled bell only, `#02957D`, no circle |
| `sharing-feedback.svg` | uses `<filter>`; shadows and white cards disappear | SVG without effects, or PNG 750x600 |
| Share icons (`*-Share.png`) | 72 px drawn at 48 dp | SVG, or PNG 144x144 |
| `whatsapp.png` | 32 px drawn at 22 dp | SVG, or PNG 96x96 |
| `links.svg` (optional) | auto-traced thin lines, unlike the other Toolkit icons | SVG in the same style as the other Toolkit icons |

## Already in the repository (code change only, no export)

- Bottom navigation: use `home.svg`, `search_active.svg`, `favorite.svg`, `profile.svg` and tint them. Same shapes as
  the 24 px PNGs. Selected `#02957D` (identical), unselected `#BFCCCE` (the PNG grey; the grey SVGs use `#B2C5C2`).
  The `*_active.svg` names are the grey, unselected art.
- `flag_arab.svg` is square while `flag_us.svg` is round: clip both with `ClipOval`.

## Leave as is

Home category icons, list avatars, field and label icons, language radio icons, flags, upload and feedback icons,
`search.svg`, `confirm-logout.svg`, map marker PNGs (48 px, drawn at 46 px or less), `UAE_Dirham.png`,
`whatsApp-disabled.png` (always tinted).

## Other findings (owner decision)

- `google-icon.svg` does not use Google's brand colours; replace it with the official asset from Google's branding page.
- `profile_view.dart` passes `isSvg: false` to every `SettingsTile`, so its SVG paths are never drawn (including
  `subscription.svg`, which would render blank). `help_support_view` and `security_view` mix SVG and Material icons.
- Android uses `@mipmap/launcher_icon`, which has no adaptive-icon XML.
- `avatar-placeholder.jpg` is 1920x1920 for an avatar of about 48 dp.
- Paths that point to no file: `listdots.png`, `assets/icons/bottom_navbar/*_active.svg`, `assets/icons/placeholder.png`.
- Many assets have no use in `lib/` (among them the social SVGs with embedded rasters, up to 225 KB). Check tests before
  removing any.
- `Combine-PDFs-icon.svg` renders as a plain document without lines: confirm that is intended.
