<div align="center">

# Fernlet

**A tamagotchi of yourself.**

An iOS self-care companion where a small creature reflects how you have been treating
yourself — not how optimized you have been. No streaks. No calorie targets. No leaderboards.
No accounts. No server that holds your data.

[fernlet.com](https://fernlet.com) · [Privacy policy](Docs/Privacy-Policy.md) ·
[Verifiability](Docs/Verifiability.md) ·
[Accessibility](ACCESSIBILITY.md)

</div>

---

## What it is

Feed it when you eat, rest it when you sleep, take it outside when you move. The companion reads a
rolling 24-hour window of food, movement, sleep, cycle, journaling and hygiene signals and simply
*looks* how the day has gone — thriving, okay, tired. That is the whole feedback loop. Absence is
met with silence, never a nudge, and every unlock you earn is cumulative and can never be taken
back.

The social half works **only in person**: two phones held within ~25 cm for about a second is the entire
friend handshake. Hearts, recipes and hand-drawn clothing travel device-to-device over a signed,
sealed peer-to-peer mesh. There is no friend server, no follow button and no discovery feed.

**Status:** in active development, pre-App-Store.

**Free and open source, permanently.** Fernlet has no purchase price, no subscription, no in-app
purchases and no ads, and its full source code, including every line of the cryptography, is published
here under the Mozilla Public License 2.0. The artwork has its own terms. These are commitments rather than launch
pricing, and the app's US export-control assessment relies on them.

**The code is open; the name and the artwork are not.** Fernlet™ is a trademark of Michael Bowman Olay.
Forks are welcome under the Mozilla Public License 2.0, but they ship under their own name, icon and artwork. See
[TRADEMARKS.md](TRADEMARKS.md) and the [artwork terms](ARTWORK-LICENSE.md).

**Requires:** iOS 27 or later. iPhone 15 Pro or newer for the full on-device AI features; the 25 cm
handshake needs a phone with precise ranging (U1/UWB), with an on-screen confirm as the fallback.

## Privacy is the architecture, not a policy paragraph

Two independent, mechanically-enforced walls hold the privacy claims up. Both fail CI rather than
ship.

**The S3 wall — sealed data is structurally unreachable.** Period/cycle data, journal text,
Worry Box notes and intimate-activity notes live in encrypted `Private*` stores.
The walled on-device-AI (`AIProviders`) and iCloud-sync (`CloudKitSync`) modules cannot import them:
a forbidden cross-wall `import` is a **compile error**, not a code-review note. Enforced by
[`Scripts/spm-wall-check.sh`](Scripts/spm-wall-check.sh) (building with
`DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`), proven by
[`Scripts/spm-wall-selftest.sh`](Scripts/spm-wall-selftest.sh), backstopped by the
`Tests/FernletTests/S3BoundaryTests` grep-wall, and run in CI by
[`.github/workflows/s3-wall.yml`](.github/workflows/s3-wall.yml).

**The no-tracking wall — an exact allowlist of outbound destinations.** No advertising, attribution
or analytics SDK anywhere, and every network destination is enumerated in
[`Docs/No-Tracking-Wall.md`](Docs/No-Tracking-Wall.md). Adding an endpoint or an SPM dependency
fails `Tests/FernletTests/NoTrackingBoundaryTests` until it is deliberately allowlisted **and** documented
in the same commit. All outbound fetching goes through `WebScrapingKit`'s `EphemeralWebSession` — a
private-tab `URLSession` with no cookie jar, cache, or credential store; `URLSession.shared` is
banned outright in shipping code.

On top of that: the sealed store's key is bound to the Secure Enclave (so sealed data cannot be
lifted out of a device backup), the app lock supports a duress PIN with decoy / silent-wipe /
recovery-lock responses, and local data files are excluded from device backups by default.

Don't take any of it on faith — [`Docs/Verifiability.md`](Docs/Verifiability.md) names the exact
command, test or file behind every guarantee, and there is a standing invitation to point a proxy
at the app and check that the published egress list is the whole list.

## Repository layout

