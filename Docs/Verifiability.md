# Verifiability — how to check Fernlet's privacy claims yourself

**Status:** Standing commitment. This document is the bridge between the promises in
[`Docs/Privacy-Policy.md`](Privacy-Policy.md) (what we say to users) and the machinery in this
repository (what a machine or an outside auditor can actually check). Its companion documents are
[`Docs/No-Tracking-Wall.md`](No-Tracking-Wall.md) (the network-egress wall) and
[`FernletKit/Package.swift`](../FernletKit/Package.swift) (the module graph that is the S3 sealed-data wall).

The premise: **a privacy policy is a claim; this repo is the evidence.** Every guarantee below
names the exact command, test, or file that backs it, so "trust us" can be replaced with
"run this".

> **Publishing status — DONE 2026-08-19/20.** The repository is public at
> <https://github.com/bowman-mw/fernlet> and `fernlet.com` is deployed, with the privacy policy
> live at <https://fernlet.com/privacy/>. Every verification step below is now runnable by anyone;
> nothing here depends on being an insider. (This note previously said the opposite, and stayed
> that way for a day after both steps landed — a trust document that is wrong about its own
> premise is worse than one that says nothing, so re-read it whenever §7 changes.)

---

## 1. What Fernlet guarantees

1. **No server that receives your data, no telemetry, no tracking.** No user data reaches the developer or any
   third party for advertising, attribution, analytics, crash telemetry, or any other form of
   tracking. No server of the developer's receives user data. The one thing the developer hosts for the
   app is a store of encrypted map files at Cloudflare, `maps.fernlet.com`, asked only after
   someone chooses Download maps. It takes requests for files and nothing else. There is no
   account, no install ping, no crash reporter, no "anonymous usage statistics".
   ([`No-Tracking-Wall.md`](No-Tracking-Wall.md) §1)
2. **Every byte that leaves the device is enumerable, and enumerated.** The complete outbound
   surface — six hardcoded hosts, Apple-operated system services the user opts into, URLs the
   user themself supplies, and link-local peer-to-peer — is written down in
   [`No-Tracking-Wall.md`](No-Tracking-Wall.md) §3–§4 and enforced by tests.
3. **Sealed data is structurally unreachable by AI and sync code.** The on-device AI
   (`AIProviders`) and iCloud-sync (`CloudKitSync`) modules cannot import the sealed `Private*`
   stores — a forbidden `import` is a hard build error, not a code-review catch.
4. **The sealed corpus is device-bound at rest.** Every key that can open the sealed
   journal/worry/cycle/intimacy ciphertext is a `ThisDeviceOnly` keychain item (restorable only
   onto the same physical device), and new sealed writes are additionally bound to a per-install
   random ID via AEAD associated data (§4). The two deliberate exceptions — the media key and the
   backup-escrow key — are documented with their reasons in §4.
5. **These promises bind future versions.** Privacy-Policy §13 makes the no-retroactive-use and
   no-collection commitments perpetual; this document plus the CI walls make a quiet violation
   *mechanically loud* (§4, §5); and the governance layer (CODEOWNERS on the wall files, signed
   release tags, required status checks) makes a
   deliberate violation *attributable*.

## 2. How to verify each guarantee

All commands run from the repo root and need Xcode with an iOS simulator. Build once:

