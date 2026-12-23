# Fernlet Specification v3

Working name. Domain: `fernlet.com` (also owned: `dewpip.com`).

Fernlet is a tamagotchi-of-yourself iOS health app emphasizing gentle, consistent self-care over optimization and streaks.

This document captures the product and architecture requirements from the v3 specification provided on 2026-05-16. Treat it as the canonical implementation reference for future work.

**Last updated 2026-11-12** against `main` (`5a61baeb`). This pass reconciles the spec with what is built (the World live-map Home, gold hearts, the workout engine, food additions, localization, and the smaller surfaces in Section 12a) and adds the future direction (Section 20). Earlier dated notes are kept as the record of when each decision was made.

**Edits of 2026-12-01** (the owner's review sitting, every line approved by the owner that day): Weight Management's deficit (Sections 1, 6, 15 and the Guardrails Recap), the journal score line, the Resting and Sick names, avatar emotions, the sick-day weights, recipes made in parts and recipes as ingredients, the Messages card format, and Section 14's creature shapes, unlock rule and coins. The food, exercise and sleep formula lines were not changed that day; they were rewritten on 2026-12-02 (see the next note).

**Edits of 2026-12-02** (the owner's review of the richer-scoring text, every passage approved as written that day): the sleep quality derivation (Section 5), the food, exercise and sleep component notes and two new bullets on the period comparison and the stored day's formula version (Section 6), and one sentence each on how the care score reads energy in the design axioms, the Weight Management paragraph and the Guardrails Recap. They describe the richer scores shipped in #262, #271, #274 and #278.

## 0. Prototype Decision Layer

The production specification remains privacy-first and module-enforced. Current prototype and web proof-of-concept builds may use a narrower feature set and simpler storage so the product shape can be tested quickly. Prototype exceptions must be labeled as such and must not silently become production privacy policy.

Current prototype priorities:
- Phase 0 is data model and storage: define the local domain model, replace prototype `UserDefaults` blobs where practical, and remove Notion as an implementation dependency/source of truth.
- All logging writes (`MealLog`, `Workout`, `HygieneLog`, `HydrationLog`) must accept an explicit `date` parameter from day one — never assume "today" as a hardcoded write target. This is required for past-date backfill and Day Detail editing.
- Integrate the new storage layer into the current SwiftUI work that came from the website before adding large new systems.
- Add goal-based scoring for the six goal types: Wellness, Strength, Weight Management, Mental Health, Recovery, and Exploring. *(Since extended to eight with Sports Prep and Bodybuilding; Section 6.)*
- Add sickness mode with a Settings toggle, sick avatar state, exercise-weight redistribution, and hydration target bump.
- Add all per-feature deterministic AI fallbacks before adding or expanding AI integration. Logging flows must keep working when AI is unavailable, rate-limited, disabled, or not implemented.
- Add a meal retry queue: failed meal analyses save immediately as manual/pending entries with a tap-to-analyze-later action.
- Add voice-matched messaging for errors, empty states, and fallback states. User-facing failures should sound like Fernlet, not transport errors.
- Add AI status indicator in Settings: `AI ready`, `AI sleepy` for low usage remaining, `AI resting` for unavailable/rate-limited, and `AI off` for manual mode.
- Add recipe parsing with a manual fallback.
- Add derived signals and log trends to local storage.
- Add a prototype Tier 2 memory store locally. Production Sensitive Memory remains sealed, opaque, non-exportable, and never transmitted.
- Add Journal day history browsing: a Day Detail sheet showing all data logged for any past day, month navigation with chevrons, and past-date food and workout logging.
- Begin proximity handshake and local file sharing not too long after fallback-first solo features are stable.
- Add a trainer/nutritionist sharing surface that can share workouts, nutrients, derived trends, and other explicitly selected relevant data over local Bluetooth/proximity only. Whether this is an in-app view or a companion app is an open product decision.
- Add three to five low-cost ambient features before larger systems.

Prototype implementation status as of 2026-05-28:
- App state persists through a `FernletRepository` chosen by `StoragePreferences`: `CoreDataFernletRepository` (Core Data, mirrored to the user's CloudKit private database when iCloud sync is on) or `LocalFernletRepository` (local JSON, this device only). Both carry days, settings, meals, journals, workouts, retry queue, food items, recipes, daily scores, memories, goals, and workshop data. *(Updated 2026-11-12; this line used to say only the local JSON repository was active.)*
- Food and recipe work now uses a bundled USDA FoodData Central subset in `USDAFoodItems.json`, generated from Foundation Foods April 2026, SR Legacy April 2018, and a curated Branded Foods April 2026 subset. The bundled file is a reduced read-only JSON resource, not SQLite, and currently contains 13,104 foods; 13,078 include at least one micronutrient and 12,302 include USDA portion or serving gram weights. No USDA API is used at runtime.
- Ingredient search is local and indexed in memory for the recipe sheet. It normalizes punctuation/case, token-matches out-of-order USDA names, and does not show suggestions until at least 3 characters are entered.
- Recipe ingredient lookup supports selected USDA items with read-only macros and unmatched manual items with editable macros.
- Recipe unit selection uses a fixed picker (`g`, `oz`, `cup`, `tbsp`, `tsp`, `each`, `serving`). USDA `foodPortions` gram weights are used for mass/volume conversion when available; generic conversions are fallback only.
- Recipes are create/edit capable, searchable by recipe name and ingredient names/categories, and support optional notes.
- Recipe export is implemented through the iOS share sheet as readable text plus an embedded `fernlet.recipe` JSON payload for future import support. Import is not implemented yet.
- App lock is implemented: passcode and biometric gates (`FernletLockService`) with a scrypt-derived salt + verifier as the entry gate, monotonic anchor, and reboot detection. Since the 2026-08-10/11 security-hardening round, scrypt is the entry gate and the SE-less legacy custody only — on Secure-Enclave hardware the content key is hard-bound to the enclave and the scrypt-wrapped copy is deleted (Section 2, "App-lock content-key custody"). The period tracker keeps every cycle entry as ONE sealed `CycleRecord` (clinical and narrative blocks in one ColumnCrypto blob, no plaintext dates) in both passcode modes, with Apple Health an optional mirror written only while cycle sharing is on (period-data design 2026-09-30; the legacy sealed menstrual narratives are imported into records and only drain).
- **App lock unlocks are per-surface, not global.** One passcode, but an unlock is granted to exactly one `FernletLockScope` — `.privateHub` (Private tab: journal, cycle, intimacy, Worry Box), `.progressPhotos` (the gym photo strip under Move and its photo detail), or `.appLockSettings` (Settings → App lock). A gated surface reveals only for its own scope and, on appear, calls `revokeUnlockOutside(_:)` to revoke (not inherit) an unlock held by another surface — so the guarantee does not depend on the departing screen's `onDisappear` re-lock, which sheets, the camera's full-screen cover and scene transitions legitimately suppress. `contentKey(for:)` is the decrypt seam: the sealed-content key is released only to `.privateHub`, and a non-hub unlock does not keep it resident at all (progress photos are sealed under the own-photos media-key row — `…ownContentKey`, a second key distinct from the friend-wall key since the Phase 5 media-key split — which is never released to any lock scope; App-lock settings open on the verifier match alone, holding no key). A lock that is not open for the hub also drops already-decrypted cycle state (`PeriodTrackerStore.scrubCycleState()`), because `prediction` feeds the Home tab's ungated cycle-outlook card.
- **Enabling an encrypted paged backup defers rather than fails.** Period, journal and intimacy payloads are all sealed under the `.privateHub` content key, but their toggles live in Privacy & Data, reached from the Home tab — where the hub is always re-locked. So `setSealedBackupEnabled(true, …)` treats every "cannot export right now" as an owed upload: a locked content key, a hidden surface, entries that cannot open, and a restore this install has not pulled yet. The preference sticks, a per-payload flag (`sealedBackupPeriodReuploadDeferred` / `…JournalReuploadDeferred` / `…IntimacyReuploadDeferred`) is set and surfaced by the Privacy & Data status banner, and the upload runs at the next Private visit behind the v2 export guards (below) — restore first, so an owed upload can never discharge into an empty export that replaces the cloud copy. Disabling never takes this path; it deletes the cloud chunk set and needs no content key. **The period payload is backup v2** (period-data design 2026-09-30, §9.10): its flag also means "the cloud copy is behind this iPhone" — every cycle-record change sets it through the record funnels' mutation hook (never the backup's switch) — and it is discharged at the next Cycle settle behind the v2 export guards (restore first, the compare-and-swap, a full decrypt pre-pass, a live Private tab key), and cleared only when no record changed while the export ran. **The intimate-log and journal payloads are backup v2 too** (journal and intimacy Sealed backup v2 design 2026-09-30, units B2 and B3): every write through the app's one intimacy funnel, and every journal seal, re-seal and delete by `JournalSealingCoordinator`, marks its upload owed the same way, and the next Private visit — on any section — exports it behind the same guards, so an un-restored empty store is held by E1. (`mayReuploadFromLocalStore`, the v1 empty-store guard, is gone with the last v1 payload.)
- **Every paged payload restores by merge.** There is no freshness or store-empty gate any more (the launch pass restores nothing: nothing can be opened with the Private tab closed). **The journal restore is an id-keyed merge** (unit B3): gated by `fernlet.journalNarrative.restoreResolved` (seeded once from the journal divergence latch — unresolved instead while an app-lock reset's owner hold still keeps the journal's pre-reset copy, as for every v2 marker), it runs at any hub session outside a duress session, keeps every entry this iPhone can open — under the hub key or the journal device key, so entries that survived an erase-and-restore no longer block it — adds a backup entry whose words differ beside the local one as its own entry (an entry changed on both iPhones shows both versions, and the other iPhone's copy of an entry this iPhone already holds — the same words and creation stamp — is recognised, so "Restore it here" on both settles at the two versions), replaces entries that can never open, never deletes, and rebuilds the day skeletons, writing only a day that lacks one (a failed skeleton write keeps the restore unresolved, and the next visit's idempotent merge re-adds it). The journal export's snapshot never drops a day it could not read: a day row that will not decode (a corrupt row, or another iPhone's newer build) keeps every sealed entry on that day in the export, and only while the day store cannot account for every row (read-only recovery, a failed fetch, a row with no date key) is nothing exported, rather than a truncated set over the full one. A set that authenticates but that only a newer Fernlet can read (its envelope, or a record such as an unknown feeling tag) is named as needing a newer Fernlet, for every payload — never retried in the same process, never called damaged. **The intimate-log restore is the same id-keyed merge as the period one** (unit B2): gated by `fernlet.intimacyLog.restoreResolved` (seeded once from the intimacy divergence latch), it runs at any hub session while intimacy is visible, never decrypts behind the hidden, under-16 or duress gate, keeps every log this iPhone can open (filling only a missing Health link), replaces logs that can never open, and never writes HealthKit. **The period restore is an id-keyed MERGE** (`restorePeriodBackup`, backup v2): no freshness or store-empty gate (a merge inserts absent ids, completes present ones and never deletes or regresses an openable record), gated instead by the persisted `fernlet.cycleRecord.periodRestoreResolved` marker — it runs ambiently at the Cycle settle until this install's restore has landed (`.restored` / `.nothingToRestore`), and never again after, which is what stops a stale cloud copy from resurrecting deleted entries. Privacy & Data's "Restore it here" merges a named set explicitly.
- **The app-lock content key is hard-bound to the Secure Enclave, and biometrics require one passcode unlock first (2026-08-10/11, security-hardening P4 `9f9af1b` + P0b `f5c1f13`).** On enclave hardware the content key is wrapped under a non-exportable enclave-resident key and the scrypt-wrapped copy is deleted after a verified round-trip (keep-old-until-verified; SE-less hardware keeps scrypt custody forever). Sealed data is unrecoverable off-device without the opt-in escrow backup — stated plainly in Section 2. Biometric unlock is refused until one passcode unlock succeeds in the current process (`isBiometricUnlockAvailable`, fail-closed at the service guard).
- **The media key is split, and the user's own photos have an opt-in escrow backup plus device binding (2026-08-11, security-hardening P5 `9388aec`).** The friend photo wall keeps backup-restorable custody by design; own photos (meal, recipe, gym-progress + sealed progress index) moved to the `…ownContentKey` row, gain an opt-in per-photo encrypted CloudKit backup (`SealedPhotoRecord`), and are re-bound to `AfterFirstUnlockThisDeviceOnly` once the migration latch is set AND a committed escrow backup or explicit consent exists (Sections 11 and 19).
- **Device backups exclude the sealed store by default for fresh installs (2026-08-11, security-hardening P6 `4a853d4`).** Existing installs are never silently flipped — they get a one-time honest trade-off prompt (Section 19).
- **A duress PIN with three configurable responses ships (2026-08-11, security-hardening P7 `d43bbce`).** Decoy, silent wipe, or recovery-lock; entry is indistinguishable from a normal unlock attempt (Section 2). The feature's existence is public; whether a given user configured one is not.
- **Deletion semantics are tiered and audited (2026-08-10, security-hardening P1a `aaa4aac` + P1b `500cf5d`).** "Reset app lock" is fully honest crypto-erasure; "Delete everything" is bounded-honest and must never be called crypto-erasure; `Docs/PrivacyWipeCoverage.md` is the enforced ledger (Section 19, "Deleting Everything").
- **Capture friction covers six Private-tab surfaces (2026-08-11, security-hardening P8 `2e6cadb`).** Friction against casual self-sharing, never a security control — described only in honest-limits voice (Section 15; Verifiability §5).
- Mesh networking Phase 1 through group-encryption hardening are implemented: `MeshMultipeerSession` (replaced by the QUIC radio `NetworkMeshSession` and deleted on 2026-09-22; the mesh now lives in the external ProximityKit package), `MeshNetworkManager`, admission tokens, open/closed mode, block model, `MeshAdmissionPromptSheet`, and `FriendListView` all exist. The legacy `MeshLobbyView` has been removed; the active flow is the single-Join `ConnectView` / `DisposableCameraView` surface.
- **Life-tab redesign (workstreams B + C) is implemented:** The Connect surface uses a single **Join** button; peers are committed via a 25 cm / 1 s UWB proximity gate (manual confirm fallback on non-UWB). One committed peer = pairwise; two or more = mesh (auto-promoted in place). In session, `ConnectView` shows `DisposableCameraView`: small live viewfinder, 27-shot film counter, shutter gated behind a thumbwheel wind gesture, photos hidden until "Develop" triggers the existing review-and-save flow (`FriendPhotoReviewSheet`).
- Foundation Models is wired for meal-candidate selection (`FoundationFoodSelection`) and thought bubbles. Day summaries are plain text written by the app's own code, not AI (owner's pick, 2026-12-12; Section 15). No third-party or OHTTP AI path exists yet; all AI is on-device.

Stretch goals (not yet prioritized):
- Historical data import from external sources (Apple Health XML export, CSV from apps such as MyFitnessPal or Cronometer, manual paste). Foundation Models maps imported rows to Fernlet data types so new users can seed historical data at setup.

Deferred for prototype builds (historical, 2026-05-28; status as of 2026-11-12):
- ~~Period tracker and period-aware scoring~~ — **shipped**: sealed `CycleRecord`s in `PrivateHealthStore`, behind `PeriodContextBridge`.
- ~~Customization, wardrobe, background composer, and Creation Studio~~ — **shipped** (the pixel wardrobe, Customize, Studio and Your spaces). Milestones remain cumulative unlocks (Section 14).
- ~~Photowall, gallery, journal photos~~ — **shipped** (Section 11). Memory-aware photo surfacing is still to build.
- Coaching tone profile — still deferred; now Phase 3 AI work (Section 20).
- Avatar event reactions — partly covered by companion feelings (Section 12a).
- Historical daily snapshots are stored per day (`DailyHealthScore`); past days are never rewritten by live-only boosts such as gold hearts.
- Cloud-backed multi-person group sharing: only a household's lasting things (Section 10). Everything else stays deferred, and friend features stay in person.

Recommended first ambient subset:
- Year-ago journal card.
- Context-aware thought bubble template bank.
- Macro-gap meal suggestions from the user's own history.
- Forgotten-good-things prompts from recent meal/workout history.
- Preventive care thought bubbles.

## 1. Overview and Design Philosophy

Core thesis: Fernlet is a small persistent character whose state reflects how the user has treated themself over a rolling 24-hour window. The app rejects optimization framing and focuses on consistent-enough self-care.

Design axioms:
- Enough, not everything.
- No streaks. Unlocks must be cumulative and non-resettable, except by the user's own Delete everything.
- No target weight, body composition, or aesthetic goals; calorie targets only as Weight Management's gentle, floored deficit (Section 6). The care score reads the day's energy only to see that enough was eaten; it shows no calorie number and never rewards eating less.
- Privacy by architecture, enforced through module boundaries and types.
- Friends see fuzzy vibes, never numbers.
- Gentle gamification: the tamagotchi reacts but does not punish.
- Friend primitives require physical co-location. A household is joined in person, and its lasting things may then sync (Section 10).
- Gentlest exactly when life is hardest: sickness softens scoring and hard journal tags still count.

Platform requirements:
- iOS 27 or later (the minimum since 2026-12-18; iOS 26 before).
- Full AI features require Apple Intelligence-capable hardware, with graceful degradation elsewhere.
- Proximity features use UWB (NearbyInteraction) where the hardware has it. A device without UWB still pairs: the peer waits in an `awaitingManualCommit` slot until both people confirm by hand (`commitManualProximity`), and that manual confirmation can be upgraded to ceremony grade by scanning the peer's signed QR (`VerifyQRViews`). A "Connect with a code" path for non-UWB devices is **not built**.
- Apple Watch: Apple Health data from a watch (sleep stages, heart rate) is read through HealthKit today. A Fernlet Apple Watch companion app is **planned as part of the iOS 27 update and not built** (Section 20).

Explicitly not building:
- No general chat or messaging product. The one exception is the live-session transcript in Section 10:
  it exists only while an in-person proximity session is active, vanishes at session end, is never stored
  or synced, and is gated at 13+ (Section 5.2).
- No year-in-review data story.
- No predictive scoring.
- No compare-to-others metrics.
- No data-gap shaming.
- No face recognition.
- No remote-only friend features. A household is not one: nobody can be added from afar, and today's things are shared only in person, apart from a pet's walk line.

## 2. Identity and Cryptography

On first install, generate:
- Ed25519 signing keypair using `Curve25519.Signing.PrivateKey`.
- X25519 key agreement keypair using `Curve25519.KeyAgreement.PrivateKey`.

The Ed25519 public key is the only persistent identifier shared with peers. Private keys never leave Keychain.

