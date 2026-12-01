# Fernlet — App Privacy "Nutrition Label" Spec (App Store Connect)

> Draft for the App Store Connect **App Privacy** questionnaire. Reflects the shipped architecture as
> of 2026-09-24: the 2026-08-10/11 security-hardening round (P3 journal/intimacy escrow payloads, P4
> hard SE-binding, P5 photo escrow backup, P6 default device-backup exclusion) and the 2026-09-23
> owner-decisions round (HealthKit values off iCloud, Tier-2 memories device-only, Core memory without
> journal text, the iMessage app, the Open Food Facts barcode lookup). *2026-10-17: the Sensitive-info row
> was re-reviewed for period data in Fernlet and Sealed backup v2 (2026-10-01). Its answer is unchanged
> and its scope is widened. The other rows were not re-audited in that pass.* Re-review with legal before
> submission, and re-review whenever a data type gains a new egress path. *2026-11-19: the location rows
> were re-reviewed for everything merged since build 460; live planes add Coarse Location (see the last
> section for the App Store Connect entries; superseded 2026-12-01: not collected).* *2026-12-01: re-derived from the code at main `f68dd3cc` against the answers of 2026-11-01
> (`7bb2174f`). Coarse Location (live planes) is **Not collected**, the owner's answer of 2026-12-01 ("answer data
> not collected"), which replaces the 2026-11-19 entry. Browsing History (reading a shared Instagram or TikTok post,
> since 2026-11-30) is still pending the owner's and legal's call. See the last section.*
>
> **Social data does sync to CloudKit.** This header used to say no social/friend type did — false for
> as long as the roster has lived in the aggregate blob. When iCloud sync is on, the friend roster and
> an in-person session log ride the user's own private CloudKit database, unencrypted beyond Apple's own
> protection (owner decision 2026-09-23: acceptable there, not end-to-end encrypted); see the Contacts
> row. And the opt-in away-hearts sit, sealed, in the developer's CloudKit **public** database; see the
> away-hearts row.

## Summary answer

**Data used to track you:** None. Fernlet has no third-party advertising, no analytics SDKs, no
cross-app/cross-site tracking, and no tracking domains.

**Data collected by the developer:** Effectively none in the App Store sense. Fernlet operates no
backend. Health/journal/etc. data is either on-device or in the user's **own** iCloud private database
(Apple's infrastructure, tied to the user's Apple ID) — the developer never receives or can read it.
Where the questionnaire forces a "collected/linked" answer because CloudKit private-DB sync associates
data with the user's Apple ID, classify those types as **Data Linked to You**, **not used for tracking**.

## Per-type declarations