| Path | What lives there |
| --- | --- |
| [`App/Fernlet/`](App/Fernlet) | The app target — composition root, `FernletStore`, and the tab surfaces. |
| [`FernletKit/`](FernletKit) | Local SPM package: 32 modules (domain, persistence, crypto, the sealed `Private*` stores, the walled `AIProviders` + `CloudKitSync`, Fernlet's connection rules and social features on top of `ProximityKit`, UI kits, services). |
| [`bowman-mw/proximitykit`](https://github.com/bowman-mw/proximitykit) | `ProximityKit`, the peer-to-peer subsystem (radios, identity, sealing, the mesh engine), in a repository of its own: FernletKit depends on its tag `0.5.0`, exactly, and its own CI builds and tests it. |
| [`App/FernletWidgets/`](App/FernletWidgets), [`App/FernletShareExtension/`](App/FernletShareExtension) | Widget and recipe-share extension targets. |
| [`Tests/FernletTests/`](Tests/FernletTests), [`Tests/FernletUITests/`](Tests/FernletUITests) | Unit tests (including the grep-walls) and UI tests. |
| [`Site/`](Site) | The whole public web presence — static files only. See [`Site/README.md`](Site/README.md). |
| [`Docs/`](Docs) | The privacy policy, what backs it up, the list of every network destination, and the map data's format and licence. |
| [`Scripts/`](Scripts) | Wall checks, git hooks, doc-coverage scan, release checksum. |

Start with the app's own landing page
([`Fernlet.md`](App/Fernlet/Documentation.docc/Fernlet.md)), then the DocC landing page for
whichever module you are touching (`FernletKit/Sources/<Module>/Documentation.docc/<Module>.md`) —
every type in the codebase carries a `///` doc comment, and
[`Scripts/doc-coverage-scan.py`](Scripts/doc-coverage-scan.py) keeps it that way.

## Build and test

Open and build `Fernlet.xcworkspace`, which holds the app project and the FernletKit package side by
side; the strict build and every CI test line go through it. ProximityKit resolves from its own
repository at the pinned tag; to work on it beside Fernlet, drag a local checkout of it into the
workspace (a local override that is never committed: CI always builds the tag).

```bash
xcodebuild build-for-testing -workspace Fernlet.xcworkspace -scheme Fernlet -destination 'platform=iOS Simulator,name=iPhone 17'
```

```bash
xcodebuild test-without-building -workspace Fernlet.xcworkspace -scheme Fernlet -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:FernletTests
```

A build through `-project App/Fernlet.xcodeproj` (a release archive's container) lands in other
derived data than the workspace's, so run tests through the container you built with.
ProximityKit's own tests run in its repository.

The full suite takes several minutes; run it in batches by suite when iterating.

**`FernletUITests` is pinned to iPhone 17, in portrait, and wants its own invocation.** The
appearance suites freeze a per-screen accessibility-audit baseline
([`UXScreenProbe.auditBaselines`](Tests/FernletUITests/UXScreenProbe.swift)), and those findings are
layout facts — what clips, what is under 44pt. Three things therefore change the result without any
app change, and all three have been mistaken for real regressions:

- **A different device.** iPhone 17 Pro is not the baseline device; run the destination above.
- **A rotated or dark simulator.** Orientation is host state that survives between runs. The suite
  forces portrait now, and fails loudly naming the destination if the window is not 402×874, but a
  simulator booted fresh (light, `large`) is the reliable starting point.
- **A whole-target run.** `performAccessibilityAudit` under-reports, and sometimes returns nothing
  at all, when a great many screens are audited in one `xcodebuild` invocation — measured at fifteen
  screens silent in one whole-`FernletUITests` run. Prefer
  `-only-testing:FernletUITests/ScreenAppearanceUITests` and its sibling probe suites.

Before pushing, install the git hooks once so the wall check runs on wall-relevant pushes:

```bash
Scripts/install-git-hooks.sh
```

## The website

[`Site/`](Site) is the entire public web presence — landing page, privacy policy, support page —
as static HTML/CSS/JS with no build step, no cookies, no analytics and no external requests. It
deploys from `main` via [`.github/workflows/pages.yml`](.github/workflows/pages.yml), to GitHub
Pages or, once the repository variable `FERNLET_SITE_HOST` is `cloudflare`, to Cloudflare Pages,
which also serves the security headers GitHub Pages cannot. [`Site/README.md`](Site/README.md)
covers the setup and the move.

[`CoachSite/`](CoachSite) is the site for Fernlet Coach, the app for coaches that is still being
built. It is published to `coach.fernlet.com` by
[`.github/workflows/coach-site.yml`](.github/workflows/coach-site.yml) under the same rules, with
no script at all; see [`CoachSite/README.md`](CoachSite/README.md).

`Site/privacy/index.html` is a generated copy of [`Docs/Privacy-Policy.md`](Docs/Privacy-Policy.md).
That document is the source of truth, and the same text is pinned in three places — the document,
the in-app view (`App/Fernlet/PrivacyPolicyView.swift`), and the hosted page. They are held in sync by
`Tests/FernletTests/PrivacyPolicyParityTests` and re-checked in the Pages workflow before every deploy.

## Found a privacy hole?

That is the most valuable bug report this project can receive — traffic that is not in the published
egress inventory, a cross-wall data path, anything that contradicts the policy. Email
**fernletapp@gmail.com** with "privacy" in the subject.

## Accessibility

[ACCESSIBILITY.md](ACCESSIBILITY.md) says what Fernlet supports today, how it is checked, which
device checks are still pending, and the known gaps. If something in the app is hard or impossible
to use with VoiceOver, Voice Control, a larger text size or any other accessibility feature, email
**fernletapp@gmail.com** with "accessibility" in the subject, or open an issue.

## License

Everything here is licensed under the [Mozilla Public License 2.0](LICENSE), except:

- **Fernlet's own artwork and sounds**, which have their own [artwork terms](ARTWORK-LICENSE.md).
- **The bundled fonts** in [`FernletKit/Sources/FernletUI/Resources/Fonts/`](FernletKit/Sources/FernletUI/Resources/Fonts), which are under the SIL Open Font
  License 1.1. Each family's copyright notice and license are in
  [`FernletKit/Sources/FernletUI/Resources/Fonts/LICENSES/`](FernletKit/Sources/FernletUI/Resources/Fonts/LICENSES).
  The websites' copies in [`Site/fonts/`](Site/fonts) and [`CoachSite/fonts/`](CoachSite/fonts) are under the same license, with each family's text beside them.
- **The third-party material** listed in [`NOTICE`](NOTICE).

If you ship an app with Fernlet files you changed, you publish those changed files under the same
license. Files you write yourself can have any license you like.

Fernlet was under the Apache License 2.0 until December 2026. Versions published under it stay under it,
artwork included.

Fernlet is a wellness and self-care companion, not a medical device; it does not provide medical
advice, diagnosis, or treatment.
