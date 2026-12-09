# Public brand assets (`assets.brokerwallet.ae`)

The files an authentication email loads. They are deployed as their own
Cloudflare Pages project, `broker-wallet-assets`, for three reasons:

- Nothing public is served from a host that also serves user data.
- Rebuilding the app's web bundle can never remove the logo that an email
  already in someone's inbox points at.
- A missing file is a real 404.

**Status: implemented locally, not deployed.** No Pages project exists, no DNS
record was created and nothing was uploaded. The deployment below is an owner
action.

## Layout

| Path | Deployed | What it is |
|---|---|---|
| `public/` | **yes: the deploy root, and the only folder uploaded** | Everything served at `assets.brokerwallet.ae`. |
| `public/brand/v1/broker-wallet-logo-email.png` | yes | The email logo. |
| `public/brand/v1/broker-wallet-logo.png` | yes | The general-purpose mark. |
| `public/404.html` | yes | The not-found page. Without it, a missing file would answer 200 (see "Why a real 404"). |
| `public/index.html` | yes | A one-line description of the host, with `noindex`. |
| `public/_headers` | yes, read by Pages and never served | Caching and security headers. |
| `manifest.json` | no | Checksums, sizes, provenance and URLs. The guard tests check it against the files. |
| `README.md` | no | This file. |

The README and the manifest sit outside `public/`. Cloudflare's documentation
does not say that Pages skips any file name, so anything inside the deploy root
must be assumed public.

## The files

| URL | Size | Alpha | sha256 |
|---|---|---|---|
| `https://assets.brokerwallet.ae/brand/v1/broker-wallet-logo-email.png` | 320x320, 18,885 bytes | no: opaque `#F4F7F6` plate | `8f3c1aec9ab7818874d8149bfcfa9722f2abd1c1e8d227561df6df52c839a85b` |
| `https://assets.brokerwallet.ae/brand/v1/broker-wallet-logo.png` | 320x320, 21,466 bytes | yes | `fad8024396474b836c057030f460a4b04bd739c049b815d3a8b0102a69006f19` |

Both are served as `image/png`.

### Provenance

Both files come from `assets/images/app-logo.png`. That file is 1024x1024 RGBA,
sha256 `34899f65...c99451a`, and was last changed in `732467f9`. It is the
approved mark the app already ships.

They are produced by:

```
dart run tool/brand_email_logo.dart
```

The tool resizes (cubic) and composites the email copy onto the plate. It does
no recolouring or cropping and adds no artwork. Running it again produces the
same bytes; that was checked on 2026-12-09.

### Light and dark mail clients

The mark is a two-tone green. On a dark background its darker half nearly
disappears: the right roof slope and the wallet's lower contour. This was
checked by compositing the real file on `#1a1a1a` and `#27292c` and looking at
the result. The tool writes those previews to `build/brand` by default.

A mail client chooses its own background, so the email copy carries the light
plate the app itself puts behind the mark. That makes it read the same in light
and dark clients. A transparent PNG is not, in itself, a compatibility problem.
The reason here is this particular mark on a dark background.

## Versioning and caching

- A published version is **never changed or deleted**. Emails in inboxes keep
  pointing at it for years, and `/brand/*` is cached for a year as
  `immutable`.
- New artwork goes into a new folder (`brand/v2/...`). The templates then move
  to the new URL in a new template version, which is recorded in
  `supabase/templates/inventory.json`.
- `v1` stays deployed for as long as any template version that references it
  might still be in someone's inbox.

## Why a real 404

`app.brokerwallet.ae` is the Flutter web app. A single-page app answers a path
it does not have with its own `index.html` and **HTTP 200**. That is what broke
the old logo:

1. The file had gone.
2. Every request still returned `200 text/html`.
3. No mail client could draw it, and no monitor reported an error.

Cloudflare Pages behaves the same way **unless the project has a top-level
`404.html`**. Its documentation says: "If Pages cannot find a static asset or a
custom `404.html` for a request, it falls back to the root `index.html`."
(Source: developers.cloudflare.com/pages/configuration/serving-pages/, read on
2026-12-09.) `public/404.html` is there to switch that fallback off. The guard
tests fail if it is removed, or if a `_redirects` file is added.

## Headers

A request that matches several `_headers` rules gets the headers of all of
them. A header set by two rules is joined with a comma. So each header is set
by exactly one rule:

- `/brand/*`: `Cache-Control: public, max-age=31536000, immutable`,
  `Access-Control-Allow-Origin: *`, `Cross-Origin-Resource-Policy: cross-origin`.
- `/*`: `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`,
  `Referrer-Policy: no-referrer`, `X-Robots-Tag: noindex`, and a
  `Content-Security-Policy` that allows only same-origin images and inline
  styles.

Pages allows at most 100 rules, with 2,000 characters per line.

## What may live here

Public, non-personal brand files only: logos, icons, a brand colour swatch.

**Never** put any of these here:

- user media, documents or avatars;
- anything from the private R2 bucket;
- anything that needs a signed URL or whose URL expires;
- any key, token or configuration value.

Those stay behind the media Worker (`media-api.brokerwallet.ae`), as they do
today.

## Deploying (owner action, not performed)

Each step needs the owner's approval: creating the project, adding the custom
domain (which creates a DNS record) and uploading.

1. **Create the project.** In the Cloudflare dashboard, open the account that
   already holds `brokerwallet.ae`. Go to Workers & Pages, then Create, then
   Pages, then **Upload assets**. Name the project `broker-wallet-assets`.
   - Upload **only the contents of `brand-assets/public/`**.
   - Alternatively, from the repository root, on a machine that already has
     Wrangler signed in to that account:
     `npx wrangler pages deploy brand-assets/public --project-name broker-wallet-assets --branch main`
2. **Check on the `*.pages.dev` address before any DNS change.** Every check
   below must pass.
3. **Add the custom domain.** In the project, go to Custom domains and add
   `assets.brokerwallet.ae`. Cloudflare creates the proxied CNAME in the same
   account. No other DNS record is touched.
4. **Repeat the checks on `https://assets.brokerwallet.ae`.**

### Checks (each one must pass)

```
curl -sI https://assets.brokerwallet.ae/brand/v1/broker-wallet-logo-email.png
```
Expected: `200`, `content-type: image/png`, `content-length: 18885`,
`cache-control: public, max-age=31536000, immutable` and
`x-content-type-options: nosniff`.

```
curl -s https://assets.brokerwallet.ae/brand/v1/broker-wallet-logo-email.png | sha256sum
```
Expected: `8f3c1aec9ab7818874d8149bfcfa9722f2abd1c1e8d227561df6df52c839a85b`.

```
curl -sI https://assets.brokerwallet.ae/brand/v1/missing.png
```
Expected: **`404`**, not 200. A 200 here means the single-page fallback is
active: stop and do not point any template at this host.

```
curl -sI https://assets.brokerwallet.ae/README.md
curl -sI https://assets.brokerwallet.ae/manifest.json
```
Expected: `404` for both, which proves only `public/` was uploaded.

Finally, open the logo URL in a browser in light mode and in dark mode.

### Rollback

- **A bad upload.** In the project, go to Deployments and choose "Rollback to
  this deployment" on the previous good one. The URLs do not change.
- **The host itself has to go.** Remove the custom domain. The templates show
  the logo's alt text ("Broker Wallet") in its place. The code and every
  operation still work, because the logo is decorative.
- Never delete `brand/v1` while a template version that uses it is live.
