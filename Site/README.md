# fernlet.com — static site

The entire public web presence for Fernlet. **Static files only, forever** — the app's
"no servers anyone operates" rule applies here: no server-side code, no analytics, no cookies,
no external requests (enforced by the CSP, which ships both as a `<meta http-equiv>` in every page
and as a header rule in `_headers`).

Every page **renders completely with JavaScript disabled.** `app.js` is progressive
enhancement only — the companion poke, the friend-mesh walkthrough and the collapsing nav. It sets no cookies, writes no storage, and makes no
requests. Fonts, styles and script are all served from this origin. The temporary probe page has a
second small script of its own, `probe/probe.js`, under the same rules.

## Contents

| Path | Purpose |
| --- | --- |
| `index.html` | Home page — the hero with the poke-able companion, one short card per feature page, one block for privacy and what Fernlet leaves out, and the beta button. About 200 words: keep it that short. |
| `companion/`, `food/`, `workouts/`, `friends/`, `your-data/` | The main pages, in nav order: Companion & map, Food, Workouts, Friends (with the household section), Privacy. About 300 words each, one or two pictures; each ends with a link to the next. `your-data/` is longer because it carries every privacy fact: cycle data (`#cycle`), the map and location (`#location`) and when Fernlet goes online (`#online`). A privacy fact cut from a feature page must still be stated there, on `technical/` or in the policy. |
| `map/`, `cycle/` | Old addresses. Each is a small `noindex` page that forwards (a `<meta http-equiv="refresh">` and a visible link, like `testflight/`) to `/companion/#map` and `/your-data/#cycle`. Not in `sitemap.xml`. Keep them: the old links are out there. |
| `beta/index.html` | The public beta: the TestFlight link, how to join and send feedback, what a tester needs, what TestFlight shows the developer, and what is next. It goes when the App Store release does. |
| `testflight/index.html` | The public TestFlight link, all lowercase: `fernlet.com/testflight` forwards to `https://testflight.apple.com/join/JPSRJKU6` with a `<meta http-equiv="refresh">` (no script, no server), and shows a button to it in case the redirect doesn't fire. Instagram lowercases pasted links, which breaks the case-sensitive TestFlight code, so post this one there. `noindex`. The Pages workflow allows that exact invite address as an off-origin `href` (it is a link out that loads nothing), here and on the home and beta pages; a new invite code is changed everywhere it appears. |
| `privacy/index.html` | The privacy policy — **generated from [`Docs/Privacy-Policy.md`](../Docs/Privacy-Policy.md)**, which stays the source of truth. When the policy changes, regenerate this page (and update `App/Fernlet/PrivacyPolicyView.swift`) so all three copies match. This URL goes in App Store Connect as the Privacy Policy URL. |
| `technical/index.html` | How the privacy policy is kept, the map and location in full (`#map`), how the workout planner decides (`#workouts`), and the acknowledgments. Linked from the footer. |
| `support/index.html` | Support/contact page — the ASC Support URL — and the FAQ (`/support/#faq`). |
| `404.html` | Not-found page (both GitHub Pages and Cloudflare Pages pick it up automatically). |
| `probe/index.html` | **Temporary.** The Phase 0 link probe's page: where a `fernlet.com/probe/` test link lands on a device with no probe app (a Mac, a browser). `noindex`, the same CSP as every page. It goes away with the probe. |
| `probe/probe.js` | **Temporary.** The probe page's own script. It reads the page's address, measures the part after the `#` and says whether the test payload in it arrived whole, written into the page as text. Like `app.js`: no cookies, no storage, no requests. The page reads fine without it. |
| `.well-known/apple-app-site-association` | The universal-links association file. Right now it claims one path for one app: `/probe/*` for the link probe (`3RTUPF8FFH.MBO.FernletLinkProbe`). See *Universal links* below. |
| `style.css` | The whole site's styling, light **and** dark (`prefers-color-scheme`, no toggle — it follows the OS). Design tokens mirror the Fernlet Design System (parchment/cream/bark/moss, Fraunces + DM Serif Display + Instrument Serif + DM Sans); the dark palette is the app's own (`FernletThemeDefaults`). |
| `app.js` | Progressive-enhancement interactions. Optional by construction. |
| `assets/` | The brand mark and the favicons. `fernlet-mark-header.svg` is the nav/footer logo, the pixel fern; `fernlet-mark-header-dark.svg` is the same mark with the bark-brown stem recoloured to pale sage (`#C8DBC2`, the app's own dark-icon treatment) because the brown vanishes on the dark ground — the pages pick between them with `<picture media="(prefers-color-scheme:dark)">`. `favicon.svg` is the tab icon, the pixel fern drawn on a 16-pixel grid with no background (its stem turns pale sage in a dark browser), with `favicon-32.png` / `favicon-16.png` as the raster fallback; `apple-touch-icon.png` (180px) is the App Store icon's pixel Sprout, for iOS home screens. These and the two header marks are drawn by [`Scripts/render-pixel-icons.py`](../Scripts/render-pixel-icons.py) along with the app icon set: rerun it, never hand-edit them. `assets/companion/` is the pixel companion, five states × three frames (resting, in-breath, settled), drawn by the app's own painter through [`Scripts/render-site-companion.sh`](../Scripts/render-site-companion.sh): rerun it when the painter changes. `assets/screens/` holds the app screenshots, 600 px wide JPEGs with a `.dark` twin each, captured on a simulator from the DEBUG demo data only (Laurelhurst Park) — never from anyone's own phone. |
| `fonts/` | Self-hosted woff2 files — see [`fonts/README.md`](fonts/README.md) for what to drop in. |
| `_headers` | Cloudflare/Netlify header rules: security baseline + font caching + the `application/json` content-type rule for the association file. **Ignored by GitHub Pages** (see below). |
| `.nojekyll` | Stops any Jekyll processing, so `_headers` and future `_`-prefixed paths publish verbatim. |

## Keeping the policy honest

`privacy/index.html` is a **generated** page. The same policy text is pinned in three places and
they must always match:

1. `Docs/Privacy-Policy.md` — the source of truth
2. `App/Fernlet/PrivacyPolicyView.swift` — the in-app copy
3. `Site/privacy/index.html` — the hosted copy (the App Store Connect Privacy Policy URL)

`Tests/FernletTests/PrivacyPolicyParityTests` pins the effective date and the load-bearing clauses across
all three, and the Pages workflow re-checks the same thing before every deploy — so a stale hosted
policy fails the deploy instead of going live. Any material change: update all three and bump the
effective date in all three.

## Still to do

1. **Add the font files** listed in [`fonts/README.md`](fonts/README.md). The site degrades to
   system serifs without them, so this is not blocking — but it is not on-brand until done.

After editing `style.css`, `app.js`, `probe/probe.js` or the favicons, run
[`Scripts/site-asset-versions.py`](../Scripts/site-asset-versions.py). GitHub Pages caches the pages for
10 minutes but stylesheets and scripts for 4 hours, so every page links them as `style.css?v=<content
hash>`. A changed file then gets a new URL, and the new page never renders with a stale stylesheet. The
tab and home-screen icon links carry the same version, because browsers keep a favicon for weeks under
an unchanged URL. The Pages workflow runs the script with `--check` and refuses to deploy a stale reference.

When editing `style.css`, remember the dark theme at the bottom of the file. Anything hard-coded
as `rgba(61,46,30,…)` — a hairline, a sunken fill, a track — is invisible on the dark ground, so
use the `--hair` / `--hair-2` / `--hair-3` / `--sunken` / `--track` tokens instead. The companion's
paper plates and the mesh demo's little phones deliberately stay light in dark mode: they are
illustrations of lit objects, and they re-declare the light tokens locally rather than flipping.
The screenshots switch to their dark-mode captures through `<picture>`.

## Deploying — GitHub Pages (the wired-up path)

[`.github/workflows/pages.yml`](../.github/workflows/pages.yml) publishes this folder on every push
to `main` that touches `Site/` (and on demand via **Actions → Pages → Run workflow**). There is no
build step; the workflow runs the privacy-parity and no-third-party-asset checks, then uploads the
folder as-is.

One-time setup (owner):

1. **Settings → Pages → Build and deployment → Source: GitHub Actions.** Until this is set, the
   deploy job fails.
2. **The repo must be public**, or the account needs GitHub Pro — GitHub Pages does not serve from
   a private repo on the free plan. (Going public is the plan anyway; see
   [`Docs/Verifiability.md`](../Docs/Verifiability.md) §7.)
3. **Custom domain (optional but intended):** Settings → Pages → Custom domain → `fernlet.com`.
   GitHub writes a `CNAME` file into the repo; keep it. Then at the registrar point the apex at
   GitHub's four A records (185.199.108–111.153) plus the AAAA records. To serve
   `www.fernlet.com` too, add a DNS CNAME record for `www` pointing to `bowman-mw.github.io`.
   GitHub Pages redirects it to the canonical `https://fernlet.com/` address. Tick **Enforce HTTPS**
   once the certificate is issued.
4. In App Store Connect, set:
   - Privacy Policy URL: `https://fernlet.com/privacy/`
   - Support URL: `https://fernlet.com/support/`

### What GitHub Pages cannot do

GitHub Pages serves fixed headers and **ignores `_headers`**. The CSP is therefore also declared as
a `<meta http-equiv="Content-Security-Policy">` in every page, so the "no external requests"
guarantee holds on either host. Three things have no meta equivalent and are simply absent on
Pages: `Strict-Transport-Security` (Pages sends its own HSTS when *Enforce HTTPS* is on),
`X-Frame-Options` (the CSP's `frame-ancestors` is meta-ignored too), and `X-Content-Type-Options`.
If those matter, use Cloudflare Pages below.

Note also that `404.html` links with absolute paths (`/style.css`, `/assets/…`, `/privacy/`), which is correct at
a domain root but **wrong under a project sub-path** like `bowman-mw.github.io/fernlet/`. Either use
the custom domain, or make those links relative before relying on the 404 page there.

## Deploying — Cloudflare Pages (alternative; serves the real headers)

One-time setup (needs a Cloudflare account + registrar access):

1. Create a free Cloudflare account → **Workers & Pages → Create → Pages**.
2. Either **connect the Git repo** (project root = `Site/`, no build command, output dir = `/`)
   or **Direct Upload** the `Site/` folder contents.
3. **Custom domains → add `fernlet.com`** (and `www.fernlet.com` if desired). Cloudflare will ask
   to manage DNS: at the registrar, change the nameservers to the two Cloudflare gives you.
   HTTPS is automatic once DNS propagates.
4. Set the same two App Store Connect URLs as above.

Subsequent deploys: push (Git-connected) or re-upload the folder (Direct Upload). Use one host or
the other — pointing both at `fernlet.com` is a DNS conflict, not a fallback.

## Universal links

`.well-known/apple-app-site-association` tells iOS which paths on fernlet.com open an app. It was
reserved until the coach work started. It exists now for **one path only**: `/probe/*`, claimed by
the Phase 0 link probe (`3RTUPF8FFH.MBO.FernletLinkProbe`), a throwaway test app that checks whether
a long link fragment survives Messages and a universal link. Fernlet itself claims nothing yet.

- **The Pages workflow pins the file's contents.** A step fails the deploy if the file claims
  anything other than the probe path, so widening it is a deliberate edit in
  [`pages.yml`](../.github/workflows/pages.yml) and here, in the same commit.
- **Keep `actions/upload-pages-artifact` at `@v3`.** v4 leaves dot-folders out of the artifact
  without saying so, which drops `.well-known/`. A workflow step reads the uploaded artifact and
  fails if the association file is missing from it.
- **Content type.** GitHub Pages serves this extensionless file as `application/octet-stream`. The
  `_headers` rule that sets `application/json` only takes effect on Cloudflare. Apple's association
  CDN is reported to accept the GitHub Pages form. Confirm it after a deploy at
  `https://app-site-association.cdn-apple.com/a/v1/fernlet.com`.
- **Removing the probe.** When the probe is finished, delete `probe/` and either delete the
  association file or replace its entry with Fernlet's, and update the workflow step to match.

## Still reserved for the coach track (do NOT add yet)

- Fernlet's own entries in the association file: `/plan/*` and `/recipe/*` for
  `3RTUPF8FFH.MBO.Fernlet` (and later `appclips`, if that returns). They wait for the probe's
  result.
- `/plan/` and `/recipe/`: the universal-link fallback pages with static OG card metadata.