| Data type | Collected? | Linked to user? | Used for tracking? | Purpose | Notes |
|---|---|---|---|---|---|
| Health & Fitness (meals, workouts logged in Fernlet, sleep the user logs, hydration, hygiene, the body profile the user types, wellbeing score) | Only via user's own iCloud (opt-in) | Yes (Apple ID, if sync on) | No | App Functionality | On-device by default; syncs only to the user's private CloudKit DB — user-entered data and the wellbeing score only. Values read from HealthKit (readings, Apple Health workout imports, the imported body profile) never sync and stay on the device that read them (App Review 5.1.3(ii); next row). The wellbeing score, its per-area components, the companion state and the coin rows for an active day are the app's own results, computed partly from HealthKit readings, and they DO sync. Foods kept from an Open Food Facts lookup are ordinary user foods here. Not received by developer. |
| HealthKit readings (steps, active energy, exercise minutes, sleep incl. stages, resting heart rate, HRV, mindful minutes, workouts imported from Apple Health, the imported age/sex/height/weight; respiratory rate and wrist temperature for the opt-in body-tension estimate) | No | — | No | App Functionality | Read on-device only; stripped at the one sanitize boundary before any synced row or blob (owner decision 2026-09-23). Kept in a device-local residue file that is backup-excluded; the opt-in body-tension history (`StressLocalState.json`) is likewise device-only and backup-excluded (re-flagged after every write). Never in the encrypted sealed backup; never sent to the developer. |
| User Content — journal entries | Only if user opts into the encrypted sealed backup | Ciphertext only | No | App Functionality | Sealed/encrypted on device; never in plaintext CloudKit sync (only the entry structure/days ride core-data sync). Since P3 (2026-08-11), journal text leaves the device only as client-side AES-256-GCM ciphertext via the opt-in encrypted backup — same classification as the Sensitive-info row. Core memories never carry journal text (owner decision 2026-09-23): an entry leaves only its mood token or, with the on-device AI helper on, a short on-device summary checked to be non-verbatim (next row). Developer cannot read. |
| User Content — core memories (journal moods; short on-device AI summaries of journal entries; notes the user types) | Only via user's own iCloud (opt-in) | Yes (Apple ID, if sync on) | No | App Functionality | Plain in the user's private CloudKit DB, like the rest of the synced blob; never journal text. An AI summary is refused if it runs past 140 characters, uses diagnostic language, or copies the entry (verbatim, a prefix, or any 5-word run of it) — but a summary still describes what the entry was about. Not received by developer. |
| User Content — saved recipes (ingredients, steps, notes, the cleaned source link; added 2026-12-01, a gap since before 11-01) | Only via user's own iCloud (opt-in) | Yes (Apple ID, if sync on) | No | App Functionality | Plain in the user's private CloudKit DB (`CD_SavedRecipeRecord`) like the rest of the synced data; a recipe's photo is the Photos row. Falls under Other User Content, which core memories already tick, so no new tick in App Store Connect. Not received by developer. |
| Sensitive info — period/cycle logs, intimate logs | Only if user opts into encrypted backup | Ciphertext only | No | App Functionality | Since 2026-10-01 every period log (flow, first day, temperature, mucus, ovulation test, symptoms, note) lives in Fernlet's own sealed cycle store, whatever the Health switches say; Apple Health gets a copy only while the user's cycle sharing is on (a HealthKit write on the device, never to the developer). The opt-in Sealed backup v2 for period, journal and intimacy seals client-side (AES-256-GCM) before upload to the user's own private CloudKit DB; Apple sees only ciphertext. Off by default (`StoragePreferences.sealedBackupPeriodEnabled` / `…IntimacyEnabled` default `false`). *(Re-reviewed 2026-10-17: the answer is unchanged; the scope widened from notes to every entry.)* |
| Sensitive (Tier-2) memories — the behavioral observations the app infers | No | — | No | — | Device-local only since 2026-09-23: never synced, never in the encrypted backup (the "sensitive notes" payload is retired) or a device backup (backup-excluded, complete file protection); a copy an earlier build uploaded is deleted by the app's launch pass. Re-derived from the day history on a new device. |
| Photos | Only if user opts into the encrypted photo backup | Ciphertext only (Apple ID, if that backup is on) | No | App Functionality | Encrypted in app container; by default only in the standard device backup. The opt-in "Sealed backup for your photos" (own meal/recipe/progress photos ONLY — never friends' shared photos) uploads client-side AES-256-GCM ciphertext to the user's own private CloudKit DB. Off by default; never received by the developer; user-initiated Save-to-Photos export only. Apple's on-device Vision reads barcodes, nutrition labels and (AI on, on request) the food in a photo taken to log food; nothing leaves the device. |
| Contacts — the in-app friends list (social graph) and in-person session log | Only via user's own iCloud (opt-in sync) | Yes (Apple ID, if sync on) | No | App Functionality | The roster (`trustedProximityPeers`: display names, key fingerprints, signing and key-agreement public keys, first-accepted / last-seen times, revoked / blocked / reported state and the report reason) and the in-person session log (`trainerAuditEvents`, ≤ 500 events: time, event kind, peer fingerprint and display name, item TYPE — never item content) ride the aggregate blob to the user's private CloudKit DB when sync is on, unencrypted beyond Apple's own protection — owner decision 2026-09-23 that this is acceptable. The blob's `connectionSessionLogs` diagnostic history can also hold entries written by older builds; the current build records none (no session is wired to the Connection log). Not received by developer. Confirm with legal whether Contacts is the right category for an in-app social graph. |
| User Content — sealed away-hearts ("Deliver hearts later", opt-in) | In the developer's CloudKit **public** database, sealed, only while the setting is on | Contents: no. Records carry Apple's per-container pseudonymous `creatorUserRecordID` | No | App Functionality | One sealed (ChaChaPoly) heart per record under a rotating pseudonymous day tag; unreadable to the developer; deleted on pickup or by the sending device (only the creator can delete; no server-side expiry). The developer's CloudKit dashboard can see one anonymous account's send-activity timeline (records per day, distinct tags per day). Disclosed in Privacy Policy §6/§12. Confirm with legal whether this is "collected": if it is, the candidate answers are Other User Content (and possibly Identifiers → User ID, for the creator ID) → Not Linked to You → App Functionality. |
| User Content — recipes and planned workouts sent as Messages cards | No | — | No | — | Leaves the device only when the user sends a card, to recipients the user picks, through Apple's Messages service; the developer never receives or can access it. The App Group catalog the extension reads stays on the device, and the Messages extension keeps nothing of its own (its only writes are the review-inbox records of cards received, which the app consumes, expires after seven days, and wipes). |
| Search History — typed product searches (DuckDuckGo) and barcode lookups (Open Food Facts) | Not collected by the developer; sent to a third-party lookup service only when the user taps to look something up, behind the Web-nutrition-lookup consent (off by default; AI helper on) | No (no account, email or device identifier is sent; the service sees an IP address) | No | App Functionality | The request carries only the typed query or the barcode digits plus standard HTTP metadata (OFF also gets the app's name/version User-Agent); the developer never receives it, and neither service is a partner or receives data for advertising. Confirm with legal whether Apple's "collected" definition reaches a third-party lookup the user initiates; if it does, declare **Search History → Not Linked to You → App Functionality**. The saved product itself is covered by the Health & Fitness row (user's own foods, iCloud sync if on). Since 2026-11-27 "Find the menu" on a restaurant arrival offer opens Log meal worded "from <the restaurant's name>"; that text goes to DuckDuckGo only if the person logs it and the web lookup is allowed, like any typed query (the same as for a favourite place to eat). No location is sent. |
| Browsing History — reading a post shared from Instagram or TikTok (since 2026-11-30), and the web pages a person pastes or shares to import a recipe | Sent to the site that serves the post or page, only when the person shares or pastes it, never in the background. Pending the owner and legal: declare it only under the conservative rule | No for a post's long address, which is cleaned of every share parameter before it is requested. Legal to confirm for a short share link (`vm.tiktok.com/…`, `tiktok.com/t/…`, `instagram.com/share/…`): it cannot be cleaned, and its token can tell the site which account made the share | No | App Functionality | `RecipePostClient` asks the site for the post, once (caption; then, only if needed, the creator's website named in the caption, the slide pictures, or a TikTok video's spoken-words file), with no cookies, login or referrer, `Accept-Language: en` and the Safari User-Agent; at most 40 posts a day per site, an hour's rest after any refusal. What leaves: the address of a public post or page and the IP address. Nothing the person wrote and nothing from Fernlet's data. The pictures are read on the phone and discarded. Neither site is a partner, and neither receives an identifier or data for advertising. Read literally (Apple: "collect" = the developer or partners whose code is in the app; "unless you are enabling the user to navigate the open web") this may not be collection at all. Under the conservative rule of 2026-11-19 (which the owner set aside for live planes on 2026-12-01), the sites keep logs beyond the request, so declare **Browsing History → App Functionality → Not Linked to You → not used for tracking**. The same row covers the recipe and product page imports, which fetch the address the person chose and predate this note. Disclosed in Privacy Policy §7; egress rows in `No-Tracking-Wall.md` §3 (`www.instagram.com`) and §4b. |
| Identifiers — public key | Peer-to-peer only | Yes (device identity) | No | App Functionality | Ed25519 public key exchanged in person with friends; no server. A friend's key also rides the roster in the Contacts row. |
| Coarse location — live planes ("Live planes nearby", opt-in, since 2026-11-19) | **No** (owner, 2026-12-01: "answer data not collected"). Sent to adsb.lol, an outside API, only while the switch is on and Home's map is in front | No | No | App Functionality | Off by default (`WorldMapPreferences.showsLivePlanes`; turned on only by a tap in Settings → Home map or onboarding). Each request to `api.adsb.lol` (`LiveAircraftClient.pointRequest`) carries the centre of the 0.5° grid cell under the middle of the visible map (two decimal places, so Coarse by Apple's three-decimal line), a fixed 50 NM radius and `User-Agent: Fernlet/<version>`; adsb.lol also sees the IP address and keeps temporary logs under its own policy. No account, key or identifier. At most one request every 30 seconds and 400 a day. The developer never receives it. Apple's "collect" covers the developer and its "third-party partners", which Apple defines as analytics tools, advertising networks, third-party SDKs or other external vendors **whose code is added to the app**. adsb.lol is an outside API the app calls; none of its code is in Fernlet, and the developer never receives the data. So the owner's answer is **Data Not Collected** for live planes, replacing the conservative 2026-11-19 entry (Coarse Location, Not linked). Disclosed in Privacy Policy §6; egress row in `No-Tracking-Wall.md`. |
| Location — everything else (the map, uncovered and driven-past ground, walks, rides, places, airports and flights, weather prompts, activity tagging) | No | — | No | App Functionality | Kept on the device only, encrypted in the map's own folder, never synced or sent to the developer (the passport's opt-in sealed backup is ciphertext in the user's own iCloud). Apple services receive a location to answer a request, and Apple's guidance says "You are not responsible for disclosing data collected by Apple": WeatherKit (reduced-accuracy location, weather prompts, off by default), Apple Maps tiles for the area on screen, the stop lookup while the map is open, the drive-end lookup for hotels, restaurants and gyms (since 2026-11-15/27; it can run in the background while background mapping traces a drive), the stations at the ends of a tapped subway hop (since 2026-11-20), and the map widget's picture. Not tracked over time by anyone but the device. |
| Location and Photos — road trips (since 2026-11-10) | No | — | No | — | A road trip the person starts or joins shares the road driven together and the trip's photos with the friends on it, phone to phone over the in-person connection, each getting only the stretch they were there for. Nothing goes to the developer or to any server, so it is sharing between users' devices, not collection by the developer, and adds nothing to the label. Disclosed in Privacy Policy §6. |
| Contact Info / Financial Info / Purchases / Usage Data / Diagnostics / Identifiers → Device ID / User Content → Emails or Text Messages, Audio, Gameplay, Customer Support / Other Data | No | — | — | — | Not collected. Usage counters (the post-reading tally, the live-planes daily count, the weather budget) stay on the device. |

## Required-reason API declarations (`PrivacyInfo.xcprivacy`)

Four bundles, four manifests — App Store Connect checks each executable against the manifest of the
bundle that carries it. Declared reasons, per bundle (re-read from the files 2026-09-24):
- **App** (`App/Fernlet/PrivacyInfo.xcprivacy`):
  - `NSPrivacyAccessedAPICategoryUserDefaults` — **CA92.1** (the app's own settings).
  - `NSPrivacyAccessedAPICategoryFileTimestamp` — **C617.1**.
  - `NSPrivacyAccessedAPICategorySystemBootTime` — **35F9.1** (monotonic anti-tamper timing for the
    app lock and the moderation ban clock).
- **Widgets** (`App/FernletWidgets/PrivacyInfo.xcprivacy`): `NSPrivacyAccessedAPICategoryUserDefaults`
  — **1C8F.1** (App Group). Verify on a Release archive before relying on it: a Debug widget build
  references no `NSUserDefaults`, so the declaration may be broader than the binary needs.
- **Share extension** (`App/FernletShareExtension/PrivacyInfo.xcprivacy`):
  `NSPrivacyAccessedAPICategoryFileTimestamp` — **C617.1** (since 2026-11-30: it reads the modification
  dates of its own App Group inbox files to drop the oldest share past twenty).
- **Messages extension** (`App/FernletMessagesExtension/PrivacyInfo.xcprivacy`): none — true since
  2026-09-23, when its one `UserDefaults` write was removed, and enforced by
  `MessagesExtensionBoundaryTests.theExtensionManifestDeclaresExactlyTheRequiredReasonAPIsItsBinaryUses`
  (the manifest must declare exactly the required-reason categories its compiled sources use).
- All four: `NSPrivacyTracking` = `false`; `NSPrivacyTrackingDomains` empty;
  `NSPrivacyCollectedDataTypes` empty (developer collects nothing server-side — keep empty unless a
  type starts syncing to a developer backend, which Fernlet has none of; revisit if legal reads the
  away-hearts row as "collected"). `NoTrackingBoundaryTests` pins all four for tracking flags.

## Encryption

`ITSAppUsesNonExemptEncryption = NO` (set from the build settings —
`INFOPLIST_KEY_ITSAppUsesNonExemptEncryption` in both configurations of the `Fernlet` target, not the
`Info.plist` file). This is the App Store Connect result recorded on 2026-08-23: for Fernlet's current
distribution, with France excluded and no proprietary/non-standard algorithms declared, Apple requires
no encryption documentation and provides no compliance code. `NO` means exempt from Apple's
documentation requirement; it does **not** mean Fernlet has no encryption.

Fernlet still ships CryptoKit-based confidentiality encryption and CryptoSwift's third-party scrypt
implementation. Its separate EAR classification remains mass-market **5D992.c**, self-classified under
License Exception ENC §740.17(b)(1). Re-run the App Store Connect declaration before adding France as a
release country or introducing proprietary/unpublished cryptography; France may require an ANSSI
declaration.

Revised 2026-08-19: there is **no recurring BIS filing**. §740.17(e)(3) was rewritten in 2021 to cover
only encryption components and "executable software", which a finished consumer app is not — at most
one Supplement No. 8 report, once. And because Fernlet is free and its source is public, the shipped
app can fall **outside the EAR** altogether once self-classification is done.

Full determination, the App Store Connect questionnaire answers, the crypto inventory, and the
filing checklist: [Export-Compliance-Encryption.md](Export-Compliance-Encryption.md).

**Amendment drafted 2026-10-17.** Revision 2 of the memo, unsigned until the owner signs it, and a dated
revision of Export-Compliance-Encryption.md now describe the QUIC/TLS 1.3 transport and re-inventory every
surface. The classification is unchanged. What follows is the 2026-09-24 note, kept.

**Amendment owed (noted 2026-09-24, owner-signed documents not edited here).** The signed
[self-classification memo](Export-Self-Classification-Memo.md) and Export-Compliance-Encryption.md still
describe the peer-to-peer link as MultipeerConnectivity and name `URLSession` TLS as the only OS-level
cryptography. HEAD ships the friend mesh, presence and recipe-share radios over Network.framework QUIC
(TLS 1.3) with app-minted, never-persisted self-signed P-256 certificates, and MultipeerConnectivity
left the tree on 2026-09-22. The memo's own §9 ("a new cryptographic … protocol is introduced") calls
for it to be re-issued; whether the classification moves is the owner's call (with counsel), and every
primitive involved is a published standard.

## Post-S2 note (carried from spec §18) — resolved 2026-08-12

Journal text is sealed and excluded from plaintext CloudKit sync. The open question this note used
to carry is settled: since P3 (4ed7437, 2026-08-11) journal narratives and intimacy logs are
first-class opt-in encrypted-backup payloads — client-side AES-256-GCM ciphertext only, never
plaintext sync — and the journal row above now declares "Only if user opts into the encrypted
sealed backup / Ciphertext only", matching the Sensitive-info row. The sealed categories may still
be argued as not "collected" at all; confirm the final questionnaire answers with legal before
submission.

## Owner action — re-review the App Store Connect questionnaire (2026-09-24)

The answers entered in App Store Connect's App Privacy questionnaire must be re-reviewed against this
document before the next submission; nothing here updates them. The 2026-09-24 revision changes or may
change these answers:

- **Health & Fitness** — narrowed: what syncs is user-entered data plus the app-computed wellbeing
  score; HealthKit readings no longer ride iCloud at all.
- **Contacts** (new) — the friend roster and in-person session log DO sync to the user's private
  CloudKit DB; the old header said no social type did.
- **User Content** — core memories (moods and short AI summaries, no journal text); the away-hearts
  in the developer's public CloudKit DB (a "collected" question for legal, with the creator ID); the
  Messages cards (not collected).
- **Search History** (new) — the DuckDuckGo search and the Open Food Facts barcode lookup, pending
  legal's reading of "collected" for a third-party lookup the user initiates.
- **Sensitive info** — sensitive (Tier-2) memories left the encrypted-backup row; they are now
  device-only.
- **Required-reason APIs** — four manifests now, each declared per bundle above.

## Owner action — App Store Connect entries for the build after 460 (2026-11-19)

Reviewed 2026-11-19 against everything merged since build 460 (`0e8037ff`). One answer changes; the
rest is recorded so the next review does not have to re-derive it. Nothing here updates App Store
Connect: the owner enters it under **App Privacy → Edit** (Data Types).

**Coarse Location (live planes): do not tick it. If it was entered after 2026-11-19, untick it.** *(Superseded
2026-12-01: the owner answered "data not collected".)*

1. Data types → **Location**: leave **Coarse Location** and **Precise Location** unticked. If Coarse Location is
   ticked, untick it and confirm.
2. Publish.

Why: with the off-by-default **Live planes nearby** switch on, a 55 km grid cell under the map's centre goes to
adsb.lol. adsb.lol is an outside API, not code in the app, so it is not a "third-party partner" by Apple's
definition and the developer never receives the data. The 2026-11-19 version of this step ticked Coarse Location
under a conservative rule (a third party that keeps logs counts); the owner replaced that on 2026-12-01.
Everything else about location stays on the device.

**Checked since build 460, no label change:**

- **Road trips** share a driven road and trip photos between friends' phones in person. Not
  collection by the developer.
- **Worn paths, frequent roads, railways and ferries, kept rides, driven-past ground, car signals
  (Bluetooth tags and car names), homes and hotels, airports, flights and the Hangar:** on the
  device only, encrypted with the map.
- **Flights from Calendar** and the **Flighty file**: read on the device; nothing sent.
- **Apple Maps lookup when a drive ends** (hotel check-in; since 2026-11-27 also the restaurant and gym arrival
  offers, through the same request): a location goes to Apple to answer the request, as the existing place
  lookups do. Apple is not a partner that keeps it for the developer. The arrival offers add no data type and no
  destination: the restaurant's or gym's name is held in memory only and never sent to the developer, so no label
  changes.
- **Recovery code:** the backup keys, sealed to the 12 words, sit in the user's own iCloud private
  database. Ciphertext in the user's iCloud, like the sealed backups (Sensitive-info row).
- **Memories as their own synced rows** and **the per-device day key**: the same user's-own-iCloud
  sync already declared (Health & Fitness and User Content rows).
- **Passport sealed backup** (opt-in): ciphertext in the user's own iCloud; same treatment as the
  Sensitive-info row. Confirm with legal whether it adds Location under "Data Linked to You", as
  the other sealed-backup rows may.
- **Travel-day city in memory:** device only, on-device AI only.
- `PrivacyInfo.xcprivacy`: unchanged since build 460 except the share extension, which declares
  `NSPrivacyAccessedAPICategoryFileTimestamp` **C617.1** since 2026-11-30. `NSPrivacyCollectedDataTypes` is still empty
  in all four. Live planes' location is not declared (owner, 2026-12-01); ask legal whether Browsing History, if
  declared, should also be listed there (changing the manifest is a code change and is not part of this note).

## Owner action — App Store Connect entries for the build after #255 (2026-12-01)

Re-derived 2026-12-01 from main `f68dd3cc` against the answers of 2026-11-01 (`7bb2174f`). Nothing here updates
App Store Connect: the owner enters it under **App Privacy → Edit** (Data Types).

**Changed from 2026-11-19: Coarse Location is not collected** (owner, 2026-12-01, "answer data not collected"). Do
not tick Location → Coarse Location; if it was entered after 2026-11-19, untick it and publish. adsb.lol is an outside
API, not code in the app, so it is not a "third-party partner" by Apple's definition.

**Add, if the owner and legal keep the conservative rule (pending): Browsing History (reading shared posts and pages).**

1. Data types → **Browsing History** → tick it.
2. Purposes: **App Functionality** only.
3. Linked to the user's identity? → **No** (legal to confirm for short share links; if legal says they are linked,
   answer **Yes** instead).
4. Used for tracking? → **No.**
5. Publish. The label then shows Browsing History under **Data Not Linked to You**.

Why: since 2026-11-30, when the person shares an Instagram or TikTok post that carried no recipe, Fernlet asks that
site for the post, and the site learns from the IP address that this post was opened. The recipe and product page
imports have done the same for a page the person chose since before this note.

**Checked since 2026-11-01, no label change:** the arrival offers and subway-hop stations (Apple Maps; Apple's data);
the share extension (no HTTP client; it reads the page Safari already loaded and leaves it in the App Group inbox);
Messages file attachments (same Messages route); alcohol in meals and recipes (Health & Fitness, same sync); the
social-ledger records (the same synced roster and log); `CD_MemoryRecord`, `RecoveryEscrowRecord` and the passport
sealed backup (cleared on 2026-11-19).

**Open for the owner and legal (2026-12-01):**

- **Which reading of "collect" for Browsing History?** For live planes the owner took the literal reading on
  2026-12-01 (only the developer and partners whose code is in the app count), so Coarse Location is not collected.
  Browsing History is still undecided. Under the literal reading, and Apple's exemption for "enabling the user to
  navigate the open web", reading a shared Instagram/TikTok post or importing a page is not collection either.
  Under the conservative rule of 2026-11-19 (a third party that keeps logs counts), Browsing History would be added,
  and it would also cover the recipe and product page imports, which predate 2026-11-01 and were never declared.
  Applying the owner's live-planes reading consistently points to not declaring it; the owner and legal decide.
- **Are short share links Linked?** A TikTok or Instagram short link (`vm.tiktok.com/…`, `tiktok.com/t/…`,
  `instagram.com/share/…`) cannot be cleaned, and its token can tell the site which account made the share, usually
  the person. If legal says that is linked, answer Browsing History as Linked, and the policy's "nothing that
  identifies you" (§7) may overstate the case for short links.
- **Does the IP address alone make Coarse Location** for the post sites, DuckDuckGo or Open Food Facts? This doc has
  never treated it as one.
- **Should `NSPrivacyCollectedDataTypes` list the declared types** (Browsing History, if added)?
  It is empty in all four manifests; changing it is a code change.