```
xcodebuild build-for-testing -workspace Fernlet.xcworkspace -scheme Fernlet \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

Then run any single suite by name:

```
xcodebuild test-without-building -workspace Fernlet.xcworkspace -scheme Fernlet \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:FernletTests/NoTrackingBoundaryTests
```

> **Two things this section got wrong until 2026-08-20, both of which made every command here fail
> to run.** A verification document whose commands do not execute is worse than none — it invites an
> outsider to check the claims and then hands them a command that errors, which reads as evasion.
> Corrected, and worth knowing if you have an old copy:
>
> - **`-project App/Fernlet.xcodeproj` was missing.** The 2026-08-12 repo restructure moved the
>   sources under `App/` and the tests under `Tests/`; there is no `.xcodeproj` at the repo root any
>   more, so a bare `xcodebuild -scheme Fernlet` from the root finds no project. Same invocation
>   shape as `Scripts/spm-wall-check.sh` (since ProximityKit plan step A0.8 the root holds
>   `Fernlet.xcworkspace`, which the commands above and that script name with `-workspace`; a build
>   through `-project App/Fernlet.xcodeproj` lands in other derived data, so run tests through the
>   container you built with, and the build/test pair in `CLAUDE.md`, which is untracked and the
>   owner's, names `-project` until the owner switches it).
> - **`-only-testing:` takes a TEST-TARGET path, not a filesystem path.** The old commands read
>   `-only-testing:Tests/FernletTests/<Suite>`, which mirrors where the file lives on disk.
>   `xcodebuild` wants `<TestTarget>/<Suite>`: the app's unit-test target is named **`FernletTests`**
>   — so it is `-only-testing:FernletTests/<Suite>`. (ProximityKit's own package tests, the
>   `ProximityKitTests` target here from plan step A0.8, run in its own repository since A1.3.)
>   The disk-path form does not error usefully; it matches nothing and the run passes having
>   executed **zero tests**, which is the worst possible failure mode for a verification command.
>   Whatever you run, confirm the `Test case` lines you expected actually appear — never accept the
>   success banner alone.
>
> Suite identifiers are matched **exactly**, with no prefix matching, so a file declaring several
> suites needs each one named. The `-only-testing:` fragments in the table below all assume the
> `xcodebuild test-without-building -workspace … -scheme Fernlet -destination …` prefix above.
>
> **Since 2026-09-06 the zero-tests failure mode is refused mechanically in CI**, not merely warned
> about: every test step in `s3-wall.yml` runs through `Scripts/run-gated-suites.sh`, which writes a
> result bundle and fails the step unless `xcresulttool`'s `totalTestCount` reaches the step's floor
> (1 for the older single-wall steps; a MEASURED count for the mesh batteries, the crypto goldens
> and every wall line added since 2026-09-24), and
> `CIGateSelectorBoundaryTests` pins every named suite to a declared type. Since ProximityKit plan
> step A0.8 the script also reads the bundle's tests tree and fails the step when any suite it named
> ran no test case, so a suite that matched nothing cannot hide behind the rest of its line's total.
> Use the same script locally — after `Scripts/spm-wall-check.sh` has built through
> the same workspace, `Scripts/run-gated-suites.sh check 1 NoTrackingBoundaryTests` — and it will
> refuse the green banner over nothing for you too.
>
> The floor has a second half: a test run that **restarts** re-runs suites, so the bundle's
> `totalTestCount` counts cells twice and a floor it clears proves nothing. The script refuses a
> run whose output carries `Restarting after unexpected exit, crash, or test timeout`, and since
> P10 item 5 that refusal is itself proved on the LIVE branch rather than only at its
> `--check-log` seam: `Scripts/run-gated-suites-selftest.sh` runs the real script with
> `xcodebuild` and `xcrun` stubbed on `PATH` — a green-looking run, a count above the floor —
> and asserts the exit code with the restart line present and absent, on both code paths, and
> (since plan step A0.8) that the script runs through the workspace and refuses a named suite that
> ran no test case. It needs no Simulator and runs beside `spm-wall-selftest.sh` on CI's
> enforcement step.

| Claim | Verification |
|---|---|
| No tracking SDK, no unlisted network destination, no package dependency beyond CryptoSwift (from Fernlet's fork at exactly `1.10.0-fernlet.2`, upstream 1.10.0 with only `Package.swift`'s iOS floor raised: `git diff 1.10.0 1.10.0-fernlet.2` in `https://github.com/bowman-mw/CryptoSwift` shows that line and the comment marking it as altered) and ProximityKit (Fernlet's own peer-to-peer subsystem, from its own repository since ProximityKit plan step A1.3, at exactly `0.1.1`, whose CI holds it to the same no-tracking rules), private-tab-only fetching, clean privacy manifests | `xcodebuild test-without-building -workspace Fernlet.xcworkspace -scheme Fernlet -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:FernletTests/NoTrackingBoundaryTests` — eleven independent scans, with planted-violation fixtures proving the scans themselves work (this row said eight until 2026-09-24; the two local-link scans and the retired-radio scan had joined since). What each test forbids is tabled in [`No-Tracking-Wall.md`](No-Tracking-Wall.md) §2. The Open Food Facts barcode lookup's consent gate — no request is even built without the web-nutrition-lookup consent — is pinned separately by `-only-testing:FernletTests/OpenFoodFactsLookupTests`. |
| AI/sync modules structurally cannot reach sealed stores | `Scripts/spm-wall-check.sh` (the enforcement build), and `Scripts/spm-wall-selftest.sh` — the negative test: it *plants* a forbidden `import PrivateHealthStore` inside the walled `AIProviders`, asserts the build fails, reverts, and re-confirms the clean tree passes. Plus the grep half: `-only-testing:FernletTests/S3BoundaryTests` (which holds CloudKitSync to no ProximityKit import); ProximityKit's half of the proximity↔cloud pair, that its code names no CloudKit, is its own repository's `ProximityPlatformNeutralityTests` (W1, run by its CI on every lane since ProximityKit plan step A1.3). |
| ProximityKit, the in-person subsystem, builds for native macOS as well as iOS, and holds no platform policy: every platform fact comes from its host (ProximityKit plan step A0.6); the Fernlet modules a Mac host needs build for native macOS too | ProximityKit's own repository's CI (since ProximityKit plan step A1.3): `swift build`/`swift test` and `xcodebuild test` on macOS and `xcodebuild test` on an iOS simulator, each strict, and its package test `ProximityPlatformNeutralityTests` (its imports held to a neutral baseline and its two guarded mechanism seams, no device-name read, platform directory or default for a host fact at all, and its channel-ready doors asking their host for ranging). Here: `Scripts/macos-build-check.sh` (the Mac-ready set, FernletFoundation, FernletCrypto and FernletDomainModel, built for `generic/platform=macOS` with warnings as errors, then checked for native macOS products, since that destination also matches Mac Catalyst), and `Scripts/macos-build-selftest.sh` — the negative test: it *plants* an `import UIKit` inside FernletFoundation, asserts the macOS build fails on it (native macOS has no UIKit; an iOS or Mac Catalyst build would pass), removes it, and re-confirms the clean tree passes; and `-only-testing:FernletTests/ProximityPlatformBoundaryTests` (Fernlet's own channel-ready door asking its host for ranging, and the macOS build pinned to run in CI and on pre-push). |
| The complete egress inventory is accurate | Read [`No-Tracking-Wall.md`](No-Tracking-Wall.md) §3 (hardcoded-host allowlist — the test fails on both an unlisted host AND a stale listed one) and §4 (Apple services, user-supplied URLs, link-local mesh). Then grep the tree yourself: every HTTP client must live in one of the four pinned files (three fetchers and the session factory they share), each held to its own exact host set, so there is very little to read. |
| Key custody: every sealed-data key is device-bound; only the two sanctioned exceptions exist | `-only-testing:FernletTests/KeyCustodyBoundaryTests` — writes through each production key store and reads the keychain row's actual `kSecAttrAccessible` / `kSecAttrSynchronizable` attributes back, then greps shipping code (ProximityKit's own through its repository's `ProximitySourceWallTests`, which holds it to no synchronizable row and no non-`ThisDeviceOnly` class at all) so `synchronizable: true` and any non-`ThisDeviceOnly` accessibility class appear only at the sanctioned sites. |
| The at-rest crypto formats cannot drift silently | `-only-testing:FernletTests/FernletLockCryptoTests` (scrypt/verifier/wrap primitives + known-answer vectors pinning all four sealed-column HKDF labels), `-only-testing:FernletTests/ColumnCryptoDeviceBindingTests` (device-bound format **v3** — the round trip, the cross-install refusal, and, since the crypto standardization round's Phase 3, the two retired generations pinned as *refusals by name* rather than as compatibility: every "still opens" assertion there is now an inverted "is refused" one, and the fail-open write is pinned CLOSED), `-only-testing:FernletTests/SealedBackupFormatPinTests` (pins record format **v1 and v2**: both escrow HKDF derivations — the legacy static one and the per-generation-salted one — plus the sealed-backup AAD v2 byte layout, which v2 leaves unchanged, all pinned end-to-end, including that a v1 and a v2 record both open on one identity. It also pins **every payload type's raw value** and round-trips all four on v2 — the raw value keys the CloudKit record name *and* is bound into the AAD, so a rename would orphan existing backups; a relabelled chunk is proved unopenable as another payload). |
| Nothing read from HealthKit reaches iCloud sync — not the synced day rows, not the blob, not the stored scores — while this device keeps working from a device-local, backup-excluded cache (owner decision 2026-09-23; App Review 5.1.3(ii)) | `-only-testing:FernletTests/HealthKitCloudBoundaryTests` — every stored field of the health-bearing types is classified (a field added later fails until someone decides whether it is HealthKit's), and sentinel values planted in every HealthKit field are checked absent from the JSON a synced row or blob would carry, while what the user typed survives. `-only-testing:FernletTests/DeviceHealthResidueStoreTests` (the cache directory is excluded from device backup; clearing it removes the file, the learned maximum heart rate with it) and `-only-testing:FernletTests/HealthImportedBodyProfileTests` (an age/sex/height/weight import never reaches the synced settings). The one Health-derived file this does not cover is stated in §5. |
| Fernlet writes to Apple Health only while its own switches are on | `-only-testing:FernletTests/HealthKitWriteGateTests` — every write kind against each closed switch, through the real service over a recording seam, with positive controls, a mixed batch refused whole, the ungated removal of Fernlet's own samples, and a source scan proving no third door into HealthKit exists; `-only-testing:FernletTests/WorkoutHealthAccessOfferTests` (the first-workout ask happens once, never after a decline or an explicit off, and never re-enables sharing silently). |
| Core Memory never holds journal text | `-only-testing:FernletTests/JournalMemoryCaptureTests` — with AI off (or unavailable, or failing) only the mood token is stored; verbatim, prefix, padded-excerpt, re-cased, diagnostic, refusal and runaway summaries are refused; and the persisted blob is decoded to show it carries the emotion or an accepted summary, never the entry. |
| Tier-2 behavioral memories never reach iCloud, in any form (owner decision 2026-09-23) | `-only-testing:FernletTests/TierTwoDeviceLocalTests` (decodes the bytes written to the mirrored record and to the day-blob file; checks the sidecar's backup exclusion) and `-only-testing:FernletTests/SensitiveNotesRetirementTests` (the retired "sensitive notes" backup uploads nothing and restores nothing, and a surviving iCloud copy is deleted). |
| No AI day summary is written, shown, synced or exported (retired 2026-12-12; the day review's line is plain text worked out when shown), and what older builds left is cleared | `-only-testing:FernletTests/RetiredDaySummaryTests` — a planted sentinel summary is cleared from the loaded rows and from the rewritten blob, not adopted from a synced one, and absent from the data export; the folder older builds used is removed after launch and by "Delete everything". `-only-testing:FernletTests/LaunchDayScoreBackfillTests` pins that the launch pipeline asks the model for the companion thought only. `-only-testing:FernletTests/HealthKitCloudBoundaryTests` classifies `daySummaryText` among the stripped score fields. |
| Your companion's feelings are never saved, synced, exported or sent to friends, and the widget never carries a body-signal, heart or petting feeling | `-only-testing:FernletTests/CompanionEmotionPrivacyTests` (the emotion type is not `Codable`, so no persisted or synced model can hold one; a reviewed allowlist names every file that may mention it; the friend payload and the stored day score are pinned unchanged) and `-only-testing:FernletTests/CompanionEmotionPresentationTests` (the published widget timeline carries only the six publishable tokens) |
| Observe the app's actual traffic (no source trust required) | Run the app in a simulator behind an intercepting proxy (e.g. mitmproxy: `mitmproxy --mode local`, or set the Mac's system proxy and trust the mitm CA in the simulator). You should see: nothing at install, nothing at launch, nothing during normal logging. Traffic appears **only** when you invoke a feature that names its egress: the off-by-default packaged-food lookup (one request to `html.duckduckgo.com`), a barcode lookup you tap on the scanner's not-found screen behind the same consent (one request to `world.openfoodfacts.org`), a recipe/product URL you pasted, the one-time GET for a saved recipe's own picture on first open of its detail page (to the image host the recipe page itself named via JSON-LD/`og:image` — often a third-party CDN, not the pasted URL's host), the `SFSafariViewController` connection pre-warm to a saved recipe's source host when its detail or notes sheet appears (a DNS lookup + TLS handshake only, no HTTP request), or Apple's own CloudKit/WeatherKit endpoints when you enabled those features (and Apple's Messages traffic when you send a card from Fernlet's iMessage app — sent by Messages, not by Fernlet's process). The complete expected-traffic inventory is [`No-Tracking-Wall.md`](No-Tracking-Wall.md) §3–§4 — judge any capture against that list, not this summary. Note Apple system services (APNs, App Store, CloudKit) use certificate pinning and will not decrypt — but their *hosts* are visible and are Apple's, not ours. |
| Release binaries correspond to the source | Byte-exact reproduction of an App Store build is not possible on iOS (Apple re-signs, re-encrypts, and may recompile bitcode-free binaries server-side; see §5). The honest substitute: every release is an annotated **signed git tag**, `Scripts/release-checksum.sh` publishes SHA-256 checksums of the exact archived products for that tag, and anyone can build the same tag themselves and diff behavior — plus sideload their own build; nothing in the app depends on being the App Store copy. |

## 3. Standing invitation: independent traffic audit

**We invite — at any time, without notice or permission — anyone to intercept, record, and
publish Fernlet's complete network traffic.** Security researchers, journalists, or a user with
an afternoon and mitmproxy: instrument the app, use every feature, and publish everything you
find, favorable or not.

- No terms of service restrict analyzing Fernlet's own traffic; this invitation is the opposite
  of a gag.
- Report findings to **fernletapp@gmail.com** (or a public issue once the repo is public). A
  finding that contradicts §1 is a release-blocking bug, treated with the same severity as data
  loss.
- The falsifiable claim on record: **apart from the enumerated egress in
  [`No-Tracking-Wall.md`](No-Tracking-Wall.md) §3–§4, the app makes no network requests.** If you
  observe one, we are wrong somewhere, and we want the capture.

## 4. Device binding — what it does, and what a future "make it shareable" must visibly do

The sealed corpus (journal narratives, Worry Box notes, cycle narratives, intimacy logs) is
protected by keys that never leave the device:

- **Already bound (attribute-verified by `KeyCustodyBoundaryTests`):** every lock keychain item
  including the wrapped content key, in whichever custody state it exists
  (`WhenUnlockedThisDeviceOnly`), the biometric content-key
  copy (`WhenPasscodeSetThisDeviceOnly` + `.biometryCurrentSet`), the no-lock device journal and
  worry keys, the pending-narrative buffer key, the proximity identity private keys, heart-drop
  prekeys and sidecar key, and the HealthKit/moderation/preferences ancillaries (all
  `…ThisDeviceOnly`, non-synchronizable). Column keys are never stored at all — they are derived
  per call via HKDF-SHA256 from the content key, and those derivations are pinned by
  known-answer tests.
- **Bound further by this change:** sealed-column writes carry the column purpose plus a
  per-install random ID as AEAD associated data (format **v3**, version-byte-prefixed), so the
  ciphertext itself — not just its keys — refuses to open on any other install. **There is no
  fallback left, and no progressive rebinding**: the crypto standardization round's Phase 3 deleted
  both lower rungs — the unprefixed no-AAD blob and the v2 binding-only blob (owner decision D2) —
  together with the migrator that converted through them, so v3 is the only format on the read side
  and the write side alike. Bytes in either retired generation are refused by name
  (`SealedColumnOpenError.retiredFormat(_:)`, which says WHICH generation the marker reports) and
  the writer fails closed rather than degrading to an unbound blob when no binding ID exists
  (`SealedColumnStrictSealError.bindingUnavailable`) — the sealed save can now FAIL where it used to
  succeed in the wrong format, which is the accepted cost of making a format-census zero a latch
  rather than a moment.
- **Hard-bound to the Secure Enclave (§6.1, done):** where a Secure Enclave is present, the lock
  content key is wrapped under a non-exportable enclave-resident key **and the scrypt-wrapped
  copy is deleted** — after, and only after, a freshly re-read enclave wrap is proven to unwrap
  to exactly that key (keep-old-until-verified; every failure path keeps the scrypt item, and
  SE-less hardware keeps it forever). Custody is therefore a two-state machine discriminated by
  the presence of `com.fernlet.lock.wrappedContentKey`: **present** = legacy (scrypt
  authoritative), **absent** = hard-bound (the enclave wrap is the only recoverable copy). The
  passcode still gates entry through the unchanged salt + verifier; what changes is that
  possessing the passcode is no longer *sufficient* — the enclave must also be present. A fresh
  install on enclave hardware is born hard-bound at setup; an existing install flips on its first
  unlock under this build.
- **The two deliberate exceptions**, each of which exists to serve the user, not the developer:
  the **friend-wall media key** (`AfterFirstUnlock`, non-sync) rides the encrypted device backup so
  friends' shared photos survive onto a replacement phone — that is permanent, and it is now the
  *only* media key with that property; the **backup-escrow key** is the *only* synchronizable sealed-data key
  (iCloud Keychain E2EE) because cross-device restore of the opt-in sealed backup is its entire
  purpose. One key outside this list also syncs, because it seals nothing: the key a paired coach
  knows your phone by (`com.fernlet.coach-key`, off in shipping builds) follows you to a new phone,
  and its keychain item says nothing about the coach.
- **Bound by the Phase-5 media-key split (§6.3 item 3, done):** the user's OWN photos — meal,
  recipe and gym-progress bytes plus the sealed progress index — moved to a second keychain row
  (`…ownContentKey`) that is re-bound in place to `AfterFirstUnlockThisDeviceOnly` once, and only
  once, two conditions hold: the eager re-seal pass has proven no own file is still under the
  pre-split key, AND the user has a sanctioned cross-device route — the own-photo escrow backup
  having actually COMMITTED a copy (`OwnPhotoEscrowCommitLedger`, not merely the preference being
  switched on), or an explicit recorded consent that these photos will not restore to a new phone. The
  flip is an in-place `SecItemUpdate` — a delete-then-add re-store would open a window in which no
  own-photos key exists at all — and it never changes the key material, so no photo is stranded by
  it. Afterwards the own read paths drop their pre-split dual-open fallback, which is what makes the
  binding mean anything. Pinned by `KeyCustodyBoundaryTests.ownPhotoKeyBindsToThisDeviceOnceItsGateIsSatisfied`
  and `Tests/FernletTests/OwnPhotoKeyBindingTests`. Honest limit: an encrypted device backup taken while
  the row was still backup-restorable already carries the old key, so the binding protects backups
  taken *after* the flip, and a user who takes neither route keeps the old, backup-restorable
  custody rather than being bound without a recovery path.
- **Born bound (2026-09-30):** the pending session-photo key (`…pendingContentKey`), which seals
  friend-session photos only until the person chooses them, is minted
  `AfterFirstUnlockThisDeviceOnly` from its first mint, and its corpus directory is excluded from
  the device backup (§6 item 3's update). Pinned by
  `KeyCustodyBoundaryTests.pendingSessionPhotoKeyIsDeviceBoundAtMint`.

- **Destroyed on the duress WIPE (Phase 7):** every key listed above that this device holds for the
  sealed corpus — the salt/verifier pair, the scrypt-wrapped and enclave-wrapped content keys, **the
  Secure-Enclave key itself**, **the biometric bypass copy** (the one that would otherwise let a
  coercer walk around the wipe with Face ID), the duress and recovery rows, and the journal /
  Worry Box device fallback keys, **and the private-media keys under `com.fernlet.private-media`**
  (the own-photo key that seals progress/body photos, meal and recipe photos and the sealed progress
  index, the pending session-photo key, plus the friend-wall key) — is deleted synchronously when the duress PIN is entered on a
  device configured for `DuressMode.silentWipe`. The media sweep is a Phase-7 review fix and it is
  load-bearing to the sentence: those photos are sealed under a key the app lock never holds and the
  ordinary delete funnel deliberately keeps, so before it the "no surviving key" claim was false for
  the body-photo corpus until the asynchronous purge caught up. That is the whole of the sub-second
  crypto-erase:
  what remains on disk, in a sealed iCloud backup, or in a heart-drop dead-drop is ciphertext with
  no surviving key anywhere. A throwaway empty lock is re-minted under the same PIN afterwards, so
  the device is a normal, empty install rather than an obvious one. This is the ONE seam that
  destroys `com.fernlet.lock` — "Delete everything" still keeps it (see
  [`PrivacyWipeCoverageTests`](../Tests/FernletTests/PrivacyWipeCoverageTests.swift)) and cannot reach this path.

- **The recovery blob's second dependency, and how it is policed (Phase 7 review fix):** the blob is
  sealed with THIS device's long-term X25519 key-agreement key mixed into the key derivation and the
  AEAD's additional data, and the custodian opens it with the live, ceremony-proven sender key — so
  the enrollment dies the moment this device's proximity identity rotates, which an ordinary
  "Delete everything" does while deliberately keeping the app lock and the enrollment rows. The
  enrollment therefore records the owner's key-agreement public key beside the custodian's, and
  `DuressRecoveryCoordinator.reconcileEnrollmentWithLocalIdentity()` (run at launch and in-line from
  the delete funnel) retires an enrollment whose owner key no longer matches, rewriting an armed
  `.recoveryLock` to the non-destructive `.decoy`. A row-presence check could not see this: it
  proves three rows exist, not that they can still be turned back into a key. The same distinction
  drives the superseded-blob mark — a device that sets up a new app lock after a recovery-lock fired
  keeps the blob (it is the only route back to the pre-lock corpus) but may not re-arm
  `.recoveryLock` over it, because the blob now seals a key the lock no longer uses.

- **Destroyed on the duress RECOVERY-LOCK (Phase 7):** the same local keys as the wipe — salt/verifier, both wrapped content keys, **the Secure-Enclave key**, **the biometric bypass**, the biometric-enabled flag and the duress rows — with two deliberate survivors. The recovery blob and the enrolled custodian's public keys stay, because they are the entire point: the corpus is not erased, it is locked out of reach of this phone and recoverable in person from the user's own second device. And the journal / Worry Box device fallback keys stay, because nothing in the recovery blob can give them back — destroying them would be unrecoverable loss on the one response built to be recoverable, and the rows they seal were never protected by the app lock in the first place. The return ceremony ends at `reestablishLocalUnlock`, which verifies the recovered key against a device-local, domain-separated digest of the key the blob seals and REFUSES anything else, so a wrong answer is a named error rather than a silent, permanent re-lock around bytes that open nothing.

**What this buys, concretely:** a bulk copy of the app's files plus a keychain dump is
cryptographically worthless off the device — on enclave hardware, *even with the passcode*, which
is what kills off-device PIN brute force (a 4-digit PIN through scrypt is ~10⁴ tries). And a future app version that wanted to make sealed
data shareable or cloud-syncable could not do it with a quiet schema flag — it would have to add
new key custody (fails `KeyCustodyBoundaryTests`' exact-set attribute and grep pins), change the
at-rest format (fails the known-answer and format-pin tests), and ship an explicit re-encryption
migration — a loud, reviewable diff across CODEOWNERS-protected files, in a public repo, under a
signed tag.

## 5. Honest limits — what none of this can promise

Aligned with [`No-Tracking-Wall.md`](No-Tracking-Wall.md) §6; stated here without varnish:

- **Nothing can stop a future version from exfiltrating what the *user* can see.** Any build
  running while the user unlocks holds plaintext in memory; the display path is always a
  potential exfil path. What device/SE binding actually buys is narrower and real: bulk theft of
  the at-rest corpus becomes worthless off-device, and a "make it shareable" change must be a
  loud diff (§4). The standing defenses against a quiet-exfil future version are structural, not
  cryptographic: the S3 wall, the no-tracking allowlist, the open-source diff, CODEOWNERS +
  signed tags, and App Store review.
- **A malicious fork or a determined insider can delete the walls.** The walls protect this
  repository against accidental regression and make deliberate regression legible — a visible,
  attributable deletion — not impossible.
- **`ThisDeviceOnly` is an OS promise, not physics.** A jailbroken or forensically imaged device
  with the device passcode can yield those keychain items. Only Secure Enclave non-exportability
  makes the stronger claim that the key never exists in extractable form — which is what the
  hard binding in §4 now buys on enclave hardware, and it comes with the three costs below.
- **The hard binding costs a real recovery path: a same-device restore from an encrypted iOS
  backup can no longer unlock sealed data with the passcode.** `ThisDeviceOnly` keychain items
  restore to the *same* device, but Secure Enclave keys never restore anywhere — so an "Erase All
  Content and Settings", a Secure-Enclave reset, or a restore onto replacement hardware destroys
  the content key permanently. Escrow-backed payloads (cycle narratives, journal narratives,
  intimacy logs, each behind its own opt-in toggle) survive via the sealed iCloud backup; the
  Tier-2 sensitive memories deliberately do not (owner decision 2026-09-23) — they are re-derived
  from the day history; **the Worry Box does not and is accepted to die on an Erase All** — "let it
  go" notes are deliberately device-only. When this happens the app says so: a correct passcode surfaces
  "Sealed data can no longer be opened on this device. Reset app lock to continue." rather than
  silently failing to decrypt — and the reset it names is reachable from that very screen (the
  unlock overlay grows its own card for this state, because a correct passcode never trips the
  failed-attempt ladder that the app's other reset button hangs off). Three narrower properties
  keep that message honest. A keychain that merely *would not answer* — the device auto-locked
  during the scrypt derive, protected data unavailable — is a **different, retryable** error that
  never mentions reset; only a provably absent or provably rejecting enclave key is terminal. The
  two surfaces that never receive the content key (the progress-photo strip, which seals under its
  own intact key, and Settings → App lock) still open on the verifier match, so the terminal state
  degrades non-hub entry to a passcode check rather than bricking it. And while biometrics are
  enabled the bypass copy below is a real recovery path: Face ID re-establishes the enclave wrap
  from it, so the app offers that repair *before* it offers the destructive reset.
- **With biometrics enabled, the strongest form of the claim does not hold.** Face ID / Touch ID
  unlock keeps a second copy of the raw content key in its own keychain item
  (`WhenPasscodeSetThisDeviceOnly` + `.biometryCurrentSet`) rather than inside the enclave. It
  never leaves the device, iOS invalidates it when enrollment changes, and `reset()` destroys it —
  but while it exists the content key lives behind a data-protection ACL, not enclave
  non-exportability. **"The key never exists in extractable form except behind the Secure
  Enclave" is exactly true only with biometrics off.** Routing that copy through the enclave too
  is a tracked follow-up, not done here. The same copy is also, honestly, a **recovery path**: if
  the enclave key dies while biometrics are on, a Face ID unlock still opens the corpus and
  re-establishes the wrap, so a hard-bound install is not unconditionally lost — it is lost when
  the enclave key dies *and* no bypass copy exists. The enclave never yields to it, though: an
  openable enclave wrap outranks the bypass, and a bypass whose bytes the enclave contradicts is
  deleted rather than honored (nothing unauthenticated may overwrite the authoritative wrap).
- **The hard binding is an off-device guarantee, not an on-device one.** The enclave key is gated
  on device unlock, not on the app passcode, so a forensic attacker working on the *unlocked
  device itself* can ask the enclave to unwrap the content key without knowing the app PIN. For a
  4-digit PIN that barrier was already worth ~nothing (10⁴ scrypt attempts); for an alphanumeric
  app password it was real, and this trade removes it. Restoring it means SE-wrapping the
  scrypt-sealed blob instead of the raw key (unlock would then need the enclave AND the passcode)
  — recorded as an open owner sub-decision, not silently chosen.
- **Device-binding your own photos costs you those photos on a phone swap, and it only protects
  backups taken after the flip.** Once the own-photos key is bound (§6.3 item 3), meal, recipe and
  gym-progress photos do not restore from a device backup onto a new or erased phone — the opt-in
  own-photo escrow backup is the only route that brings them back, which is why binding requires
  either that backup or an explicit confirmation that says so. And because an encrypted device
  backup taken *before* the flip already contains the loose key, binding cannot retroactively
  protect a copy someone already has. Until a user takes one of those two routes their own photos
  stay under the pre-5c, backup-restorable custody: the hardening is opt-in because its cost is
  theirs to accept. The new phone *is* covered: the escrow route's per-corpus no-clobber gate asks
  two questions, not one — is this corpus empty, **and** does it hold nothing this install can open
  — so a device that got the sealed photo files back from a device backup without the bound key
  restores from the escrow copy instead of reading those dead bytes as "this corpus is in use".
  The stranded files are never deleted to achieve that (the same "opens under no key" bucket also
  covers truncated files and the meal corpus's legitimate pre-sealing plaintext, which the read
  path still returns); the restore simply writes the real photos back over their own ids. Pinned by
  `SealedPhotoBackupTests.aCorpusOfUnopenableBytesIsRestoredIntoRatherThanReadAsInUse` and
  `legacyPlaintextIsNotMistakenForStrandedBytes`.
- **Binding follows a COMMITTED backup, never a switch.** The gate's second half is not "the
  encrypted photo backup preference is on" — a preference records intent, and a user who flips it
  while offline, signed out of iCloud, or over quota would otherwise have the device-backup route
  taken away, irreversibly, without the replacement ever having been built. It is
  `OwnPhotoEscrowCommitLedger`: a manifest write actually reached iCloud for every corpus that holds
  photos (vacuously true for a device with no own photos, which has nothing to strand). Enabling the
  backup reports failure when that did not happen, so the preference does not persist either, and
  the failure is shown in Privacy & Data with a Retry rather than swallowed. Pinned by
  `SealedPhotoBackupTests.enablingReportsFailureWhenNothingReachedICloud`.
- **The escrow-sealed iCloud backup is, by design, exactly as strong as the user's Apple
  account.** It is openable on any device holding the user's iCloud Keychain — it can never be
  bound tighter without destroying its purpose. The per-generation-salt hardening (§6.4, done)
  **bounds** a compromise to one generation per derived key; it does not eliminate it — the escrow
  private key still derives every generation's key, one at a time. Records written before that
  change (format v1) remain openable under the single static derivation, by design: re-keying them
  is impossible without the plaintext, and they are replaced by their next re-seal.
- **"Nothing read from HealthKit is stored in iCloud" covers the readings, not what is computed from
  them.** Sync and the encrypted backup never carry a HealthKit value (§2); the two device-local
  files that hold them — the residue cache that keeps this device scoring, and the opt-in
  body-tension estimate's 60-day history in `StressLocalState.json` — are excluded from device
  backups (the latter re-flagged after every atomic write,
  `StressEngineTests.serviceSidecarIsExcludedFromDeviceBackupAfterEveryWrite`). A device backup taken
  by an earlier build may still hold the body-tension file. What the app *computes* from the
  readings — the wellbeing score and its components, the companion state, the coins for an active
  day — does sync, by design.
- **iOS builds are not byte-exactly reproducible** (§2, last row). Checksums + signed tags are a
  self-build baseline and an attribution trail, not a store-binary proof.
- **Apple frameworks are trusted, not audited.** CloudKit, WeatherKit, APNs, and the OS itself
  make traffic we neither see nor control.
- **The tests are lexical and attribute-level, not semantic.** They read source text and keychain
  attributes; they do not prove the absence of a sufficiently indirect construction. The
  HTTP-client pin and the S3 compiler wall are the structural answers to the realistic versions
  of that.
- **Screen-capture friction exists and is only friction.** The Private-tab surfaces (the hub and
  the five sensitive sheets) draw an opaque cover while the screen is being recorded or mirrored
  and while the scene is inactive (app-switcher snapshots), and react to a screenshot with a brief
  blur and a once-per-session nudge (`captureProtected(surface:)`). None of that prevents a screenshot — the image
  already exists in Photos when the reaction fires — or a photograph of the screen, and it is
  aimed at the user's own impulsive self-sharing, never at an attacker. It does not belong in
  §1's guarantee list and must never be cited as if it protected the sealed corpus.

## 6. Further hardening awaiting an owner decision

Each one trades away a recovery path or a documented product decision, so each is recorded here
and decided consciously rather than by drift. Items marked **DONE** were subsequently decided and
shipped; the rest are still open.

1. **Hard SE-binding of the lock content key — DONE (2026-08-10, security-hardening Phase 4).**
   The scrypt-wrapped legacy item is deleted once the Secure-Enclave wrap verifies. Gain
   (realized): the sealed corpus plus a full keychain dump are useless off-device *even with the
   passcode* — kills off-device PIN brute force (a 4-digit PIN through scrypt is ~10⁴ tries) and
   forces any future sharing feature into an explicit decrypt-and-re-export migration. Cost
   (accepted): "Erase All Content and Settings" or any Secure Enclave reset destroys the SE key,
   so a same-device restore from an encrypted backup can no longer unlock sealed data with the
   passcode (before this change it could — `ThisDeviceOnly` items restore to the *same* device).
   Escrow-backed payloads survive; sealed types not covered by the backup are lost, and the app
   says so explicitly (§5) instead of failing silently. How the transition avoids destroying data:
   the deletion is **keep-old-until-verified** — the scrypt item goes only after a freshly re-read
   enclave wrap has been proven to unwrap to exactly the authoritative key, and no error path ever
   deletes. Two residuals stay open and are stated in §5: the biometric-bypass copy of the key is
   not enclave-wrapped, and the enclave key is device-unlock gated rather than app-PIN gated, so
   the guarantee is off-device rather than on-device.
   **The bypass residual is narrowed, not closed, by Phase 7 (duress).** Both destructive duress
   responses delete the `.biometricBypass` row and the Secure-Enclave key outright (§4), so the
   copy of the content key that sits behind Face ID rather than inside the enclave — the copy a
   coercer could use with no PIN at all — does not survive a duress WIPE or a duress RECOVERY-LOCK.
   In the non-destructive DECOY it *does* survive, by design (nothing is destroyed there), and the
   defense is behavioural instead: `isBiometricUnlockAvailable` and the fail-closed guard inside
   `unlockWithBiometrics` both AND in `!isDuressSessionActive`, and that flag deliberately survives
   a re-lock, so biometrics stay suppressed for the whole duress session. Both halves —
   PIN-before-biometrics and the duress flag — must hold for that to be safe; neither alone is
   sufficient. Four properties keep the terminal state from
   being worse than the trade it was approved as, and each is pinned by a test in
   `Tests/FernletTests/SecureEnclaveWrapTests`: the reset the error prescribes is reachable from the
   unlock overlay itself; a transient keychain read failure is a separate retryable error that
   never advises a reset; the two scopes that never receive the content key still unlock on the
   verifier match (so Settings → App lock cannot be bricked); and while a biometric bypass copy
   survives, the repair is offered before the destruction — with the enclave, never the bypass, as
   the authority on what the key is.
   **Precondition partly satisfied (2026-08-10, security-hardening Phase 3):** journal narratives
   and intimacy logs are now first-class sealed-backup payload types (`journalNarratives`,
   `intimacyLogs`, launched directly on record format v2), each behind its own opt-in toggle, so
   they survive a device reset for any user who enables them. **This REVERSES the earlier
   "intimacy is not part of any sealed backup" decision** — recorded here
   rather than left to drift.
   Two gaps remain, both deliberate and both narrowing what #1 may promise:
   the **Worry Box stays out by design** ("let it go" notes are device-only and are accepted to die
   on a device reset), and **no-lock installs were uncovered** — the backup paged the lock content
   key, which was nil when no lock was configured. **That second gap is CLOSED (period-data design
   2026-09-30):** every install now has the Private tab's content key K, held in device custody
   (Secure-Enclave-wrapped where an enclave exists) when there is no passcode and opened by a
   deliberate tap, and every backup reads K through one provider — so the journal, period and
   intimacy backups work in both passcode modes. After an app-lock reset every restore waits for
   Privacy & Data's device-owner-checked "Restore" (Q14), and all three backups moved to v2 (period
   design unit 5; journal and intimacy Sealed backup v2 design 2026-09-30, units B1–B3) — an
   id-keyed merge restore gated by a persisted "restore resolved" marker, and an export that
   replaces only the set this install last wrote or merged (a compare-and-swap on a writer tag
   sealed inside the head), with every chunk decrypted and sealed before the first save.
   §6.2 below is a separate
   decision that stands as it was.
   A third, narrower gap found in the P3 review — **journal rows sealed under the device journal
   key** (written while Private was closed, or before any key existed) that the export could not
   open, so it refused rather than ship a partial set — **is CLOSED (unit B3, 2026-10-01):** the
   journal export reads every entry under the hub key OR the device key (read without minting), so
   such an entry is backed up as it is at the next Private visit, whether or not the fold has run;
   and the journal restore is a merge, so device-key entries that survived an erase-and-restore no
   longer block it. What remains is the Worry Box (by design) and an entry no key on this iPhone
   opens, which pauses the backup and is named in Privacy & Data with an explicit "Remove them".
2. **The same hard-binding decision for the no-lock device journal/worry keys.** SE-wrapping them
   removes the erase-and-restore-same-device recovery those users currently have — and no-lock
   users are the least likely to have sealed backup enabled.
3. **Device-binding the media key — DONE (2026-08-11, security-hardening Phase 5).** (`ThisDeviceOnly`
   for the user's OWN photos; the friend wall deliberately keeps the old custody.) Directly reverses
   the documented product decision in `PrivateMediaKeyStore.swift` for own photos: they no longer
   survive a device-backup restore onto a new phone. Middle path worth pricing: bind the key AND
   add a deliberate export/import ceremony (or fold photos into the escrow-sealed backup) as the
   sanctioned cross-device route. Note: the "harden the photo store before gym progress pics"
   follow-up is gated on this decision.
   **STEP 5a (2026-08-11): custody is split, binding is not yet flipped.**
   The middle path above was chosen. There are now TWO media keys under one keychain service: the
   friend photo wall keeps the original backup-restorable row (`…contentKey`, `AfterFirstUnlock`,
   non-sync — that product decision is unchanged and permanent, because the wall's whole value is
   surviving onto a replacement phone), while the user's OWN photos — meal, recipe, gym-progress
   bytes and the sealed progress index — moved to a new `…ownContentKey` row. The own row is still
   minted `AfterFirstUnlock` today, so **nothing about restore-ability has changed yet**; what has
   changed is that binding is now a one-line policy flip
   (`KeychainPrivateMediaKeyProvider.defaultDeviceBinding(for:)`) instead of a flag-day. An eager,
   idempotent, crash-safe pass (`OwnPhotoKeyMigrator`, run once per launch off the main path)
   re-sealed the own corpora onto the own key, with a read-path dual-open fallback so nothing was
   unreadable in the meantime.

   **That pass no longer exists, and the sentence above is history. Recorded here in full, because
   the property it used to guarantee is one this document claims.** The crypto standardization
   round's Phase 3 made `MediaAtRestCrypto` require the `FMA2` marker on read, and every file the
   pre-split key actually sealed predates that marker. Two things followed at once: the pass could no
   longer OPEN a genuine pre-split file (it counted one as `unopenable`, never deleted it, and the
   read path resolves it to nil), and its latch silently stopped meaning what its name said — because
   `unopenable` is deliberately outside `isClean`, so a pass over a corpus of such files latched
   anyway. **Those photos are not recoverable by anything this build ships, and no future build can
   make them so.** At the round's close the owner retired the pass and its latch rather than keep a
   healer that could not heal, and `MediaAtRestFormatMigrationLatch` — which sweeps the same
   locations and refuses on the same "I could not look" grounds (an unlistable directory, bytes that
   could not be READ, no own key) — took over the gate half.

   **What the swap costs, stated rather than glossed:** the surviving latch classifies by format
   MARKER and never asks which key opens a file, so a *marked* own-corpus file sealed under the wall
   key no longer blocks the gate and becomes unreadable when the fallback drops. No shipping writer
   produces that state — the key split predates the marker, so every genuinely wall-key-sealed own
   file is unmarked and was already unopenable — and the Phase 2.3 probe that was the one other check
   on it had already gone with the wall-key open it depended on. It is accepted knowingly and pinned
   by `OwnPhotoKeyBindingTests.aWallKeySealedOwnFileNoLongerBlocksTheGateAndIsLostAcrossTheFlip`; a
   future feature that can land marked foreign-key bytes in an own corpus (an escrow restore sealed
   elsewhere is the named candidate) must call `MediaAtRestFormatMigrationLatch.reset()`.

   The flip is gated on that latch AND on the sanctioned cross-device route
   (a COMMITTED escrow photo backup, or explicit consent). The latch is fail-closed in the ways a
   pass can fail to prove the property: the own key is unavailable, a directory will not enumerate,
   or a file's BYTES could not be read at all. That last one is subtle and is why it
   is spelled out here — own photo files are `.completeFileProtection` while both key rows are
   `AfterFirstUnlock` and cached in memory, so a device that locks mid-pass fails every read while
   both providers keep vending keys; counting those as "nothing here to look at" would let a pass that
   read nothing look identical to a fully swept corpus. Pinned by
   `Tests/FernletTests/OwnPhotoKeyBindingTests` and `KeyCustodyBoundaryTests`
   (`ownPhotoKeyIsASecondRowDistinctFromTheFriendWallKey` asserts the two rows really are two
   independent, non-synchronizable keys, so a "split" that vended the same bytes twice fails loudly;
   the row's accessibility class is asserted by the step-5c test named below).
   **UPDATE (2026-08-11, Phase 5 step 5b): the sanctioned cross-device route now exists.** Own photos
   have an **opt-in, per-photo escrow backup** — one AES-GCM-sealed CloudKit record per photo id
   (`sealed-photo.<corpus>.<photoId>`, record type `SealedPhotoRecord`) plus a sealed per-corpus
   manifest written LAST as the commit marker, all derived on the same v2 salted escrow key as item 4
   and domain-separated from it by a v3 AAD layout (`fernlet.sealed-photo.aad.v3`, binding corpus +
   signing key + slot + generation + timestamp). Deliberately NOT a `SealedBackupPayloadType` case:
   delete-all and the settings toggles iterate `allCases`, and photos must not be routed through the
   chunked path, which rewrites its whole set on every change. What that buys the user: adding one
   photo uploads one record plus a small manifest, deleting one drops an entry, and a phone swap
   restores from the manifest — so binding the own key in 5c no longer means "your photos die with
   the phone". Off by default; the enable dialog carries an honest size disclosure (own corpora have
   no count cap, so a large library really can cost 100–250 MB of the user's iCloud quota); turning it
   off runs the WS-5 destructive ceremony and deletes the records. Restore is gated per corpus by a
   FILE-PRESENCE emptiness check and always runs BEFORE any re-upload, so a device that has not
   restored yet can never replace the cloud copy with an empty manifest — with two deliberate
   refinements, each closing a way the plain presence check gets the question wrong. A corpus that
   holds files but nothing THIS install can open (the phone-swap case: sealed files back from a
   device backup, bound key not) is restored into, exactly like an empty one. And a corpus this
   device HAS uploaded to and has since emptied is empty because the user deleted their photos, so
   it prunes its own ids from the manifest instead of restoring them back onto disk as orphans
   nothing references. A partial restore records the ids it could not land
   (`OwnPhotoRestoreRepairLedger`) and the next pass re-fetches exactly those, because the restore
   itself is what closes the emptiness gate behind them. The progress corpus's sealed
   timeline index travels inside the (authenticated) manifest — bytes without dates and captions
   would restore as an invisible timeline — and it is committed only once at least one body has
   landed, since writing it is itself what makes that corpus "not empty". A manifest that EXISTS but
   cannot be read (dropped fetch, foreign escrow identity, corrupt bytes) is never replaced: it is
   the sole authority on membership, and rewriting it from one device's ids would leave the other
   device's bodies as permanently unnamed orphans. Rollback is caught by a photo-namespaced
   `SealedBackupGenerationStore` high-water mark on the manifest, plus a per-id content hash inside
   it. Pinned by `Tests/FernletTests/SealedPhotoBackupTests` and the byte-exact AAD v3 pin in
   `SealedBackupFormatPinTests`; the delete-all teardown is enforced by `PrivacyWipeCoverageTests`
   (`deleteOwnPhotoEscrowBackups`).
   **UPDATE (2026-08-11, Phase 5 step 5c): the binding is flipped, and the fallback is gone with it.**
   `…ownContentKey` is re-bound to `AfterFirstUnlockThisDeviceOnly` by `OwnPhotoKeyBinder`, gated on
   `MediaAtRestFormatMigrationLatch` (`OwnPhotoMigrationLatch` until the crypto standardization round
   retired the pass that set it — see §5a) **AND** a sanctioned cross-device route — the escrow photo backup above
   having actually committed a copy of this device's photos (a manifest write that reached iCloud;
   the preference alone is intent, not a route, and binding is irreversible), or an explicit
   `OwnPhotoDeviceBindingConsent` recorded through Privacy & Data →
   "Lock photos to this device", whose confirmation says in as many words that these photos will not
   come back on a new or erased phone. Both halves are runtime facts about this device, which is why
   the flip is a gate rather than the "one-line policy constant" the plan sketched: a build-time flip
   would bind on devices satisfying neither condition, which is exactly the data-loss shape the gate
   exists to prevent. Three mechanics carry the safety: the flip is an in-place `SecItemUpdate` (a
   delete-then-add would open a window with no own-photos key on the device, and a crash inside it
   destroys every own photo); "is it bound?" is read from the row's live `kSecAttrAccessible` rather
   than a persisted flag (a flag rides the backup onto a phone the bound row never reached); and the
   own read paths drop their pre-split `legacyKeyProvider` exactly when the row is bound —
   `FernletStore` and `OwnPhotoBackupCoordinator` both, pinned as a biconditional. A user who takes
   neither route is not bound and keeps the pre-5c custody: the hardening is opt-in *because* its
   cost is the user's, not because it is unfinished. Honest limit: a device backup taken before the
   flip already carries the loose key, so the binding protects backups taken after it. Pinned by
   `Tests/FernletTests/OwnPhotoKeyBindingTests` (including "no own photo becomes unreadable across the
   flip", end to end on the real keychain rows) and by `KeyCustodyBoundaryTests`
   (`ownPhotoKeyBindsToThisDeviceOnceItsGateIsSatisfied`). Item 3 is now **closed**.
   **UPDATE (2026-09-30): a third media key, born bound.** Session photos nobody has chosen yet
   (the friend-session review, where the owner ruled that nothing is saved until the person chooses)
   are held in a separate sealed corpus, `PendingSessionPhotoStore`, under a third row in the same
   service: `…pendingContentKey`, minted `AfterFirstUnlockThisDeviceOnly`, non-synchronizable, with
   **no gate** — unlike the own-photo row there is nothing to escrow and nothing meant to survive
   onto another phone, so binding it strands nothing. Its directory is also excluded from the device
   backup; the key binding is defence in depth behind that flag. It is not a decision reversed: the
   friend wall's backup-restorable row is unchanged, and a photo reaches the wall only by being
   re-sealed under the wall key when the person keeps it. Pinned by `KeyCustodyBoundaryTests`
   (`pendingSessionPhotoKeyIsDeviceBoundAtMint`,
   `pendingSessionPhotoKeyLivesUnderTheServiceTheDuressWipeSweeps`) and
   `Tests/FernletTests/PendingSessionPhotoStoreTests`.
4. **Sealed-backup escrow: do NOT device-bind it** — cross-device restore is its entire purpose.
   **DONE (2026-08-10): the bounded hardening shipped as record format v2.** Every backup generation
   mints a 32-byte CSPRNG salt, stamped on *every* chunk of that generation (not just the head — the
   head is written last as the commit marker) and mixed into the escrow HKDF under the versioned info
   string `com.fernlet.sealed-backup.v2`. One escrow-key compromise now derives one key per
   generation instead of one key for all of them. Coexistence is pure read-compat with no migration:
   a record with no `formatVersion`/`keySalt` decodes as v1 (empty salt, info
   `com.fernlet.sealed-backup`) and keeps opening byte-identically, while a `formatVersion >= 2`
   record *requires* a 32-byte salt or fails closed as malformed, and a chunk set that mixes formats
   or salts is rejected. All new writes are v2. The device-binding half stays rejected, unchanged:
   binding the escrow key would destroy cross-device restore. Pinned by
   `Tests/FernletTests/SealedBackupFormatPinTests`.
5. **The escrow custody model itself.** It is exactly as strong as iCloud Keychain E2EE plus the
   user's Apple account. If that is not acceptable, the alternative is a user-held recovery
   secret or a device-to-device QR ceremony instead of iCloud Keychain — and zero-config
   new-device restore stops being zero-config. A trade to decide, not a code fix.
6. **Default-on backup exclusion for the sealed `FernletPrivate` store file — DONE (2026-08-11,
   security-hardening Phase 6).** Fresh installs now default to excluded from iOS/iCloud device
   backups; existing installs are never silently flipped — they get a ONE-TIME honest trade-off
   prompt at launch (either answer is recorded and the prompt never returns), and an install that
   had already opted into exclusion just has its choice recorded. The mechanism is a new
   `StoragePreferences.backupExclusionChoiceMade` tri-state plus THREE prior-use signals OR'd
   together — a device-local first-run marker (`FernletPriorUseMarker`, UserDefaults —
   deliberately not the lazily-minted install-binding row, which would misclassify
   genuinely-fresh installs), the legacy onboarding-completed key, and the PRESENCE of the
   persisted preferences keychain blob itself, the one signal that survives delete + reinstall
   (so a reinstall over a surviving recorded preference classifies as an existing install and
   gets the prompt, never the silent fresh-install default). The gate classifies over the LIVE
   keychain blob, not the store's launch-frozen in-memory copy, and fails closed — deferring to
   the next foreground activation, touching nothing — when the keychain is unreadable (a
   pre-first-unlock prewarmed process), so an already-decided user can never be re-prompted and
   no gate write can clobber the real blob with launch-fallback defaults. The flip NEVER rides
   the tolerant decode — both `localBackupExcludedFromiOSBackup` and the new field keep `false`
   as their absent-key default, so a pre-Phase-6 blob decodes with its exclusion value
   byte-for-byte unchanged (pinned in `Tests/FernletTests/StoragePreferencesTests`).
   Post-#1 justification, which is why this sequenced after the hard SE binding: an *included*
   `FernletPrivate` file is ciphertext-unreadable off-device even with the passcode (the SE key
   never restores to another device and the scrypt fallback is gone), so its only marginal backup
   exposure was the plaintext metadata columns — `id`/`dayKey`/`tag`/`entryDate`/`createdAt`/
   `updatedAt` (JournalNarrative), `id`/`hkExternalUUID`/`dateKey`/dates (MenstrualNarrative),
   `id`/`dayKey`/`eventDate`/`healthKitExternalUUID`/dates (IntimacyLog), `id`/`createdAt`
   (WorryNarrative) — which days have entries and their HealthKit linkage, never content.
   Default-on exclusion removes even that at near-zero recovery cost: the ciphertext already
   cannot be opened off-device, and each escrow-backed payload type (period, journal, intimacy,
   own photos) restores via its encrypted iCloud backup — for the users who switched that backup
   on. All four live `sealedBackup*Enabled` toggles default OFF (the fifth,
   `sealedBackupSensitiveNotesEnabled`, is retired: no switch, only the marker that a
   pre-2026-09-23 copy still owes a delete), so the escrow restore path exists exactly for the
   opted-in; for everyone else the flip trades away only a
   device-backup copy that was already unreadable off-device, which is the near-zero part. The
   same preference now also flags the `LocalFernletRepository` JSON day blob (re-applied after
   every atomic rewrite). To be precise about that file's role: it is NOT the live history —
   production always runs `CoreDataFernletRepository` over `Fernlet.sqlite` regardless of the
   iCloud preference, and the store-load path has excluded `Fernlet.sqlite` (with sidecars)
   under this same preference since before Phase 6 (`CloudKitSync/Persistence.swift`), which is
   what actually covers a sync-off user's live history. The JSON blob is the one-time
   legacy-migration source: never rewritten in production, but it can still hold a user's
   pre-migration history in plaintext, and it was the last local Fernlet-data file the
   preference did not reach — flagging it closes that gap in the Privacy & Data toggle's "your
   local Fernlet data is excluded" copy. The manual toggle remains for later changes. Gate logic
   pinned by `Tests/FernletTests/BackupExclusionLaunchGateTests`, the day-blob flag by
   `Tests/FernletTests/LocalDayBlobBackupExclusionTests`. Two device-local files added on
   2026-09-23 do not follow this preference at all: the Tier-2 memory sidecar and the HealthKit
   residue cache are excluded from device backups unconditionally, because neither may reach iCloud
   in any form (`TierTwoDeviceLocalTests`, `DeviceHealthResidueStoreTests`); the body-tension
   history (`StressLocalState.json`) is excluded the same way (`StressEngineTests`).

## 7. What publishing unlocks

Two steps remain, both owner actions:

1. **Flip the repository public.** Until then, "read the source" and "run the tests" work only
   for the owner. Public, they become the primary guarantee: removing a wall is a visible diff;
   §3's invitation gains an audience; CODEOWNERS + branch protection + signed tags become
   third-party-checkable.
2. **Deploy [`Site/`](../Site/README.md) to `fernlet.com`** (currently a parking page), which
   hosts the privacy policy at a public URL (an App Store submission requirement) and should link
   this document.

Until both happen, every claim above is still *enforced* — CI, hooks, and the tests run
regardless — but only *verifiable* by the owner. This document deliberately over-prepares for
publication rather than waiting for it.

## 8. Related

- [`Docs/Privacy-Policy.md`](Privacy-Policy.md) — the user-facing promises, including the
  perpetual §13 commitments this document backs.
- [`Docs/No-Tracking-Wall.md`](No-Tracking-Wall.md) — the egress wall: guarantee, enforcement
  table, allowlist, full traffic inventory, honest limits.
- [`.github/CODEOWNERS`](../.github/CODEOWNERS) — review gate on every wall file.
- `Tests/FernletTests/NoTrackingBoundaryTests.swift`, `Tests/FernletTests/S3BoundaryTests.swift`,
  `Tests/FernletTests/KeyCustodyBoundaryTests.swift`, `Tests/FernletTests/ColumnCryptoDeviceBindingTests.swift`,
  `Tests/FernletTests/SealedBackupFormatPinTests.swift` — the mechanical halves.
