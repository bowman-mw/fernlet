# coach.fernlet.com — the Fernlet Coach site

The public pages for Fernlet Coach, the app for coaches and trainers. **Static files only**, like
[`Site/`](../Site): no server-side code, no analytics, no cookies, no external requests. This site
goes one step further and has **no script at all**.

**Fernlet Coach is not released.** Every page says so, and no page names a store, a download or a
date. [`Scripts/coach-site-check.py`](../Scripts/coach-site-check.py) holds the pages to that, and
to the rules below, before every deploy.

## Contents

| Path | Purpose |
| --- | --- |
| `index.html` | Home: what the app is being built to do, and that it is not available yet. |
| `trainee-data/` | Where a trainee's information is kept: what stays on the coach's devices and what syncs through the coach's iCloud. |
| `trainees/` | For the people a coach trains: they use Fernlet, not Fernlet Coach. |
| `support/` | The contact address and four common questions. This will be the App Store support URL. |
| `privacy/` | The website's privacy statement. The app's policy goes here before release; this will be the App Store privacy policy URL. |
| `404.html` | Not-found page. |
| `style.css` | The whole site's styling. Follows the device's light or dark setting. |
| `fonts/` | The three fonts the site uses, and their licences (SIL Open Font License). |
| `assets/coach-icon.svg`, `favicon.svg`, `favicon-32.png`, `apple-touch-icon.png` | The app icon, the cream whistle on light Sea. The SVG is the icon redrawn square by square on its 26-square grid. |
| `assets/screens/` | Pieces of the approved screen drawings. They are drawings, not screenshots: the app is not built yet. |
| `_headers` | Cloudflare Pages header rules: the security headers and the same Content-Security-Policy as the pages' `<meta>` tag. |

## Rules for the pages

- **Wording.** Say only what the app is being built to do. Headlines name the feature plainly.
  Privacy sentences must stay exact: information about a trainee (notes, measurements, sessions,
  form videos) stays on the coach's own devices and never goes through iCloud; exercises, recipes,
  plans and trainees' names do sync through the coach's own iCloud, sealed first.
- **Pictures.** No pictures of people, and that includes drawn figures in a screen. Every screen
  picture carries the caption "Drawing of a planned screen" until it is replaced by a real screenshot.
- **Nothing from outside.** No script, no inline styles, no forms, no fonts or pictures from another
  site. The only links out are to `https://fernlet.com/` and the support address.
- **Text size.** Sizes are in `rem`, so the page follows the reader's text size. Check a changed
  page at phone width with the text doubled: nothing may be cut off.
- **Fonts.** `fonts/` holds this site's own copies of Fraunces, DM Sans and Playfair Display,
  identical to the files in `Site/fonts/`, each with its licence beside it. Never edit or subset
  them: [`Site/fonts/README.md`](../Site/fonts/README.md) says why, and where they come from.

## Previewing

Serve a copy of this folder from any static server, for example
`python3 -m http.server` run inside it, and open `http://localhost:8000/`. Links are written from
the site's root (`/style.css`), so opening the files directly does not work.

## Publishing

[`.github/workflows/coach-site.yml`](../.github/workflows/coach-site.yml) checks this folder on
every pull request that touches it. On `main` it then uploads the folder to the Cloudflare Pages
project `fernlet-coach`, but only once the repository variable `COACH_SITE_DEPLOY` is `on`.

One-time setup (owner):

1. **Cloudflare token.** Cloudflare dashboard → My Profile → API Tokens → Create Token → Custom
   token. Permission: Account → Cloudflare Pages → Edit. Copy the token. Copy the Account ID from
   the Workers & Pages overview page.
2. **GitHub.** Repository → Settings → Secrets and variables → Actions. Secrets:
   `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`. Variables: `COACH_SITE_DEPLOY` = `on`.
3. **First deploy.** Actions → Coach site → Run workflow, on `main`. It creates the project and
   uploads the folder. Check the `fernlet-coach.pages.dev` address the run prints.
4. **The address.** Cloudflare dashboard → Workers & Pages → `fernlet-coach` → Custom domains →
   Set up a domain → `coach.fernlet.com`. Cloudflare adds the DNS record itself, because
   fernlet.com's DNS is already there.
5. Leave Web Analytics off for the project. It is off unless someone turns it on.

## When the app ships

Change these in one commit:

- Set `RELEASED = True` in `Scripts/coach-site-check.py`, then take "In development · not
  available yet" off every page and the footer, and remove Home's closing block.
- Home: add the App Store link, and allow that one address in the checker's `ALLOWED_OUT`.
- Replace each drawing in `assets/screens/` with a real screenshot and remove its "Drawing of a
  planned screen" caption. Still no people.
- Rewrite "is being built to" sentences on every page as plain present tense, after checking each
  against the shipped app.
- `privacy/`: publish the app's privacy policy. `trainee-data/`: bring it in line with the app.
- `support/`: replace "Can I download Fernlet Coach?" and add the system versions.
- fernlet.com: add the "For coaches" strip on the home page (whistle icon, "Fernlet Coach: build
  plans for the people you train."), linking to `https://coach.fernlet.com/`, and allow that
  address in `pages.yml`'s off-origin check.
