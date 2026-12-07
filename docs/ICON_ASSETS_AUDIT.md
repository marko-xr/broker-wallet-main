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

## Done from Figma (`Real Estate Full`)

Copied with "Copy as SVG" (the Figma file was not modified).

- `assets/icons/notification-bell.svg`: `vuesax/bold/notification-bing`, tinted primary, 24 dp as before.
- `assets/images/3.0x/`: WhatsApp button (96 px) and the share icons for WhatsApp, Facebook, Instagram, AirDrop and
  LinkedIn (216 px), composed from the original images inside the design at the same position and size.
- `assets/images/feedback-success.png` (+ 3.0x): the same artwork as the old SVG, rendered with its shadows.
- `assets/icons/links.svg`: `vuesax/bold/link-square`, the filled family of the other Toolkit icons (the design has no
  UAE Links tile).

## Not in the Figma file (redrawn)

`3.0x/X-Share.png`, `3.0x/Telegram-Share.png` and `3.0x/Email-Share.png` (216 px) were redrawn from the 72 px
originals: same shapes, colours and position. The design has no X or Telegram, and its email icon is an outlined
envelope while the app shows a filled one.

## Leave as is

Home category icons, list avatars, field and label icons, language radio icons, flags, upload and feedback icons,
`search.svg`, `confirm-logout.svg`, map marker PNGs (48 px, drawn at 46 px or less), `UAE_Dirham.png`,
`whatsApp-disabled.png` (always tinted).

## Other findings

- Done: settings rows draw one outlined Material style and no longer carry unused SVG paths.
- Done: 63 asset files nothing referred to were removed (about 1 MB), with their constants. Kept: the artwork of
  tools not built yet (`pdf-annotate`, `pdf-compress`, `pdf-split`, `qr-generator`, `mortgage-roi`,
  `commission-calc`, `unit-price-calc`, `image-watermark`).
- Open: `assets/icons/placeholder.png` is used as a fallback image in `offline_media_service.dart` and
  `media_cache_manager.dart` but no such file exists.
- Open: `avatar-placeholder.jpg` is 1920x1920 for an avatar of about 48 dp.
- Open: macOS (not a shipped platform) still has the default Flutter app icon.
