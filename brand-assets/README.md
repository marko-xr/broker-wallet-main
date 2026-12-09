# Public brand assets (`assets.brokerwallet.ae`)

The files an authentication email loads. Deployed as its own Cloudflare Pages
project so that **nothing public is served from a host that also serves user
data**, and so that rebuilding the app's web bundle can never remove the logo
an email in someone's inbox still points at.

## Why not `app.brokerwallet.ae`

`app.brokerwallet.ae` is the Flutter web app, and a single-page app answers a
path it does not have with its own `index.html` and **HTTP 200**, not 404.
That is exactly what broke the old logo: the file had gone, every request
still returned 200, and `Content-Type: text/html` meant no mail client could
draw it - while no monitor anywhere reported an error. A separate static
project has no such fallback, so a missing file is a real 404 and is noticed.

## What may live here

Public, non-personal brand files only: logos, icons, a brand colour swatch.

**Never** here: user media, documents, avatars, anything from the private R2
bucket, anything that needs a signed URL, and anything whose URL expires.
Those stay behind the Worker, as they are today.

## Files

| Path | What it is |
|---|---|
| `brand/broker-wallet-logo.png` | The approved app mark, 320x320, transparent. |
| `brand/broker-wallet-logo-email.png` | The same mark on an opaque `#F4F7F6` plate, 320x320. **This is the one the email templates use.** |

Both are produced from `assets/images/app-logo.png` by
`dart run tool/brand_email_logo.dart`, which only resizes: no recolouring, no
cropping, no new artwork.

### Why the email export is not transparent

The mark is a two-tone green. Rendered on a dark background its darker half
(the right roof slope and the wallet's lower contour) all but disappears -
confirmed by compositing the real file on `#1a1a1a` and `#27292c` and looking
at the result, not assumed. A mail client's background is not ours to choose,
so the email export carries the light plate the app itself puts behind the
mark and reads identically in a light and a dark client.

The transparent file stays for every other use, where the background is known.

## Deploying (owner action - not performed)

Nothing here has been deployed and no DNS record has been created. The exact
steps, and the checks that must pass afterwards, are in
`docs/CORPORATE_EMAIL_OTP_IMPLEMENTATION.md`.