Keychain storage:
- Store CryptoKit raw key bytes as `kSecClassGenericPassword` items.
- Service: `com.fernlet.identity`.
- Accounts: `primary-ed25519`, `primary-x25519`.
- Accessibility: `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. The `ThisDeviceOnly` half is load-bearing and pinned by `KeyCustodyBoundaryTests`.
- Identity keypairs are **non-synchronizable** — they never enter iCloud Keychain. A new device signed into the same Apple ID does not inherit the proximity identity; friends see a stranger until re-pairing in person.
- A separate, dedicated **backup-escrow X25519 key** is the ONLY synchronizable keychain item in the app (iCloud Keychain E2EE), because cross-device restore of the opt-in encrypted sealed backup is its entire purpose (`IdentityService.localBackupEscrowPublicKey`). Verifiability §4 records it as the one sanctioned synchronizable exception, and `KeyCustodyBoundaryTests` pins the sanctioned sites.

> **Decision resolved 2026-08-11 (security-hardening round):** the question this block used to pose — the spec said identity keys are synchronizable while the implementation stored them `ThisDeviceOnly`; choose (a) make identity keys synchronizable to match the spec's recovery design, or (b) device-local keys with recovery via the deferred recovery-code mechanism only — is answered as **(b), plus a third element the decision text did not anticipate**: recovery is carried by the dedicated synchronizable backup-escrow key above, not by a recovery code and never by the identity keys. A new device signed into the same Apple ID recovers the escrow-sealed backups via iCloud Keychain but does NOT inherit the proximity identity. The sealed-backup recovery story holds via the escrow key, not the identity keys.

Secure Enclave is not used for the **identity keys**, because Secure Enclave does not support Curve25519 keys. It **is** used for app-lock content-key custody, below.

### App-lock content-key custody

> **Decided 2026-08-11 (owner GO, security-hardening Phase 4, merge `9f9af1b`; Verifiability §6.1):** the app-lock content key is hard-bound to the Secure Enclave, and the scrypt fallback custody is deleted where an enclave exists.

Custody is a **two-state machine**:

- **Hard-bound (Secure-Enclave hardware):** the content key is wrapped under a non-exportable, enclave-resident key, and the scrypt-wrapped copy is **deleted** — after, and only after, a freshly re-read enclave wrap is proven to unwrap to exactly the authoritative key (**keep-old-until-verified**; every failure path keeps the scrypt item). A fresh install on enclave hardware is born hard-bound at setup; an existing install flips on its first unlock.
- **Legacy (SE-less hardware):** the scrypt-wrapped copy is kept forever and remains authoritative.

The passcode still gates entry through the unchanged scrypt salt + verifier. What changed is that possessing the passcode is no longer *sufficient* off-device: **sealed data (journal, cycle, intimacy, Worry Box) is unrecoverable off this device without the opt-in escrow backup.** "Erase All Content and Settings", a Secure-Enclave reset, or a restore onto replacement hardware permanently destroys the content key. Escrow-backed payloads survive for users who opted into the encrypted sealed backup (Section 19); **the Worry Box is accepted to die** ("let it go" notes are deliberately device-only). Since the no-passcode Private tab (period-data design 2026-09-30) every install has one hub content key whether or not a passcode exists, so the journal, period and intimacy backups work in both modes; after an app-lock reset their restore waits for Privacy & Data's device-owner-checked "Restore" (Q14).

When the enclave key is dead, the app says so instead of failing silently: a correct passcode surfaces "Sealed data can no longer be opened on this device. Reset app lock to continue.", with the reset reachable from that very screen. A transient keychain failure is a separate, retryable error that never advises a reset. The two scopes that never receive the content key (the progress-photo strip and Settings → App lock) still open on the verifier match. And while biometrics are enabled, Face ID can repair the enclave wrap from the biometric bypass copy — that repair is offered *before* the destructive reset.

**PIN-before-biometrics (security-hardening Phase 0b, merge `f5c1f13`):** biometric unlock is refused until one passcode unlock (or the initial configure) succeeds in the current process — fail-closed at the service guard, with the biometric button and auto-prompt both gated on the single `isBiometricUnlockAvailable` policy. After an app relaunch, Face ID/Touch ID alone will not open locked surfaces; the passcode must be entered once first. This is load-bearing for duress: PIN-first plus the duress-session flag are jointly what keep biometrics from walking around a decoy session.

**Owner-accepted residuals (recorded, not hidden; Verifiability §5):** the enclave wraps the RAW key, and the enclave key is device-unlock gated rather than app-PIN gated — so the guarantee is **off-device, not on-device**; and the biometric bypass copy of the content key is a data-protection ACL keychain item (`WhenPasscodeSetThisDeviceOnly` + `.biometryCurrentSet`), not enclave-wrapped.

### Duress PIN

> **Decided 2026-08-11 (owner-locked, security-hardening Phase 7, merge `d43bbce`; per-path honesty table in `Docs/PrivacyWipeCoverage.md`):** one duress PIN, one chosen response. The feature's existence is publicly describable; whether a given user configured one is not.

Entry is **indistinguishable** from an ordinary unlock attempt: the duress check runs before the reset/cooldown guards, uses its own salt with an unconditional dummy derivation (constant work shape), records no failed attempt, and logs under a benign audit label. The three configurable responses:

- **Decoy:** a non-destructive keyless unlock riding the hide machinery. Persists nothing; biometrics are suppressed for the whole duress session. *(2026-12-01 state-map fixes, owner's picks.)* The Journal and the Worry Box are **believably empty**: no real entry, date, feeling or worry shows, and what the decoy writes (entries, check-ins, edits, worries) lives in memory only, is never sealed, never grows the real Worry Box count, and is gone when the decoy ends; the real day is only ever read. Progress photos taken in a decoy are **memory only** (up to 24) and vanish with it. A walk in progress is never saved for later in a decoy (Section 12b). *(2026-12-03, owner's picks.)* The decoy hides what comes from behind the code wherever it shows: Core memories, AI day summaries, mood and energy trends, the day calendar's mood word, the Stamp book's journal count, the AI log's journal calls, the data export, and Privacy & Data's lines about sealed backups. It can't change or delete what it hides: the Core memory controls and the two tracking switches answer on screen and change nothing real, and deleting a workout space or a walk leaves its sealed pin or line. What never needed the code (friends, meals, workouts, iCloud sync, Delete everything, turning a backup off) is as it is outside a decoy; away hearts wait, unannounced, until it ends. Force-quitting Fernlet ends the hiding on the screens that need no code (the map, Core memories), and the Duress code page says so.
- **Silent wipe:** sub-second synchronous destruction of every key that opens a sealed byte — including the Secure-Enclave key, the biometric bypass copy, and the private-media keys — then a throwaway lock re-minted under the same PIN and a best-effort purge of rows and cloud copies. This is the ONE path that destroys the app lock itself. Afterwards the app always reads as locked, never as "Set up app lock": a failed re-mint is retried, and a wipe cut short (a kill mid-re-mint) still leaves a lock.
- **Recovery-lock:** local unlock keys destroyed but the corpus kept, recoverable only in person via QR mutual-auth from the user's enrolled second device (the custodian). The journal/Worry Box device fallback keys and the media keys deliberately survive — nothing in the recovery blob can give them back. **Honest description: a deliberate lock-out, never an erase** — "this phone can no longer open it, and neither can anyone holding this phone." The enrollment is retired (an armed recovery-lock is rewritten to decoy) if the device identity rotates, e.g. by "Delete everything".

Setup lives behind Settings → App lock; custodian enrollment is an in-person ceremony with a second device (Section 15).

Sealed store encryption key derivation:
- When an encrypted sealed backup payload is enabled, derive a 256-bit symmetric key from the dedicated **backup-escrow X25519 private key** (never the proximity/identity X25519, which is per-device and must not bind backups) using HKDF-SHA256.
- **Record format v2 (all new writes; security-hardening Phase 2, merge `2faf53e`; Verifiability §6.4):** every backup generation mints a 32-byte CSPRNG salt, stamped on every chunk of the generation (the head is written last as the commit marker) and mixed into the HKDF under the versioned info string `com.fernlet.sealed-backup.v2`. This bounds an escrow-key compromise to one derived key per generation instead of one key for every backup ever written. v1 records keep opening byte-identically under the legacy static derivation (empty salt, fixed info `com.fernlet.sealed-backup`); decode is fail-closed — v2 requires exactly 32 salt bytes, and mixed-format or mixed-salt chunk sets are rejected.
- Encrypt sealed backup payloads with AES-GCM (256-bit key, random 96-bit nonce per payload).
- The backup-escrow private key syncs via iCloud Keychain (E2EE). On any device the user signs into with the same Apple ID and Keychain access, the derived keys are available. The identity keys never sync.
- Key recovery: iCloud Keychain sync of the backup-escrow key is the primary recovery mechanism. If iCloud Keychain is unavailable on a new device, encrypted sealed data cannot be decrypted. The user must be informed of this at the time they enable encrypted backup. An optional 12-word **recovery code** (G9-2, PR #176, 2026-11-15) reopens the sealed backups on a phone without the escrow key; it recovers backups only, never a forgotten passcode (Section 19, "Key recovery"). *(Was "a formal recovery code mechanism is deferred".)*

Trust model:
- Trust on first use for friend public keys.
- Future handshakes must be signed by the same key.
- Key changes trigger a re-pair prompt.
- Trust, block, and revoke decisions key on the **full 32-byte Ed25519 signing public key**, not a short fingerprint prefix. The displayed fingerprint (≥16 hex characters) is a human-readable verification aid only — never the primary key for trust decisions.
- Friend handshakes require a physical-proximity confirmation: a UWB ≤-threshold tap when hardware supports it, or an explicit user confirmation step on non-UWB devices. Auto-proceeding on transport connect alone is not sufficient for friend mode.

## 3. Data Model and Storage Architecture

Storage zones:
1. Device encrypted local store: most app data. Synced to CloudKit private database (opt-in, default on).
2. Device-sealed store: period data, sensitive memory, journal narratives, intimacy logs, Worry Box notes, and photo bytes. AI/cloud modules cannot import raw types. Sealed types may be backed up to CloudKit as client-side AES-GCM encrypted blobs (see Section 19); every sealed-backup payload is opt-in and off by default, and period data backup is a separate hard opt-in. Journal text/emotions and local intimacy notes are sealed-store types today and, since security-hardening Phase 3 (merge `4ed7437`), first-class opt-in backup payloads. Sealed Core Data entities must be in a **non-CloudKit-mirrored** store configuration; period date metadata (dateKey, createdAt) must not appear in the CloudKit-synced store. The sealed `FernletPrivate` store file is **excluded from iOS/iCloud device backups by default for fresh installs**; existing installs get a one-time choice, never a silent flip (security-hardening Phase 6, merge `4a853d4`; Verifiability §6.6; Section 19).
3. Cloud minimal store: friend links, fuzzy state, ephemeral hearts, activity rosters.
4. Transient inference context: exists only during Foundation Models or Core ML calls.
5. Bundled read-only reference store: production target remains a compact USDA FoodData Central reference store plus curated entries for major restaurant chains. Current prototype ships a reduced JSON resource generated from Foundation Foods April 2026, SR Legacy April 2018, and a curated Branded Foods April 2026 subset (`USDAFoodItems.json`, 13,104 foods; 13,078 include at least one micronutrient and 12,302 include USDA portion or serving gram weights). This resource is never written to by the app; user-added/manual `FoodItem` records go into local app storage. Lookup checks the local food table seeded from the bundle plus user-added records.

Core device types:
- `User`: display name, goal type, macro goals, AI provider settings, and AI mode/status preference.
- `AIStatus`: prototype-visible status enum: `ready`, `sleepy`, `resting`, `off`. Production implementations may derive this from on-device availability, third-party quota, local manual-mode preference, and recent failures.
- `FoodItem`: a single ingredient or menu item. Fields: name, brand/source, servingSize, servingUnit (gram, oz, cup, tablespoon, teaspoon, ml, item, slice), macros (protein, carbs, fat), calories, micronutrients (see below), category (`.restaurant`, `.ingredient`, `.packagedGood`, `.produce`), source (`.usdaBundle`, `.aiResolved`, `.userAdded`), verificationPolicy (`.never`, `.yearly`, `.biannual`), lastVerified date, isFlagged bool, tags, and optional portion gram weights. All micronutrient fields are optional — absence means data not available, not zero. Prototype status: macros, USDA portion gram weights, and available USDA micronutrients are populated in the bundled JSON subset.
- `Micronutrients`: optional per-serving values captured on `FoodItem` and snapshotted on `MealLog`. Fields: fiber (g), sugar (g), saturatedFat (g), cholesterol (mg), vitaminA (µg RAE), vitaminC (mg), vitaminD (µg), vitaminE (mg), vitaminB12 (µg), folate (µg DFE), calcium (mg), iron (mg), magnesium (mg), potassium (mg), sodium (mg), zinc (mg), omega3 (g).
- `RecipeDefinition`: user-created recipe. Fields: name, servings, ingredients (array of `RecipeIngredient`: foodItemId, foodItemNameSnapshot, quantity, unit), perServingMacros (computed), perServingCalories (computed), perServingMicronutrients (computed, optional), notes, source (`.userBuilt`, `.aiParsed`), createdAt, updatedAt. Macros and micronutrients are computed live from current ingredient values. If an ingredient's `FoodItem` is updated, a "nutrition may have changed" notice surfaces on next view — no silent retroactive change. Prototype status: recipes can be created, edited, searched, noted, and exported; import and nutrition-change notices remain future work.
- A recipe may be made in named parts (e.g. a dressing made first, then the salad). Parts are an id partition over the recipe's own ingredients and steps; nutrition, scaling, grocery and logging count every row once. The `fernlet.recipe` wire stays version 1: a multipart payload carries the whole recipe flat with part-labelled steps plus an optional `components` count partition, so older builds read a flat recipe and newer builds rebuild the parts. A recipe may also use other saved recipes as ingredients; they travel with it as `subRecipes` (wire version 1, optional key), so the receiver gets them as recipes of their own.
- `MealDefinition`: reusable meal template, optionally assembled from `FoodItem` references. Stores macro and micronutrient values at creation time.
- `MealLog`: timestamped record with a reference to a `MealDefinition` or `RecipeDefinition` plus the target date. Stores a frozen `macroSnapshot`, `calorieSnapshot`, and `micronutrientSnapshot` captured at log time. Snapshots never change after logging — editing the source recipe or meal definition does not retroactively alter past logs.
- `Workout`: exercise details, duration, HealthKit refs, heart rate, active energy, source.
- `JournalEntry`: date, color tag, <=100 words, derived emotions, optional photo reference.
- `HygieneLog`: date and toggles.
- `HydrationLog`: date, container units, container type.
- `SleepRecord`: HealthKit-derived sleep data and derived quality score.
- `SicknessFlag`: active sickness window.
- `DailyHealthScore`: stored snapshot with component scores, weights, avatar state, sickness override, optional period phase enum, and `daySummaryText` (retired 2026-12-12: it held an AI-written summary. Nothing writes or shows it; the key stays so old rows decode, and any value found is cleared). An Edit day change rescores the stored day (Section 6).
- `ScheduledSnapshot`: per-day random 2pm-10pm local snapshot schedule.
- `DerivedSignal`: cached derived signals such as mood trend, energy trend, progression trend, intensity readiness, eating pattern, and log trends. Prototype builds store these locally; production builds keep derived signals on-device unless a specific privacy-reviewed sync path is added.
- `AIAnalysisRetry`: pending analysis item for meals, journals, recipes, or other AI-assisted flows that saved successfully but still need analysis retry.
- `CoreMemory`: user-visible memory, editable and deletable.
- `CustomizationItem` (`CustomItemModels.swift`) for wardrobe and Creation Studio items. *(2026-11-12: the earlier list also named `CoachingToneProfile`, `UserCreation`, `CreationCredit`, `UserCustomization` and `MilestoneProgress`; none exists in code. Coaching tone is future Phase 3 AI work, Section 20.)*

Device-sealed types:
- `CycleRecord` (one sealed record per cycle entry, clinical and narrative blocks in one ColumnCrypto blob) in `CycleRecordStore`, and `IntimacyLog` (`IntimacyLogRepository`), in `PrivateHealthStore`. *(Replaces the earlier `PeriodEntry` / `PeriodCycleHistory` / `PeriodPrediction` / `PeriodHealthTrend` names.)*
- The World map's sealed vault (`WorldMapVault` in `WorldMapStore`): fog cells, walk lines, places, passport, road trips (Section 12b).
- `SensitiveMemory` in `PrivateMemoryStore`.
- `Photo` in `PrivateMediaStore`.

Cloud-minimal types:
- `Friend`: display name, public key, fuzzy state, last active.
- `FriendLink`: peer relation.
- `Activity`: creator, title, type, participants, optional coarse location.
- `ActivityJoinToken`: ephemeral group activity trust token.
- `HeartSent`: ephemeral, ~24h, rate-limited.

Module boundaries are part of the privacy guarantee. The walled `AIProviders` module (and every provider on the AI provider ladder, [AI-Provider-Ladder-2026-07-23.md](AI-Provider-Ladder-2026-07-23.md): on-device Foundation Models first, deterministic fallback always; Private Cloud Compute and BYOK planned with iOS 27) must not import raw period types, period bridge signals, sensitive memory, photos, or raw journal text — a hard build error via `Scripts/spm-wall-check.sh`. *(One exception for photos, owner 2026-12-12: the one meal photo a person asks Fernlet to identify is handed to the on-device model by the app, Section 12a; the module still opens no photo store.)* *(This sentence used to name an `OHTTPProvider`, which was never built.)* `PrivateMediaStore` must not be importable by AI providers. `MemoryExtractionContext` must not import period modules.

## 4. Period Context Bridge

`PeriodContextBridge` is the only path from private period data to scoring or AI systems. It imports `PrivateHealthStore` read-only and exports abstract signals only:
- `PeriodPhaseSignal`
- `PeriodNutritionSignal`
- `PeriodExerciseSignal`

The bridge must not export raw period rows, exact historical period dates, symptom details, sexual activity data, or anything that can reconstruct a log.

Bridge signals are recomputed on demand and not cached independently. Deleting period data immediately causes bridge outputs to return `.unknown` or `.noData`.

Period predictions use pure calendar math, not AI:
- Rolling mean from last 6-12 completed cycles.
- Standard deviation for confidence window.
- Minimum 3 completed cycles.
- Weighted average for flow and duration.

Period health trends use statistical correlations in a `BGProcessingTask`, not AI:
- Sleep by phase.
- Mood by phase.
- Exercise by phase.
- Nutrition by phase.
- Symptom correlations.

## 5. HealthKit and Sensor Integration

Read authorization:
- Heart rate.
- Active energy burned.
- Sleep analysis.
- Step count.
- Workouts.

Write authorization:
- Fernlet writes logged workouts to HealthKit so they count in Apple Health and Apple Watch activity rings.
- Fernlet does not write sleep, hydration, journal, mood, or hygiene data. Period data is written to Apple Health only as an optional mirror while cycle sharing is on (Fernlet's sealed cycle store stays the source of truth), and an intimacy log's activity fact is saved as a HealthKit sexual-activity sample only after the 16+ gate and the user's opt-in (Section 5.1).

Workout sync:
- Fernlet-created workouts are written to HealthKit and store the resulting HealthKit UUID.
- HealthKit workouts not already linked are imported into Fernlet.
- Deduplication is based on HealthKit workout ID and source metadata.
- Settings include a HealthKit write-back toggle.
- Turning one kind off in Settings › Health ("Stop sharing") stops Fernlet reading that kind at once, background reads included; it never waits for a relaunch (2026-12-01).

Sleep quality derivation (since 2026-12-01; how the night felt comes first):
- The person's rating: great 1.0, good 0.8, ok 0.6, poor 0.35.
- The tracked score measures the night's hours against the band for the person's age: 8 to 10 h under 18, 7 to 9 h from 18 to 64 (and when the age is unknown), 7 to 8 h from 65. Inside the band 1.0; short of it, hours ÷ the band's lower edge, never under 0.3; up to an hour over 0.9; beyond that 0.75.
- With stages, the tracked score is 70% hours, 15% deep sleep (deep share ÷ 13%, capped) and 15% REM sleep (REM share ÷ 20%, capped), less a small amount for time awake beyond 45 minutes, rising to at most 0.05 at 1 h 45. Nothing comes off on a night rated good or great, or on a sick day.
- With a rating and hours: 60% the rating, 40% the tracked score. With hours and no rating: the tracked score alone. With no hours at all: the earlier formula.
- Hours typed by hand count when Apple Health has none.
- A night never scores lower than it did under the earlier formula (70% rating and 30% hours, plus a small stage bonus), which also stays as the sleep reading Move's readiness line uses.

WeatherKit is used only for gentle mood-recovery prompts and can use coarse location.

### 5.1 Intimate Tracking

Intimate tracking is built as an optional, sealed log. *(Updated 2026-11-12; this section was a placeholder.)*

- **Storage:** each entry is an `IntimacyLog` in `PrivateHealthStore` (`IntimacyLogRepository`), in the sealed, never-synced private store: an id, a day key, the event date and timestamps in the clear for querying, and a free-text **note that exists only as ciphertext**. The clinical fact of the activity lives in HealthKit as a sexual-activity sample, linked by `healthKitExternalUUID`; the log carries only Fernlet's note about it.
- **One funnel:** every write goes through the app's one intimacy funnel, which marks the encrypted backup upload owed (Section 19). Its opt-in sealed-backup payload (`intimacyLogs`) is off by default.
- On by default for a person the gate admits, who is asked once in onboarding, right after Apple's age
  answer, whether to keep it or turn it off. *(Owner, 2026-11-13; was "hidden by default and not
  requested during onboarding".)* The page follows Apple's own answer in that run: an age under 16, no
  answer, a failed request or a confirmation made by hand earlier never shows it.
- Available only at **16 or older**, established by the system age check in Section 5.2. The body
  profile age (typed in onboarding or Settings, or read from Apple Health) can only close it: under 16,
  the gate stays shut whatever Apple answered, because Apple answers for the Apple Account on the phone,
  which is not always the person's own. It never opens the gate. *(Owner, 2026-12-04; was "gates
  nothing".)* The onboarding page reads the age typed on its own step.
- Below the line (Apple's answer, or the person's own age) nothing lists, draws, asks about or names it: no onboarding page, Settings card or
  sentence, search row, quick-log tile (in Log or in its editor), Health row, Health read, request or
  change observer, backup switch, note or found-backup line. Settings keeps only the "Check my age with
  Apple" button, which names no feature, and not even that while the person's own age is under 16 (a
  re-check could not open it then). A person Apple never ruled on, whose own age is 16 or more, keeps
  the Settings notice and the search row that leads to it.
- HealthKit sexual activity access is requested only after the age gate passes and the user explicitly enables the feature.
- Hidden, under-16 and duress sessions open, decrypt, restore and write nothing (the gate is at the decrypt seam, Section 5.2).
- Revocation happens through iOS Health permissions; Fernlet guides the user to Settings rather than implying in-app revocation is possible.
- Never reaches AI, scoring, friends, or the trainer export.

### 5.2 Age Assurance

Two features carry age requirements: intimate tracking (16+, Section 5.1) and live-session mesh chat
(13+, Section 10). Both read one determination obtained from Apple's `DeclaredAgeRange` framework, which
returns an age *bracket* and never a birthday. Requires the `com.apple.developer.declared-age-range`
entitlement (public capability, no Apple approval).

One request asks for thresholds **13, 16, and 18** together — the framework accepts at most three, and
Fernlet has exactly three — so the returned bracket answers every gate and no one is prompted twice. 18
gates nothing today; it is requested so a future adult-only question needs no second prompt.

Rules, in order of precedence:
1. **Guardian communication limits win outright.** If the response reports
   `activeParentalControls.communicationLimits`, every interpersonal-communication gate closes whatever
   the age says. Checked before the age verdict so no bracket can get past it.
2. **Fail closed.** A device that has never asked allows nothing.
3. **A below-gate verdict is final** and cannot be overridden in-app. Only a later answer that carries an
   age replaces it: a decline, an error or a "sharing" answer with no bounds leaves it standing
   (`AgeAssuranceRecord.placedBelowAge`), so it can never bring the manual confirmation back. The open
   half of a bracket is not kept that way: what it had opened closes with it.
4. **Provenance is asymmetric.** A bracket with no provenance (`selfDeclared`, `guardianDeclared`, or
   `confirmed`) can *close* a gate but never *open* one — weak evidence of being old enough is not
   enough, while weak evidence of being underage is.

The two gates are deliberately **not** symmetric:
- **Intimacy (16+)** accepts a manual "I'm 16 or older" confirmation, taken behind a warning, when the
  system returns nothing. Refusing outright would strand adults whose Apple Account carries no age range,
  and the exposure is a private on-device log.
- **Chat (13+)** accepts **no manual confirmation at any confirmed age.** 13 is the line the system check
  exists to hold; a tap-to-confirm there would readmit exactly the under-13 user it is meant to stop.
  Consequence: manually confirming 16 opens intimacy but not chat, even though 16 > 13.

Prompted once during onboarding (Section 13). Settings offers a user-initiated re-check for every locked
state — including a below-gate verdict, because a birthday is the ordinary way out of one, and because a
lifted parental restriction is picked up the same way.

The determination is **device-local and never synced**: it describes the Apple Account signed in on this
device, so syncing it would carry one account's status onto a device signed in as someone else and put a
minor's status on the wire. It is stored beside the sensitive-surface visibility resolution and is
cleared by "delete everything" (see `Docs/PrivacyWipeCoverage.md`).

Enforcement is at the seam, never a UI condition. Intimacy flows through the same derived visibility that
gates the sealed-store decrypt path, so a locked device never opens an intimacy row. Chat is enforced at
**three** mesh seams — the `messages` capability is withheld from advertisement, sends refuse, and inbound
messages drop — because withholding a capability only informs well-behaved peers.

## 6. Scoring and Wellness Formula

Formula:

```text
weightedTotal = sum(weight_i * componentScore_i)
```

Components:
- Food.
- Exercise.
- Sleep.
- Hydration.
- Hygiene.
- Journal.

Goal weight vectors (each row sums to 1.0). The source of truth is `GoalWeights.forGoal(_:)` in `FernletKit/Sources/FernletScoring/Scoring.swift`; this table matches it as of 2026-11-12 (the earlier table had drifted from the code, and Sports Prep and Bodybuilding were missing). Eight goals:

| Goal           | Food | Exercise | Sleep | Hydration | Hygiene | Journal |
|----------------|------|----------|-------|-----------|---------|---------|
| Wellness       | 0.22 | 0.18     | 0.22  | 0.12      | 0.08    | 0.18    |
| Strength       | 0.28 | 0.28     | 0.18  | 0.12      | 0.04    | 0.10    |
| Weight Mgmt    | 0.30 | 0.22     | 0.18  | 0.14      | 0.04    | 0.12    |
| Mental Health  | 0.18 | 0.16     | 0.22  | 0.10      | 0.04    | 0.30    |
| Recovery       | 0.20 | 0.08     | 0.32  | 0.16      | 0.06    | 0.18    |
| Exploring      | 0.22 | 0.18     | 0.22  | 0.12      | 0.08    | 0.18    |
| Sports Prep    | 0.26 | 0.30     | 0.18  | 0.12      | 0.04    | 0.10    |
| Bodybuilding   | 0.28 | 0.26     | 0.20  | 0.12      | 0.04    | 0.10    |

Bodybuilding is hypertrophy on purpose with planned deload weeks, and is the only goal that turns on Move's day calendar.

The Weight Management goal applies a calorie deficit of 10% below estimated maintenance by default, which the user can change from none to 20% in 5% steps on the Nutrition targets card. Whatever they choose, the target never goes below 1,200 kcal (female) / 1,500 kcal (male) (1,200 kcal when no sex is set) or the estimated resting metabolic rate, and never above maintenance, and a calorie target the user sets outranks it. The rule is the same at every age. The goal also raises protein to 2.2 g/kg, the most of any goal (owner, 2026-12-22: the 2.2–3.3 g/kg range; a user who wants more sets their own protein target). Automatic protein never fills more than half the calorie target, and automatic fat gives way so that protein, fat and the 30% carb minimum fit inside it. Goals with no protein rule of their own aim for 1.5 g/kg at every activity level (owner, 2026-12-22; Plant-forward 1.4, Higher protein 1.6). For every goal, protein counts body weight in full up to a BMI of 25 for the person's height and half of anything above it (owner, 2026-12-22). The goal card states the deficit in effect; no weight-loss rate, target weight, or streak is ever shown. The care score never measures against this reduced target: its "enough food" mark is 70% of estimated maintenance. User goal is persisted at storage key `user-goal`, default `wellness`.

Avatar states:
- Thriving: >= 0.75.
- Okay: 0.50-0.74.
- Tired: 0.25-0.49.
- Resting: < 0.25.
- Sick: manual override. Color: terracotta. Label: "Sick". Rendered with terracotta body, mild blush, and drooped eyes.

Avatar emotions (2026-09-24, refreshed 2026-12-01; presentation only): a momentary feeling layered over the avatar state (happy, sad, tired, sleepy, asleep, hungry, thirsty, loved, comforted, playful, calm, frazzled), derived on-device by `CompanionEmotionEngine` from the state, today's latest journal/check-in tag, the mood trend, the last meal's time, water against target, the user's bedtime window, a friend's heart, a recent pet and opt-in body signals. Precedence: asleep > unwell (no emotion) > bedtime → sleepy > comforted > sad > tired (tag) > frazzled > playful > hungry > thirsty > loved > happy (tag) > tired (band) > calm > happy (thriving). Never synced; device-local only in the widget snapshot. Never on the friend wire, never exported, never in `DailyHealthScore`. A gentle day (tagged hard or tired, or no entry and a mood trend needing gentleness) never shows a happy-looking emotion; sad mirrors only a day the user tagged hard. Hunger and thirst are logging-gap cues (waking hours minus the 90 minutes before bedtime, silent when sick or resting), with a Settings switch to turn them off. The Home Screen widget shows happy/sad/tired/sleepy/asleep/hungry/thirsty; Lock Screen widgets show the state face, or asleep.

Sprout's state on screen (2026-12-01 state-map fixes, owner's picks):
- **The feeling reads the drawn band.** When a friend's gold hearts lift the band (Section 10), the feeling is worked out from the lifted band, and when a heart fades the band and the feeling drop back together. The widget carries the band for each number of hearts still showing, so the lift fades on time even with the app closed.
- **Asleep is said as asleep.** While Sprout sleeps, the Today card reads "Asleep · or hold it on the map" instead of the band, and the passport photo's VoiceOver label is "Sprout, Asleep."
- **The day rolls at midnight** even with the app left open, so Sprout's band and the Today card match the widget. Opt-in body signals are read again at midnight and on every return to the front, never carried over from yesterday.

Component score notes:
- Food scores eating enough first, then what was eaten. Enough (up to 0.75) is whichever is higher: the meals logged (1 meal 0.25, 2 meals 0.60, 3 or more 0.75) or 0.75 × the day's energy against 70% of the energy target (of maintenance, under Weight Management), capped. The energy part is read only once a body profile has been saved or Apple Health supplied one. Quality (up to 0.25) is protein against 80% of the protein target (0.10), variety by six plain food groups stamped when a food is logged, four for a full mark (0.08), and plants and fibre: fibre against 80% of its target together with whether a vegetable or fruit was eaten (0.07). A part is known when at least half the day's meals carry its data; an unknown part counts as 0.6, so a day typed by name scores 0.40, 0.75 or 0.90 for one, two or three meals, as before. Eating less never scores below the meals logged, overshooting never punishes, and no calorie number is shown for any of it. Micronutrient signals: a day where logged meals cover ≥50% RDI across most tracked micronutrients provides a soft positive nudge to the food score. A rolling 7-day window where a specific micronutrient is consistently below 25% RDI on days with micronutrient data produces a soft negative signal after 7 days and surfaces a dismissible preventive-care thought bubble after 14 days. Neither signal fires when fewer than 50% of the day's logged meals have micronutrient data, to avoid penalizing incomplete records. RDI reference values use standard adult FDA values; personalization by age, sex, or goal is a future enhancement. No clinical language is ever used in micronutrient nudges.
- Exercise is scored by goal family and by what the day called for (Move's readiness line, read as the day stood before its own sessions; never more than light in a deload week). Strength, Sports Prep and Bodybuilding need a session at that level: 1.0 when it fits, 0.90 harder, 0.80 lighter. Wellness, Exploring, Mental Health and Weight Management take any session of 15 minutes or more as 1.0, whatever its level, and a very active day with no session (10,000 steps, 500 active kcal or 30 exercise minutes) as 0.85. Recovery takes a light session, or any session on a day that called for rest or light, as 1.0 (otherwise 0.90), and a walk-level day with no session as 0.90. A session under 15 minutes counts as movement: 0.60, or the day's activity score when that is higher. A rest day counts (0.85, or 0.95 with a walk-level day) only when the day called for rest because of training (two hard sessions or a heavy load in the last three days) or because resting heart rate and HRV say recover; Move then shows one plain line, "Resting today is part of training.", with no number (not on a day marked sick, when exercise carries no weight). A workout whose level or length is unknown scores as before, 0.90 plus the activity bonus; a level nobody set (a strength session logged with no RPE, a planned workout ticked done) counts as unknown. A session saved with no minutes takes the time its own sets add up to when that reaches 15 minutes. A workout from Apple Health takes its level from its effort rating (1–3 light, 4–6 moderate, 7–10 hard; the person's own, else Apple Watch's estimate), else, for cardio-type workouts, from its average METs or its active energy over weight and time (under 3 light, 3 to under 6 moderate, 6 or more hard). With several sessions the best one counts. A day with no session and no earned rest scores as before: 0.45 plus the activity bonus.
- Sleep puts how the night felt first and reads tracked hours, stages and time awake under it (Section 5, "Sleep quality derivation"); missing data never lowers a night.
- Hydration uses container units over daily target; sickness and period signals may adjust target.
- Hygiene component score is `completedToggles / totalToggles`.
- Journal: any written entry earns the full journal component (1.0), whatever its feeling tag. A day whose only entries are one-tap mood check-ins earns half the credit above not journaling, 0.775 (0.55 + 0.45 ÷ 2), so a check-in always scores above writing nothing; a written entry the same day still earns the full 1.0. A day with no entry scores 0.55. The tag never lowers the score — it is kept only as an unweighted mood reading used by the period bridge.
- The cycle-phase comparison (`PeriodContextBridge`) keeps reading the earlier food, exercise and sleep formulas, kept beside each day's score as unweighted readings that never enter it, so phases are never compared across two scales.

`FoodItem` verification policy:
- `.never`: USDA bundle commodity ingredients (flour, oil, eggs, common produce). Nutritional profiles are stable; these are never flagged.
- `.yearly`: AI-resolved ingredients, branded packaged goods. Formula or labeling changes are rare but possible.
- `.biannual`: restaurant and fast food menu items. Menus change seasonally; items may be reformulated or discontinued. When an item is flagged, the next AI-available meal parse re-verifies and replaces the stored values.

`FoodItem` lookup order when parsing a meal description:
1. Exact name match in user's local store → use immediately.
2. Fuzzy match in user's local store or USDA bundle → suggest match; user confirms.
3. No match → AI resolves (Foundation Models inference or web lookup) → save to user's local store → use. Future parses of the same item hit the store directly.

Sickness override:
- Avatar switches to sick regardless of computed score. UI surfaces a small terracotta "resting today" chip on the home screen.
- Exercise weight is set to zero and moves to sleep (50%), hydration (30%) and hygiene (20%).
- Hydration target increases 20%.
- Sickness state persisted at key `is-sick-{YYYY-MM-DD}` (per calendar day; auto-clears at midnight rollover). Default false.

Snapshot rules:
- One per local calendar date.
- Random intended time between 2pm and 10pm local.
- Rolling absolute 24h window.
- If app is closed, fire on next open with intended timestamp.
- First-day limited history uses a high-but-not-perfect seed.
- A past day's stored score and band are worked out again when Edit day changes what it holds (owner's pick, 2026-12-01, for meals and workouts; sleep, water, care tasks and journal entries too since 2026-12-12), so Journal, the data export and the trainer export read the new score. Live-only boosts such as gold hearts still never reach a stored day.
- Each stored day records which formulas made it (`formulaVersion`: 3 since 2026-12-01, the richer food, exercise and sleep scores). A stored day is not rescored when the formulas change.
- Past days' scores are stored by a background pass after launch, with no AI: once per calendar day, newest first, at most 10 days a run, for days with a meal or a workout logged in Fernlet. It stops in a decoy and once "Delete everything" or an app-lock reset begins. *(2026-12-12. The rows used to be stored beside the AI day summaries, so a phone with no on-device model had none.)*

## 6a. Derived Signals

Derived signals are computed from existing logged data. No AI involved. `computeDerivedSignals(state)` returns `{moodTrend, energyTrend, eatingPattern, progressionTrend, intensityReadiness, computedAt}`. Recomputed after any data save.

`recentWorkouts` state array: cap 30, persisted at `recent-workouts`. Every workout save appends to it.

Signal definitions:

- **moodTrend** (`improving | stable | declining | volatile | insufficient data`): computed from journal emotion tag scores over the last 7 entries. Compare first-half average to second-half average; flag `volatile` if variance is high. Requires ≥4 entries to produce a non-insufficient result.

- **energyTrend** (`high | steady | low | depleted | insufficient data`): derived from today's sleep quality score plus hydration progress. No minimum history required.

- **eatingPattern** (`varied | repetitive | insufficient | on track | insufficient data`): computed from distinct meal names in `recentMeals`. Requires ≥3 logged meals.

- **progressionTrend** (`progressing | plateau | regressing | insufficient data`): derived from recent workout count and average RPE across `recentWorkouts`. Requires ≥3 recent workouts.

- **intensityReadiness** (`ready for hard | ready for moderate | needs light | needs rest`): synthesizes moodTrend, energyTrend, progressionTrend, and the sickness flag. Sickness always forces `needs rest`.

Signal display strings are lowercase and plainspoken. Signals never alarm the user.

Home screen `SignalsCard` shows mood, energy, and readiness as chips. Tapping opens `TrendsModal` with all five signals and plain-language one-line explanations. Move screen header shows "Today's readiness" when `intensityReadiness` is not `insufficient data`. `intensityReadiness` is passed as context to `aiSuggestWorkout`.

## 7. AI Layer and On-Device Intelligence

AI tiers:
1. Apple Foundation Models on-device by default.
2. Third-party AI, explicit per-feature opt-in, off by default. The transport originally specified
   here was OHTTP; that tier has since been redesigned as the provider ladder
   ([AI-Provider-Ladder-2026-07-23.md](AI-Provider-Ladder-2026-07-23.md) §8) — see §17.

> **Implementation status — Phase S3 is COMPLETE and enforced (corrected 2026-08-20).** This
> paragraph previously read "required but not yet implemented" and made that the gate on any
> third-party AI path. That was wrong, and dangerously so in both directions: it understated the
> privacy protection the app actually ships, and it invited a reader to go *build* a wall that
> already exists (or to treat the existing one as provisional and route around it). All four
> required pieces shipped and are load-bearing today:
>
> - **Module boundaries.** `PrivateHealthStore`, `PeriodContextBridge`, `PrivateMemoryStore`,
>   `PrivateMediaStore` and `AIProviders` are real SPM modules in `FernletKit/Sources/`. (The spec's
>   `ContextBuilder` shipped under the name **`AIContext`** — same role: the AI-facing control plane
>   that builds payloads, holds the audit log, the call quota, the model router and the Memory
>   Agent.) A forbidden cross-wall `import` is a **hard build error**, not a review catch:
>   `Scripts/spm-wall-check.sh` builds with `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`, and
>   `Scripts/spm-wall-selftest.sh` plants a violation to prove the check still bites.
> - **Typed per-request `AIContextPayload` allowlists.** `AIContext/AIContextPayload.swift` — a
>   `Sendable` marker protocol whose conformers enumerate the exact fields that may enter a prompt.
>   Anything not expressed as a payload field cannot reach a model. Each payload carries a frozen
>   `payloadKind` token and `includedFieldNames`.
> - **The local AI audit log.** `AIContext/AIAuditLog.swift`, device-local, recording `payloadKind`
>   and field *names* only — never values. It is cleared by "Delete everything"
>   (`aiAuditLogStore.clear`; see [PrivacyWipeCoverage.md](PrivacyWipeCoverage.md)).
> - **The Memory Agent diagnostic filter.** `AIContext/MemoryAgent.swift` applies three layers to
>   every Tier-2 record before it can reach a prompt: a fail-closed destination allowlist (only
>   `companion-thought` payloads may receive behavioral context, and since 2026-12-12 that prompt
>   sends none), a recency/confidence filter, and the
>   diagnostic-language post-classifier (`FernletDomainModel/DiagnosticLanguage.swift`), which the
>   storage side reuses to screen memories before they are persisted (§8).
>
> **The invariant that remains, and is now the operative one:** Tier-2 memory must not reach any
> prompt except through the Memory Agent, and no third-party or cloud AI path may be introduced
> that reaches around these boundaries. `payloadKind` and `allowedPayloadKinds` are **frozen
> English tokens** — the Memory Agent compares them by exact equality and its miss path is a silent
> `return ""`, so localizing either side would strip behavioral memory from every companion thought
> with no error anywhere. Do not translate them.

Foundation Models notes from Apple documentation:
- `SystemLanguageModel.default.availability` must be checked at runtime.
- Availability depends on Apple Intelligence support and user settings.
- `LanguageModelSession` handles one response at a time.
- Guided generation uses `Generable`, `Guide`, and generation schemas.
- Context window limits must be respected; exceeding it throws a generation error.

Foundation Models is used for:
- Journal emotion extraction.
- Journal memory extraction.
- Sensitive memory rewriting.
- Memory agent retrieval/filtering.
- Natural-language forget/edit parsing.
- Workout suggestions.
- Meal suggestions.
- Recipe parsing.
- Coaching tone wrapper copy *(future, Phase 3 — not built; Section 20)*.
- Mental-health diagnostic-language classifier around memory output.

Every AI-assisted feature must have a deterministic fallback:
- Meal analysis falls back to a manual stub with macros zeroed, `confidence: Manual`, and `needsRetry: true`. The original description is added to the meal retry queue (cap 20, persisted at `retry-queue`).
- Workout suggestion falls back to a curated local template library (`WORKOUT_TEMPLATES`) bucketed by energy level (low / moderate / good), two templates per bucket.
- Journal analysis falls back to saving the entry only, returning empty memory sets so the journal write still completes. Entry marked `savedWithoutAI: true`.
- Goal crafting falls back to editable local templates (`GOAL_TEMPLATES`) by goal type and level (beginner / intermediate / advanced).
- Thought bubbles fall back to a hardcoded ambient observation bank (`FALLBACK_THOUGHTS`, ~10 entries).
- Recipe parsing falls back to a manual macro + servings entry form.

All fallback notices use Fernlet voice: "Saved without analysis. You can fill in macros yourself." Never surface raw provider errors, HTTP status codes, or rate-limit language.

Voice messaging bank (`VOICE_MSGS`) categories:
- `loading` — per-feature loading phrases (meal, workout, journal, goal, recipe, thought); pick randomly per use.
- `error` — rateLimit, network, parse, timeout, aiOff, resting, generic.
- `empty` — meals, workouts, journals, goals, memories, signals.
- `status` — one-line status label per AI state (ready / sleepy / resting / off).
- `statusDesc` — longer explanation for the AI status modal.
- `fallback` — per-feature notice shown when a fallback path is used.

All strings match the app's warm, plainspoken voice. Example error tone: "The little one needs a rest" not "Rate limit exceeded."

AI status thresholds and tracking:
- `AI_BUDGET_SLEEPY = 30` calls per day. Status transitions to `sleepy` at this threshold.
- `AI_BUDGET_RESTING = 60` calls per day. Status transitions to `resting` at this threshold.
- `AI_RESTING_COOLDOWN_MS = 300000` (5 minutes). Status also transitions to `resting` if the most recent error was a rate-limit within this window.
- `_aiCallsToday`: date + count, resets at midnight rollover.
- `_aiLastError`: `{type, at}` — error type and timestamp of most recent failure.
- `_aiUserOff`: bool, persisted. User-selected manual mode.
- `getAIStatus()` returns `ready | sleepy | resting | off`. The AI call wrapper refuses calls and throws a voice-matched error when status is `resting` or `off`.

AI status indicator: a small pill visible in the home screen header. Tinted by status (moss for ready, goldenrod for sleepy, lavender for resting, slate for off). Tapping opens a modal with the `statusDesc` explanation.

Settings include an AI mode/status row and a user toggle to flip `_aiUserOff`:
- `AI ready`: feature calls can run normally.
- `AI sleepy`: low quota or constrained availability; prefer deterministic fallbacks for nonessential features.
- `AI resting`: unavailable, rate-limited, model not ready, or provider unreachable.
- `AI off`: user-selected manual mode. All AI features use deterministic fallbacks.

Meal retry queue behavior (updated 2026-12-01, state-map fixes):
- Failed meal parses save the original description to `retry-queue` (cap 20; a record ages out after 14 days).
- A badge on the Food tab shows the queued count when greater than zero.
- The Food screen's "N pending" card offers **Retry oldest**, which re-estimates one meal at a time in its own day and slot. A better answer replaces the rough guess and keeps the meal's photo, slot and logged time; the photo is never deleted. A retry that lands on the same rough guess leaves the meal exactly as it was and drops it from the queue. A meal edited or removed while the model ran is left alone.
- The card is hidden while a retry could not reach the model (AI off, an iPhone that can't run it, or today's budget spent); the meals stay queued and the card comes back once a retry could use AI. *(There is no automatic retry on app open; this list used to promise one.)*

Recipe parsing function shape: `aiParseRecipe(text)` takes up to 4000 characters of recipe text and returns `{name, servings, ingredients: [{name, quantity, unit}], note, quality}`. The parser extracts ingredient names and quantities; macros and micronutrients are resolved by looking up each ingredient in the `FoodItem` table rather than having the AI estimate them. Unresolved ingredients are queued for AI resolution and saved back to the table. Falls back to the manual ingredient builder when AI is unavailable. The recipe modal follows the same two-step pattern as meal entry: paste/parse → review ingredient list + per-serving macros → save.

Retry queue behavior (general):
- Failed meal, recipe, journal-memory, or derived-signal analyses save the user's input immediately.
- The saved item receives a small pending-analysis badge where useful.
- When AI becomes available again, batch retries may run opportunistically if the user has enabled AI.

Time limits, long pages and recipe links (2026-12-01 state-map fixes, owner's picks):
- **Every model call has a time limit.** 45 s to read a recipe or product page (pasted, shared, pictured or linked recipe text, Re-import, product import), 20 s for a swap suggestion and Adjust with AI, 30 s for background work (the journal memory line); meal analysis keeps its 15 s and the Home thought its 3 s. A call past its limit is cancelled and takes that feature's ordinary fallback; link and product import say "That took too long. Try again."
- **Long pages are cut before the model reads them:** recipe link import and Re-import send the 4,000 characters around the ingredients heading, product import the 4,000 around the nutrition label. A page that still won't fit says "This page is too long to read on this iPhone. Paste the recipe's text instead." (product import: "…Enter the label yourself instead.").
- **A recipe link says why on-device AI can't read it,** one line per reason: "Apple Intelligence is off on this iPhone, so this page can't be read. You can paste the recipe's text instead.", "Apple Intelligence is still getting ready on this iPhone. Try this link again in a little while." and "Apple Intelligence can't read recipes in this language yet." Only an iPhone that can't run Apple Intelligence at all is told it is the device.
- **Queued recipe links wait** without spending one of their tries while AI can't run today (still getting ready, Apple Intelligence off, Fernlet's AI switch off), as they already did for a spent budget; the 7-day limit still drops them.
- **The Home thought is checked:** one line, at most 140 characters, with no diagnostic words (the Memory Agent's classifier, Section 8). Anything else shows the fixed thought instead.
- **Day summaries are not AI** (owner's pick, 2026-12-12). The model's read like poetry on iOS 27 and invented details before it; a faithful one was plain enough for code to write in all three languages (Section 15, "The day's line").
- Settings' AI card and Move's Adjust with AI follow on-device AI availability as it changes (for example a model finishing its download) without leaving the screen.

Vision/Core ML is used for:
- Meal photo analysis: the one photo the person asks about, on the device only (Section 12a).
- Moderation classifier for user-created item designs.

No AI is used for:
- Period predictions.
- Period health trends.
- Scoring formula.
- Milestone progress.
- Closeness score.

Token budgets must be enforced by context builders. Payloads must be typed per request and unit-tested against forbidden fields.

AI audit log records locally:
- Request type.
- Provider.
- Field names, not values.
- Whether period context was included.
- Success or failure.

## 8. Memory System

Two tiers:

Core Memory:
- User-visible, editable, deletable.
- Safe durable facts: people, work, places, pursuits, preferences, themes, injuries/limitations.
- May be included in third-party AI only with explicit opt-in per feature.

Sensitive Memory:
- Opaque to user, never browsable, never exportable, never transmitted in production builds.
- Categories: emotional context, relationship friction, financial stress, grief, intimacy, photo-surfacing exclusion, other.
- Used only by on-device AI through the Memory Agent in production builds.
- Prototype exception: test builds may expose Tier 2 memory in a local debug/prototype view for inspection. This must be labeled as a prototype-only privacy exception, disabled for production, and never described to users as the production privacy model.

Sensitive Memory categories (enum `SENSITIVE_CATEGORIES`): `emotionalContext`, `relationshipFriction`, `financialStress`, `grief`, `intimacy`, `photoSurfacingExclusion`, `other`.

Caps: Core Memory cap follows existing system limits. Sensitive Memory cap: `MAX_SENSITIVE = 150` entries.

Journal analysis extracts both Core and Sensitive memories in a single inference pass. Return shape: `{thoughtBubble, emotions, coreMemories: [...], sensitiveMemories: [...]}`. The prompt must explicitly forbid clinical labels in both sets.

Hard deny list:
- No generated mental-health diagnostic or pseudo-clinical labels.
- `DIAGNOSTIC_PATTERNS` is a regex array matching: depressed, anxious, ADHD, bipolar, traumatized, burned out, codependent, avoidant, OCD, PTSD, insomnia, panic disorder, eating disorder, manic, dissociation, narcissism.
- A `containsDiagnosticLanguage(text)` post-classifier runs on every proposed memory before storage; any match is silently rejected.
- User-provided self-descriptions may be stored only as direct quotes in Sensitive Memory.
- Period data never enters memory extraction because memory extraction cannot import period modules.

Memory Agent is the only reader of memory stores. It filters facts by request type, context type, recency, max facts, and destination.

Natural-language forget: `aiNaturalLanguageForget(command, coreMemories, sensitiveMemories)` returns `{coreToRemove: [indices], sensitiveToRemove: [indices], confirmation: "warm 8–15 word phrase"}`. Confirmations are warm, not transactional ("Forgot anything about your old job." not "2 entries removed.").

User controls:
- Browse Core Memory grouped by category; each entry is inline-editable (tap text → editable input; saving sets `userEdited: true`).
- Browse Sensitive Memory grouped by category in prototype builds only (labeled "visible in test mode — would be invisible in the real app").
- Natural-language forget input applies to both tiers.
- Wipe Core Memory (with confirmation).
- Wipe Sensitive Memory (with confirmation).
- Turn extraction off.
- Export both memory tiers as a single JSON download (Core + Sensitive; production builds may restrict Sensitive export).
- Sensitive Memory cannot be viewed, revealed, or exported in production builds.
- Prototype exception: a readable local Tier 2 view may exist for test builds only, clearly labeled.

## 9. Proximity Handshake Protocol

Prototype direction:
- Proximity handshake should start earlier than cloud-backed friend systems.
- First implementation goal is local identity exchange and local file sharing between two devices.
- Cloud-backed multi-person group sharing comes after the two-device QUIC/NearbyInteraction path works reliably.
- Trainer/nutritionist sharing uses the same local-first transport and should not require cloud.

Core architecture:
- **QUIC with TLS 1.3 over Network.framework** handles discovery and transport, inside the external ProximityKit package (github.com/bowman-mw/proximitykit, pinned exactly). Discovery is Bonjour (`_fernlet-mesh2._udp`, `_fernlet-near2._udp`, `_fernlet-recipe2._udp`, which carries recipes and, since 2026-12-17, workouts, and `_fernlet-catchup._udp` for a household's devices catching up in person, switched on 2026-12-17) on the local network and Apple peer-to-peer Wi-Fi; cellular is prohibited. Each listener presents an app-minted, never-persisted, self-signed ECDSA P-256 certificate, valid 24 hours and minted fresh per session or presence epoch. TLS accepts any certificate, so peer authentication belongs to the app layer. The mesh binds an Ed25519-signed channel introduction to the TLS 1.3 exporter secret, and the pair and presence radios carry Ed25519-signed identity envelopes. Sensitive payloads are also sealed end to end inside the channel: `IdentityService.seal` (ephemeral X25519 → HKDF-SHA256 → ChaCha20-Poly1305), and AES-GCM with a per-recipient key wrap for mesh-routed friend photos.
  > **Reconciled 2026-10-17:** until the QUIC cutover of 2026-09-21 this bullet specified MultipeerConnectivity (`MCSession` with `encryptionPreference: .required`, and `payloadEncryption: .sealedTo(…)` for 1:1 payloads). MultipeerConnectivity was deleted from the app on 2026-09-22 (see [Plan-ProximityKit-Network-Migration-2026-08-27.md](Plan-ProximityKit-Network-Migration-2026-08-27.md) §28.8–§28.9).
- NearbyInteraction handles UWB ranging.

Apple documentation notes:
- `NISession.discoveryToken` is exchanged over a separate transport.
- `NINearbyPeerConfiguration(peerToken:)` starts peer interaction after token exchange.
- NearbyInteraction provides distance/direction and is not secure access control by itself.
- Runtime capability checks are required.

Handshake supports:
- Add friend.
- Join activity.
- Open shop.
- Generic presence/appearance refresh.

Flow:
1. User initiates a handshake flow.
2. App starts Bonjour advertising and browsing over QUIC (Network.framework, TLS 1.3) through the external ProximityKit package. *(Was "BLE advertising"; there is no CoreBluetooth use — Section 18.)*
3. Both users confirm.
4. Signed handshake packets are exchanged.
5. NearbyInteraction ranging starts.
6. Physical confirmation through the UWB proximity gate: within 25 cm, held 1 s. A device without UWB confirms by hand instead (optionally upgraded by a signed-QR scan); see Section 1.
7. Side effects commit based on intent.
8. Appearance sync always refreshes on successful friend handshake.
9. Session ends; no persistent connection.

Handshake packet includes protocol version, intent, sender public key, display name, avatar snapshot, NI discovery token, optional activity context, nonce, timestamp, and Ed25519 signature.

Group activities use direct host handshakes for small groups and cloud-assisted cascading trust for larger groups.

## 10. Friend System and State Sharing

### Live-Session Messaging

Peers in an active in-person session can exchange short text messages. Session-scoped by construction:
the transcript is memory-only, never enters a snapshot, and is dropped at every session-end path — there
is no offline queue and no history.

**Gated at 13+ (Section 5.2), with no manual confirmation available at any age.** Enforced at three mesh
seams, because any one alone is insufficient: the `messages` capability is withheld from advertisement so
peers skip the device in the room broadcast; sends refuse; and inbound messages drop, since a peer on a
modified build or holding capabilities cached from an earlier session can still transmit. A guardian's
`communicationLimits` closes the feature independently of age.

**Report and the send filter (App Review guideline 1.2, 2026-10-15).** Every message from another
person offers "Report…" (touch and hold, and a VoiceOver action); a session photo from another person
offers it in the photo review and the wall viewer. Report runs the same people-report flow as Friends &
Blocks: the report is recorded on this device only, the sender is blocked, their messages leave the
transcript at once, a reported photo is deleted the way declining it would delete it, and the
developer contact route is offered. A device never offers Report on its own messages or photos. On
send, a draft holding a word from a short list of widely recognized English slurs (stored as SHA-256
digests; whole-word matching after case, diacritic, substitution and repeated-letter folding; ordinary
profanity is not on it) is not sent, and the panel says so gently with the draft kept. Received
messages are not filtered: the sender's device filters, and the receiver can report.

> **Spec gap:** the wire format, dedup/rate-limit, and sanitization rules for this feature are
> implemented but not yet written up here. Only the age gate and the report/filter rules are specified
> above.

### Hangouts and Friends Nearby (2026-12-01 state-map fixes)

The owner's picks for how an in-person hangout starts, waits and ends:
- **Friends nearby gives up honestly.** After 5 minutes with nobody found, the page says "Stopped looking. Nobody turned up nearby." with **Look again**, which searches for another 5 minutes. While photos from the last hangout are still waiting for review, it says "Choose what to keep from your last hangout first." with **Choose photos**.
- **Tapping phones goes through while photos wait.** A tap both people said yes to (and a road trip's one-tap catch-up) connects even while the photo review is pending; the photos stay waiting. A hand-off that runs out is told once: Sprout says "Couldn't connect. Try tapping again."
- **Join requests are asked wherever you are,** on any tab once nothing is presented over it, by exactly one prompt, and are declined after 5 minutes unanswered.
- **A hangout ended from the other side leaves this phone by itself** once no photos are waiting, so the hangout button goes, the shop button comes back and tapping phones works again. The keep-as-friends prompt still shows.
- **Blocking or reporting someone mid-hangout** asks the hangout to remove them. With just the two of you, the hangout ends. With three or more, they stay until another member agrees, and the notice says so: "{name} is blocked" / "They stay until someone else in the hangout agrees. You can leave now.", with **Leave hangout** and **Stay**. The Block confirmation no longer promises to drop them from the hangout.
- A hangout whose link blips (someone walks out of range) keeps looking for them within its 5-minute window while the person is elsewhere in the app, instead of shutting its radios.

### Trainer and Nutritionist Sharing

> **Direction (2026-11-12):** the professional side is **Fernlet Coach**, a separate iPhone/iPad/Mac app, paired in person over ProximityKit and fed by signed `fernlet.com` plan links. It is specified in [Plan-FernletCoach-ProximityKit-2026-10-01.md](Plan-FernletCoach-ProximityKit-2026-10-01.md), which supersedes parts of [FernletCoach-Specification-2026-07-19.md](FernletCoach-Specification-2026-07-19.md); it is Phase 3 work (Section 20). The in-app trainer export (`TrainerExportBuilder`) ships today and the rules below still govern what it may carry. The "open product decision" further down is answered by this direction.

Fernlet should support a local-only professional sharing mode for a personal trainer, nutritionist, coach, or similar trusted helper. The first version should use the same proximity transport as the handshake system (QUIC over Network.framework via ProximityKit), with no cloud requirement.

Shared data should be explicit and reviewable before transfer. Candidate export bundles:
- Workouts over time, including exercise names, sets, reps, weights, duration, and perceived effort.
- Nutrition summaries over time: macro and micronutrient totals per day from `MealLog` snapshots, meal names, nutrient gaps, and derived eating patterns. Recipe ingredient lists are not exported — only the computed per-serving macro and micronutrient values that were logged.
- Hydration, sleep summary, sickness mode windows, derived signals, and goal type when the user chooses to include them.
- Excluded by default: raw journal text, Sensitive Memory, period data, photos, friend data, location, recipe ingredient details, and any hidden/debug-only prototype fields.

Open product decision: this can be implemented either as another authenticated view inside Fernlet or as a separate companion app. Default recommendation for v1 is an in-app `Trainer/Nutritionist Export` view because it avoids a second app, keeps consent screens close to the data, and can still transfer files locally over Bluetooth/proximity. A separate app should be considered only if the professional workflow needs its own long-lived dashboard, client roster, or App Store positioning.

Friend limits:
- Up to **12 friends total**: 8 core friend slots plus 4 additional close friend slots.
- Close friends are not added as a separate relationship. They are the 4 friends with the highest
  closeness, promoted automatically; the remaining friends occupy the core slots.

Closeness score (deterministic, no AI, trailing 30 days, computed and kept on-device):
- Derived from in-person interaction signals recorded over the last 30 days: in-person friend
  sessions (weighted most heavily, since friend primitives require physical co-location), photos taken
  together, recipes/clothing shared and accepted, and hearts sent and received. More recent days count
  for more than older days (linear decay across the 30-day window).
- Hearts count at most once per direction per day toward closeness, so sending many hearts can never
  outweigh real in-person time.
- Closeness is a private, per-device view. A friend never sees their closeness value or whether they
  occupy one of your close slots. Closeness never leaves the device and is never synced to iCloud.

Close-friend promotion (evaluated once per day at local midnight, with hysteresis to avoid churn):
- The 4 highest-closeness friends hold the close slots. An empty close slot fills freely with the
  next-highest friend.
- To keep the close circle stable, a challenger displaces the lowest-scoring close friend only when it
  leads by a clear margin, and a newly promoted close friend keeps its slot for a short minimum period
  before it can be challenged. At most one close slot changes per day.
- Blocking, removing, or revoking a friend frees their slot immediately.
- When you already have 12 friends, adding another drops the lowest-closeness core friend to make
  room (or declines the new friend) — a close friend is never dropped to admit a new acquaintance.

Friends see:
- Fuzzy state only: thriving, okay, struggling.
- Cached appearance from last in-person handshake.
- Send-heart button.

Friends never see:
- Numeric score.
- Component breakdown.
- Goal type.
- Cycle phase.
- Raw health data.

Hearts:
- Rate-limited to one per friend per day.
- Receiver gets decaying health-bar bonus segments for about 24h.

Gold hearts (`GoldHeartRules`, `FernletStore+GoldHearts.swift`):
- **Given by friends in person, never earned.** A heart a friend gives in person shows as a gold heart.
- Each lasts **12 hours**; **at most 2** show, and count, at once.
- Each adds one half heart (1/12) to the **live** care score only. Two can lift the companion one state; a sick day still reads as sick.
- Display only: the stored day score, the nearby-friend broadcast, exports and the trainer summary never see the boost, so a friend's visit cannot rewrite history.
- Drawn after the six hearts (Home's status plate, widgets, Lock Screen).
- Sprout's feeling follows the lifted band, and both drop back together when a heart fades, in the app and on the widget with the app closed (Section 6).

### Household

A household is up to 8 people who live together. Each joins in person and says yes on their own device. A person can add their own other device by scanning a code between the two. Nobody can be added from afar, and leaving tells nobody.

Lasting things sync through iCloud, sealed so only the household's devices can open them: recipes and their versions, ingredients, scanned products and custom foods, the grocery list, the home gym's equipment, the house with its plants and pets, and how each member's companion looks. Joining shares only a person's name and how their companion looks; a person chooses what else to put in.

Today's things pass only in person: dishes on the table, leftovers, and joining a walk.

Never shared: who ate what, amounts, what anyone logged or didn't, goals, scores, hearts, workouts, sleep, mood, journal, cycle, intimacy, map history, and who is home. No serving counts, read receipts, reminders or chores. Nothing is ever logged for someone else.

A household says whether it shares most meals or just the basics (roommates). It only sets where new recipes, dishes, leftovers and groceries start; basics are a list of names the household agrees on. Things marked Just you or Mine are never sent to the household. No cost splitting and no turns.

A recipe carries the name of the person who added it, and only they can change it. Anyone can make a version, which is a recipe of its own linked to the original; a change to the original never changes a version or a meal already logged. A leaver's recipes stay and nobody can change them; the leaver keeps a copy of every recipe.

A pet may show that it had a walk today, with no name, time, distance or route. This line is off until the person who walked turns it on, and it syncs with the pet. It is the one of today's things that does.

One person's Delete Everything never changes what others hold. Recipes, versions and products they put in stay with their name, and the delete screen says so.

## 11. Photowall

Purpose: photos of real moments, not curation.

Rules:
- Photos are stored in `PrivateMediaStore` with encryption.
- Photos never leave the device to be read by AI. The one exception to “AI never sees a photo” is the meal photo a person has just taken or chosen and asked Fernlet to identify: Apple's on-device model may read that one picture on iOS 27 and later. It never goes to Private Cloud Compute or any other provider, and AI code can't open the sealed photo store. Photos reach the cloud only via the opt-in encrypted photo backup (Section 19), where Apple sees only ciphertext.
- No face recognition.
- People tags come from handshake metadata or manual tagging.
- Hard cap of 1000 photos, warning at 900, FIFO eviction at 1000.

Sources:
- One photo per participant during active handshake.
- One photo per journal entry; camera first, library behind extra tap.

Photos stay in `PrivateMediaStore` by default and are not synced to iCloud Photos. Custody is split into two keys under `com.fernlet.private-media` (security-hardening Phase 5, merge `9388aec`; Verifiability §6.3):

- The **friend photo wall** keeps backup-restorable custody permanently — a deliberate product decision, unchanged, because the wall's whole value is surviving onto a replacement phone. Friend photos remain included in standard iCloud device backup through the app container.
- The user's **own photos** — meal, recipe, and gym-progress bytes plus the sealed progress index — live under a second key row (`…ownContentKey`) that is re-bound in place (`SecItemUpdate`) to `AfterFirstUnlockThisDeviceOnly` once, and only once, the eager re-seal migration latch is set AND a sanctioned cross-device route exists: a COMMITTED opt-in escrow photo backup (`OwnPhotoEscrowCommitLedger` — a manifest write that actually reached iCloud, not merely the preference) or an explicit recorded "Lock photos to this device" consent (Section 15). **Once bound, own photos do not restore from a device backup onto a new or erased phone**; the opt-in encrypted photo backup (Section 19) is the sanctioned cross-device route, and the consent's confirmation says exactly that. Binding protects only backups taken after the flip, and a user who takes neither route keeps the old backup-restorable custody — the hardening is opt-in because its cost is theirs.

A user may explicitly save an individual photo to their system Photos library via a "Save to Photos" action; this is an intentional one-way export, not automatic sync. `NSPhotoLibraryAddUsageDescription` covers this write.

Memory-aware exclusion:
- Sensitive Memory can hold `photoSurfacingExclusion` facts.
- Surfacing filters out excluded people and recently shown photos.

## 12. Ambient Features

Ambient features should avoid dashboards, charts, percentiles, comparisons, and nags.

Features:
- Loading-screen companions during AI inference.
- Gentle pattern observations.
- Reappearance of forgotten good things, max once per month per category.
- Seasonal rhythm recognition after roughly one year.
- Symmetric privacy-clean friend activity suggestions.
- Matched struggling-state heart nudges.
- Meal suggestions from user history and macro gaps.
- Gentle mood-recovery prompts using WeatherKit.
- Shopping lists via share sheet and optionally Reminders.
- Tamagotchi reactions to logged events.
- Wardrobe unlocks from cumulative patterns.
- Optional temporary background auto-decorations.
- Preventive-care thought bubbles.
- Year-ago journal card.

Prototype ambient subset:
- Start with three to five low-risk features that do not require photos, friends, coaching profiles, or sealed stores.
- Preferred first set: year-ago journal card, context-aware thought templates, macro-gap meal suggestions, forgotten-good-things prompts, and preventive-care thought bubbles.
- Avatar event reactions are explicitly deferred for the current prototype even though they remain part of the production concept.

### Prototype Ambient Feature Specifications

**Looking-back journal card (Journal screen):** Show a card above today's entries if an entry exists from approximately N days ago. Try 365, 180, 90, 30 in that order — use the most recent match. Card shows relative date label ("a year ago", "six months back", etc.), the entry's color tag, and entry text. Styled with a goldenrod left border to distinguish it from regular entries.

**Macro-gap meal suggestion (Food screen):** After macro rings, if today has a meaningful gap in any macro (>15g remaining) and `recentMeals` contains a meal high in that macro not already logged today, show one suggestion card: "A nudge — protein gap of 40g" + meal name + macros + "tap to log again." Tapping copies the meal to today. Empty/insufficient state renders nothing.

**Forgotten favorites (Food screen):** Meals from `recentMeals` that appear 2+ times historically but have not been logged in the last 7 entries. Display as small tappable chips with a goldenrod tint. Section label: "Haven't had in a while." Limit to 3. Empty state renders nothing.

**Ambient signal observations in thought bubble:** When generating the ambient home thought, pass `derivedSignals` to the prompt so the model may surface a high-confidence observation ("You tend to sleep better the weeks you move more often"). This is a prompt-level change, not new infrastructure.

**"Today's intent" empty state (Home screen):** If by mid-afternoon (local time >= 14:00) the user has logged nothing, show a single voice-matched line: "Most of the day is still here." Dismissible; does not repeat that calendar day.

**Micronutrient gap observations (preventive-care thought bubble variant):** After 14 consecutive days where a specific micronutrient is consistently below 25% RDI on days with micronutrient data, surface a single dismissible preventive-care thought bubble in Fernlet voice. Example: "You haven't had much vitamin C lately — citrus, peppers, and broccoli are good sources." Never uses clinical or deficiency language. Does not repeat for the same nutrient within 2 weeks of dismissal. Does not fire if fewer than 50% of logged meals have data for that nutrient (to avoid false positives from incomplete records).

All ambient features are either dismissible or ephemeral (today only). Each has an insufficient-data path that renders nothing rather than a "no data" card.

## 12a. Built Features Not Previously Specified (2026-11-12)

These shipped on `main` after the last spec pass. Each module's DocC landing page and the cited code are the detail; the bullets below are the rules.

### Workout engine (Move)
- **Guided runner** (`GuidedWorkoutRunState`): a planned workout runs step by step, with rest timers, a weight picker per loadable lift, set-by-set editing (drop sets included) and a workout Live Activity. A finished run logs itself; editing a set's weight wins over the taps.
- **Guided runner on the Lock Screen and with Siri** (2026-12-01 state-map fixes, owner's picks): the rest-over alert still arrives after a Lock Screen "Done set" when Fernlet was fully closed, worded in the profile's form of address. The Live Activity stays live until 30 minutes past a step's own expected time (a "… - 45 min" line gets its 45 minutes) or a rest's end, so a long walk step or a long rest keeps its buttons. A run that already finished makes Siri say so ("Your workout is already finished, so there's no set to finish." and the rest-skip and rest-change twins), never "You're resting".
- **Load-aware progression** (`WorkoutLoadEngine`, deterministic, no AI): estimate, confidence, prescribed weight range and next step per lift; long-trained lifters get block holds. The monthly strength check waits for a day with room for it, but once it has waited 14 days since it fell due, a short session takes it on its main lift and trims the rest (owner's pick, 2026-12-01).
- **Plateaus** (`WorkoutPlateau`) are read from a fixed lookback of sessions and answered gently — never framed as failure.
- **Weights on hand** (`WorkoutWeightInventory`) per workout location; prescriptions use only loads the person can make.
- **Injury lists** (`WorkoutInjuryPicker`): per body area, a severity or avoided muscles. "No longer an issue" (`InjuryEasing`) eases the area back in over **two weeks** rather than dropping the limit at once; choosing a severity again is a new injury.
- **Exercise catalog and animations:** 219 exercises in the bundled workout pack (`WorkoutPack/Workouts`, format in `WorkoutPack/README.md`) with search aliases and how-to text; a newer copy of the same files can arrive as an asset pack Apple hosts and iOS downloads with the install, or when the open app asks for it (Background Assets), used only when it is whole, valid and keeps every bundled name and its id, else the bundled copy; animations are the approved motion engine's poses, baked into the pack when it is built and played back by the app (`ExerciseAnimationMotion`, no script runs in the app), drawn by a Swift renderer, the character following the profile's Sex setting.
- **Exercise names:** a bundled exercise's stored English name is its key for good, in saved rows and files alike. The drawn name can change with a pack; screens and text for people use it, and it and any former English name still find the exercise's history.

### Food
- **Barcode scanning** against the local catalogs first; on a miss, an **Open Food Facts** lookup (`OpenFoodFactsClient`, `world.openfoodfacts.org`, read-only) behind the web-nutrition-lookup consent (by itself once the person agrees to that, else one tap per lookup), through `EphemeralWebSession`. Allowlisted in [No-Tracking-Wall.md](No-Tracking-Wall.md). Data shown with "Data from Open Food Facts (ODbL)".
- **Branded catalog:** the full branded food database (~364k products) is an asset pack Apple hosts and iOS downloads after install (Background Assets; `BrandedFoodPack/README.md`); when it is absent the catalog falls back to its bundled base (generics + a curated branded floor). Never fetched from a server Fernlet runs.
- **Meal photo reading** on device turns a photo into foods to confirm. On iOS 27 and later Apple's on-device model reads the picture, with the name the person gives it if they type one; otherwise, or if that fails, Vision labels do (`FoodImageClassifier`). Nutrition always comes from the food catalog, never the model. Nothing is logged without the review sheet. The picture never leaves the device.
- **Cooking mode** with a cooking **Live Activity** (`CookingLiveActivityController`). *(2026-12-01 state-map fixes, owner's picks.)*
  - A finished cook is kept until it is logged or set aside, even after a Lock Screen finish with Fernlet closed: Food shows "You finished cooking {recipe}" / "Want to log it as a meal?" with **Log this meal** (to the day the cook began) and **Not now**. The offer lasts 6 hours from the finish and goes if the recipe is deleted or a new cook starts.
  - A running step timer posts a notification at its end while Fernlet is locked or in the background: "Timer's up" / "Your cooking timer is done. Tap Next when you're ready." It names no recipe, chimes with Timer sound on and buzzes otherwise, and is not shown over cooking mode itself, which plays its own signal.
  - Siri's cooking commands say what actually happened: they read the next step, or say there is nothing cooking, the cook is already done, the step has no timer, or "Couldn't update your cooking just now. Please try again in a moment."
  - Cooking mode drives only its own recipe's run, so cooking a second recipe never moves or ends another cook.
- A product lookup runs once per tap: a second Find or Return while one runs starts no second web lookup, and leaving the screen cancels it.
- A shared recipe waits while a full-screen view (cooking mode, a workout, the camera, the passport, a sheet) is up, and its review opens once that closes.
- **Grocery planner** (`GroceryPlannerView`, `GroceryListComposer`): pick recipes (optionally "cook for N"), preview the combined list, share as plain text.

### Localization
- Shipped languages: **English, Spanish (Spain, `es`), Spanish (Mexico, `es-MX`)**. `es-MX` is a complete copy, because iOS has no key-by-key `es-MX` → `es` fallback.
- **Tokens never localize** — persisted raw values, wire bytes, AI prompt vocabulary, dictionary keys, accessibility identifiers and export fields stay English forever. Inside an SPM module every lookup passes `bundle: .module`. Enforced by `LocalizationBoundaryTests`; catalogs are synced by `Scripts/sync-string-catalogs.sh`.

### Smaller surfaces
- **Silly stats** (`SillyStats`): playful counts revealed only once meaningful, with a stats page, a Home card, companion mentions and stamps. No streaks, no comparisons.
- **Widgets** (`FernletWidgets`): companion, map and water widgets, Lock Screen widgets, and a **Control Center control** to log a bottle of water (`FernletWaterControl`).
- **Messages extension** (`FernletMessagesExtension`): an iMessage app that shares a recipe or one day's planned workout as a Messages card and hands a received card to Fernlet for review. It links only `FernletExchange` — no repository, no store (`MessagesExtensionBoundaryTests`). Collapsing the panel over a received card returns to the Recipes / Workouts picker.
  - Messages cards (2026-09-24, refreshed 2026-12-01): `MSMessage.url` is a `data:` URL. Version 2 (written): the packet's raw JSON inside `{format "fernlet.exchange.message", formatVersion 2, recipe|workoutPlan, scheduledStartDayKey?}`, raw-DEFLATE compressed behind a 4-byte header (magic F, version 2, UInt16 big-endian document length), base64url-encoded once, unpadded, after `data:application/vnd.fernlet.exchange.v2,`. Version 1 (read only): the envelope's own JSON with the packet base64'd inside, base64'd again. Bounds derive from Apple's 5,000-character URL limit: frame <= 3,719 bytes, packet <= 12 KiB (the review inbox's record cap), decompressed document <= 13 KiB, checked before inflating. Recipe exchange packets: format version 1 = one part (frozen), version 2 = made in parts (the `components` partition), version 3 = carries alcohol (one part or several); content hash = SHA-256 over the canonical pre-image, which carries the version. The saved recipes a recipe uses travel beside it in an optional `usedRecipes` key with its own hash, outside the recipe's content hash, so older builds ignore it and open the flat recipe. An item too large for a card goes as a file attachment in the same conversation: `.fernletrecipe` for a recipe, `.fernletplan` for a workout plan.
- **App Review demo mode** (`ReviewDemo`): sample data and one pretend friend, compiled **only** in the `Demo` build configuration (`FERNLET_DEMO`) — never present in Debug or Release, never fakes the age check.
- **Companion feelings** (`CompanionEmotion*`): the companion shows simple feelings, with a Settings card to tune them.
- **Care tools:** First Aid, the **Worry Box** ("let it go" notes, sealed and device-only, Section 19), a **breathing** exercise, and a **crisis support card** (`CrisisResources`) whose call/text actions only render with a valid URL.

## 12b. World

The Home tab is a **live map** ("World"). Fernlet draws its own layers (fog, trails, Sprout, pins, stamps) over Apple's muted map; MapKit is imported in exactly one app file. `WorldMapStore` holds the geometry and the sealed stores; its DocC landing page is the detail.

**Map and fog**
- **Fog of war** on one global hex grid (`MercatorHexGrid`, cells about 35 m across): walking lifts it; coarse on purpose, so the fog says "you've been round here", never which door.
- Coasts, lakes and rivers come from a **bundled OpenStreetMap shore pack** ([World-Shore-Pack.md](World-Shore-Pack.md)); terrain, countries, cities and seas come from the bundled atlas ([World-Atlas-Pack.md](World-Atlas-Pack.md)). Both ship in the app; nothing is fetched.
- Fog lifts only with precise location, "Uncover the map as you go" on, and never in a decoy session. Past a cap new cells are refused, never evicting history.
- **One new corner a week:** Sprout may point at a nearby fogged patch. No streak, no penalty.
- **Offline** (the parchment over undrawn tiles) clears once a map load finishes, or once Apple's map reports every visible tile drawn after a new load began or Fernlet came back to the front (2026-12-01). Coming back to the front alone never clears it.

**Stamps and books**
- **Stamps** at first reveals (countries, places, silly stats); the **stamp book** keeps them.
- **Sprout's passport** (tap the companion): every country, continent, ocean, sea, city, landmark and terrain class first visited, plus **flights**, **planned flights** (dashed; totals count flown only) and **road trips**. Past a cap a first visit is refused and counted, never evicted.

**Airports and flights**
- Airports carry their **runways**; found airports' grounds are drawn as **translucent fog**; planes use the runways.
- Flights keep two IATA codes, UTC times and sources only — never airline, flight number, seat or booking code. Imports (Fernlet, Flighty, Calendar) are de-duplicated and are records only: they never stamp or lift fog.
- **Flights from Calendar** (EventKit, read-only, **off by default**) reads only flight events' date, airports and times, on device.
- **Calendar flights can be other people's** (shared calendars, pick-ups). A calendar flight is **never acted on** — no trip started, no stamp, no fog — without proof the person was at its departure airport; it is only offered when the phone is at that airport.
- **Sprout at the plane window on Home** (2026-12-01, owner's pick): shown only while Fernlet may read location; with location off, Home shows the location-off scene instead, and turning location back on mid-flight brings the plane back. The plane also stops 24 hours after take-off by the clock; the flight itself still closes at the next reading, which tries a landing first.

**Getting around**
- **Car and bike detection** from Core Motion activity and the audio route (CarPlay or a learned Bluetooth car). Cells only **driven** past are drawn as see-through fog (`DrivenFogStore`); walking or riding a bike through them clears them for good.
- **Road trip mode** — [World-RoadTrip-Spec.md](World-RoadTrip-Spec.md): friends on a trip share the mapping load over a direct in-person mesh session; trip photos sit on the trip's road; the trip's road is shared **only** with the people on the trip, in person, and only the stretch each was there for. No server.
- **Friends nearby:** where an in-person hangout starts or an open one is joined (Section 9; waiting and ending rules in Section 10).
- **Walks from the quick-start button** (2026-11-30/12-01 state-map fixes, owner's picks):
  - The walk bar says "Precise location on for this walk" only while it is; with precise location off it reads "Precise location is off · this walk isn't recording" ("this run" on a run), and VoiceOver hears the same. The walk stays on and no new iOS prompt is shown.
  - A walk ends by itself when location is turned off (logged as far as it went, with Home's usual walk note), when a drive, bike ride or flight is found, or after 30 minutes with nothing new on the line. It is logged up to its last reading on foot; readings faster than about 25 km/h never join a walk.
  - A walk in progress is saved about once a minute. If Fernlet closes, the next open logs it to its last saved reading, with "Your walk was saved when Fernlet closed · 1.2 km · 34 min" and Undo; the walk does not resume. The saved line is deleted once the walk is logged or dropped, and never written in a decoy.
  - The quick-start card closes when Fernlet goes to the background. **End trip** shows whenever a trip is on, even with "Airports and flights" off. "Log my bike rides" turns itself off once Motion & Fitness is withdrawn.
- **Check in at a hotel** from Settings starts with the name of a past hotel within 150 m, always the person's own name for it, never Apple's (owner's pick, 2026-12-01).
- **Offers when you arrive** (owner's picks, 2026-11-15, 11-27, 12-01 and 12-02). The blue quick-start button can offer one thing that fits where the person has just arrived. Nothing is logged or started until they tap it.
  - **When a drive ends**, Fernlet asks Apple Maps once for hotels, gyms and restaurants within 150 m. Only the point where the drive ended and the kinds of place go out. Hotels and gyms are asked for only with "Remember places I stop at" on, restaurants only with "Remember places I eat out" on; with both off nothing is asked.
  - **At a stop while the map is open**, the places' own lookup can make the same restaurant or gym offer. No offer runs a lookup in the background for a stop.
  - **A hotel:** "Check in at …", which outranks the other two. The check-in sheet's name starts as Apple's name, or the person's own name for a hotel stayed at before. Only the name they confirm is kept ("Your hotel" when left empty).
  - **A restaurant:** "Log a meal here", with the meal type picked by the time of day, and "Find the menu". After a drive, a meal logged from the offer counts at that place to eat: Apple's reference and the person's own point are kept, never Apple's name.
  - **A gym:** "Start a workout here": today's plan when one is due, else logging or suggesting a workout. A gym at one of the person's saved spaces shows that space's card.
  - **No offer** in a decoy, without precise location, or at a home or the current hotel.
  - **An offer is held in memory only.** It goes once the person is more than 120 m away, when a new drive starts, once it is used, and on a wipe.

**Privacy**
- Everything the map remembers is in `WorldMapVault`: AES-GCM sealed per file, this-device-only keys, folder **excluded from device backups**; a store key usable only while unlocked and a locked-phone buffer drained at next unlock. A locked drive buffers only tiles new to the map, with room for 200,000 (about 3,000 km of new road), the same cap the drive widget counts to, so a long locked drive uncovers all of it at the unlock (owner's pick, 2026-12-01).
- **Where you've been** is a rolling **30-day** history of stops and places, sealed under the Private tab's hub key. Medical, legal and therapy places refuse the visit; only Apple's place reference is kept, never its name or data. Single places, stops and days can be deleted.
- **Passport backup** is its own opt-in sealed iCloud payload behind its own switch; a restore merges and keeps the earliest date.
- Map history is never shared with friends, except a road trip's road with its members (above). A decoy session reads and writes nothing; "Delete everything", the duress wipe and the recovery lock all reach the vault.
- Location precision and Always mode are opt-in; the default is when-in-use.

## 13. Onboarding and Permissions

Onboarding: 8 steps (`OnboardingCoordinatorModel.Step`; "3 of 8" caption). *(Was "6 screens max"; updated 2026-11-12.)*
1. Welcome and privacy promise (`welcome`).
2. App lock setup (`lockSetup`).
3. Storage choice: Sync to iCloud or Just on this device (`storageChoice`; Section 19).
4. Goal selection (`goal`).
5. Starter customization (`starterCustomization`).
6. Optional personal details, then the system age-range request (`personalDetails`; Section 5.2).
7. Dietary pattern (`dietaryPattern`).
8. HealthKit and notification permissions (`permissions`).

Going Back to the lock step after a passcode is set shows a "Passcode set" card with a check ("Your passcode is ready. You can change it any time in Settings.") and moves on; it never asks for a second passcode (2026-11-30, owner's pick).

The age-range request is the one place Fernlet prompts unasked. It runs on Continue from the personal-
details screen; the system sheet explains itself (the paragraph that announced it was removed on the
owner's word, 2026-12-02). Declining is recorded as undetermined and never blocks onboarding. An answer
that arrives after Back has left the step is recorded and moves nothing.

Tier 1 onboarding data:
- Goal required.
- Age bracket required. The profile age feeds nutrition targets, and an age under 16 also keeps
  intimate tracking shut (Section 5.1); the bracket that opens a gate comes from the system age check.
- Biological sex optional.
- Height optional.
- Current weight optional and never tracked over time.
- Dietary pattern optional.

Tier 2 contextual data:
- Exercise context on first Exercise use.
- Food preferences on first food log.
- Hydration container on first hydration use.
- Period context on first Period use.
- Friends via proximity handshake.

Never collect exact weight goals, target weight, weight history, body fat, diagnoses, medications, or social-demographic data.

Permissions are requested at first use where practical:
- HealthKit read/write.
- Local Network (proximity; there is no Bluetooth permission — Section 18).
- Camera.
- Photo Library Add.
- Notifications.
- Location: when in use for WeatherKit and the World map; Always only as an opt-in (low-power visits, drives, road trips; Section 12b).
- Motion & Fitness (car and bike detection; with it read, the step cadence Sprout hops in step with on a walk or a run).
- Calendars, only when "Flights from Calendar" is turned on (off by default).
- Face ID for the app lock.
- Background App Refresh.

## 14. Milestones, Unlocks, and Customization

Starter customization:
- Hair, eyes, skin, glasses, clothing color, bottle, accessibility items.
- No human body types. The companion has four creature shapes (Circle, Soft, Pear, Puddle), purely cosmetic and never tied to the user's body or data.

Unlock rules:
- Every unlock is cumulative and non-resettable — except by the user's own Delete everything, which clears them.
- No streak-like conditions.
- No weight/calorie/body-composition unlocks.
- No friend count target.

User-created items:
- Coins: 5 per active day (a day with anything logged), plus small milestone gifts; earned once per day, never for a streak. Spent buying a friend's design at a price they set (1–100); listing your own designs is free, up to 6 at a time. Drafts unlimited.
- On-device moderation via Core ML and text classifier.
- Sharing only in person via shop access window.

## 15. Screens and Navigation

Navigation (as built, 2026-11-12): five tabs (`FernletTab`: Home, Food, Move, Friends, Private), plus two books: Sprout's passport and the stamp book.
- **Home** — the World live map (Section 12b): Sprout on the map, the fog, the status plate (six hearts, then any gold hearts; protein, carbs and fat bars; water), the quick-start button, and Home cards.
- **Food** — logging, recipes, barcode, grocery planner, cooking mode (Section 12a).
- **Move** — workouts, the guided runner, plans and progress photos (Section 12a).
- **Friends** (`social`) — in-person friends, Connect, friends nearby, shops, shared photos.
- **Private** (`personal`) — the locked hub: journal, cycle, intimacy, Worry Box (app lock, Section 2).
- Settings (including Privacy & Data) opens as a sheet over the tabs (`SettingsSheet`).
- **Sprout's passport** — tap the companion: countries, cities, airports, flights, road trips (Section 12b).
- **The stamp book** — every stamp earned (silly stats and places).

*(The earlier 17-screen list — Home/Tamagotchi, Exercise, Journal, Hygiene, Period, Hydration, Sleep, Friends, Photo Gallery, Activities, Wardrobe and Background, Creation Studio, Friend Shops, Memory, Coaching Tone, Settings — is retired. Those surfaces now live inside the tabs above; Coaching Tone is not built.)*

Home includes the companion, health bar with heart bonus, quick log row, subtle live score, preventive-care bubbles, and period prediction bubbles when enabled — all drawn over the live map.

Food shows macro rings only: no calorie number by default (Show calories is off) and no deficit to chase; the Weight Management deficit only shapes the targets behind the rings.

Exercise shows suggestion, workout logging, progress, and HealthKit summary.

Journal shows heatmap with month navigation, <=100-word entry, optional photo, year-ago card, entry detail, and day history browsing via Day Detail Sheet.

Period screen is walled off and includes predictions, trends, adjustment toggles, and privacy reaffirmation.

### Day Detail Sheet

Tapping any day in the Journal calendar heatmap opens a modal sheet for that day. The sheet can be dismissed with a swipe or close button.

**Calendar and navigation:**
- Month/year label is flanked by `<` `>` chevron buttons. Navigation goes as far back as the earliest logged data; no hard cutoff.
- Today's date always has a highlight box. When browsing a past month, a "Back to today" pill appears below the month header and snaps the calendar to the current month with today's date highlighted.

**Day Detail content:**
- Day score and avatar state for that day (from stored snapshot if available, otherwise computed live).
- The day's line: short plain sentences about what the day holds, written by the app's own code with no AI (see "The day's line" below).
- Logged meals for that day: meal names, macro totals. Empty state shows nothing plus a "Log food" button.
- Logged workouts for that day: exercise names, duration, RPE. Empty state shows nothing plus a "Log workout" button.
- Hydration for that day: units vs. target.
- Hygiene for that day: completed toggles.
- Sleep for that day: quality label and hours.
- Journal entry for that day: text and color tag. Read-only — past journal entries cannot be edited or deleted from this view.

**Past-date logging:**
- Food and workout log flows launched from Day Detail pass the target date as a parameter. The write is attributed to that calendar day, not today.
- All other data (hydration, hygiene, sleep) is read-only in Day Detail for now; editing those for past dates is a future extension.
- Empty days (no data at all) show a quiet "Nothing logged this day." line plus Log food and Log workout buttons.

**The day's line** *(owner's pick and wording, 2026-12-12; replaces the AI day summaries)*:
- Short plain sentences, in a fixed order: the last journal feeling, meals and workouts, sleep, water, care tasks. Example: "You felt good. You logged 3 meals and did a workout. You slept well. You drank 6 bottles of water. You ticked off 4 care tasks."
- Facts only: no advice, judgement, guesses or companion voice. "Did a workout", not "logged": some come from Apple Health. A hard day reads "You marked the day as hard."
- A day with none of these reads "Nothing logged yet. Tap "Edit day" to add missed details."
- Each sentence is one whole catalog phrase, its counts plural-ruled, in English, Spanish (Spain) and Mexican Spanish.
- Worked out each time it is shown and never stored, synced or exported, so it is never stale and nothing read from Apple Health is written by it. It needs no AI and works the same with the AI helper off.
- In a decoy it is written from the decoy's own day, so it names no real feeling.
- AI summaries from older builds never show: the file that held them is deleted after launch (and by "Delete everything"), and any left in a stored or synced row are cleared.

### Privacy & Data and App-lock Surfaces (2026-08-10/11 hardening round)

Settings → Privacy & Data grows three surfaces from the security-hardening round:
- **Encrypted photo backup toggle** (opt-in, default off; Section 19). The enable dialog carries an honest size disclosure — a large library can cost 100–250 MB of the user's iCloud quota. Enabling reports failure (and does not persist the preference) when nothing actually reached iCloud, surfaced here with a Retry. An enable cut short after some photos reached iCloud (a kill mid-upload) is named after a relaunch — "Turning on your encrypted photo backup didn't finish, so it's still off, but some of your photos are already in iCloud. Tap Retry to finish turning it on." — and Retry finishes it. Disabling runs the destructive teardown ceremony.
- **"Lock photos to this device"** — the explicit-consent route for own-photo device binding (Section 11). Its confirmation says in as many words that these photos will not come back on a new or erased phone.
- **The one-time backup-exclusion prompt** for existing installs (Section 19): fresh installs adopt the excluded default silently; an existing install is asked once at launch, either answer is recorded, and the prompt never returns. The manual toggle remains for later changes.

Settings → App lock hosts **duress PIN setup** — choose the PIN and one of the three responses (decoy, silent wipe, recovery-lock; Section 2) — and **custodian enrollment** for the recovery-lock response: an in-person QR mutual-auth ceremony with the user's own second device.

**Lock, privacy and storage (2026-11-30/12-01 state-map fixes, owner's picks):**
- **An unlock never lands in the background.** A passcode check, first setup, Face ID or recovery that finishes after Fernlet left the screen re-locks on arrival (the entry still counts; a setup keeps its passcode). Change passcode and the Duress code sheets close when Fernlet goes to the background and refuse to save while the App lock page is locked; a mistyped passcode keeps the sheet open with its error.
- **A launch interrupted by the phone locking** retries by itself at the next unlock, with no Try again tap.
- **A refused privacy switch is said.** When this iPhone's keychain refuses to save a switch on Privacy & Data or Health access, the switch stays as tapped and a note says "Fernlet couldn't save that change on this iPhone, so it may switch back next time Fernlet opens.", with **Try again**.
- **An unreadable progress-photo timeline** (often after moving to a new iPhone without a photo backup) no longer blocks new photos: the alert "Your photo timeline can't be opened" offers **Start a new timeline**, which sets the old timeline aside without deleting it (Delete everything still removes it), and saves the photo; or **Not now**. Never in a decoy.
- **The recovery code** (Section 19): Cancel and swipe-down wait while Done saves a new code.

### Capture Friction on the Private Tab

> **Friction, never a security control.** This feature lives in Verifiability's honest-limits register (§5), never beside the mechanical guarantees, and must never be described as protecting the sealed corpus. It does not prevent a screenshot — the image already exists in Photos when the reaction fires — nor a photograph of the screen. It is aimed at the user's own impulsive self-sharing, not at an attacker.

Exactly six Private-tab surfaces — the hub root, inner to the lock gate, plus the five sensitive sheet types — draw an opaque cover while the screen is being recorded or mirrored and while the scene is inactive (app-switcher snapshots), and react to a screenshot with a brief blur and a once-per-session nudge (`captureProtected(surface:)`; security-hardening Phase 8, merge `2e6cadb`; spec `Docs/Design-Capture-Protection-2026-08-10.md`). Always-on, no toggle. The Home cycle-outlook card is deliberately capturable. Still owed before ship: the manual device matrix, plus the surfaced-but-not-built follow-up surfaces (`lookingBackCard`, the First Aid worry composer, `redactForSnapshot` consolidation).

## 16. Privacy Architecture and Data Flow

On-device (always):
- Raw journal text.
- Sensitive memory.
- Age determination (Section 5.2). Never synced: it describes the Apple Account signed in on this device,
  so syncing it would carry one account's status onto a device signed in as someone else and put a minor's
  status on the wire.
- Period entries, predictions, trends.
- Photos (stored in `PrivateMediaStore` under two keys since the Phase 5 media-key split: the friend wall stays device-backup-restorable by design; the user's own photos stop restoring from device backup once the own-photos key is device-bound — the opt-in encrypted photo backup is their cross-device route, Sections 11 and 19).
- The app-lock content key: Secure-Enclave-bound where hardware allows (Section 2). Sealed data is unrecoverable off-device without the opt-in escrow backup.
- The sealed `FernletPrivate` store file is excluded from iOS/iCloud device backups by default for fresh installs; existing installs get a one-time choice (Section 19).
- On-device AI inferences.
- Scoring.
- Meals, workouts, customization, creations.

iCloud Keychain:
- The dedicated **backup-escrow X25519 key ONLY** — the app's one synchronizable keychain item. It is the key recovery path for the encrypted sealed backup and the encrypted photo backup (Section 2; Verifiability §4).
- Identity keypairs (Ed25519, X25519) are device-local and non-synchronizable (`…ThisDeviceOnly`). A new device recovers escrow-sealed backups but not the proximity identity — friends see a stranger until re-pairing in person.

CloudKit private database (opt-in, default on for core data):
- Core device data: meals, workouts, journal entries (day/structure skeletons only — narrative text is a sealed-store type and never rides this sync; see the sealed-backup bullet below), hydration, hygiene, sleep records, scoring snapshots, settings, derived signals, core memories. Synced to the user's CloudKit private database. Apple sees this data in its standard CloudKit privacy model.
- Encrypted sealed backup (separate opt-in per type, default off): sealed store types (sensitive memory, period data, journal narratives, intimacy logs — the last two added 2026-08-10, reversing the earlier "intimacy not in backup" call; Worry Box stays out by design) encrypted client-side with AES-GCM before upload. Apple sees only ciphertext. See Section 19 for architecture.
- Period data encrypted backup is a hard opt-in with a dedicated warning modal explaining that period data will leave the device in encrypted form, and that losing iCloud Keychain access on all devices makes this data permanently unrecoverable. Default off.
- Sensitive memory encrypted backup: opt-in, default off. Same key derivation and unrecoverability disclosure.
- Photos: uploaded to CloudKit only via the opt-in encrypted photo backup (`SealedPhotoRecord` + sealed per-corpus manifest, ciphertext only — Section 19), off by default. Device backups carry the friend wall by design; own photos stop restoring from device backup once the own-photos key is device-bound (Section 11).
- Friend and activity metadata: public-key-keyed records only, no health content.
- Deletion: "Delete everything" is bounded-honest (no live ciphertext; residue is key-bound); only "Reset app lock" and the duress silent wipe may claim crypto-erasure; the duress recovery-lock is a lock-out, not an erase. The contract and its deliberate survivors: Section 19 "Deleting Everything" and `Docs/PrivacyWipeCoverage.md`.

HealthKit:
- Workout samples written with consent.
- No period, mood, journal, hydration, or hygiene data.

Third-party AI:
- Explicit per-feature opt-in only.
- Routed through the AI provider ladder ([AI-Provider-Ladder-2026-07-23.md](AI-Provider-Ladder-2026-07-23.md)): on-device Foundation Models first, the deterministic fallback always; Private Cloud Compute (with first-use consent) and BYOK arrive with iOS 27, through the `AIProviders` wall, each new destination allowlisted in [No-Tracking-Wall.md](No-Tracking-Wall.md). None is built today. *(Was "Routed through OHTTP".)*
- No raw journal text except explicit reflection action.
- No Sensitive Memory.
- No period data or period bridge signals.
- No photos, friend data, or location.

## 17. Third-Party Integrations and Cloud Fallbacks

Default: all third-party AI off. **Still true, and still the shipped behavior.**

> **Superseded transport (noted 2026-08-20).** The OHTTP relay/gateway design below is retained for
> its reasoning but is no longer the plan: it is superseded by
> [AI-Provider-Ladder-2026-07-23.md](AI-Provider-Ladder-2026-07-23.md) §8, which reaches the same
> privacy property through Apple's Private Cloud Compute (which provides what OHTTP was
> hand-rolling) and through BYOK, a direct user-authorized connection where OHTTP's
> relay/gateway split buys nothing. Nothing on either track is wired today — `AIProviders` contains
> only on-device Foundation Models providers plus the recipe web importer — so "all third-party AI
> off" is a statement about the code, not just a default. The S3 precondition the old §7 status
> block held this behind is met (§7); what gates the cloud tracks now is the ladder document.

OHTTP architecture:
- App encrypts payload for gateway.
- Relay sees IP, not content.
- Gateway sees content, not IP.
- Response returns through same path.

Implementation is a multi-week security-sensitive task because iOS has no built-in OHTTP client.

Third-party AI cannot provide period-aware meal/workout adjustments because period bridge signals are stripped and unavailable to any off-device provider on the ladder (Private Cloud Compute or BYOK). *(Was `OHTTPProvider`, never built.)*

## 18. App Store Compliance

> **Corrected 2026-08-20 — read this before filling in anything.** The five bullets that used to
> stand here described a privacy manifest the app does not have, and they are exactly the kind of
> text that gets retyped verbatim into App Store Connect. They claimed the manifest declares four
> collected data types including **Diagnostics**. It declares none, and the app collects no
> diagnostics at all. Declaring a collected type the app does not collect is not a harmless
> over-disclosure: it is a false statement on a submission, and it contradicts the no-tracking wall
> the app is built around. **Copy from the manifest files, never from this spec.**

Privacy manifest — what the three `PrivacyInfo.xcprivacy` files actually declare
(`App/Fernlet/`, `App/FernletWidgets/`, `App/FernletShareExtension/`; verified 2026-08-20):

- `NSPrivacyTracking`: **false**, in all three.
- `NSPrivacyTrackingDomains`: **empty**, in all three.
- `NSPrivacyCollectedDataTypes`: **empty**, in all three. Nothing is declared as collected —
  because nothing is. Apple's definition of "collect" is transmission off-device to the developer
  or a third party; Fernlet has no server, and CloudKit sync writes to the *user's own* private
  database in the user's own iCloud account, which is not developer collection. The one place this
  needs a human's judgement is the opt-in client-side-encrypted uploads — see the label-review flag
  below.
- `NSPrivacyAccessedAPITypes`: declared, with reason codes. This is the **required-reason API**
  key, a different question entirely ("why does this binary call this API?"), and declaring it is
  not a collection disclosure. App target: `UserDefaults` (CA92.1), `FileTimestamp` (C617.1),
  `SystemBootTime` (35F9.1). Widgets: `UserDefaults` (1C8F.1 — the app-group reason). Share
  extension: none.
- **Diagnostics: not collected, not declared, and there is no code that could.** No crash reporter,
  no analytics SDK, no MetricKit upload. `FernletAuditLog` writes to Apple's on-device unified log
  (`os.Logger`, subsystem `com.fernlet`) and to a device-local file the wipe clears; neither leaves
  the phone. `NoTrackingBoundaryTests/privacyManifestsDeclareNoTrackingOrAdvertising` fails the
  build if any of the three manifests grows a tracking flag, a tracking domain, or a collected type
  flagged for tracking/advertising/analytics.

App privacy labels (App Store Connect — a separate questionnaire from the manifest above, and the
owner's to answer; these are the facts to answer it from):
- Data Used to Track You: None.
- Data Linked to You: Health and Fitness (meals, workouts, sleep, hydration, hygiene — synced to user's own CloudKit private database), User Content (journal entries — synced to user's own CloudKit private database).

> **Label review needed (widened 2026-08-11, security-hardening round):** journal text IS now sealed and excluded from plaintext CloudKit sync, so the "User Content (journal entries — synced to CloudKit)" label as originally written is stale. The opt-in client-side-encrypted uploads now cover journal narratives, intimacy logs, sensitive memory, period data, AND photos (Phases 3 and 5) — one review item covers them all: the privacy-label classification for every opt-in client-side-encrypted payload type must be reviewed with legal before shipping. The in-app privacy-policy text and nutrition labels were already corrected for the photo upload in Phase 5. **Ship blocker:** `SealedPhotoRecord` (queryable) is still owed a Production CloudKit schema promotion (`Docs/CloudKit-Schema-Deploy.md`) before any build ships with the photo-backup toggle reachable.
- Data Not Linked to You: **None — corrected 2026-08-20.** This line used to read "Diagnostics",
  matching the equally-wrong manifest bullet above. There is no diagnostics collection anywhere in
  the app, so answering "Diagnostics" on the questionnaire would declare a data flow that does not
  exist. Leave the category unselected.

Note: CloudKit private database sync means health and journal data is associated with the user's Apple ID in Apple's infrastructure, changing the "Not Linked to You" classification for those types. Encrypted sealed backup (period data, sensitive memory, journal narratives, intimacy logs) and the encrypted photo backup may be considered separately — review with legal before shipping.

Usage descriptions required:
- `NSNearbyInteractionUsageDescription`.
- `NSCameraUsageDescription`.
- `NSPhotoLibraryAddUsageDescription`.
- `NSHealthShareUsageDescription`.
- `NSHealthUpdateUsageDescription`.
- `NSLocationWhenInUseUsageDescription`.
- `NSLocalNetworkUsageDescription` + `NSBonjourServices` (the `_fernlet-*` service families).
- `NSLocationAlwaysAndWhenInUseUsageDescription` and `NSLocationTemporaryUsageDescriptionDictionary` — the World map's opt-in Always mode, drives and road trips, and precise location for the fog (Section 12b). `UIBackgroundModes` declares `location`, `fetch` and `remote-notification`.
- `NSMotionUsageDescription` — car and bike detection (Core Motion activity), and the step cadence for Sprout's hops on foot (`CMPedometer`, under the same rule: Motion allowed and "Log my bike rides" or background mapping on).
- `NSCalendarsFullAccessUsageDescription` — "Flights from Calendar" (EventKit), read-only, off by default (Section 12b).
- `NSFaceIDUsageDescription` — biometric app-lock unlock.
- CarPlay is read only as a car-detection signal from the audio route; Fernlet has no CarPlay app or CarPlay entitlement.

Extension targets (2026-11-12): `FernletWidgets` (widgets, Live Activities, the Control Center water control), `FernletShareExtension` (recipe share), and `FernletMessagesExtension` (an iMessage app with its own `Localizable.xcstrings` and entitlements). Each ships its own copy text and must keep the no-tracking and localization walls.

Entitlements required beyond HealthKit/CloudKit/App Groups:
- `com.apple.developer.declared-age-range` — the Section 5.2 age check. A public capability requiring no
  Apple approval. Simulator builds sign ad-hoc and never validate entitlements, so device or TestFlight
  builds are the only real check that the App ID carries it.

> **Reconciled 2026-07-11:** `NSBluetoothAlwaysUsageDescription` is intentionally **not** declared.
> The proximity transport is MultipeerConnectivity over the **Local Network** permission (Bonjour) plus
> NearbyInteraction/UWB — there is no direct `CoreBluetooth`/`CBCentralManager` use, so no Bluetooth
> usage string is required or appropriate. Declare only permissions the app actually exercises.
> *Reconciled 2026-10-17:* the transport is now Network.framework QUIC (the `_udp` Bonjour services
> above) over the same Local Network permission, plus NearbyInteraction/UWB. There is still no
> `CoreBluetooth` use in the app or in ProximityKit, so the conclusion stands.

## 19. iCloud Sync and Encrypted Backup

### Onboarding Storage Choice

During onboarding (step 3 of 8), the user sees a two-card picker: **Sync to iCloud** and **Just on this device**. If existing Fernlet data is detected in iCloud, the first card reads **Restore from iCloud** and shows a summary count of found records. The Continue button is disabled until one card is selected.

This is the primary surface for setting `StoragePreferences.iCloudSyncEnabled`. The choice is persisted immediately to the Keychain via `StoragePreferencesStore` and audited as `onboarding.storage.chosen`.

Default at fresh install: no selection (user must choose). The user may change their choice at any time in Settings → Privacy & Data.

### Core Data CloudKit Sync

Core device types are synced to the user's CloudKit private database using `NSPersistentCloudKitContainer`.

- Sync is opt-in, chosen at onboarding. The user can change it in Settings → Privacy & Data.
- `PersistenceController` is initialised with the user's persisted `StoragePreferences` at first access, so CloudKit is enabled or disabled from the first container load — there is no window where the wrong configuration is active.
- `FernletApp` subscribes to `StoragePreferencesStore` changes. When `iCloudSyncEnabled` or `localBackupExcludedFromiOSBackup` changes, `PersistenceController.reload(with:)` is triggered automatically. This is a safety net for programmatic updates; the Privacy & Data screen also triggers reload directly before updating preferences. *(2026-11-30 state-map fixes.)* Reloads run one at a time, in the order asked, and each reads the live choice when its turn comes, so the person's last choice always wins; a switch writes only its own change over the record as it stands after the reload, and a failed reload writes nothing. A sync switch that didn't take is retried on every open and shown under it: "Fernlet couldn't finish turning iCloud sync on. It will try again the next time you open Fernlet." (or "off"), with **Try again**.
- While sync is off, a store that has synced before keeps its change history back to its last synced load (at most 90 days), so changes still waiting to be sent are not pruned; a store that never synced keeps the plain 7-day window (2026-12-01).
- **Default-on device-backup exclusion for the sealed store (security-hardening Phase 6, merge `4a853d4`; Verifiability §6.6):** fresh installs default to excluding the sealed `FernletPrivate` store file from iOS/iCloud device backups, with the choice latched silently. Existing installs are never silently flipped — they get a one-time honest trade-off prompt at launch, gated by the tri-state `StoragePreferences.backupExclusionChoiceMade` plus three OR'd prior-use signals: the device-local `FernletPriorUseMarker`, the legacy onboarding key, and the presence of the preferences keychain blob (the reinstall signal). The gate classifies over the live keychain blob and fails closed when it is unreadable. What exclusion removes from backups is only plaintext metadata — which days have entries, HealthKit linkage — because the ciphertext was already unreadable off-device after the Phase 4 hard SE-binding; the recovery cost is near zero because escrow-backed payloads restore via the opt-in encrypted backup. The legacy JSON day blob honors the same preference; the manual toggle remains.
- Conflict resolution: last-write-wins by `modifiedAt` timestamp for most types. Journal entries are append-only; conflicts produce both entries and let the user dismiss the duplicate.
- CloudKit schema versioning must be managed carefully; additive-only changes are preferred to avoid migration requirements.
- The `DerivedSignal` and `DaySummaryText` types are excluded from CloudKit sync by default — they are computed values that can be regenerated locally and their sync is not worth the quota or merge complexity. (`DaySummaryText` is retired since 2026-12-12; Section 15.)

### iCloud Account Switch (2026-12-01, PR #279)

> **Decided 2026-12-01 (owner's picks; plan `Docs/iCloud-Account-Switch-Plan-2026-11-30.md`):** pause now, before the two-Apple-ID phone test; that test only decides whether the pause can later be loosened.

Fernlet remembers which iCloud account each cloud copy belongs to as a one-way tag of the account (never synced, never an Apple ID). When the iPhone is signed in to a **different** account than the one Fernlet used, Fernlet stops and asks instead of carrying on into the new account. **Nothing is deleted in either account** on any path below.
- **Sync.** If sync is on, Fernlet loads the data from this iPhone only (sync stays chosen) and Privacy & Data shows, under "Sync to iCloud": "This iPhone is now signed in to a different iCloud account. Fernlet has paused syncing so your data doesn't move between accounts." **Sync to this account** remembers the account and starts syncing with it; **Keep on this iPhone only** remembers it and turns sync off, without marking the old account's copy as kept. The same account, being signed out, the first launch, and turning sync on yourself behave as before.
- **The account is recorded only where a person chooses:** onboarding's "Restore from iCloud" card, the Privacy & Data sync switch, and the two buttons above. A setting refreshed at first unlock never counts as a choice.
- **Photo backup.** This iPhone's own bookkeeping for the backup is reset, and nothing uploads until the person answers: "Your photo backup is on, but this iPhone is now signed in to a different iCloud account. Back up your photos to this account?" (with the switch off, after a Retry met the new account: "This iPhone is now signed in to a different iCloud account. Back up your photos to this account?"). **Back up** restores the new account's photos first, then uploads; **Turn off** turns the backup off without its usual delete-from-iCloud step. While the question waits, turning the switch off, Retry and Delete everything never delete the new account's photos, and the switch's turn-off skips its "permanently deletes" warning because it would be untrue.
- **Sealed backups** (period, intimacy, journal, passport) wait while sync is paused. After **Sync to this account** they restore from the new account before writing anything there.
- **Delete everything** clears the remembered accounts, except the synced store's while sync is paused or the iPhone is signed out, so the pause stands until the person answers.
- A switch in the middle of an upload uploads nothing; the next pass starts over for the new account. Known roughness: going A → B → A with the photo backup on asks the photo question again on the way back.

### Asymmetric Deletion

Deleting iCloud data (the "Delete iCloud data" action in Privacy & Data) removes all CloudKit records from the user's private database. **HealthKit data is never deleted by this action.** Health samples written by Fernlet remain in Apple Health and must be removed by the user through the Health app if desired. Fernlet's local Core Data store is also unaffected — the local copy of app data is always preserved.

This asymmetry is intentional: iCloud deletion is about removing the cloud copy, not destroying the user's health history.

### Deleting Everything

> **Decided 2026-08-10 (security-hardening Phases 1a `aaa4aac` + 1b `500cf5d`):** deletion honesty is tiered, and each path may claim only its tier. `Docs/PrivacyWipeCoverage.md` is the enforced ledger — every persistence surface is either wiped by "Delete everything" or a documented deliberate exception, pinned mechanically by `PrivacyWipeCoverageTests`.

The sealed-store delete is a two-step keyless contract: row-delete, then a full store-file rebuild (sqlite + `-wal`/`-shm` + the `_SUPPORT` external-blob directory destroyed and re-added), removing logical residue. The tiers:

- **"Reset app lock" is FULLY honest crypto-erasure:** it sweeps every content key — including the Secure-Enclave wrap and the journal/Worry Box device fallback keys — plus the store rebuild.
- **"Delete everything" is BOUNDED-honest:** rows gone, file rebuilt, but the lock keys are kept by design so that losing data never silently un-locks the app. Its dialog and any public copy must use the bounded wording — "no live ciphertext; residue is key-bound" — and must never call it crypto-erasure.
- **The duress silent wipe is fully honest for the keys** (including the media keys), with rows and cloud copies purged best-effort afterwards.
- **The duress recovery-lock is not an erase at all** — a deliberate lock-out, recoverable in person from the enrolled custodian device (Section 2).

Documented deliberate survivors of "Delete everything", each justified in the ledger, include: the app-lock keychain, the friend photo wall, the hangout photos still waiting for their choice, and the private-media keys (the friend-wall, own-photos and pending-photos rows, plus the own-photo binding consent), the moderation self-ban, the install-binding ID, the HealthKit anchor cursors, the locked-note buffer key (a flagged owner call), the sealed-store divergence latches, and the prior-use marker. The ledger's deliberate-exceptions table is the complete, enforced set.

### Encrypted Sealed Backup

The encrypted sealed backup path covers Sensitive Memory, period data, **journal narratives**, and **intimacy logs**. Each is controlled by a separate opt-in toggle in Settings → Privacy → Backup.

> **Decision reversed 2026-08-10 (owner-locked, security-hardening Phase 3):** intimacy logs — previously **excluded** from every sealed-backup payload — are now a first-class payload type (`intimacyLogs`), alongside the newly added `journalNarratives`. The reason the earlier call is overturned: hard-binding the lock content key to the Secure Enclave (Verifiability §6.1) makes any sealed type *outside* the backup unrecoverable after a device reset, so "not in the backup" stopped meaning "less exposed" and started meaning "destroyed". Both new payloads are opt-in, off by default, launched directly on record format v2, and gated exactly like period data — the intimacy toggle is withheld while intimacy tracking is hidden, and the reconcile is a silent no-op (never a pref flip) if the surface is hidden, so hiding is never destructive.
>
> **The Worry Box stays OUT, by design.** "Let it go" notes are deliberately device-only: they are not mirrored into the synced blob and are not part of any backup payload, so they die on a device reset. That is the accepted property, not an oversight.
>
> **No-passcode installs ARE covered (period-data design 2026-09-30, superseding the earlier "no-lock installs are not covered").** Every install now has the Private tab's content key K — in device custody without a passcode, opened by a deliberate tap — and every backup reads K through `hubContentKeyProvider`, so the journal, period and intimacy backups work in both passcode modes. Journal rows written from Home while Private was closed are sealed under the journal device key; since unit B3 the backup reads them under that key as they are (the fold under K when Private opens is key custody, no longer a backup precondition), so they reach the backup at the next Private visit.
>
> **The period payload runs on the Sealed backup v2 engine** (journal and intimacy Sealed backup v2 design 2026-09-30, §3–§5, building on period-data design §9.10). One engine (`SealedBackupV2Engine`) runs every pass of every v2 payload on one serial worker, each payload through an adapter over its own gated store. The intimate-log payload joined it in unit B2 with every rule below (its keys `fernlet.intimacyLog.restoreResolved` and `fernlet.sealedBackup.intimacyAcceptedHead` / `…ObservedHead` / `…InFlight`, its records whole sealed `IntimacyLog`s, a v1 set a bare `[IntimacyLog]` array; every decrypt of an intimacy backup chunk runs inside the intimacy funnel's own gate — hidden, under 16 or in duress it fetches, decrypts and writes nothing and Privacy & Data names nothing — and the adapter works through the app's ONE intimacy funnel, whose every write marks the upload owed). The journal payload joined it in unit B3 with every rule below (its keys `fernlet.journalNarrative.restoreResolved` and `fernlet.sealedBackup.journalAcceptedHead` / `…ObservedHead` / `…InFlight`, its records whole sealed `JournalNarrative`s, a v1 set a bare `[JournalNarrative]` array): its snapshot is the sealed entries some day still references (an orphan row is never exported), each chunk is read under the hub key or the journal DEVICE key read without minting (an entry written from Home and not folded yet is backed up as it is; an unknown feeling tag needs a newer build, never dead), its restore merge forks a different text instead of choosing by clock and rebuilds the day skeletons, every journal write marks the upload owed, and a duress session shuts its seam and hides every journal row. With it every live payload is on the engine; the v1 in-place writer has no shipping caller left. **Gates (G):** not wiping and the work epoch unchanged, no duress session, the surface visible, the Private tab's hub key live, iCloud sync and that backup on (and not being turned off), the sealed store attached — checked at the start of a pass, **after every await, and immediately before every decrypt and every local write**; a failed gate writes and records nothing. **Chunks** carry whole sealed `CycleRecord`s in `{"v":2,"writer":"<32 hex>","set":"<32 hex>","total":N,"records":[…]}` (the head; the rest the same without `total`) — the writer and set tags in EVERY chunk, inside the escrow-sealed plaintext; the writer tag is the first 16 bytes of `SHA256(Hash.sealedBackupWriterTagV1 ‖ DeviceBindingID)` and the set tag 16 random bytes per pass; a v1 set (a bare `[MenstrualNarrative]` array) still restores, as narrative-only records under their legacy ids. **Record layout:** the head keeps `sealed-backup.periodData`; a v2 set's suffix chunks are scoped to it, `sealed-backup.periodData.chunk.<i>.<set>`, and the head save is the ONE commit point — an export interrupted before its head (offline, killed, a wipe) leaves the previous set whole and restorable, and two iPhones exporting at once can never interleave chunks; a commit verifies its head and every suffix chunk of its set, then prunes only the sets at or below the head its compare-and-swap read (never the set the current head names), so a concurrent export's chunks survive while its head is still landing. **Restore** is an id-keyed merge (never deletes or regresses a record this iPhone can open), run while this install's restore is unresolved — `fernlet.cycleRecord.periodRestoreResolved`, which resolves only on a restore that landed or a confirmed Replace / Start new, never because sync or the backup is off — and never while an app-lock reset waits for the device owner, the Retry included; a set is verified before a record is decoded (every chunk's writer, set and salt equal the head's, the record total matches, v1 and v2 never mixed) and rollback-checked against this iPhone's floor. A key mismatch is a retryable wait for the synced key, never a terminal refusal; with no escrow key the restore still reads whether a set exists (nothing opened) — none resolves it, so a first install with no key anywhere mints one at its export and is backed up — and Privacy & Data names a restore waiting for its key from iCloud Keychain as waiting (never as a set sealed with another key: on a new iPhone that set may be the only copy of the history) and offers "Start a new backup" for it, and for a set it cannot open, behind its own confirmation, which says to wait for the key unless iCloud Keychain was reset or the backup is damaged, and "Restore it here" or "Replace" for one refused as older than a set this iPhone has seen (the set this install then accepted is never a rollback of itself). **Export** only behind (E1) the restore resolved, (E2) a writer-first compare-and-swap — the head is this install's own (its writer tag; for a v1 set, its AAD-bound signing key, device-only and never in a device backup) numbered no higher than anything this install recorded (its rollback floor, accepted head and in-flight generation `fernlet.sealedBackup.periodInFlight`, `"<acceptor>:<generation>"`, recorded before each commit's first save and cleared only by an uninstall — an own set numbered above that was written after the state this iPhone now holds, put back from an older device backup of itself, and reopens the restore, which merges it before anything is exported), or the install-bound accepted head `fernlet.sealedBackup.periodAcceptedHead` (`"<acceptor>:<writer>:<generation>:<salt8>"`, read as absent when another install recorded it; kept by "Delete everything"), or exactly the set the user chose to replace ("Start a new backup" writes only over a set this iPhone cannot open); a head whose metadata — generation and salt, never a writer and number alone — is the accepted one is recognised without decrypting anything — and (E3) every chunk decrypted and sealed in memory before the first save, then the commit inside a background-task assertion, with no wipe, reset, sync-off or turn-off allowed past any save. The generation is computed above everything this install has seen and recorded only on a verified commit. No escrow key is ever minted while a backup exists in iCloud, except by an explicit "Start a new backup". **Two iPhones, one slot (Q9):** a set this install neither owns nor accepted is never replaced silently; Privacy & Data names it ("saved from another iPhone", or for a v1 set "saved by an earlier version of Fernlet"; the observation `fernlet.sealedBackup.periodObservedHead` keeps the name across a relaunch) and offers "Restore it here" (an explicit merge of exactly that set, accepted below this iPhone's rollback floor, which never touches the restore marker) or "Replace it with this iPhone's history"; a set sealed with a backup key this iPhone does not hold offers the replace ("Start a new backup"). Turning this iPhone's switch off while the slot is another iPhone's keeps that backup; "Delete everything" deletes every enabled set, whoever wrote it, set-scoped chunks included. **Stopping:** "Delete everything" stops the engine (raised bracket, moved work epoch, a quiesce awaited before its cloud leg); the app-lock reset moves the epoch and drops every pending explicit choice; turning the backup off and "Stop syncing and delete iCloud data" wait for the engine before their delete — so no set is ever written after its cloud copy was deleted. A hub session settles every v2 payload once, on whichever Private section opens first, with a 15-minute backoff after a failure; every cycle-record, intimate-log and journal change marks the upload owed. The delete-all sheet says, while any Sealed backup is on, that Sealed backups in iCloud are deleted for every iPhone that uses them. The compare-and-swap is read-then-write, not atomic in CloudKit: the loser of a race keeps the winner's complete set and is held at its next visit.
>
> **One further named honest limit (Phase 3 review; Verifiability §6.1, third gap):** on a lock-configured device, journal rows sealed under the pre-lock DEVICE key — written before the lock existed, outside the migration window — are not exportable. The export REFUSES rather than shipping a chunk set that silently omits them, and audits the shortfall (`sealedBackup.journalPartialExport`). A user with pre-lock journal entries may see the journal backup refuse until a full re-key pass exists — a named honest limit, not a bug.

Encryption model:
- Derive a 256-bit symmetric key from the dedicated **backup-escrow X25519 private key** (Section 2 — never the identity X25519, which is device-local) using HKDF-SHA256.
- **Record format v2 (all new writes; security-hardening Phase 2, merge `2faf53e`; Verifiability §6.4):** each backup generation mints a 32-byte CSPRNG salt, stamped on every chunk (the head is written last as the commit marker) and mixed into the HKDF under the versioned info string `com.fernlet.sealed-backup.v2` — bounding an escrow-key compromise to one generation per derived key instead of every backup ever written, an honesty upgrade to the "exactly as strong as your Apple account" disclosure. v1 records keep opening byte-identically under the legacy static derivation (empty salt, fixed info `com.fernlet.sealed-backup`); decode is fail-closed — v2 requires exactly 32 salt bytes, and mixed chunk sets are rejected.
- Encrypt each backup payload with AES-GCM: 256-bit key, 96-bit random nonce, authenticated with the payload type and user public key as additional data.
- Store the encrypted blob as a CloudKit `CKAsset` on a `SealedBackupRecord` keyed by the user's Ed25519 public key and payload type, carrying `generation` (Int64, the rollback high-water defense), `formatVersion` (Int64), and `keySalt` (bytes) — promoted to the Production CloudKit schema 2026-08-11, owner-confirmed (`Docs/CloudKit-Schema-Deploy.md`).
- Apple sees only ciphertext. The escrow decryption key never leaves the device except via iCloud Keychain sync; the identity keys never sync at all.

Opt-in UX:
- Each sealed type (Sensitive Memory, period data, journal narratives, intimacy logs) has its own toggle.
- Enabling either toggle presents a modal with three pieces of information: (1) the data will leave the device encrypted, (2) Apple cannot read it, (3) if iCloud Keychain is permanently lost, the data cannot be recovered on a new device. The user must tap a confirm button, not just dismiss.
- Period data toggle is a hard opt-in with additional context about the political sensitivity of period data leaving a device in any form, even encrypted. The intimacy toggle carries the equivalent sensitivity line, and the journal toggle states that journal text is uploaded only in encrypted form.
- The period backup's card names each export state on its own (2026-11-30): "Your cycle history is too large for Sealed backup." (with no Retry), and "Your cycle backup didn't finish. It will try again the next time you open the Cycle page in Private."; its "will catch up" line stays down while another period line is showing.

Key recovery:
- Primary recovery path: iCloud Keychain sync carries the dedicated backup-escrow X25519 private key to new devices automatically. The identity X25519 never syncs — a new device recovers the backups, not the proximity identity (Section 2).
- Fallback: if iCloud Keychain is unavailable, encrypted sealed data is unrecoverable unless the person made a recovery code. This is disclosed at toggle-on time.
- **Recovery code** (G9-2, PR #176, 2026-11-15; *was "deferred to a production hardening phase"*): 12 numbered words, made from Privacy & Data's Recovery code row or the one-time offer when a backup is first turned on, after the passcode or Face ID; the person types 3 words back, and only then is the code saved and any earlier code revoked. It reopens the sealed backups on a phone without the escrow key ("Use a recovery code" on the restore banner), never a forgotten passcode, and is hidden in a duress session. "Check my code" tests it later. *(2026-11-30/12-01 state-map fixes.)* While the code's status can't be read, the sheet warns "If you made a code before, making a new one stops it from working." and offers Check my code; after Delete everything the row reads "Not set up"; a failure on the phone itself says "Something went wrong on this iPhone, so nothing was changed. Try again." instead of blaming iCloud; Cancel and swipe-down wait while Done saves.

### Encrypted Photo Backup

> **Decided 2026-08-11 (owner-locked, security-hardening Phase 5 step 5b, merge `9388aec`; Verifiability §6.3):** the user's own photos gain an opt-in, per-photo escrow backup — the sanctioned cross-device route that makes own-photo device binding (Section 11) survivable across a phone swap. Off by default, like every backup in the app.

Mechanism:
- One AES-GCM-sealed CloudKit record per photo id (record type `SealedPhotoRecord`, names `sealed-photo.<corpus>.<photoId>`) plus a sealed per-corpus manifest written LAST as the commit marker. Sealed on the same v2 salted escrow key as the chunked sealed backup, domain-separated from it by a v3 AAD layout.
- Deliberately NOT a `SealedBackupPayloadType` case: photos must not ride the chunked rewrite-everything path — adding one photo uploads one record plus a small manifest.
- Restore is gated per corpus by a file-presence emptiness check that also treats "holds only bytes this install cannot open" as restorable (the phone-swap case), and prunes rather than restores a corpus this device itself emptied. Partial restores are recorded and repaired; an existing manifest that cannot be read is never replaced.
- Disabling runs the destructive teardown ceremony and deletes the records. Enabling reports failure — and does not persist the preference — when nothing actually reached iCloud, surfaced with a Retry in Privacy & Data (Section 15); an enable cut short after some photos landed is named after a relaunch and finished by Retry.
- Turning the backup off and "Delete everything" stop and wait for a photo pass in flight before deleting; a stopped pass records nothing, so no photo is written back after the wipe (2026-11-30).
- After an iCloud account switch, uploads wait for the person's answer (above, "iCloud Account Switch").
- The enable dialog carries an honest size disclosure: a large library can cost 100–250 MB of the user's iCloud quota. Apple sees only ciphertext.

> **Owner action still pending (ship blocker):** promote `SealedPhotoRecord` (queryable) to the Production CloudKit schema (`Docs/CloudKit-Schema-Deploy.md`) before shipping with this toggle reachable. Also recorded in Section 18.

### Photos

Photos reach CloudKit only through the opt-in Encrypted Photo Backup above; there is no plaintext photo sync. They are stored in `PrivateMediaStore` inside the app container. Device-backup behavior follows the Phase 5 custody split (Section 11): friend-wall photos remain restorable from standard iCloud device backup by design, while the user's own photos stop restoring from device backup once the own-photos key is device-bound — the encrypted photo backup or the explicit "Lock photos to this device" consent is the required precursor to that binding. An explicit "Save to Photos" action lets the user export an individual photo to their system Photos library at their discretion.

## Prototype Guardrails

These temporary decisions applied to the test/prototype line. Status as of 2026-11-12: struck items are historical — they shipped or were retired; the rest still hold.
- ~~Goal-based scoring and sickness mode are immediate priorities.~~ Shipped.
- ~~Period tracker is deferred until data protection and sealed stores exist.~~ Shipped behind the sealed stores (Sections 3–4).
- ~~Customization and Creation Studio are deferred to v8.~~ Shipped (wardrobe, Customize, Creation Studio).
- Tier 2 memory may be readable in a local debug/prototype view only for test builds.
- Derived signals and log trends are stored locally; Notion is not an active implementation dependency.
- ~~No photowall or coaching profile in the current prototype.~~ The photo wall shipped (Section 11); coaching tone is still not built (Phase 3, Section 20).
- ~~Score can remain live-only for now.~~ Day scores are stored per day; historical snapshot rules apply.
- AI failures should route to deterministic fallbacks, retry queues, and Fernlet-voice messaging.
- Settings should show AI status as ready, sleepy, resting, or off.

## Guardrails Recap

- No streaks.
- No aggressive deficits or calorie goals: Weight Management's deficit is 10% by default, adjustable up to 20%, and never below the 1,200/1,500 kcal and resting-rate floors.
- The food score's "enough" part is one-sided: it never rewards eating less, and eating more changes nothing.
- Fuzzy friend visibility only.
- Hearts one per friend per day.
- Period data walled off by module boundary.
- Soft mental-health nudge only for extended low mood, dismissible, non-repeating, with 988 link.
- No aesthetic goals.
- Sickness softens scoring.
- Period-aware scoring softens only user-specific historically harder phases.
- Third-party AI off by default.
- No face recognition.
- Private Cloud Compute is planned as the default deep AI tier on iOS 27, behind first-use consent; until then no AI model runs off the device. *(Was "No Private Cloud Compute escalation assumption".)*
- QUIC over Network.framework (TLS 1.3, via ProximityKit) plus NearbyInteraction for proximity. *(Was "BLE".)*
- Vision plus Core ML for image analysis.
- Foundation Models and Core ML are stateless for app data.
- Sexual content may exist only in Sensitive Memory under the strongest privacy guarantees.
- Gold hearts are given in person, never earned, and never change a stored score.
- Map history stays on the device and is never shared, except a road trip's road with its members, in person.
- A calendar flight is never acted on without proof the person was at its departure airport.

## 20. Future Direction (2026-11-12)

The order of work from here. Nothing in this section is built unless it says so.

**Phase 1 — finish features, then a complete build.**
- Close the open feature work and device checks, and ship one complete build, for iOS 27 and later (owner, 2026-12-18).
- Every wall stays green: S3, no-tracking, Power of 10, localization, accessibility.

**Phase 2 — the iOS 27 update.**
- **Apple Watch companion app** (not built): workouts and heart rate on the wrist.
- **iPhone Duo foldable layout:** the tabs and the map adapt to the folding iPhone's larger screen.
- **Other AI models** on the provider ladder ([AI-Provider-Ladder-2026-07-23.md](AI-Provider-Ladder-2026-07-23.md)): **Private Cloud Compute** as the default deep tier with first-use consent, and **BYOK** (the user's own key to a provider they choose). Both go only through the walled `AIProviders` module, never reach the sealed `Private*` stores, and each new destination is allowlisted and documented in [No-Tracking-Wall.md](No-Tracking-Wall.md) in the same commit. On-device first and the deterministic fallback stay the default.

**Phase 3 — more AI, and Fernlet Coach.**
- **Coaching tone:** bounded tone adaptation of Fernlet's copy (the old `CoachingToneProfile` idea).
- **Two-tier journal extraction:** Core and Sensitive memories in a richer pass, still through the Memory Agent and the diagnostic-language filter (Section 8).
- **Deep-tier suggestions:** meal and workout suggestions that may use the deep tier, with the same payload allowlists and no period or sensitive data.
- **Fernlet Coach:** a separate iPhone/iPad/Mac app for trainers and nutritionists. Pairing is in person over ProximityKit; plans travel as signed `fernlet.com` plan links. Specified in [Plan-FernletCoach-ProximityKit-2026-10-01.md](Plan-FernletCoach-ProximityKit-2026-10-01.md), which supersedes parts of [FernletCoach-Specification-2026-07-19.md](FernletCoach-Specification-2026-07-19.md). The sharing rules in Section 10 still govern what leaves Fernlet.

Still not built and not scheduled: "Connect with a code" for non-UWB devices, memory-aware photo surfacing, and cloud-backed group sharing.
