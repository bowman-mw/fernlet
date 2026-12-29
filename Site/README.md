# fernlet.com — static site

The entire public web presence for Fernlet. **Static files only, forever** — the app's
"no servers anyone operates" rule applies here: no server-side code, no analytics, no cookies,
no external requests (enforced by the CSP, which ships both as a `<meta http-equiv>` in every page
and as a header rule in `_headers`).

Every page **renders completely with JavaScript disabled.** `app.js` is progressive
enhancement only — the companion poke, the friend-mesh walkthrough and the collapsing nav. It sets no cookies, writes no storage, and makes no
requests. Fonts, styles and script are all served from this origin. The temporary probe page has a
second small script of its own, `probe/probe.js`, under the same rules, and the two link pages share
`link/link.js`. The link pages say what Fernlet is without it, but showing what is in a link needs it.

## Contents

| Path | Purpose |
| --- | --- |
| `index.html` | Home page — the hero with the poke-able companion, one short card per feature page, one block for privacy and what Fernlet leaves out, and the beta button. About 200 words: keep it that short. |
| `companion/`, `food/`, `workouts/`, `health/`, `friends/`, `your-data/` | The main pages, in nav order: Companion & map, Food, Workouts, Health, Friends & family (with the household section), Privacy. Short text with a piece of the real screen beside each point; each ends with a link to the next. `health/` says what can be tracked (`#cycle`, `#daily`, `#hard-days`, `#apple-health`). `your-data/` carries every privacy fact: cycle data (`#cycle`), the map and location (`#location`) and when Fernlet goes online (`#online`). A privacy fact cut from a feature page must still be stated there, on `technical/` or in the policy. |
| `map/`, `cycle/` | Old addresses. Each is a small `noindex` page that forwards (a `<meta http-equiv="refresh">` and a visible link, like `testflight/`) to `/companion/#map` and `/health/#cycle`. Not in `sitemap.xml`. Keep them: the old links are out there. |
| `beta/index.html` | The public beta: the TestFlight link, how to join and send feedback, what a tester needs, what TestFlight shows the developer, and what is next. It goes when the App Store release does. |
| `testflight/index.html` | The public TestFlight link, all lowercase: `fernlet.com/testflight` forwards to `https://testflight.apple.com/join/JPSRJKU6` with a `<meta http-equiv="refresh">` (no script, no server), and shows a button to it in case the redirect doesn't fire. Instagram lowercases pasted links, which breaks the case-sensitive TestFlight code, so post this one there. `noindex`. The Pages workflow allows that exact invite address as an off-origin `href` (it is a link out that loads nothing), here and on the home, beta, plan and recipe pages; a new invite code is changed everywhere it appears (`plan/` and `recipe/` too). |
| `privacy/index.html` | The privacy policy — **generated from [`Docs/Privacy-Policy.md`](../Docs/Privacy-Policy.md)**, which stays the source of truth. When the policy changes, regenerate this page (and update `App/Fernlet/PrivacyPolicyView.swift`) so all three copies match. This URL goes in App Store Connect as the Privacy Policy URL. |
| `technical/index.html` | How the privacy policy is kept, the map and location in full (`#map`), how the workout planner decides (`#workouts`), and the acknowledgments. Linked from the footer. |
| `support/index.html` | Support/contact page — the ASC Support URL — and the FAQ (`/support/#faq`). |
| `404.html` | Not-found page (both GitHub Pages and Cloudflare Pages pick it up automatically). |
| `probe/index.html` | **Temporary.** The Phase 0 link probe's page: where a `fernlet.com/probe/` test link lands on a device with no probe app (a Mac, a browser). `noindex`, the same CSP as every page. It goes away with the probe. |
| `probe/probe.js` | **Temporary.** The probe page's own script. It reads the page's address, measures the part after the `#` and says whether the test payload in it arrived whole, written into the page as text. Like `app.js`: no cookies, no storage, no requests. The page reads fine without it. |
| `plan/index.html`, `recipe/index.html` | Where a Fernlet plan or recipe link lands when the app does not open it. With the script, the page shows what the link holds; without it (or in an old browser) it says what Fernlet is. `noindex`, not in `sitemap.xml`, the same CSP as every page, static social-card text that never names what is in a link. Their "Get Fernlet on the App Store" button goes to the TestFlight invite, like the home page's, until the app is on the App Store: change it then. |
| `coach-key/index.html` | Where the link with a coach's new key for check-ins lands when the app does not open it. It says what the link is for and has no script: nothing on it looks at the key. `noindex`, not in `sitemap.xml`, the same CSP as every page. |
| `link/link.js`, `link/link.css` | The script of the plan and recipe pages, and the styles of all three link pages. The script reads the address after the `#`, checks and inflates it in the browser and writes it into the page as text: no cookies, no storage, no requests. Its format follows the app's reader, so change them together. A plan is shown one day at a time (a day list in weeks, Sunday to Saturday when the plan has dates and sevens from day 1 when it has not; Previous and Next; the left and right arrow keys), with each exercise's sets, reps and rest in large type, its superset, drop set, backup and the coach's words as typed. Which day is showing lives only in the script's memory: never in the address or in storage. Nothing in it moves, and it has no timers, no ticking off and no pictures. |
| `.well-known/apple-app-site-association` | The universal-links association file. It claims `/plan/*`, `/recipe/*` and `/coach-key/*` for Fernlet (`3RTUPF8FFH.MBO.Fernlet`), and `/probe/*` for the link probe (`3RTUPF8FFH.MBO.FernletLinkProbe`). See *Universal links* below. |
| `style.css` | The whole site's styling. One light look for everyone, whatever the device is set to (owner, 2026-12-18). Design tokens mirror the Fernlet Design System (Fraunces + DM Serif Display + Instrument Serif + DM Sans) on a near-white ground, with five soft tints (mint, butter, sky, blush, lilac) for the top of each page and behind the pictures. |
| `app.js` | Progressive-enhancement interactions. Optional by construction. |
| `assets/` | The brand mark and the favicons. `fernlet-mark-header.svg` is the nav/footer logo, the pixel fern; `fernlet-mark-header-dark.svg` is the same mark with the bark-brown stem recoloured to pale sage (`#C8DBC2`, the app's own dark-icon treatment) for a dark ground; the pages no longer use it. `favicon.svg` is the tab icon, the pixel fern drawn on a 16-pixel grid with no background (its stem turns pale sage in a dark browser), with `favicon-32.png` / `favicon-16.png` as the raster fallback; `apple-touch-icon.png` (180px) is the App Store icon's pixel Sprout, for iOS home screens. These and the two header marks are drawn by [`Scripts/render-pixel-icons.py`](../Scripts/render-pixel-icons.py) along with the app icon set: rerun it, never hand-edit them. `assets/companion/` is the pixel companion, five states × three frames (resting, in-breath, settled), drawn by the app's own painter through [`Scripts/render-site-companion.sh`](../Scripts/render-site-companion.sh): rerun it when the painter changes. `assets/screens/` holds the app screenshots, 600 px wide JPEGs, and `assets/bits/` holds 6:5 pieces of them for the picture cards. All are captured on a simulator from the DEBUG demo data and the household's test scenes only, never from anyone's own phone, and none shows a person. |
| `fonts/` | Self-hosted woff2 files — see [`fonts/README.md`](fonts/README.md) for where they come from and their licenses. |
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

## After editing styles or scripts

After editing `style.css`, `app.js`, `probe/probe.js`, `link/link.js`, `link/link.css` or the favicons, run
[`Scripts/site-asset-versions.py`](../Scripts/site-asset-versions.py). GitHub Pages caches the pages for
10 minutes but stylesheets and scripts for 4 hours, so every page links them as `style.css?v=<content
hash>`. A changed file then gets a new URL, and the new page never renders with a stale stylesheet. The
tab and home-screen icon links carry the same version, because browsers keep a favicon for weeks under
an unchanged URL. The Pages workflow runs the script with `--check` and refuses to deploy a stale reference.

When editing `style.css`, keep text at 4.5:1 or better on every tint, not only on white, and use the
`--hair` tokens for hairlines. There is no dark theme: `color-scheme:only light` keeps browsers from
making one.

## Deploying — GitHub Pages (the host until the move below)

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

## Moving to Cloudflare Pages

The same workflow can publish to Cloudflare Pages instead. Cloudflare serves `_headers`, so the
real security headers go out, and fernlet.com's DNS is already at Cloudflare. The checks still run
first: the workflow uploads the folder itself, so Cloudflare needs no access to the repository.
The Coach site ([`CoachSite/`](../CoachSite)) is published the same way.

The switch is the repository variable `FERNLET_SITE_HOST`. Nothing changes until it is set.

1. **Token and secrets.** As in [`CoachSite/README.md`](../CoachSite/README.md), steps 1 and 2:
   a Cloudflare token with Account → Cloudflare Pages → Edit, saved with the Account ID as the
   repository secrets `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`. The two sites share them.
2. **Switch the workflow.** Settings → Secrets and variables → Actions → Variables:
   `FERNLET_SITE_HOST` = `cloudflare`. Then Actions → Pages → Run workflow, on `main`. It creates
   the project `fernlet`, uploads `Site/`, and checks that the association file is served.
   fernlet.com itself is still served by GitHub at this point.
3. **Look at the copy.** Open the `pages.dev` address the run prints. Check the home page, a
   feature page, `/privacy/`, `/support/` and a made-up address for the 404 page.
4. **Move the address.** Cloudflare dashboard → Workers & Pages → `fernlet` → Custom domains →
   Set up a domain → `fernlet.com`, then again for `www.fernlet.com`. If Cloudflare says a DNS
   record already exists, delete the old records for that name (the A and AAAA records that point
   at GitHub, and the `www` CNAME to `bowman-mw.github.io`) and press again. The site is
   unreachable for the moment between the two.
5. **Check.** `curl -sI https://fernlet.com/` should show `x-frame-options: DENY` and no
   `x-github-request-id`. `https://fernlet.com/.well-known/apple-app-site-association` should come
   back as `application/json`. The App Store Connect URLs do not change.
6. **Retire GitHub Pages.** Settings → Pages → remove the custom domain, then unpublish the site.
   Afterwards the GitHub Pages steps in `pages.yml` and the `CNAME` file at the repository root
   can be deleted in a follow-up change.

To go back: delete the variable, put the DNS records and the GitHub Pages custom domain back, and
run the workflow. Use one host or the other — pointing both at `fernlet.com` is a DNS conflict,
not a fallback.

`www.fernlet.com` shows the same pages on Cloudflare instead of forwarding to `fernlet.com`. Every
page names its `fernlet.com` address as canonical, so search engines treat them as one. A
forwarding rule (Cloudflare → Rules → Redirect Rules) is optional.

## Universal links

`.well-known/apple-app-site-association` tells iOS which paths on fernlet.com open an app. Fernlet
(`3RTUPF8FFH.MBO.Fernlet`) claims the three a coach's links use, and the Phase 0 link probe
(`3RTUPF8FFH.MBO.FernletLinkProbe`), a throwaway test app that checks whether a long link fragment
survives Messages and a universal link, claims `/probe/*`.

**The file is only half of it.** iOS opens the app only when the app names the site too, with
`applinks:fernlet.com` in its associated-domains entitlement. No build of Fernlet has that yet, because
coach links are switched off in every shipping build: until both change, the links open these pages.

**A coach's links** (`fernlet.com/plan/#v1.…`, `/recipe/#v1.…`, `/coach-key/#v1.…`) carry everything after
the `#`. A browser never sends that part to a server, so the host sees only a request for `/plan/`,
`/recipe/` or `/coach-key/` with the usual request details (IP address, time, browser), and then the
page's own files. The pages send no referrer. The browser's own history does keep the whole address, as
for any page.

- **The Pages workflow pins the file's contents.** A step fails the deploy if the file claims
  anything other than those paths, so widening it is a deliberate edit in
  [`pages.yml`](../.github/workflows/pages.yml) and here, in the same commit.
- **Keep `actions/upload-pages-artifact` at `@v3`.** v4 leaves dot-folders out of the artifact
  without saying so, which drops `.well-known/`. A workflow step reads the uploaded artifact and
  fails if the association file is missing from it.
- **Content type.** GitHub Pages serves this extensionless file as `application/octet-stream`. The
  `_headers` rule that sets `application/json` only takes effect on Cloudflare. Apple's association
  CDN is reported to accept the GitHub Pages form. Confirm it after a deploy at
  `https://app-site-association.cdn-apple.com/a/v1/fernlet.com`.
- **Removing the probe.** When the probe is finished, delete `probe/` and its entry in the association
  file, and update the workflow steps to match.

## Still reserved for the coach track (do NOT add yet)

- `appclips` in the association file, if that returns.
