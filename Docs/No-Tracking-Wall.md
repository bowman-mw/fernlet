# The No-Tracking Wall

**Status:** Enforced. Mechanical enforcement lives in
[`Tests/FernletTests/NoTrackingBoundaryTests.swift`](../Tests/FernletTests/NoTrackingBoundaryTests.swift); this
document is the human half — what the guarantee actually says, what a machine checks, what only a
human can check, and what a contributor does when they legitimately need a new network destination.

**Sibling wall:** the [S3 privacy wall](../FernletKit/Package.swift) answers *"which code may touch
sealed data?"* This one answers *"where may bytes go at all?"* They are independent: the S3 wall
would happily let a fully de-identified payload be POSTed to an analytics endpoint, and this wall
would happily let sealed data flow to a permitted destination. You need both.

---

## 1. The guarantee

**No user data is sent to the developer, or to any third party, for advertising, attribution,
analytics, crash telemetry, or any other form of tracking — in this version or any future one.**

Three concrete commitments follow from it:

1. **No server of the developer's receives user data.** The one thing the developer hosts for the app is a
   store of encrypted map files at Cloudflare, `maps.fernlet.com`, asked only after someone chooses Download
   maps. It takes requests for files and nothing else. `fernlet.com` hosts a static
   marketing/privacy site ([`Site/`](../Site/README.md)) and nothing else — the app never contacts
   it. There is no account, no login, no device ID, no install ping, no crash reporter, no
   feature-flag fetch, no "anonymous usage statistics".

   **The site's script, stated precisely (corrected 2026-08-20).** This bullet used to call the site
   "JS-free". It is not, and an outsider can disprove that in thirty seconds by viewing source — a
   trivially falsifiable claim on the one page whose entire job is to be believed, which is worse
   than a bigger honest one. What actually ships is **one first-party file, `/app.js` (~8 KB), served
   from the same origin**, and the honest claim is: *no third-party script, no analytics, no
   cookies, no storage, no network requests from the page.* It is progressive enhancement over
   fully-rendered HTML — nav collapse on scroll, the companion-state demo, the poke animation, the
   screenshot tabs, the mesh walkthrough, the encrypted-backup toggle demo — and every page is
   complete and readable with JavaScript disabled. It calls no `fetch`/`XHR`, sets no cookie, and
   touches neither `localStorage` nor `sessionStorage`.

   **A second, temporary first-party file (added 2026-10-01).** While the Phase 0 link probe is
   deployed, `/probe/` loads `/probe/probe.js` (~3.5 KB) and no other page does. It reads the page's
   own address, hashes the part after the `#` in the browser, and writes what it measured into the
   page as text. The same rules hold: no `fetch`/`XHR`, no cookie, no storage, and the page is
   complete without it. It is removed with the probe page.

   The CSP is what makes that checkable rather than a promise: `default-src 'none'` with
   `script-src 'self'` (no `'unsafe-inline'`, so no inline `<script>` and no `on*` handlers can run
   even if one were added), `font-src 'self'` over self-hosted fonts, and `img-src 'self' data:`.
   The one loosening is `style-src 'self' 'unsafe-inline'`, needed because the pages position
   cycle-dial dots, workout range bars and swatch colours with inline `style=""` attributes; it is not an external-load
   allowance, and the site has no user-generated content for an injection to ride in on. The policy
   lives in both `Site/_headers` (Cloudflare) and a `<meta http-equiv>` in every page, because
   GitHub Pages ignores `_headers` entirely.

   **This wall does not enforce any of that** — `Site/` is not Swift and no test in
   `NoTrackingBoundaryTests` reads it. The site is a human-reviewed surface; adding a third-party
   `<script>` would pass CI and break this bullet, which is precisely why the CSP is written to
   block it at the browser instead.
2. **The advertising ecosystem is not merely unused, it is not linked.** No `AdSupport`, no
   `AppTrackingTransparency`, no IDFA, no SKAdNetwork, no third-party SDK of any kind except one
   crypto library. The app has never shown an ATT prompt and structurally cannot.
3. **Everything the app sends leaves for a reason the user chose.** The complete outbound surface is
   enumerated in §4 and is either Apple-operated infrastructure the user opted into (iCloud sync and
   the opt-in heart drop-off, WeatherKit, Messages when the user sends a card from Fernlet's
   iMessage app, and, for someone who joins a household, its sealed records in the user's own
   iCloud, shared read-only with the people they set the household up with in person; built 2026-12-03,
   switched on 2026-12-17), one of two fixed lookup endpoints behind a single explicit off-by-default toggle (a
   search endpoint for typed product searches, and Open Food Facts' product database for a scanned
   barcode, looked up on the scan once the person has said yes to that), requests for encrypted map files
   from `maps.fernlet.com` once the person has chosen **Download maps**, a URL the *user* pasted, or a link-local peer in the same room.

The point of writing this down mechanically is not that the current code is clean — it is, and the
numbers in §7 prove it. The point is the **next** commit. A well-meaning contributor adding Firebase
Crashlytics to debug a crash report should not need a reviewer who happens to remember this policy.
They should get a red CI run that explains it.

---

## 2. What is enforced mechanically

All of it is in one test file, in the house style of
[`S3BoundaryTests`](../Tests/FernletTests/S3BoundaryTests.swift): inputs are **discovered** from the file
system (so new files are covered automatically), every scan carries a **hard floor** (so a moved root
fails loudly instead of passing over zero files), and every pure matcher has a **planted-violation
fixture** (so the matcher cannot rot into always-returning-nothing).

| Test | What it forbids | How it fails |
|---|---|---|
| `noAdvertisingOrTrackingSDKIsReferencedAnywhere` | 45 banned SDK/framework module names and 11 banned tracking symbols, in **every** Swift file of **every** target — app, every package module, all three extensions, and both test targets (ProximityKit's package tests, here from plan step A0.8, left with the package at A1.3; its repository's own scan holds them). | `import FirebaseAnalytics`, `#if canImport(AppTrackingTransparency)`, `ASIdentifierManager.shared().advertisingIdentifier`, `identifierForVendor`. |
| `packageDependenciesAreExactlyTheAllowedPackages` | Any package dependency other than the two below (CryptoSwift and ProximityKit), in `FernletKit/Package.swift` **or** the pbxproj's `XCRemoteSwiftPackageReference` / `packageProductDependencies`. | Adding *any* new SPM dependency, named or not — the rule is an allowlist, not a blocklist: no package URL outside the two in either manifest, and (`CIGateSelectorBoundaryTests`) exactly their two identities pinned in both `Package.resolved` files, so a dependency of a dependency, which no manifest names, fails too. |
| `hardcodedNetworkDestinationsAreExactlyTheAllowlist` | Any hardcoded host in shipping code outside the §3 allowlist — **and** any stale allowlist entry the code no longer uses. | `URL(string: "https://telemetry.fernlet.com/v1/events")`. |
| `onlyThePinnedWebImportersMayHoldAnHTTPClient` | A raw HTTP/socket client (`URLSession`, `URLRequest`, `NWConnection`, `WKWebView`, …) anywhere in shipping code except the six pinned fetchers (the two web importers, the Open Food Facts client, the live-planes client, since 2026-11-30 the Instagram / TikTok post client and, since 2026-12-27, the map store client) and the session factory they share — and, per file, any hardcoded host other than that file's own exact set (DuckDuckGo's two hosts in the product importer, `world.openfoodfacts.org` in the Open Food Facts client, `api.adsb.lol` in the live-planes client, `www.instagram.com` in the post client, `maps.fernlet.com` in the map store client, none elsewhere). | A new `URLSession` in a "TelemetryUploader.swift" — *even if its hostname is assembled at runtime*, which is the gap the host allowlist alone cannot close; or an allowlisted host drifting into a client it was never reviewed for. |
| `onlyThePinnedMeshTransportsMayHoldALocalLinkNetworkAPI` | Network.framework's **local-link** surface (`NetworkConnection`, `NetworkListener`, `NetworkBrowser`, `NWListener`, `NWParameters`, `NWParametersBuilder`, `NWTXTRecord`) anywhere in this repository's shipping code except the DEBUG feasibility probe (ProximityKit's three QUIC radios, permitted here until plan step A1.3, are its repository's, whose own scan permits them and nothing else). A **second marker family with its own permit set** — see §4c. | A new `NetworkListener` in a feature that "just needs to see nearby devices" — a new local-network capability nobody reviewed. |
| `theTwoNetworkPermitSetsAreDisjoint` | Any file holding **both** network permissions, and any marker on both families' lists. | Fixing the marker gap by appending the TN3213 names to `httpClientMarkers`, which would have handed the mesh transport a `URLSession` too. |
| `everyOutboundFetchUsesTheEphemeralPrivateTabSession` | `URLSession.shared`, `URLSessionConfiguration.default`, or `.background` **anywhere** in shipping code; a `URLSession(configuration:)` built outside the one reviewed factory or without `.ephemeral`; a factory that has quietly stopped setting one of its seven privacy knobs; a pinned fetcher that no longer routes through it. See §2a. | Someone "just quickly" fetching something with `URLSession.shared`, which silently re-attaches the process-wide cookie jar. |
| `sharedICloudAndItsPushesAreEachSpokenInOneFile` (2026-12-03) | CloudKit's sharing, subscription and account-id spellings (`sharedCloudDatabase`, `CKShare…`, `shareMetadata(for`, `container.accept(`, `shareParticipants(for`, `userRecordID`, `CKDatabaseSubscription`, `CKRecordZoneSubscription`, `modifySubscriptions(`, `NotificationInfo`) in any shipping file but `HouseholdCloudKitDatabase.swift`, and the reading of a CloudKit push (`CKNotification`, `CKDatabaseNotification`, `CKRecordZoneNotification`) in any but `HouseholdPush.swift`; both directions. | A second file that shares a zone, joins a share or subscribes: a new way to reach somebody else's iCloud, with no host in the source for the allowlist to see. |
| `noOtherWayToShareIdentifyOrBeNotifiedExists` (2026-12-03) | Every other door to the same things, anywhere in shipping code: the operation classes and older spellings, `CKSyncEngine`, query subscriptions, the system's sharing screens and share links handed over by iOS, a title or picture on a share, requests for access, one-time links, finding people by address, number or Contacts, and registering for, ending or being handed remote notifications (`registerForRemoteNotifications` and `didReceiveRemoteNotification` stay banned with households switched on: a household is read while Fernlet is in front, and no build is handed a push). | Reading the device token; a `UICloudSharingController`; `discoverUserIdentity(withEmailAddress:)`. |
| `aSubscriptionOfOursIsSilentAndCarriesNothing` (2026-12-03) | Anything on a subscription's push but `shouldSendContentAvailable`, set afterwards or in its initialiser. | `info.alertBody = …`, or `info.desiredKeys = ["payload"]`, which would put record fields in the push. |
| `householdFilesReadNobodysNameOrAddress` (2026-12-03) | In the household's files: any reading of a person on a share but `userRecordID`, and the spellings of a name, an address, a number or a contact. | `participant.userIdentity.nameComponents`. |
| `noPersistentWebViewExistsAndInAppBrowsersArePinned` | Any `WKWebView` / `WKWebViewConfiguration` / `WKProcessPool` / `WKHTTPCookieStore` in shipping code (there are none), and, forward-compatibly, any that appears without `WKWebsiteDataStore.nonPersistent()`. Plus an exact-set pin on which file may present an out-of-process browser. | Adding a `WKWebView` for an OAuth flow or a help page — its default data store is an on-disk cookie/localStorage jar shared app-wide. |
| `privacyManifestsDeclareNoTrackingOrAdvertising` | `NSPrivacyTracking: true`, a non-empty `NSPrivacyTrackingDomains`, or a collected data type flagged for tracking / third-party advertising / developer advertising / analytics, in any of the four `PrivacyInfo.xcprivacy` files (the Messages extension's joined the pin on 2026-09-23). | Flipping the manifest to match a newly added SDK — which is what an SDK's own integration guide tells you to do. |
| `plistFamilyFilesDeclareNoTrackingPermissionOrForeignContainer` | `NSUserTrackingUsageDescription`, `SKAdNetworkItems`, or `NSAdvertisingAttributionReportEndpoint` in any Info.plist/entitlements, plus any iCloud container other than Fernlet's own `iCloud.MBO.Fernlet` and `iCloud.MBO.Fernlet.Household`. | Adding the ATT usage string, or repointing sync at somebody else's CloudKit container. |

**The two package dependencies.** `allowedPackageURLs` holds exactly two URLs, each declared in
`FernletKit/Package.swift` and as an `XCRemoteSwiftPackageReference` in the app project, and
`CIGateSelectorBoundaryTests` holds the workspace's and the project's `Package.resolved` to one
revision of each and to nothing else: since plan step A1.3's review fixes either file pinning a third
identity fails, which is where a package a later ProximityKit tag depended on would first appear,
since neither manifest would name it. Since the re-pin to `0.1.1` it also holds ProximityKit's four
spellings (the manifest's `exact:`, the project's `exactVersion` and both resolved versions) to one
tag at the commit that tag was cut on:

| Package | URL | Requirement | Why it may be here |
|---|---|---|---|
| CryptoSwift | `https://github.com/bowman-mw/CryptoSwift` | exactly `1.10.0-fernlet.2` (since 2026-10-25; up to next minor from 1.10.0 on upstream `https://github.com/krzyzanowskim/CryptoSwift` before) | `FernletLock`'s memory-hard Scrypt KDF: pure local computation, no network code. Fernlet's fork, which differs from upstream 1.10.0 in one line of `Package.swift`, the iOS floor, and the comment marking it as altered, so the app image keeps class_ro_t pointer signing; no source file differs. |
| ProximityKit | `https://github.com/bowman-mw/proximitykit` | exactly `0.5.0` (since 2026-12-24, how a connection is confirmed and what it may carry are stated by the app, `FernletConnections/FernletConnectionPolicies.swift`; nothing Fernlet sends changed; `0.4.1` from 2026-12-19, phone clocks up to five minutes apart and two pair radio calls; `0.4.0` from 2026-12-18, the 25 cm tap and the rings' measuring retry; `0.3.1` earlier that day, calmer hangout links, one share radio and the nearby audit lines; `0.3.0` from 2026-12-13, who the share radios introduce this phone to; `0.2.2` from 2026-12-12, the tap rendezvous's re-link fix; `0.2.1` from 2026-12-01, the session follow-ups; `0.2.0` from 2026-11-15, mesh privacy; `0.1.2` from 2026-10-31, the tap rendezvous; `0.1.1` from 2026-10-17, `0.1.0` from plan step A1.3) | Fernlet's own peer-to-peer subsystem (the radios, identity, sealing, the mesh engine), moved with its history to a repository of its own. It depends on nothing, and that repository's CI holds its code to this wall's rules: no tracking SDK or symbol in its sources or tests, no HTTP client at all, and the local-link API in its four radio files alone (§4c), of which a shipping Fernlet runs three: the fourth, `Sources/ProximityKit/HostedSession/HostedNetworkTransport.swift` (0.5.0), is a session one app hosts for others. Fernlet hosts none; it joins one as a guest to meet a coach's device (§4c), behind a switch that is off in every shipping build. It names no internet host: its own no-tracking scan (`Scripts/no-tracking-scan.py` there, run by its CI's Walls step) refuses a `scheme://` literal on any code line of its sources, and a web view or in-app browser, the pasteboard and app-wide defaults there too, while `hardcodedNetworkDestinationsAreExactlyTheAllowlist` and this repository's web-view, pasteboard and persisted-surface walls read Fernlet's code only since plan step A1.3. |

### Two design decisions worth knowing

**Banned SDK names are matched as `import` declarations only, never as free text.** Several SDK names
are ordinary English words a health app uses constantly — *Adjust* servings, a *Branch* of the graph,
a *Segment* of a workout, a *Singular* value. A substring rule would produce false CI hard-fails, and
a wall that cries wolf gets disabled, which is how walls die. `import Adjust` is unambiguous; the word
"adjust" is not. Unambiguous *symbols* (`ATTrackingManager`, `advertisingIdentifier`) are matched
everywhere, at identifier boundaries, so `advertisingIdentifierPolicyDoc` does not trip.

**Hardcoded destinations are distinguished from user-supplied ones by construction.** The host
extractor reads the literal run of hostname characters immediately after `://`. Swift interpolation
(`"https://\(trimmed)"`), concatenation (`"https://" + host`) and a plain variable
(`URL(string: pastedString)`) all yield an empty run and contribute nothing. That is not a loophole —
it is the rule that keeps the recipe and product web importers legitimate: **they fetch whatever URL
the user pasted or shared, by design.** A URL the user typed is the user's decision about their own
data; a URL the developer compiled in is the developer's. Only the second is this wall's business.

### 2a. The private-tab guarantee

> **The rule:** every web fetch Fernlet makes behaves like a private browsing tab. No cookies are
> accepted, stored, or sent. Nothing is cached. No credentials are retained. Two fetches cannot be
> linked to each other by anything the app carries between them.

**The problem this fixes.** Both web importers used to fetch through `URLSession.shared`. That is not
a neutral default — it is backed by `HTTPCookieStorage.shared`, `URLCache.shared`, and
`URLCredentialStorage.shared`: one jar for the whole process, persisted across launches. A recipe page
imported in March could set a cookie, and a product page on the same domain imported in June would
hand it straight back. Nothing in that code looked like tracking; the tracking was in the default.

**The fix.** One shared session, built once, in
[`FernletKit/Sources/WebScrapingKit/EphemeralWebSession.swift`](../FernletKit/Sources/WebScrapingKit/EphemeralWebSession.swift).
Both importers — and, since 2026-09-24, the Open Food Facts barcode client — fetch through
`EphemeralWebSession.shared`, and nothing else builds a session:

| Setting | Value | Redundant under `.ephemeral`? |
|---|---|---|
| base configuration | `URLSessionConfiguration.ephemeral` | — nothing is written to disk at all |
| `httpCookieAcceptPolicy` | `.never` | **No.** Ephemeral inherits `.onlyFromMainDocumentDomain` and would accept first-party cookies into RAM. |
| `httpCookieStorage` | `nil` | **No.** Ephemeral supplies an in-memory jar; `nil` means there is no jar to write to at all. |
| `httpShouldSetCookies` | `false` | Yes — set anyway. It governs the *send* direction where the two above govern *store*; two independent locks. |
| `urlCache` | `nil` | **No.** Ephemeral supplies an in-memory cache, and a replayed `ETag` / `Last-Modified` validator is a well-known cookie substitute. |
| `requestCachePolicy` | `.reloadIgnoringLocalAndRemoteCacheData` | Yes — set anyway, so re-adding a cache later cannot quietly reintroduce validator tracking without also changing this line. |
| `urlCredentialStorage` | `nil` | **No.** Ephemeral keeps an in-memory credential store; `nil` means an auth challenge answered once can never be silently replayed. |

The redundant rows are set **on purpose**. A privacy guarantee that depends on the reader knowing what
`.ephemeral` implies is one edit away from silently regressing — swap the base configuration and
nothing else in the diff looks different. Written out, the guarantee is legible without that knowledge,
and `everyOutboundFetchUsesTheEphemeralPrivateTabSession` fails if any row is deleted.

**What the shared session deliberately does *not* touch.** Timeouts, `Accept` / `User-Agent` headers,
redirect handling, content-type checks, and body caps stay with each importer, because they differ on
purpose. The product importer spoofs a Safari User-Agent (retailer bot-walls serve nothing otherwise),
checks the raw `Content-Type` header, and **throws** on an oversized body. The recipe importer
identifies itself honestly as `App/Fernlet/1.0`, checks `httpResponse.mimeType`, **truncates** at the cap,
and attaches a per-task `RedirectValidator` delegate that re-runs its SSRF guard on every redirect hop.
That delegate is a *task* delegate, so it works identically on the custom session — the SSRF guards
were not touched by this change. The Open Food Facts client (`App/Fernlet/OpenFoodFactsClient.swift`,
2026-09-24) identifies itself honestly as `Fernlet/<version> (fernlet.com)` — the form Open Food Facts'
API policy asks for, with the project site as the contact and never an email — requires a JSON content
type, **throws** at its 128 KB cap, and attaches its own per-task delegate that refuses **every**
redirect, so it can never reach a second host.

**Web views.** There is **no** `WKWebView`, `WKWebViewConfiguration`, or `WKProcessPool` anywhere in
the app — verified by scan, not memory. That matters because a web view carries a second, completely
separate storage jar (`WKWebsiteDataStore.default()` — cookies, localStorage, and IndexedDB on disk,
shared by every web view in the process), so making the URL sessions ephemeral while leaving a web view
on the default store would move the tracking channel rather than close it. The rule is therefore
written *now*, while the answer is "there are none": the first `WKWebView` to appear must use
`WKWebsiteDataStore.nonPersistent()` and must edit this document.

**The exercise animations run no script in the app** (since workout pack build step 3, 2026-12-21;
from round 7, 2026-10-29, until then the app ran the engine in a bare JavaScriptCore `JSContext`). The
owner's approved animations are a procedural engine written in JavaScript (`WorkoutPack/Engine`). It runs
on the Mac when the workout pack is built, and the app plays the poses it saved: numbers only, read from
the bundled pack, and Swift draws the picture. The app no longer imports JavaScriptCore.
`ExerciseAnimationNoNetworkTests` pins both halves: the approved scripts (still run by the bake and the
tests, in a bare context with no DOM and no network API) name none of the browser's network or
module-loading APIs, and no shipping Swift imports JavaScriptCore or makes a `JSContext`.

**`SFSafariViewController` is the one exception, and it is honest about being one.** `App/Fernlet/FoodView.swift`
presents one — the "view the source page" affordance on the product-import review sheet, opening the
page the user is already looking at. It is **not** a surface this app can make ephemeral: it runs out
of process against Safari's own storage, which the app can neither read nor write nor configure (there
is no private-mode API). What the wall does instead is pin *where* it may be presented, as an exact
set, so a second in-app browser is a deliberate decision. In practice this is the user's own browser
opened on a page they chose, with Safari's own protections (ITP) applying — but it is not covered by
the private-tab guarantee above, and this document does not pretend otherwise.

---

## 3. The permitted-destination allowlist

Thirteen hosts (five the app itself chooses to contact). Each has to earn its row, and the test fails in **both** directions — an unlisted host is
a breach, and a listed host the code no longer uses is a stale claim that must be pruned. Since
2026-09-24 each HTTP-client file is also pinned to its **own** exact host set
(`expectedHostsPerClientFile`), so an allowlisted host cannot drift into a client it was not reviewed
for.

| Host | Why it exists |
|---|---|
| `html.duckduckgo.com` | **One of the five hosts the app itself chooses to contact.** DuckDuckGo's no-JS HTML search endpoint, used by the packaged/branded food lookup. It receives the typed product query ("costco chicken melts nutrition facts") and nothing else: no account, no identifier, no cookies, no health data. The first eligible lookup presents an explicit disclosure naming DuckDuckGo and the result-page follow-up; `webNutritionLookupEnabled` plus the recorded `.accepted` consent are both required, and Settings revocation closes the gate. Call site: `App/Fernlet/FoodProductWebImporter.swift:65`. |
| `duckduckgo.com` | **Not fetched.** Used only as the relative-URL base that unwraps `uddg=` redirect links out of that search page's HTML, so the real product page is opened directly rather than through DuckDuckGo's redirector. `App/Fernlet/FoodProductWebImporter.swift:109`. |
| `weather-data.apple.com` | **Not fetched** (added 2026-10-25, the owner's pick of WeatherKit attribution placements). Apple's legal attribution page of WeatherKit's data sources. Apple's WeatherKit terms ask an app that shows anything made from its weather data to credit " Weather", to say the data Apple provides was modified, and to link this page. A `Link` in `App/Fernlet/AppleWeatherAttribution.swift` hands it to Safari when the user taps **Weather data sources**: in Settings → AI & data sources, under the weather switch, and on Settings → Privacy & data → Acknowledgments. The app sends it nothing and holds no client for it; Safari opens it out of process with its own state. On 2026-10-25 it redirected to `developer.apple.com/weatherkit/data-source-attribution/`. The mark itself is drawn as text (the system font's Apple logo), so nothing is downloaded to show it. |
| `www.openstreetmap.org` | **Not fetched** (added 2026-11-03). OpenStreetMap's copyright page, which the OSMF's attribution guideline asks a map credit to link. A `Link` hands it to Safari when the user taps the small "© OpenStreetMap" on a map drawing a shore pack or a downloaded map region (`Fernlet/World/Map/WorldOpenStreetMapCredit.swift`); the app sends it nothing and holds no client for it. The basic shore pack ships inside the app and is never fetched; the full one comes from Apple as an asset pack (the APNs / App Store row in §4, [World-Shore-Pack.md](World-Shore-Pack.md)); the regions come from `maps.fernlet.com` (its row). |
| `open.canada.ca` | **Not fetched** (added 2026-11-13, the owner's approval of the Canadian Nutrient File as a food source). The Open Government Licence – Canada's page, named by the attribution the licence asks for. A `Link` in `App/Fernlet/AcknowledgmentsView.swift` hands it to Safari when the user taps the licence's name under **Food data** on Settings → Privacy & data → Acknowledgments; the app sends it nothing and holds no client for it. The CNF foods ship inside the app (`FoodCatalog/Resources/FoodCatalogCNF.sqlite`) and are never fetched. |
| `doi.org` | **Not fetched, and not a link** (added 2027-01-01, the owner's approval of the land heights' credit). The address at the end of NOAA's citation for ETOPO 2022, shown word for word as selectable text under **Map data** on Settings → Privacy & data → Acknowledgments (`etopoCitation` in `App/Fernlet/AcknowledgmentsView.swift`). Nothing opens it; the app sends it nothing and holds no client for it. The heights ship inside the app (`WorldHeights.pack`) or come in land files from `maps.fernlet.com`. |
| `world.openfoodfacts.org` | **Another host the app itself chooses to contact** (added 2026-09-24, tracker §3.3 — the owner's 2026-07-19 barcode decision, provider confirmed by the coordinator; see `e6a3b48:Docs/RemainingWork-2026-07-19.md`). Open Food Facts' read-only product API, pinned to v3.4, used by the optional online UPC lookup: when a scanned barcode misses every local catalog, the not-found screen looks it up **once by itself** where the person said it may go without a tap (`BarcodeAutoLookupChoice`; owner, 2026-12-23), and otherwise offers one explicit tap per lookup. **Purpose:** the product's name, brand, serving and nutrition, so the user can review them and keep the product as their own food. **Data sent:** one `GET /api/v3.4/product/<barcode digits>?fields=…&product_type=food` — the barcode digits (validated: ASCII digits, GTIN length, GS1 check digit, OFF's own leading-zero normalization), a fixed field list, `Accept: application/json`, `Accept-Language: en` (fixed, so the device's language list is not sent) and `User-Agent: Fernlet/<version> (fernlet.com)`; plus what any HTTPS request carries — the device's IP address and TLS metadata. No account, email, device identifier, cookie, health data or anything else about the user. **Consent gate:** the same web-nutrition-lookup gate as the search row above (`webNutritionLookupEnabled` plus the recorded `.accepted` consent; AI features on) — re-checked inside the client, not only in the view; while no decision exists, the screen asks first (naming Open Food Facts, what is sent, that later barcodes go without a tap, and that allowing also opens the typed-search lane); allowed earlier, by a question that didn't say so, it asks once about going without a tap and keeps the button on a no; declined or revoked, the card explains and has no button. **Session:** `EphemeralWebSession` (§2a) with every redirect refused, a 10 s idle timeout, a 20 s whole-lookup deadline, a 128 KB response cap, and no retries (at most three lookups per visit to the screen, the automatic one included). Each lookup is recorded at dispatch in the device-local AI activity log (`BarcodeLookupPayload`, field name `barcode`). **Licence:** the data is ODbL; every surface that shows an imported food's source carries "Data from Open Food Facts (ODbL)". Call site: `App/Fernlet/OpenFoodFactsClient.swift` (`productEndpoint`). |
| `api.adsb.lol` | **The third host the app itself chooses to contact** (added 2026-11-19, the owner's live-planes answers). adsb.lol's community flight-tracking API (ODbL, no key: 500 requests a day per IP), used by **Live planes nearby** on Home's map. **Purpose:** the aircraft in the air around the area the map shows, drawn as pixel planes and tapped for a card. **Data sent:** one `GET /v2/point/{lat}/{lon}/50` — the centre of the 0.5° grid cell under the visible map's centre (two numbers ending .25 or .75; the client takes only a `LiveAircraftCell`, never a `GeoPoint`, so a finer point cannot reach it), a fixed 50 NM radius, `Accept: application/json` and `User-Agent: Fernlet/<version>`; plus the device's IP address and TLS metadata. No key, account, identifier, query string or body. **Gate:** its own switch in Settings → Home map, **off by default** (`WorldMapPreferences.showsLivePlanes`), asked in onboarding and confirmed the first time with the owner's approved disclosure naming adsb.lol, the area and the internet address; re-checked inside the client. **When:** only while Home's map is in front and the app is active, every 30 s at most, never in the background, widgets, Live Activities or CarPlay; paused while the mid-flight screen is up and under Home's own sheets and covers (such as a place or photo sheet, an explore card, the camera or the runner), except the tapped plane's own card, which leaves the map showing; not for views wider than about 700 km. **Budget:** at most 400 fetches a day on this iPhone, a rest after adsb.lol's 429 (its `Retry-After`, or 5 min doubling to an hour), and a rest after each failed fetch in a row (no network, a timeout, a 403 or 5xx, a body that isn't the feed: 30 s doubling to 15 min, cleared by the next answer with planes), so an outage is a handful of requests an hour, not one every 30 s; the back-off only spaces fetches further apart; no count of people. **Session:** `EphemeralWebSession` (§2a) with every redirect refused, a 10 s idle timeout, a 15 s deadline, a 1 MB response cap, no retries. **Kept:** nothing about the planes — the sky is held in memory for drawing; only the day's fetch count is stored. **Licence:** ODbL; the map shows "© adsb.lol contributors" while the switch is on, and Acknowledgments credits it. Call site: `App/Fernlet/World/Map/LiveAircraft/LiveAircraftClient.swift` (`pointEndpoint`). |
| `www.instagram.com` | **The fourth host the app itself chooses to contact** (added 2026-11-30, the owner's picks on reading shared Instagram and TikTok posts; the whole feature is the §4b row "Instagram / TikTok post reading"). Fernlet builds exactly one address on this host itself: a shared Instagram photo post's **embed page**, `GET /p/<code>/embed/captioned/`. **Purpose:** to learn the addresses of the post's slide pictures, when the recipe is written on the pictures and not in the caption. **When:** only after the person shared that post into Fernlet, its own page was read, and its caption (and any creator's-website link in it) held no recipe; never for a Reel, never in the background. **Data sent:** the post's code, taken from the link the person shared and checked to be letters, digits, `-` and `_` only; `Accept`, `Accept-Language: en` (fixed) and, as `User-Agent`, the iPhone Safari name the product importer sends (the owner's explicit call); plus the device's IP address and TLS metadata. No cookie, referrer, account, identifier or share parameter. **Pacing:** counted with the post itself, at most 40 posts a day, an hour's rest after any refusal, no retry. **Session:** `EphemeralWebSession` (§2a), redirects followed only within the site and never to a login or challenge page, a 3 MB cap, a 30 s deadline. **Kept:** nothing from the page; the slide pictures it names are read on the phone and thrown away. **The terms:** Instagram's (4.2) forbid automated reading; the owner accepted that (§6). The shared post's own address (on Instagram or TikTok) is the person's and so is not a row in this table. Call site: `App/Fernlet/RecipePostClient.swift` (`instagramEmbedPrefix`). |
| `maps.fernlet.com` | **The fifth host the app itself chooses to contact, and the first of the developer's own** (added 2026-12-27, the owner's downloaded maps). A Cloudflare R2 bucket: it hands out files and runs no code of ours. **Purpose:** detailed map regions (land, water, rivers, small lakes and major roads). **When:** only after the person chose **Download maps** (`MapsChoice`); unanswered, or **Use standard maps**, makes no client, so nothing can be asked for. **Land files** (built 2026-12-29, switched on 2026-12-30 for a field trial; no edition lists one yet, so none can be asked for): a second file for a square, with the land's heights, the names of peaks and the outlines of parks. Where switched on it is asked for at the same moments, for the same squares and in the same way, in a fetch of its own after the region's, so the host sees more files and nothing else new. The switch is `WorldHeightsFeature`. **Topographic squares** (built 2026-12-29, switched off): the Apple Watch's offline topographic map, in squares of 1 by 1 degree (about 110 km from north to south), with heights, trails, park edges, water and peaks. Where switched on, the iPhone asks for them, never the watch, and only while a paired watch has the Fernlet app and this is no decoy, besides the yes to **Download maps**. It asks at the same moments and for the same places as the regions, plus the squares within 10 km of each place, never by moving the map. Since 2027-01-01 (build step 10) it also asks round each place on the person's own list of added places (`OfflinePlaceBook`, Settings → Home map → Offline maps; at most 40, kept beside the maps on this iPhone, never synced or backed up, and deleted with the maps): such a place brings these squares only, never a World region. It also asks round the place the watch names when it asks this iPhone for its map (an outdoor workout starts, or Fernlet opens on the watch), rounded to about 100 m between the two devices and never sent to the host. They have an edition of their own, with its own key and its own folder on this host, and are fetched in the same way, at most 64 files a fetch. So the host can tell that an address which asks in that folder has a Fernlet watch app. Shipping builds ask for them since 2027-01-01, when the switch went on (`WatchTopoFeature`; the owner's word that day). **Trails on Home** (built 2027-01-01, on in shipping builds since the same day, `WorldTrailsFeature`): Home draws the hiking trails of the squares already on the iPhone. It only opens what is kept (`MapStoreTopoKeeper.square(_:)`) and never asks the host for a square, so it adds no request; how often a trail was walked is worked out in memory from the saved lines and is not stored. **High ground** (2026-12-31): the iPhone compares its own altitude with a land file's heights to let Home zoom out farther. Nothing is asked for, stored or sent for it, and with no land file nothing changes. **Data sent:** `GET /<folder>/<name>`, both 32 hex digits that say nothing without the edition's key, and four fixed headers (`User-Agent: Fernlet`, `Accept: */*`, `Accept-Language: en`, `Accept-Encoding: identity`), the same on every phone: no place, account, identifier, app version, language, query or body; plus the IP address and TLS metadata any HTTPS request carries. Every file is the same size, and a fetch's files are asked for in random order. The app never POSTs to it. **What it does not promise:** §6. **Bounds:** the private-tab session (§2a), every redirect refused, any answer of another size refused, a 15 s idle timeout, four files at once, 256 files a fetch, three tries only for a busy host or a dropped connection, and at most 80 files started in any 10 seconds. The host refuses an internet address that asks more than 100 times in 10 seconds, so Cloudflare counts requests per address; the app then waits as long as it is told, a minute at most (`MapStorePace`). The lists of files and their checksums come through Apple (the `map-edition` and `topo-edition` packs, its row below), never from this host, so an altered file is refused. Call site: `App/Fernlet/World/MapStore/MapStoreClient.swift`. |
| `www.adsb.lol` | **Not fetched** (added 2026-11-19). adsb.lol's privacy and licence page, which the map's adsb.lol credit ("adsb.lol" after "© OpenStreetMap ·", or "© adsb.lol contributors" alone) links for the ODbL attribution. A `Link` (`LiveAircraftCredit` in `App/Fernlet/World/Map/LiveAircraft/LiveAircraftLayer.swift`) hands it to Safari on a tap, on Home's map while live planes are on and on Settings → Privacy & data → Acknowledgments; the app sends it nothing and holds no client for it. |
| `example.com` | RFC 2606 reserved documentation domain. Appears as UI **placeholder text** in the product-import field (`App/Fernlet/FoodView.swift`) and as fixture URLs in the DEBUG-only LinkPresentation prototype. Never a live destination. |
| `www.apple.com` | Apple-operated. A DEBUG-only fixture in `App/Fernlet/LinkMetadataPrototypeView.swift` — the D11 test matrix needs one real page with rich Open Graph tags. |
| `fernlet-prototype.invalid` | RFC 2606 `.invalid` TLD, guaranteed never to resolve. The DEBUG-only "unfetchable domain" row of the same prototype. |

> The last three rows are scaffolding, not product. `LinkMetadataPrototypeView.swift` is marked for
> deletion once D11 (link previews) is decided; delete these rows in the same commit
> and the "stale allowlist entry" assertion will tell you if you forget.

**Conspicuously absent: `fernlet.com`.** The developer's own domain is not on this list because the
app never talks to it. If a row for a developer-operated host ever appears here, that is the moment to
ask what it carries. `maps.fernlet.com` is the one that has (2026-12-27): it carries encrypted map files, and its
row says so.

Fernlet does recognise links to it: a coach's plan or recipe can arrive as `https://fernlet.com/plan/#…` or
`https://fernlet.com/recipe/#…` (`FernletCoachLink`). The app reads the content out of the link itself and
requests nothing. Everything is after the `#`, which a browser never sends, so a person without the app who
opens the page shows the web server only `/plan/` or `/recipe/`.

---

## 4. What the app actually talks to — the full inventory

The allowlist covers hardcoded hosts. Three other categories of outbound traffic exist and cannot
appear as a literal host in source, so they are enumerated here instead. This is the complete list; it
was produced by grepping every URL literal and every networking API in the tree, not from memory.

### 4a. Apple-operated, reached through system frameworks

A household's iCloud has no host in our source, so the §3 allowlist cannot see it. The four tests of
2026-12-03 in §2 pin where it may be spoken instead.

| Service | Where | What leaves the device |
|---|---|---|
| **CloudKit — private database** | `CloudKitSync/CloudKitDataService.swift` and the Core Data mirror (`CloudKitSync/Persistence.swift`); since 2026-12-03 also the household's zones (`CloudKitSync/HouseholdCloudKitDatabase.swift`), in a container of their own since 2026-12-11; containers `iCloud.MBO.Fernlet` and `iCloud.MBO.Fernlet.Household` | The user's own encrypted snapshot, in the user's own iCloud account. Off unless the user enables sync. Apple operates the storage; the developer has no read access to a private database. **Three kinds of household zone are in the same person's private database of the household container and do not all follow that switch** (switched on 2026-12-17; none exists until the person starts or joins a household). The *shelf* (`hh-…`), what a person shares with their household, is **not** behind the sync switch: its yes is joining a household, in person. It is shared, read-only (next row). The *drawer* (`ho-…`), private household things that follow a person between their own devices, **is** behind the sync switch, is never shared, and goes with "Delete iCloud data". The *blocks* (`hb-…`), whom the person has blocked, are **not** behind it and never shared, because a block belongs to the household; they tell Apple nothing the share's own list of readers doesn't. All three hold one record type, `HouseholdRow`, with a sealed, padded `payload` and, on a shelf, a sealed `photo`, under names that are HMACs; plus one empty record a zone (`birth`), whose creation date is the zone's age, and a throwaway empty record (`clock-…`), saved and removed to read Apple's clock at a Delete Everything. Delete Everything removes all three. Record types today: the mirrored day/blob types, `SealedBackupRecord` (the chunked sealed payloads) and — since security-hardening Phase 5 — `SealedPhotoRecord`, the opt-in own-photo escrow route (one AES-GCM-sealed photo per record plus a sealed per-corpus manifest). Same container, same endpoint, no new host: a new record TYPE is not a new destination, so the allowlist in §3 is unchanged. |
| **CloudKit — shared database** (2026-12-03, household step 2b; **switched on 2026-12-17**, `HouseholdBuild.isSwitchedOn`: used once the person starts or joins a household, in person; Delete Everything also looks in the account for a household's zones, whether or not this phone has one, except that a silent wipe on a phone with no household looks for none) | `CloudKitSync/HouseholdCloudKitDatabase.swift` (`sharedCloudDatabase`), the only file that speaks it, driven by `HouseholdCloudTransport` and `HouseholdCloudAccountKeeper`; container `iCloud.MBO.Fernlet.Household` | **Reading** the shelves other members share with this account: sealed records, which this phone opens. Nothing is ever written to somebody else's zone; a share is made read-only and anyone found with more is set back. **Making a share** of one's own shelf, with no title, picture or type, and letting people in one by one by the record id Apple made for them in this app (an opaque id that means nothing outside it), or, if the two-account test picks that way, by a link. **Joining** a share by the link in that member's own signed statement, handed over in person or read on a shelf of the same household: the link is followed only on `icloud.com` or `icloud.com.cn`, what it leads to is looked at first, and nothing is joined unless it is that member's zone in this container. **Leaving** one. Of the people on a share the app reads the record id, whether they own it, and what they may do; never a name, an address or a number. **No identity is asked for**, no lookup by address or Contacts exists, and Apple's sharing screens are not used. No new host: CloudKit, like the row above. The developer cannot see a shared database. What Apple sees is in §6. |
| **CloudKit — public database** | `CloudKitSync/HeartDropCloudTransport.swift:66` (`publicCloudDatabase`) | The heart dead-drop only: a rotating pseudonymous day tag plus a sealed (ChaChaPoly) payload. See §6 for the honest caveat about this one. |
| **WeatherKit** | `AppServices/WeatherKitService.swift:334` | A coarse location, to Apple, only when weather-aware prompts are enabled — current conditions only, at most ten calls a day (`WeatherRequestBudget`). The attribution WeatherKit's terms ask for makes no request: the Apple Weather mark is text, and the legal page is the §3 `weather-data.apple.com` link Safari opens on a tap (`WeatherService.attribution`, which would fetch from Apple, is not used). |
| **Apple Maps (MapKit)** — World build only (`world-ui`) | `App/Fernlet/World/Map/AppleMutedBaseMap.swift` (SwiftUI `Map`), the iPhone's only MapKit importer; on the Apple Watch `App/FernletWatch/WatchMapStreets.swift` alone (`MapAndLocationConfinementBoundaryTests`) | Map tiles for the area on screen, fetched by MapKit while the World Home's map is showing, as any app with a map does. Fernlet hands MapKit a camera (a centre and a height) and nothing else. While the map follows the companion, that centre is near where the person is, so Apple's tile requests reveal the area on screen, as they do in any map app. The stored history (fog cells, walk lines, workout-space pins) is drawn by Fernlet on top and never passed to MapKit. Points of interest are hidden on the map. Two place requests since World build step 5c and round 5 (`ApplePlaceLookup`, in the same file), both to this same destination: **(1) the lookup**, Apple's points of interest within 300 m of where the person stands (`MKLocalPointsOfInterestRequest`), asked only in the foreground while the map is on screen, to decide whether a stop is at an everyday place for "Where you've been" and whether a solo photo may keep where it was taken (only at those everyday places); the point it sends is inside the area the map's own tiles already show, the device decides at once and keeps nothing of the answer but an allowed place's reference (`MKMapItem.identifier`) and, when the person taps Remember this place at a restaurant or a gym, Fernlet's own icon key (`eat` or `gym`, `WorldKeptPlace.icon`), never Apple's name or category, and no such lookup runs in the background or for a past day; **(2) the name refresh**, while Private's Places page is open, each place the person returns to that has a reference (and that they haven't renamed) is asked for by that reference (`MKMapItemRequest`), so Apple receives the references of the places on the page, not a location; the name and kind that come back are shown and held in memory only (forgotten with the wipes; since 2026-12-01 one thing is kept from the kind, Fernlet's own building key, below), and offline the page shows the person's own names or "A place you return to". Since round 6 the same refresh names, while the World Home's map is open, the favourite places to eat it draws (and, once a session, a known place's kind, to tell whether a meal logged there was eaten out); a place the person added themselves, a home or a hotel has no reference and is never asked about, and the small map on the Remember this place sheet is the same tiles for the area on screen. Since 2026-12-01 (place buildings, the owner's pick A; `WorldPlacesKeeper.seedBuildings`) the same request, after those names while the World Home's map is open, also seeds the building a kept place stands as: each favourite place to eat, and each remembered restaurant or gym that has a reference, is asked for by its reference while it has no building yet, even when the person renamed it (the refresh itself skips a renamed place). A place already named since launch is not asked for again (`ApplePlaceLookup.names`), and once a building is kept it is never asked for this again; a place whose answer gives no building is asked about again, at a later launch when Apple named it, or the next time the map comes to the front when nothing came back that Fernlet shows. Apple's category is turned into Fernlet's own building key as the answer arrives (`ApplePlaceLookup.building(of:)`: `cafe`, `bakery`, `bar`, `restaurant` or `gym`) and dropped; only that key is kept (`EatingPlace.building` in `places-device.bin`, `WorldKeptPlace.building` in `places-marks.bin`, both sealed on this iPhone under the buffer key, never synced, removed with the places), never Apple's name or category. Nothing is asked or kept in a decoy. The other building keys come from the names of the meals and the kinds of the workouts the person logged there, with no request. Since round 6b, **Open in Apple Maps** on a place the person returns to asks for that place by its reference (`MKMapItemRequest`) on their tap and hands the item to Apple's Maps app, which shows its name and address; Fernlet keeps nothing that comes back. This is what the approved policy sentence says (round 5, reworded 2026-12-02): Fernlet "keeps Apple's reference to it and, for a place to eat or a gym, its own word for the kind of building to draw, such as café or gym, never Apple's name or details". **(3) The map widget's picture** (round 6b, owner's Q36; `AppleMapSnapshot`, in the same file): when the person has added the large map widget, a still of Apple's muted map (`MKMapSnapshotter`, points of interest hidden) for the area round where they stand, about 400 m across, light and dark, asked only while the World Home's map is on screen following them (so the area is one the map's own tiles already show), at most once in five minutes unless a marked place or saved trail changed, never during a walk or in a decoy. Only the rectangle goes to Apple; Fernlet draws the person's marked places and saved trails on the picture itself and hands it to its own widget through the app group (complete file protection, never in a backup), and nothing else leaves the phone. **(4) The drive-end lookup for the arrival offers** (owner, 2026-11-15, the hotel check-in; widened 2026-11-27 to restaurants and gyms, the owner's picks N1-B, N5-B and N7-A; `AppleNearbyFinder`, in the same file, behind the `WorldNearbyFinding` seam): when car detection ends a drive (on foot or parked, never one a flight or a bike ride ended), one `MKLocalPointsOfInterestRequest` for hotels, restaurants and gyms within 150 m of where it ended, filtered to those kinds (`MKPointOfInterestFilter(including: [.hotel, .restaurant, .fitnessCenter])`) and only to the kinds whose switch is on: hotels and gyms with "Remember places I stop at", restaurants with "Remember places I eat out" (`WorldArrivalRules.driveEndCategories`); with both off nothing is asked. It is the same single request at the same call site, so the request count below is unchanged; this one may run in the background, while background mapping traces the drive. Only the point, the radius and the kinds go to Apple; nothing about the person is attached. Skipped in a decoy, without precise location, and within 120 m of a home or the current hotel. The nearest hotel's name and point, and the nearest restaurant's or gym's, are held in memory only (`WorldHotelOfferKeeper`) for the blue button's "Check in at …", "Log a meal here" or "Start a workout here" (the restaurant's or gym's name is never shown on the button and is used only to word "Find the menu"'s search by name), never written; a hotel is kept only if the person taps it and confirms its name, as their own hotel (encrypted on this iPhone, like a hotel they mark themselves): the check-in sheet's name field starts with Apple's name, and only the name in the field when they tap "Check in here" is written, "Your hotel" when they leave it empty, so Apple's name is never stored as such (owner's pick HOTEL-name, 2026-12-01, for Apple's terms on storing Map Data), and the offers are dropped when the person leaves (120 m), starts another drive, logs a meal or starts a workout from the offer, or on a wipe. One thing of a restaurant's can outlast its offer (owner, 2026-12-02): when the person logs a meal from the offer's Log meal, with "Remember places I eat out" on, the meal counts at that place to eat, which keeps what any place they eat out keeps: Apple's reference to it from this same answer (`MKMapItem.identifier`, the one part Apple's terms let an app keep), the person's own point and the meal's name, never Apple's name or point (`WorldPlacesKeeper.noteArrivalMeals`). Logging adds no request; once the place is a favourite (three meals), the name refresh (2) asks for its name by that reference, as for any favourite. Nothing is kept for a gym, a hotel that isn't checked in at, or a restaurant no meal was logged at. The same offer can come from lookup (1) while the map is open, when it decides the person has stopped at a food-and-drink place or a gym (`WorldPlacesKeeper.offerArrival`); that adds no request of its own, and nothing of the kind runs in the background. At a place already known (owner, 2026-11-29), a place the person keeps with a restaurant's or gym's icon is offered from that icon with no request at all, and any other is told by the name refresh (2)'s `MKMapItemRequest` for its reference, at most once a stop, under the lookup spacing and shared with the remember spot's and place-to-eat check's ask (`WorldPlacesKeeper.knownArrivalNeedsName`): Apple receives that reference, not a location, and no new request site exists. **(5) A tapped subway hop's stations** (owner, 2026-11-15 and 2026-11-21; `SubwayHopStations`, through the same `AppleNearbyFinder` request as (4), so no new request site): when the person taps a subway hop's dotted line, two lookups, one round each end of the hop, within 400 m, filtered to the public transport kind. Only on that tap, in the foreground; only the two points, the radius and the kind go to Apple, with nothing about the person. The names are shown on the hop's sheet and never written; no hop exists in a decoy. `NoTrackingBoundaryTests.appleMapsPlaceLookupsAreExactlyTheReviewedOnes` pins the two points-of-interest requests and their reasons; the privacy policy says it in §6 ("When a drive ends, Fernlet asks Apple Maps which places are nearby, so it can offer things like checking in at a hotel, logging a meal at a restaurant or starting a workout at a gym …"). **(6) A workout's route** (watch plan step 6, approved by the owner 2026-12-19; `WorkoutRouteSheet`, through the same `AppleMapSnapshot` as (3), so no new MapKit importer and no new host): when the person taps "Route" on a workout in Move, a still of Apple's muted map for the rectangle that holds the whole line with a margin round it (at least about 200 m on its shorter side), in the phone's current appearance; one more at full height if they tap Expand map, and another when the size or the appearance changes. Asked only while that route is open, never from the list, never by itself or in the background, and never in a decoy, which has no routes. Only the rectangle, the size and the appearance go to Apple (`WorkoutRoutePictureRequest` holds nothing else); the line, its start and its finish are drawn by Fernlet on the iPhone and never handed to MapKit. Unlike every other picture here, the rectangle can be an area from another day, often the one round a home, so Apple learns that this iPhone looked at that area, not who went there, when, or which way. The picture is held in memory only and dropped when the route closes; without a signal the line stands on plain paper. No directions, and no point is ever sent to be named (no geocoding); the one search by typed words is (8). A past day's sketch in Private is drawn by Fernlet with no base map, so Where you've been never sends Apple a past area. **(7) The map on the Apple Watch** (watch plan step 10b, 2026-12-21; `WatchStreetsView`): the watch app fetches the tiles of Apple's muted map itself for the area on its screen, 300 m to 2 km across round where the person is, only while its map page is on screen. MapKit is handed that rectangle and nothing else: the forest, the worn paths, the person's line and Sprout are drawn by Fernlet on top. No place lookups, names or directions there. `WatchConnection` (`NWPathMonitor`) only looks whether the watch is connected and opens no connection. **(8) Add a place** (watch plan step 10c, build step 10; the owner's picks 1 and 2, 2027-01-01; `ApplePlaceSearch` and `AppleWidePinMap`, in the same file, so no new MapKit importer and no new host): the screen Settings › Home map › Offline maps › Add a place, only where `WatchTopoFeature` is on, and never in a decoy, which has no such row. *The search:* when the person types in "Search for a place" and taps Search on the keyboard, one `MKLocalSearch` with the words they typed (at most 100 characters) and, as its region, the area that screen's map is showing. Typing alone sends nothing (there is no `MKLocalSearchCompleter`), nothing is searched by itself or in the background, and the region is always set, so MapKit never falls back on where the person is; this screen does not read location. Up to five places come back (a name, a short address line, a point), held in memory only while the list is on screen and never written. An added place keeps the name in the name field at the moment the person taps Download (it starts as Apple's name for a picked result, and they can change it; a dropped pin has none until they type one) and the point under the pin, which for a picked result is Apple's point unless they moved the map: the hotel check-in's rule for Apple's terms on storing Map Data. *The map:* Apple's muted map with points of interest hidden and without Fernlet's fog, zooming out to a whole country, on this screen only (every other map keeps its fog and its zoom limit). MapKit fetches the tiles of the area on screen, so Apple learns which areas this iPhone looked at while a place was chosen, often one the person has never been to; not who looked, or why. It opens over the person's first marked home from 400 km up (a region Home's own map already shows Apple), or over the whole world when none is marked. Only the camera goes to MapKit; the pin and the outline of the trail map's squares are drawn by Fernlet on top. What the place would bring is read from the topographic edition already on the iPhone (Apple-hosted, through Background Assets: the App Store row below), and nothing is asked of the map host until Download. `NoTrackingBoundaryTests.appleMapsSearchesAreExactlyTheReviewedOnes` pins the one search and refuses search completions and geocoding anywhere; `OfflineOfferTests.theWideMapAndTheSearchBelongToThisScreenAlone` pins the screen. This row and the privacy policy's sentence for it were approved by the owner on 2027-01-01; the sentence is in the policy's three copies since that day, and the feature is off in shipping builds. Apple's "Maps" logo and "Legal" link stay visible (MapKit terms). Phase 2 (MapLibre with OpenStreetMap data) will be its own allowlist entry when it lands. |
| **Apple Translation** | `AIProviders/AppleRecipeTranslator.swift`, the only file that imports Translation (`RecipeTranslationConfinementTests`) | Nothing of the recipe. A recipe in another language is translated on the iPhone (owner, 2026-12-02), only while Fernlet's AI is on and only for languages already on the phone: `TranslationSession(installedSource:target:preferredStrategy:)` cannot ask for a download, and `LanguageAvailability` is asked first. Apple documents that the text is processed on the device and that Apple may collect the app's bundle ID and the two languages as usage metrics, never the text. No address of ours and no new host, so §3 is unchanged. The AI activity log lists each translation as on the device. Privacy Policy §7 says this. |
| **Messages (iMessage)** | `App/FernletMessagesExtension/FernletMessagesViewController.swift` (`MSConversation.insert`); since 2026-09-30 also `App/Fernlet/RecipeMessageComposer.swift` (`MFMessageComposeViewController`) | Only when the user picks a recipe or a planned workout in Fernlet's iMessage app: the card — the item packed into the `MSMessage` URL, at most 5,000 characters (`ExchangeLimits`) — is inserted into the conversation's input field, and **Messages** sends it, through Apple's Messages service, when the user presses its own send button. Fernlet's process opens no connection; nothing is sent automatically, and the extension holds no HTTP client (it links only `FernletExchange`). The app's recipe Share screen is the second origin (2026-09-30, "Send in Messages"): it opens a Messages draft holding the SAME card, built by the same `FernletMessagesCard`, with no body and no recipients; the user chooses who it goes to and presses Messages' own Send. Same destination, same payload, same user-pressed send — no new host, so §3 is unchanged. Disclosed in Privacy Policy §6/§12 (added to this inventory 2026-09-24; the extension has shipped since `a814ac4`; the policy's §6 names only the iMessage app as the place a card is sent from — a line for the Share screen is the owner's policy call). Since 2026-12-12 a **finished workout** can go the same way, from the iMessage app's list (the last two weeks, never with weights) or from its Share sheet in Move (`App/Fernlet/FinishedWorkoutShareSheet.swift`, which can also hand text or a `.fernletplan` file to the system share sheet). It carries its name, exercises, sets and reps, and the weights lifted only when the person turns "Include your weights" on; `FinishedWorkoutShare` never reads its notes, effort, calories, heart rate or date. A planned workout keeps its day and notes and loses any weight written in it; since 2026-12-13 it has the same Share sheet on its row in Move (`App/Fernlet/PlannedWorkoutShareSheet.swift`), which lists all of that before anything is sent. Same destination, same user-pressed send, no new host. |
| **APNs / App Store** | `aps-environment` entitlement; the platform; Background Assets, since 2026-12-12 in place of On-Demand Resources (`App/Fernlet/BrandedFoodPack.swift`, `AssetPackManager` for the Apple-hosted `branded-foods` pack; since 2026-12-21 also `App/Fernlet/DownloadedWorkoutPack.swift`, which looks up where iOS unpacked the Apple-hosted `workout-exercises` pack, a pack iOS fetches with the install and with each app update, and since 2026-12-22 asks iOS for its newest version once per launch while the app is open; and the `App/FernletFoodDownloader` extension the system runs to fetch both; since 2026-12-27 `App/Fernlet/World/MapStore/MapStoreEditionPack.swift`, which asks iOS for the Apple-hosted `map-edition` pack, the downloadable maps' key and list of files, only after **Download maps**; since 2026-12-29 the same file can ask for a second one, `topo-edition`, the same for the watch's topographic map, only where `WatchTopoFeature` is on (shipping builds since 2027-01-01), after **Download maps**, with the Fernlet watch app installed and in no decoy; version 1 of the `topo-edition` pack is on App Store Connect; since 2027-01-01 `App/Fernlet/World/Atlas/WorldShorePack.swift`, which asks iOS for the Apple-hosted `world-shore` pack, the World map's full coast and water (30 MB, one file, the same for everyone, so the request says nothing about a person or a place), while the app is open, for people on standard maps and people who have not answered the maps question, never after **Download maps**, in a decoy as in any session since the file is public data that used to ship in the app; until it arrives the maps draw the basic file in the app; iOS itself makes the request, naming the app and the pack, and none of them holds a URL or an HTTP client) | Standard OS-level traffic. No payload of ours: **CloudKit writes the payload of every push this app gets**, the mirror's and, once the person is in a household (switched on 2026-12-17), the household's three silent subscriptions (`household-v1` on the shared database; `household-own-…` and `household-drawer-…` on a person's own two zones, saved only while the person has a second device in). Such a push holds the container, the subscription's id, and which database or zone changed; nothing of ours is in it, because a subscription sets `shouldSendContentAvailable` and nothing else, so no field of any record is in it and nothing shows or sounds (§2). Asking for them tells Apple that this account wants to hear of its shared database and of two of its zones. **The device token is never read**: the app neither registers for remote notifications nor has a method that is handed the token or a push. That still holds with households switched on: a household is read while Fernlet is in front, and nothing in the app acts on its pushes. A method for them would come with a wall of its own. The zone's 32 digits in an id are the zone's own name, which Apple holds anyway. An ODR request downloads Fernlet's own asset pack from Apple's App Store hosting and sends nothing of the user's. |

None of these can carry data *to the developer*, and none is a channel the developer chooses the
contents of — with the single documented exception in §6.

### 4b. User-supplied URLs, fetched at runtime

| Path | Where | Notes |
|---|---|---|
| Recipe web import | `AIProviders/RecipeWebImporter.swift` (`fetchHTML`) | Fetches the URL the user pasted or shared into the app. HTTPS-only, SSRF-guarded on the initial URL *and* every redirect hop (`isSafePublicHTTPSURL`), 3 MB bounded, **15 s idle / 120 s whole-transfer** bounded (2026-08-18: the caller's `URLRequest(timeoutInterval: 15)` is an *inactivity* timer a trickling server resets forever, so the whole-transfer ceiling lives on the shared session as `EphemeralWebSession.maxResourceSeconds`). |
| Shared page review (2026-11-30) | `AIProviders/SharedRecipePageReader.swift` (`fetchPage`, which calls `RecipeWebImporter.fetchHTML`), called only from `App/Fernlet/FernletStore+SharedRecipe.swift` (`SharedRecipeReader`) | **Owner picks 2026-11-30 (share a recipe into Fernlet).** A page shared from **Safari** makes **no request at all**: the share extension's JavaScript preprocessing file (`App/FernletShareExtension/SharedRecipePage.js`) reads the page Safari already loaded (its address, title, JSON-LD blocks, visible text and `og:image` address) and leaves it in the App-Group inbox (`SharedRecipeImports/Inbox`), where the app reads it into the recipe editor. That is strictly less traffic than the old share path, which fetched every shared page a second time. A bare link shared from **another app** is fetched once, while the person is looking at the review, through the same guarded `fetchHTML` as the row above (HTTPS only, SSRF-checked on every hop, 3 MB, `EphemeralWebSession`). **A link to an Instagram or TikTok post does not use this fetch** (since 2026-11-30; until then such links were never fetched at all): it is read by the next row's client, under that row's rules. When that reading finds no recipe, or the site refuses, the review asks the person to paste the caption or pick a screenshot, and both are read on the device (Vision for the screenshot). The share extension itself holds no HTTP client and makes no request. A shared link's tracking parameters (`igsh`, `_r`, `_t`, `utm_…`, `fbclid`) are dropped before the link is kept in the recipe's notes. |
| Instagram / TikTok post reading (2026-11-30) | `App/Fernlet/RecipePostClient.swift` (the requests), `App/Fernlet/RecipePostReader.swift` (the tiers) and `App/Fernlet/RecipePostBudget.swift` (the pacing), called only from `SharedRecipeReader` in `App/Fernlet/FernletStore+SharedRecipe.swift`; the pages are read by `AIProviders/RecipePostPage.swift` | **Owner picks 2026-11-30 (`p8-fetch-tiers` = A, then `f1`–`f8` after the logged-out test).** When the person shares a post from Instagram or TikTok into Fernlet and the share itself carried no recipe, Fernlet asks that site for the post, once, while the person is looking at the review. It reads the caption (Instagram: the post page's `og:title`; TikTok: the post data its page carries, in either of its two layouts). Only if the caption holds no recipe does it go on, one tier at a time. First, a link in the caption to the creator's own website is read as any shared page is (the row above, with its guards and its honest `Fernlet/1.0` name); that request goes to the creator's site, a host the public caption named, never to a social network, link list, shortener or shop. Then the post's pictures: for an Instagram photo post or carousel, one more request for its embed page (the §3 `www.instagram.com` row), then each slide's 1080-wide picture, one after another, at most 20; a TikTok photo post's pictures the same way. Their words are read on the phone and the pictures are thrown away: none is written to disk, and none is kept unless the person picks one as the recipe's photo. Last, for a TikTok video, the small text file of its spoken words (WEBVTT, served from TikTok's video host); every row read from it is marked Check. **A caption with no steps (owner pick 2026-12-02, "A: read transcript").** The tiers have one exception to "only if the caption holds no recipe": when a TikTok caption lists the ingredients and gives not one step, the method is spoken in the video, so that same spoken-words file is asked for as well (one more request for such a post, to the same file host, under the same guards and pacing; the post still counts once toward the day's 40). Its sentences from the first that names a cooking action to the last become the recipe's steps (read into steps by the on-device model when the quiet helper is on), the ingredients stay the caption's, and the editor says the steps came from the words spoken in the video. A refused file starts TikTok's hour of rest and the caption's recipe still opens; the video itself is never asked for. Instagram serves no spoken words, so an Instagram caption with no steps asks for nothing more. **A post shared from Safari (owner pick 2026-12-02).** Safari hands Fernlet the text of the page it loaded, but a post's page is the site's own buttons and counts around a caption on one line: the caption's line breaks, the post's pictures and the words spoken in it are not there, so the caption may not be readable from it and a recipe outside the caption never is. So when the address Safari shares is a post's on either site, the share is read by this same reader, exactly as a link-only share of that post is: one request for the post, the same headers, tiers, guards and pacing. If that ends without a recipe (refused, resting, the day's limit, no recipe in the post), the page Safari loaded is still read, with no request, as it was before. A Safari share of any other page on either site (a profile, a search) asks for nothing, as before. **Sent:** the post's address with every share parameter cut (`igsh`, `utm_…`, `_r`, `_t`: the whole query, on the first request and again on every redirect), `Accept`, `Accept-Language: en` (fixed, so the phone's language list is not sent) and, as `User-Agent`, the iPhone Safari name the product importer sends (the owner's explicit call, `f5-client-name` = B: the request does not say it comes from Fernlet); a TikTok video's page is asked for under the Mac Safari name an iPhone sends with "Request Desktop Website" (the owner's pick, 2026-12-02: the phone page joins the caption into one line, the desktop page keeps its lines), and a TikTok short link that leads to a photo post is followed under the iPhone name (the redirect changes it), because the desktop page carries no photo posts: the post is still asked for once. No login, no cookies, no referrer, no token or header of the sites' own web apps, and no script is run. **Never:** the video; the comments (neither site serves them to a plain request, so a "recipe in the comments" post ends at "paste it or pick a screenshot"); the sites' internal data addresses; anything in the background; a retry. **What the site learns:** that someone at this phone's network address opened this public post, which is what tapping the link in a browser tells it, minus the cookies. A short link (`vm.tiktok.com/…`, `tiktok.com/t/…`, `instagram.com/share/…`) cannot be cleaned, because the token is the link: following it tells the site that this share link was opened, as tapping it does. The long address it leads to is cleaned before it is asked for and before it is kept in the recipe's notes. **Only a post:** an address on either site that is not a post's (a profile, a sound) is never asked for. **Only this client:** the three ordinary page fetches (recipe import, shared page review, product page) refuse a link to either site and any redirect onto one (`RecipeWebImporter.fetchHTML`, `RedirectValidator.follows`, `FoodProductWebImporter.fetchHTML`), so Instagram and TikTok are never asked under another client name or outside this pacing. **Refusal and pacing:** any status but 200 (for a page, a picture or the spoken-words file), a redirect to a login or challenge page or off the site, or a page without the post's data is a refusal. Fernlet then shows "paste the caption / pick a screenshot", does not retry, works round nothing, and asks that site for nothing for an hour. At most 40 posts a day per site (`RecipePostTally`: per site a day, a count and the end of a rest, in `UserDefaults`; nothing about which posts; cleared by "Delete everything"). **Guards:** `EphemeralWebSession.shared` (§2a); public https only; a redirect followed only within the site, at most three, and every redirect of a picture or of the spoken-words file refused; a page capped at 3 MB, a picture at 4 MB (and it must be an image by its bytes), the spoken-words file at 256 KB (and it must be WEBVTT text, so a video's bytes are never read); a 30 s deadline each; if one slide does not arrive, the fetching stops and nothing is read from half a carousel. A post's picture and spoken-words addresses are named by the post's page and are fetched only from the site's own file hosts (a name ending `.cdninstagram.com` or `.fbcdn.net`; a `tiktokcdn` or `tiktokv` name with at most a short region ending), so a page cannot send Fernlet to a third host. Those endings and the two sites' names (`RecipePostSite`) are compared against hosts and carry no scheme, so the host extractor reads nothing from them. **Untested when built:** TikTok photo posts and short links (no example was at hand); both end at the paste / screenshot fallback when the answer is not the expected one. **The terms:** Instagram's (4.2) and TikTok's (3.4) forbid automated reading; the owner accepted that on 2026-11-30 (§6). |
| Recipe image download | `AIProviders/RecipeWebImporter.swift` (`downloadImage`), called only from `App/Fernlet/FernletStore.swift` (`fetchRecipeWebImageIfNeeded`) and `App/Fernlet/FernletStore+SharedRecipe.swift` (`keepSharedRecipePicture`) | One GET for the recipe page's own main food picture (a host the *page* named — JSON-LD `image` / `og:image`), which becomes the recipe's default photo, sealed through the private media store. **Owner decision 2026-08-09, consciously reversing the 2026-07-16 "no external image fetch" tester decision.** Runs on USER-PRESENT paths only — the foreground paste-a-URL import, the first open of a recipe's detail, and the post-"Re-import from source" refresh — never the share-extension background queue drain. Since 2026-11-30 there is a fourth user-present caller: `FernletStore.keepSharedRecipePicture` (`App/Fernlet/FernletStore+SharedRecipe.swift`) downloads the shared page's main picture once, right after the person taps Save in the share review, never while the review is only open, and never over a photo the person already picked. **One attempt per device, suppression syncs**: each device gets one automatic attempt (device-local `RecipeWebImageAttemptMemory` sidecar, re-armed only by the explicit re-import; cancellation by navigating away does not spend it), while deleting the photo — or the user already having their own — sets the synced `webImageSuppressed`, pinning the recipe photo-less on every device. Same guard rigor as the page fetch: SSRF-checked on the initial URL and every redirect hop (IP literals canonicalized, so decimal/hex/octal/IPv4-mapped spellings classify like their dotted form), an image MIME requirement (`image/*`, or a generic octet-stream declaration whose bytes must pass a magic-number image sniff — mislabeled image CDNs work, HTML error pages fail), 15 s idle / 120 s whole-transfer timeout, 10 MB streaming cap that aborts oversize. Proximity recipe shares carry a downscaled copy of the picture *in the sealed payload*, so a receiving device performs **no** web fetch. |
| Product page import | `App/Fernlet/FoodProductWebImporter.swift` (`fetchHTML`, `fetchImage`) | Fetches the product page the user chose (or the page the allowlisted search returned), plus candidate nutrition-label images for OCR. **SSRF parity with the recipe fetch (2026-08-18):** `fetchHTML` was scheme-only with no redirect delegate; it now runs `RecipeWebImporter.isSafePublicHTTPSURL` on the initial URL and re-validates every redirect hop with the shared `RecipeWebImporter.RedirectValidator`, and the DuckDuckGo result unwrap (`resultURL`) applies the same predicate so a private-literal result is never even surfaced as an openable preview. `fetchImage` routes through `RecipeWebImporter.downloadImage` (2026-08-09), so images get the full SSRF/redirect/MIME guard, 12 MB streaming cap, and the bytes are then pixel-probed and thumbnail-decoded before OCR (2026-08-18) so a few-hundred-KB image declaring 256 MP cannot materialise a bitmap the byte cap never bounded. 15 s idle / 120 s whole-transfer timeout. **Honest limit, shared with the recipe fetch:** the SSRF predicate rejects private *literals* in every spelling, not a public hostname whose DNS answer is private — neither importer resists DNS rebinding. |
| Source-link connection pre-warm | `App/Fernlet/FoodView.swift` (`SourceLinkPrewarmModifier`) | `SFSafariViewController.prewarmConnections(to:)` on the recipe detail page and the saved-recipe notes sheet: the recipe's own https source host is now contacted **on detail-appear** — a DNS lookup + TLS handshake for the eventual Safari presentation, no HTTP request, no page load (**owner decision 2026-08-09**: pre-warm only, no snapshot, no `WKWebView`; `SFSafariViewController` stays the opening surface). The token is invalidated on disappear. Like the Safari presentation itself (§2a exception), this runs out of process and outside the private-tab session; it reveals only "a Fernlet user who saved this recipe opened its page" to a host the user already chose by importing from it. **Peer-received recipes are excluded** (2026-08-18): a recipe imported over the proximity mesh carries a source URL a *stranger* chose, where that justification is simply false — a unique per-recipient hostname would turn every open of that recipe into a DNS+TLS beacon back to the sender. The mesh import path stamps `RecipeWebImport.sourceIsPeerSupplied = true` and `SourceLinkPrewarmModifier.prewarmURL(for:)` returns nil for such a recipe, so the pre-warm never runs for it; an explicit tap on the source link (or on "Re-import from source", which now names the host in its confirmation) stays the consent point. Recipes imported over the mesh *before* this flag existed decode it as nil and keep pre-warming — there is no reliable retroactive signal, and the flag is additive/tolerant-decoded. No permitted destination is added or removed by any of this. Repeat imports of an already-saved URL now skip the network entirely (normalized source-URL match), so this pre-warm is paired with strictly *less* re-fetching, not more. |

These are the feature working as designed. The wall deliberately does not police them, but it *does*
police where such a fetch may live (§2, `onlyThePinnedWebImportersMayHoldAnHTTPClient`) and how it
must be made (§2a — every call site goes through the ephemeral private-tab session, so no state
carries from one user-supplied URL to the next).

### 4c. Local-only, never leaves the room

Link-local peer-to-peer with signed/sealed envelopes. No server is involved at any point, and none of
these paths can reach a host at all — they are constrained by the OS to the local link, which is why
they cannot appear in the §3 allowlist and are enumerated here instead.

| Path | Where | Service types |
|---|---|---|
| **NearbyInteraction** — UWB ranging; exchanges opaque `Data` tokens inside the already-signed introduction | ProximityKit's `Sources/ProximityKit/Ranging/` | none (no Bonjour advertisement of its own) |
| **Network.framework / QUIC** — **the friend mesh's transport**, since the cutover of 2026-09-21 (the factory it flipped left the tree with the MultipeerConnectivity radio on 2026-09-22; there is one radio now and nothing selects it); migrated per the ProximityKit network migration plan §7. Since 2026-12-17 a recipe or a workout shared with a person linked in a hangout crosses this link too, because a hangout rests the share radio: the same payloads the share radio sends (`fernlet.recipe.share.v1`, `fernlet.workout.share.v1`), as one envelope sealed to that person's verified key, and only to somebody the sender picked on the share sheet who is a committed peer of the hangout, is not blocked, and whose signed introduction lists the capability `shares`. A phone lists `shares` (last in the signed capability array, after `household`) only while "Recipe and workout shares" is on, setup is done and no decoy session is in force; a phone on an older Fernlet lists nothing and keeps the radio's route. A received share is dropped in a decoy session, with the switch off, from a blocked sender, or from a sender who is not the verified peer of a slot committed now; after that it passes the share radio's own rules (size, format, rate, queue) and waits for the same review. "Sent" means handed to the link, never delivered. Nothing new is on the air for it: no Bonjour record changes, and the capability rides the hangout's signed introduction | ProximityKit's `Sources/ProximityKit/Transport/NetworkMeshSession.swift`; for shares over a hangout's link `FernletSocial/RecipeSharing/HangoutShareExchange.swift`, `FernletSocial/RecipeSharing/ProximityHangoutShares.swift` | `_fernlet-mesh2._udp` |
| **Network.framework / QUIC** — the standing presence radio, migrated off MultipeerConnectivity per the ProximityKit network migration plan §17.1 | ProximityKit's `Sources/ProximityKit/Transport/NetworkPresenceSession.swift` | `_fernlet-near2._udp` |
| **Network.framework / QUIC** — the recipe-share radio, migrated off MultipeerConnectivity per the same plan §17.1; one pairing at a time, and the listener AND browser stand down for as long as it is held. Since ProximityKit 0.2.0 (SEC-L29, owner 2026-11-13) its TXT record carries **no display name** unless the person turns on Settings › Nearby friends › "Show my name to everyone" (off by default): kept friends are named from their own records by rotating pairwise tags (`recipeFriendTag`, never equal to presence's), and a stranger sees no name. Since ProximityKit 0.3.0 (owner 2026-12-13) that holds for the connection too, and for this phone's lasting public keys: a kept friend's phone is answered with every frame sealed to that friend, a phone the person picks on the share sheet gets their name and keys with the share, and any other phone that connects gets keys made for that one connection, no name and no ranging token (§6) | ProximityKit's `Sources/ProximityKit/Transport/NetworkPairSession.swift` | `_fernlet-recipe2._udp` |
| **Network.framework / QUIC** — **finished workouts nearby** (2026-12-12; planned ones too since 2026-12-13): since 2026-12-17 they ride the recipe-share radio's one pair session, the row above. The radio row of their own that they had for five days (`_fernlet-workout._udp`, ALPN `fernlet-workout-v1`, TXT mode `workout`, the namespace `ProximityNamespace.forWorkoutShares()`) is retired: no build advertises or browses it. The recipe radio's TXT record gains one optional key, `f`, listing `workout` (`ProximityPairProfile.advertisedFeatures`, in ProximityKit 0.3.1). It is a fixed token saying that this build takes a workout share, the same for every phone on this build, so it identifies nobody. Each browsed row reads it back (`ProximityPairPeer.features`), and a workout is offered only to a row that lists it. A Fernlet from before this ignores the key and keeps recipes both ways; a nearby workout needs both phones updated. The radio listens as it did (the same switch, `allowNearbyRecipeShares`, and the one `ProximityRunPolicy` share verdict, `recipeShare`, which rests it during a hangout unless a share sheet is open, a recipe's or a workout's), shows the same names to the same people, and sends only when the person picks someone on the share sheet | `FernletConnections/FernletPairProfiles.swift` (`recipeShare(in:)`, `takesWorkoutsFeature`), `FernletSocial/RecipeSharing/ProximityRecipeShareManager.swift`, `FernletSocial/RecipeSharing/ProximityShareLane.swift`, `App/Fernlet/Proximity/UI/WorkoutNearbyShareSheet.swift`; payload `FernletSocial/Wire/WorkoutSharePayloads.swift` | `_fernlet-recipe2._udp` (the pair row; no type of its own since 2026-12-17). Sealed to the chosen phone, the same packet a Messages card carries; nothing is saved there until its owner reviews it |
| **Network.framework / QUIC** — **a household's phones catching up nearby** (household step 3a, 2026-12-13): **switched on 2026-12-17** (`HouseholdBuild.catchesUpInPerson`). It runs only while Fernlet is in front, on Home, Food and Move or while somebody cooks, with a household open here that has another device, and "Catch up in person" on; never in a decoy, during Delete Everything, under an age pause or with another Apple Account signed in. ProximityKit's presence engine on a radio row of its own (`ProximityNamespace.forHouseholdCatchUps()`: the same identity, labels and keychain rows). On the air: always exactly 24 codes of 8 bytes, whatever the household's size, that change every 15 minutes with the advertised name and certificate; no name, no household, no count. Somebody nearby who listens learns that this phone is in a Fernlet household (§6 says what more they could work out). Only the device a code names is told anything: every frame, from the first one on and both ways, is sealed under a key only those two devices can work out, so nobody else reads who either is, also not somebody who answers with a repeated code or passes the frames on between two phones | `FernletSocial/Household/HouseholdCatchUpRadio.swift` (with `+Air`, `+Connections`, `HouseholdCatchUpTags`, `HouseholdCatchUpSealedChannel`, `HouseholdCatchUpTrustPolicy`, `HouseholdCatchUpWire`), `FernletConnections/FernletPairProfiles.swift` (`forHouseholdCatchUps()`); ProximityKit's `Sources/ProximityKit/Transport/NetworkPresenceSession.swift` | `_fernlet-catchup._udp`, ALPN `fernlet-catchup-v1`. Sealed to one device that is in the household: who is in it, its keys' wraps and what passes only in person; and, since step 3b, at the end of a whole catch-up and only to a device of somebody who is in, whether this device is an iPhone (one byte; an iPad says nothing), so that a screen names somebody as here only where it met their iPhone. Nobody keeps or passes on what a device said of itself. Nothing of it goes to iCloud or any server |
| **Network.framework / QUIC** — **tap to connect** (World Friends, 2026-10-31): Home's tap rendezvous, ProximityKit's `ProximityTapRendezvous` on the recipe radio's pair row under its own TXT mode `tap`; listens only while Home or, since 2026-12-12, Friends nearby is the front page of a foreground app with "Connect by tapping phones" on, never in the background, a decoy session, Low Power Mode or a hangout (`ProximityRunPolicy`'s `tapRendezvous` row) | ProximityKit's `Sources/ProximityKit/Transport/NetworkPairSession.swift`, driven by `Sources/ProximityKit/TapRendezvous/` | `_fernlet-recipe2._udp` (the pair row; no new type) |
| **Network.framework / QUIC** — **meeting a coach's device** (2026-12-26): **off in every shipping build** (`CoachMeetingFeature`), and never in a decoy session. The trainee's phone is the guest of a session the Coach app hosts: it only looks and dials, never listens and is never listed, so nobody near by can see it. It looks only while the trainee has the page open. The coach's device lists the name the coach gave and four digits, which anybody near by can read. The name the trainee goes by goes to the device they picked and to no other. Every message after the join is sealed under keys that only the two devices hold. Anybody can list any name, so nothing else about the trainee is said before that device has proved, with the key from the pairing, that it is the coach's | `App/Fernlet/Coaches/ProximityCoachRadio.swift`, `FernletConnections/FernletCoachMeetingNamespace.swift`, `FernletCoachPairing/Facts/MeetingNames.swift`; ProximityKit's `Sources/ProximityKit/HostedSession/HostedNetworkTransport.swift` | `_fernlet-trainee._udp` |
| **Network.framework / QUIC** — the DEBUG-only feasibility spike for the same migration | `App/Fernlet/Proximity/Feasibility/NetworkMeshFeasibilityProbe.swift`, entirely inside `#if DEBUG` | `_fernlet-mesh2._udp` |

The ranging session and the three QUIC radio sessions are ProximityKit's, which Fernlet consumes from its own
repository since plan step A1.3, at exactly `0.5.0` (§2); that repository's local-link scan permits the
local-link API in those three files and in the hosted session's, which Fernlet only joins as a guest, to meet a coach, and nowhere else, and this repository's `permittedLocalLinkFiles`
holds the DEBUG probe alone. The service types they advertise are Fernlet's: its namespace
(`ProximityNamespace.fernlet`, in FernletConnections; its workout-share copy was retired on 2026-12-17) supplies them, and this wall pins them in the
app's Info.plist (below).

All service types are declared in `App/Fernlet/Info.plist` under `NSBonjourServices`; a type missing
from that list fails discovery silently on device, which is why the list is exhaustive rather than
grown as needed.

`NoTrackingBoundaryTests.theRetiredRadiosBonjourTypesAreGoneFromThePlist` pins that list three ways.
(1) The six retired MultipeerConnectivity types (`_fernlet-near`, `_fernlet-recipe`, and since the
deletion round of 2026-09-22 `_fernlet-friend`, each `._tcp` and `._udp`) must stay **absent**. The
friend pair moved from the live set to the retired set in the same commit that deleted
`MeshMultipeerSession.swift` and the plist entries, as the rule recorded here since the cutover
required — a deliberate act, not a side effect. (2) The five with a radio behind them must stay
**present**: `_fernlet-mesh2._udp`, `_fernlet-near2._udp`, `_fernlet-recipe2._udp`, since
2026-12-13 `_fernlet-catchup._udp` (the household's, whose
radio runs since 2026-12-17) and, since 2026-12-26, `_fernlet-trainee._udp` (a coach's device, whose radio
is switched off in shipping builds) — every one of them QUIC. `_fernlet-workout._udp` was one more from
2026-12-12 to 2026-12-17; it left the plist when workouts moved to the recipe radio, and it is in
the retired set of (1) since then, a seventh type that must stay absent, though it was never a
MultipeerConnectivity one. (3) Every other declared type must be **classified**: `_fernlet-coach._tcp` / `._udp` are
*held* — declared, no radio behind them (plan §18 decision 4, still the owner's), pinned in neither
direction; they are the one "declared but unused" pair the plist still carries, and they do not
belong in the transport table above because no transport exists for them — and a declared type in
none of the three sets fails the test until it is classified here and given a row in the table
above.

**Four Info.plist keys, and what each one now backs.** Two were added ahead of the code that uses
them; that asymmetry is closing as the migration lands, so the state is stated plainly. P10 item 3
adds the fourth row (`UIBackgroundModes`) and closes the third's "still inert" note:

| Key | Value | What backs it today |
|---|---|---|
| `NSLocalNetworkUsageDescription` | The copy naming direct sharing of recipes and workouts with nearby friends and, in a session or road trip the user starts, photos, short-lived messages, hearts and the road driven together, plus background continuation (reworded 2026-10-15; road trips 2026-11-10; workouts 2026-12-12) | Required the moment *any* local-network API runs, which the QUIC radios do. Not new with the QUIC work. |
| `NSBonjourServices` → `_fernlet-mesh2._udp`, `_fernlet-near2._udp`, `_fernlet-recipe2._udp`, `_fernlet-catchup._udp`, `_fernlet-trainee._udp` | Five added entries | The first four are in use: `NetworkMeshSession` advertises and browses the first in Release (the DEBUG probe uses the same one), `NetworkPresenceSession` the second and `NetworkPairSession` the third, for recipes and, since 2026-12-17, workouts. The fourth (2026-12-13) is the household catch-up's, whose radio is switched on since 2026-12-17 (`HouseholdBuild.catchesUpInPerson`) and made only where a household is open. The fifth (2026-12-26) is the one a coach's device is met on; the Coach app lists itself under it, and Fernlet looks for it only with `CoachMeetingFeature` on, which no shipping build has. One more, `_fernlet-workout._udp` (2026-12-12), was removed on 2026-12-17 with the workout radio it named. A service type is a name, not a destination — declaring one grants no reach beyond the local link. |
| `BGTaskSchedulerPermittedIdentifiers` | `MBO.Fernlet.mesh-continuation.*` (the mandatory wildcard notation) and, since P10 item 3, `MBO.Fernlet.companion-refresh` | **No longer inert.** The mesh's wildcard is still only exercised by the DEBUG probe and by the P8 host's runtime registration of the concrete `MBO.Fernlet.mesh-continuation.<meshID>`; the wildcard is only the plist's way of permitting that family. The companion identifier is a WHOLE identifier, not a prefix — there is exactly one companion refresh per process — and `CompanionRefreshCoordinator` registers it on every launch. A permitted identifier still grants nothing on its own: it widens what the app may ASK for, and iOS decides whether an opportunistic refresh ever runs. Neither task sends anything anywhere; the companion refresh makes no network request at all, which `BackgroundRefreshBoundaryTests` enforces by forbidding every networking module under `App/Fernlet/CompanionRefresh/`. |
| `UIBackgroundModes` | `remote-notification`, and since P10 item 3 `fetch` | `fetch` is what lets iOS deliver a `BGAppRefreshTask` at all; without it the identifier is registered and the task is never launched. It buys the app an occasional short opportunistic wake to roll the day, recompute the companion and refresh the widget — all of it local. **It is not a networking permission and not a location one:** the handler may never reach the mesh, HealthKit, a CloudKit force-sync or Foundation Models, which is a repository gate (plan §16.4) rather than a promise. `remote-notification` is unchanged, and since 2026-12-03 is also how the household's silent pushes arrive. Households are switched on since 2026-12-17, but the app has no method that is handed a push, so a household **pulls nothing in the background**: it is read while Fernlet is in front. No `processing` mode is declared; neither background task in this app is a `BGProcessingTask`. |

None of the four carries data anywhere. They widen what the app is *permitted* to do — on the local
link, or in the background — not what it does, and the wall's §3 host allowlist is unchanged by all of
it: a Bonjour service type is not a destination, and a background mode is not a connection.

**The marker gap is now closed — with a second family, not a longer list.** `NoTrackingBoundaryTests`
banned the marker names `NWConnection` and `NWBrowser`; TN3213 renamed the API to `NetworkConnection` /
`NetworkListener` / `NetworkBrowser`, so every line of the new one passed straight through the wall.
The obvious fix — appending the new names to `httpClientMarkers` — would have been the wrong one:
that list's permit set is the internet-egress files (three at the time, four since the Open Food
Facts client joined on 2026-09-24), so permitting a ProximityKit transport there would have silently
permitted it a `URLSession` in the same breath.

So the wall now carries **two independent network marker families, each with its own permit set**,
and a test (`theTwoNetworkPermitSetsAreDisjoint`) asserting that no file and no marker is on both:

| Family | Markers | Permitted files | Capability granted |
|---|---|---|---|
| `httpClientMarkers` | `URLSession`, `URLRequest`, `NSURLConnection`, `NWConnection`, `NWBrowser`, `CFURLRequest`, `WKWebView` | `FoodProductWebImporter.swift`, `RecipeWebImporter.swift`, `OpenFoodFactsClient.swift`, `LiveAircraftClient.swift`, `RecipePostClient.swift`, `MapStoreClient.swift`, `EphemeralWebSession.swift` | Outbound HTTP to the internet, under §3's host allowlist (pinned per file) and §2a's private-tab rule |
| `localLinkMarkers` | `NetworkConnection`, `NetworkListener`, `NetworkBrowser`, `NWListener`, `NWParameters`, `NWParametersBuilder`, `NWTXTRecord` | `NetworkMeshFeasibilityProbe.swift` (ProximityKit's three radios, here until plan step A1.3, are permitted by its repository's own scan) | Bonjour advertise/browse and QUIC tunnels **on the local link only** |

The legacy `NWConnection` / `NWBrowser` spellings deliberately stay on the *first* list: nothing in
this repo may use them, and moving them across would hand them the mesh transport's permission.
`NWListener` and `NWParameters` match nothing today and are listed anyway, in the same spirit as the
WebKit markers — the rule is written while the answer is "there are none".

**Why the local-link permission is not an egress permission.** No permitted file contains a host
literal (so `hardcodedNetworkDestinationsAreExactlyTheAllowlist` sees nothing in them, and would fail
if one appeared), none constructs a `URLSession` (so the private-tab rule holds), and the QUIC
parameters — one factory, `ProximityQUICParameters`, shared by both radios so neither can drift —
set `prohibitedInterfaceTypes = [.cellular]` on every listener, browser and connection, which turns
the serverless claim from an aspiration into something the OS enforces. Each transport's TLS
identity is a self-signed P-256 key pair that is never persisted, so it links no two sessions to one
device, and its Bonjour instance name is random for the same reason. The presence radio goes further
because its whole feature is being recognized without being identified: its name and its certificate
are a `PresenceEpochPosture` replaced **whole at every 900 s presence epoch**, so two sightings 901
seconds apart share no byte *of what this layer publishes* — name, certificate and tags. Its TXT
record carries nothing but the version token and the rotating pairwise-DH tags — no display name, no
session id, no fingerprint.

**Tap to connect sends nothing identifying before both people say yes, and nothing that lasts.** Its
TXT record is `v`, `mode` = `tap` and the pair radio's per-posture `sid` — no name, no fingerprint, no
mesh fields — and every start (each time Home comes to the front) and at least every 900 s while it
runs, it mints a new Bonjour instance name, TLS identity and `sid` and a new in-memory X25519 key and
nonce, with a fresh Nearby Interaction session for each link. On a link, the first frame each way is
that ephemeral key and nonce; everything after is sealed under the key the two agree: the ranging
token, then — only once this phone itself measured the 25 cm, one-second dwell — the name the person
appears as and their companion's look, then the answer, and only after this person tapped Start
hangout and the other's yes arrived, the long-term signing and key-agreement keys, signed over the
rendezvous so they cannot be replayed into another. Nothing a nearby phone saw before a rotation
matches anything after it, or any later connection. ProximityKit's `TapRendezvousLinkTests` (every byte
each side sends, sealed and opened, before both say yes) and `TapRendezvousRotationTests` hold it. The
hangout that follows runs on the mesh, whose join doors the app narrows to kept friends and the
people a tap matched (`MeshNetworkManager.admissibleStrangerSigningKeys`), and whose responder no
longer answers a dialer it refuses; what the mesh still shows a dialer while a hangout search is up is
stated in §6. "Someone with Fernlet is close" (the rings within ~3 m) does tell a nearby stranger
whose phone is also on Home that this phone runs Fernlet — the owner accepted that on 2026-10-31.

What the rotation does not and cannot break, stated plainly rather than left for a reader to find:
an observer **on the same link** sees one IP address throughout, and a heart tunnel opened before a
boundary stays open across it. Neither is a regression and neither is reachable by rotating a name —
same-link address correlation is a layer below this one, and the tunnel's far end is a verified
friend who already knows us. What the rotation removes is correlation by Bonjour name or by
certificate, which is what survives a change of network and a change of day.

### 4d. Bundled data, never fetched

Data that ships inside the app bundle and adds **no destination**: the app opens no connection for it, so
it has no row in the §3 allowlist.

| Data | Where | Fetched by |
|---|---|---|
| **The World atlas** (round 7): land and water, lakes, oceans and seas, countries, states and provinces, cities and their urban areas, and major roads, from Natural Earth (public domain); climate zones from Beck et al. (2018), CC BY 4.0, credited in Acknowledgments | `App/Fernlet/World/Atlas/WorldAtlas.pack`, at most 7 MiB, its SHA-256 pinned by `WorldAtlasPackTests`; format in `Scripts/world-atlas/build_world_atlas.py` | the build machine only, once, with the owner's OK (`Scripts/world-atlas/fetch-sources.sh`, pinned URLs and SHA-256s). The app never fetches it; a missing pack means the passport records nothing. |
| **The basic shore pack** (2027-01-01): the World map's land and water at a quarter of the full pack's detail, from OpenStreetMap (ODbL), credited on the map and in Acknowledgments. The maps draw it until the full pack is here, and the passport reads it on every iPhone | `App/Fernlet/World/Atlas/WorldShoreBasic.pack`, 6.8 MB, its SHA-256 pinned by `WorldShoreBasicPackTests`; format in [World-Shore-Pack.md](World-Shore-Pack.md) | the build machine only (`Scripts/fetch-world-shore.sh`, a pinned release asset of this repository). The app never fetches it. The full pack, `WorldShore.pack`, is no longer bundled: Apple hosts it as the `world-shore` asset pack (§4, the APNs / App Store row), and the app reaches no other host for it. |
| **The World rail pack** (ferry and train paths, 2026-11-16): rail lines and ferry routes from Natural Earth (public domain), credited in Acknowledgments, read only on the phone to tell a train or a ferry ride from a drive | `App/Fernlet/World/Atlas/WorldRail.pack`, at most 2 MiB, its SHA-256 pinned by `WorldRailPackTests`; format in `Scripts/world-atlas/build_world_rail.py` | the build machine only, once, with the owner's OK (`Scripts/world-atlas/fetch-rail-sources.sh` and `fetch-sources.sh`, pinned URLs and SHA-256s). The app never fetches it; a missing pack means every trip is a road. |
| **The World heights overview** (heights on the World map, 2026-12-28): the land's height every 2 arc-minutes (3.7 km), with three coarser copies, from NOAA's ETOPO 2022 (public domain, CC0-1.0), credited in Acknowledgments. Heights of the ground only: nothing about a person, and the same file on every phone | `App/Fernlet/World/Atlas/WorldHeights.pack`, at most 12 MiB, its SHA-256 pinned by `WorldHeightOverviewPackTests`; format in `Scripts/map-store/build_heights_overview.py` | the build machine only, once, with the owner's OK (the source's address is in the builder's docstring). The app never fetches it; a missing pack means a map with no heights. |
| **The highest peak of each state or province** (2026-12-31): 1,724 peaks, each with its name, height and place from OpenStreetMap (ODbL), checked against Wikidata (CC0-1.0), for Your world. Public map data: nothing about a person, and the same file on every phone | `App/Fernlet/World/Atlas/WorldHighPoints.tsv`, 87 KB, its size and SHA-256 pinned by `WorldHighPointsTests`; format and rule in `Scripts/map-store/build_high_points.py` | the build machine only. The app never fetches it; a missing file means Your world shows no peaks. |
| **Three land files for Georgia, USA** (a field trial, 2026-12-30; they go when land files can be downloaded): the land's heights every 15 arc-seconds (460 m) from NOAA's ETOPO 2022 (CC0-1.0), and named peaks and park outlines from OpenStreetMap (ODbL). Public map data: nothing about a person, and the same files on every phone | `App/Fernlet/World/Atlas/TrialLand-*.pack`, 1.4 MB together, their sizes and SHA-256s pinned by `WorldTrialLandTests`; format in `Scripts/map-store/FWL1-Format.md` | the build machine only. The app never fetches them (`WorldTrialLand`); a missing one means the heights overview there. |

---

## 5. If you legitimately need a new network destination

The wall is meant to be *passable* — deliberately, with a paper trail. It is not meant to be
unpleasant enough that someone routes around it.

1. **First, check whether you actually need one.** Most reasons to add an endpoint (crash reports,
   usage metrics, remote config, feature flags, A/B tests, error aggregation) are precisely what this
   wall exists to refuse. There is no version of "just anonymous analytics" that is in scope.
2. **Prefer a user-supplied URL over a hardcoded one.** If the user types, pastes, or configures the
   destination, it is their data going where they chose — and the host extractor already ignores it.
   The planned **BYOK AI providers** (`AIDestination.externalAnthropic`,
   `.externalOpenAICompatible`) are the model here: the user brings the endpoint and the key. When
   that path is implemented it will still trip `onlyThePinnedWebImportersMayHoldAnHTTPClient`, and it
   should — a new HTTP client is exactly the change that deserves a deliberate review.
3. **If it must be hardcoded**, in one commit:
   - add a `PermittedDestination` to `NoTrackingBoundaryTests.permittedDestinations`, with a `reason`
     that states *what data reaches it* and *which consent gate guards it*;
   - add a row to §3 of this document;
   - if it needs a new HTTP client, add the file to `pinnedWebImporterFiles` and say why here — and
     fetch through `EphemeralWebSession.shared`, never a session of your own (§2a);
   - put the egress behind an explicit, off-by-default user setting whose copy names the destination,
     the way `webNutritionLookupEnabled` does.
4. **A new SPM dependency** additionally needs an `allowedPackageURLs` entry and its identity in
   `CIGateSelectorBoundaryTests.sharedPinIdentities`; a dependency of a dependency, which no manifest
   names, needs the second and a row in §2's table. Adding *any* package fails the wall, not just a
   recognised tracker — the blocklist can only catch SDKs someone thought to name, so the dependency
   rule is an allowlist instead, and the resolved graph an exact set.
5. **A new *local-link* API — Bonjour, QUIC, a listener — is a different permission and a different
   list.** It fails `onlyThePinnedMeshTransportsMayHoldALocalLinkNetworkAPI`, not the HTTP rule, and
   it is fixed by adding the file to `permittedLocalLinkFiles` plus a row in §4c — never by adding
   it to `permittedHTTPClientFiles`, which would grant it internet egress it does not need. The two
   permit sets must stay disjoint; a test enforces that. Say in §4c what the new path advertises,
   what it carries, and how it is constrained to the link (`prohibitedInterfaceTypes = [.cellular]`
   at minimum), the way the mesh transport's row does.

If the PR touches the allowlist, the reviewer's job is the `reason` string, not the diff.

---

## 6. Honest limits — what this does **not** guarantee

A privacy claim that overstates itself is worse than none. Specifically:

- **A hangout search no longer shows anyone this phone's long-term key (ProximityKit 0.2.0, owner
  2026-11-15), but it still shows that a Fernlet is searching.** Before either side of a mesh tunnel
  sends the hello that carries its long-term signing key, the dialer sends 24 short tags bound to that
  one TLS connection, one for each kept friend or tap match it would accept (padded with random ones),
  and the answering phone replies only if one of them is a pair key it shares; otherwise it closes the
  tunnel having sent nothing, and the dialer sends its hello only after checking that reply. A phone
  that advertises the mesh's service type therefore learns no key and nothing it can replay or link.
  The mesh `sid` and the radio's Bonjour name and TLS identity now rotate at every search start and
  every 15 minutes rather than lasting the launch. What remains: a nearby phone can see that a Fernlet
  is advertising or dialing the mesh while a search is up (the service type is public), and, inside one
  15-minute window, that it is the same one. Phones on ProximityKit 0.1.x and 0.2.0 do not meet on the
  mesh.

- **The share radios show a stranger that a Fernlet is listening, and nothing that lasts (ProximityKit
  0.3.0, owner 2026-12-13).** A phone that connects to the share radio (one radio for recipes and workouts since 2026-12-17) is introduced to this
  phone's lasting public keys and its name only if it belongs to a kept friend, recognized by the rotating
  tag the two share, and then sealed, so a copied tag opens nothing. Anyone else meets keys made for that
  one connection. What remains: a nearby phone sees that the radio is up, and that it is the same one until its
  record changes (every 15 minutes with a friend kept, otherwise when the radio restarts or a pairing ends);
  picking somebody on the share sheet shows them your name and your lasting public key, whoever they are, so
  that a phone whose owner blocked you still refuses the share; somebody you blocked can be behind an unnamed
  row, and your phone cannot tell; a row that is not a kept friend's with this version is only as certain as
  its public record, so somebody nearby could answer in its place and be handed the share; and a phone on an
  older Fernlet introduces itself in the clear until it is updated.

- **This cannot stop a malicious fork.** Anyone can clone the repo, delete
  `NoTrackingBoundaryTests.swift`, and ship a build that phones home. The wall protects **this
  repository** against **accidental regression** — a well-meaning commit, a dependency added on
  autopilot, an SDK pulled in for one debugging session and never removed. It is a guardrail, not a
  cage. What it *does* give a fork's users is a diff: removing the wall is a visible, reviewable
  deletion in a public repo, not a silent addition.
- **This cannot stop a determined insider with commit access.** Anyone who can edit the test can edit
  the allowlist in the same commit. The mitigation is social, not mechanical: the wall is structured
  so that doing so requires *writing down what the new endpoint receives*, in two places, in the same
  change — which makes the intent legible in review and in `git log` forever.
- **The heart dead-drop uses the CloudKit *public* database**, and public-DB records carry a
  `creatorUserRecordID`. An observer with dashboard access — including the developer — can see that
  *some* iCloud user wrote N records on a given day. They cannot see who, to whom, or what: tags are
  pseudonymous, rotate daily, are uncorrelatable across days, and payloads are sealed and padded to a
  size bucket. Two things that residual *does* include, stated so it is not read as smaller than it
  is. First, the creator id is **stable per container**: the tags don't link across days, but the
  account does, so what a dashboard viewer really has is one anonymous account's send-activity
  timeline — and its distinct tags on a day equal how many different friends it wrote to that day.
  Second, **cleanup is client-side and creator-only**: only the device that wrote a record can delete
  it, from record names held in its own local outbox, and there is no server-side TTL. Deleting the
  app without running Delete Everything — or a delete-everything whose remote purge couldn't run, the
  case the app itself names as "hearts parked in iCloud" — leaves those sealed records in the public
  database indefinitely, unopenable by anyone but the intended recipient and deletable by nobody.
  This is a documented, accepted residual (`HeartDropCloudTransport.swift`), not an oversight, and it
  is the one place where a developer-visible byte exists at all.
- **A household tells Apple who shares with whom (built 2026-12-03, switched on 2026-12-17).** What is in a
  household is sealed before it leaves the phone, and the developer sees none of it. Apple, which runs
  the storage, can tell: which Apple Accounts share a shelf with which (a share's list of readers, by
  account); how many records each shelf holds, their sizes in nine steps, and when each was written;
  which records were sealed under which key, because a record's first bytes name the key, so it can see
  that a household changed its key, which happens when somebody goes; that an account asked to hear of
  changes, and which of its devices it told and when; and, of a person's own private zones, that they
  exist and how much is in them (a blocks zone is first made when somebody is blocked; the share's list
  of readers shows as much). Record and zone names are HMACs, so no two shelves look related by their
  names, though the shares between them relate them. Other members see of each other what CloudKit gives
  a participant: Fernlet reads only the record id Apple made for them in this app, and what Apple itself
  shows people of each other is not known until the two-account test.
  A shelf open to anyone with its
  link, if that way in is ever chosen, is not end-to-end encrypted by Apple whatever the members'
  settings; the seal is ours either way.
- **Someone nearby can tell that a phone is in a household (built 2026-12-13, switched on 2026-12-17; accepted by
  the owner on 2026-12-13).** While a household's phones look for each other, anybody within radio reach who has the right tools can see
  that this phone runs that radio, and so that it is in *a* Fernlet household. They can't see whose it is, which
  household, or how many people live there: there are always exactly 24 codes, new every 15 minutes with the name and the
  certificate. Hiding it would mean that every Fernlet phone runs this radio. Somebody who goes further, repeating one
  phone's codes near others one at a time and watching which of them dials, can learn which two phones belong together,
  though not whose they are, and for at most 15 minutes, until the codes change. Somebody who then stands between those
  two and passes everything on sees how much they say to each other and when. Repeating codes also takes one of the
  radio's four connection places for up to 25 seconds at a time. It opens nothing: every frame is sealed for the one
  device a code named, by a key only the two have, and a phone says nothing of itself to anybody else.
- **The scan is lexical, not semantic.** It reads source text; it does not run the app or inspect the
  linked binary. A sufficiently indirect construction — reflection, a hostname decoded from base64 at
  runtime, an endpoint fetched from a permitted destination — would not be caught by grep. The
  HTTP-client pin (§2) is the answer to the realistic version of this: however the URL is built, the
  *client* has to live somewhere, and there are exactly three places it may live (plus the session
  factory, which builds the one session and fetches nothing).
- **Apple frameworks are trusted, not audited.** CloudKit, WeatherKit, and APNs make network calls we
  do not see. The wall asserts we use Fernlet's two iCloud containers in the user's own account and nothing else (a shelf
  that a household member shares is in the household container, in their account); it cannot
  audit Apple's own telemetry, which is governed by the user's system-level Apple settings. Note the
  capability this gives the *service operator*, which is a different and larger one than the dashboard
  view described above: CloudKit necessarily sees which account queried which tag, so a tag that was
  actually written links the writer's account to the reader's — Apple-side only, never
  developer-side.
- **The private tab (§2a) is not anonymity, and stops at the connection layer.** It removes the state
  *the app carries between requests*. It does not hide the device's IP address, and there is no public
  API to disable TLS session-ticket resumption or HTTP/2 connection coalescing — so a server can still
  correlate two fetches that reuse one live connection within the process lifetime, and can always
  correlate by IP. A user who needs network-layer unlinkability needs a VPN or Private Relay; this
  guarantee is about Fernlet not being the one doing the linking.
- **An Open Food Facts lookup tells Open Food Facts what you are holding.** The request carries only
  the barcode digits, but a barcode names a product, and some products are health-adjacent (an infant
  formula, a medical nutrition drink, a pregnancy supplement). Open Food Facts sees that product code
  next to the device's IP address, under its own privacy policy, not ours. That is why the lookup
  runs only behind the web-nutrition-lookup consent, and without a tap only after the person's own yes
  to that (2026-12-23; before, every lookup took a tap): the question says exactly what is sent, and a barcode already saved resolves locally with
  no request at all. The app keeps no record of lookups beyond the device-local AI activity log entry.
- **Reading a shared Instagram or TikTok post is against those sites' terms, and tells the site the
  post was opened.** Instagram's terms of use (4.2) and TikTok's (3.4) forbid collecting from them by
  automated means. On 2026-11-30 the owner decided that Fernlet reads a post the person shares anyway,
  one post at a time and only on the person's own share, and accepted that. Two things follow that
  this document will not dress up. The sites may refuse the requests at any time; Fernlet then shows
  the paste / screenshot fallback, does not retry, and leaves the site alone for an hour. And the
  requests carry a Safari client name (the iPhone's; for a TikTok video's page the Mac's, as an iPhone
  sends with "Request Desktop Website", owner 2026-12-02, because only that page keeps the caption's
  lines), so they do not say they come from Fernlet: that is a disguise towards the site, the owner's
  explicit call. It hides nothing from the person and carries
  nothing about them. Each request shows the site this phone's network address and which public post
  was asked for, as opening the link in a browser would, without cookies. Share parameters are cut,
  except a short link's token, which is the link itself. Comments are not read and the video is never
  fetched (§4b).
- **The map host could work out which area was downloaded.** With **Download maps** chosen, Cloudflare
  sees the phone's internet address and which encrypted files it took, and when. The names and
  contents say nothing by themselves, but the key that explains them is in every phone that has the
  edition, so anybody, Cloudflare included, can take it from there. A new key with each edition stops an
  old copied key, not a new one. A topographic square (asked for by shipping builds since 2027-01-01) says more: it is about 110 km
  across where a region is about 550, and that it was asked for says there is a Fernlet watch app. The owner accepted the
  regions' part of this on 2026-12-27, and the squares' part with the privacy policy's wording for it on 2027-01-01; a relay at a second company
  would be the real fix. So copy says the host "isn't told" which area it is, never that nobody can know.
- **Live planes tell adsb.lol roughly where the map is.** With the switch on, each fetch sends the
  centre of a 0.5° grid cell (about 55 km) under the map's centre, next to the device's IP address, which
  adsb.lol keeps in temporary logs under its own policy. The map is usually where the person is, and
  a panned map can be their home town or a friend's. That is why the switch is off by default and its
  disclosure names adsb.lol, the area and the internet address; why only the cell is ever sent, the
  same for everyone in it; and why it runs only while Home's map is in front. The feed itself shows
  every aircraft adsb.lol has, private planes and registrations included (the owner's call): Fernlet
  draws them and keeps none of it.
- **`SFSafariViewController` is outside the private-tab guarantee.** The one in-app browser
  presentation (`App/Fernlet/FoodView.swift`) runs out of process against Safari's own storage. The app
  cannot read it, cannot write it, and cannot make it ephemeral — there is no API. The wall pins
  *where* one may be presented, which is all it can do; the browsing itself is governed by the user's
  Safari settings, not by ours.
- **It says nothing about on-device data handling.** That is the S3 wall's job, plus
  [`PrivacyWipeCoverageTests`](../Tests/FernletTests/PrivacyWipeCoverageTests.swift) for deletion and the sealed-store design for
  encryption at rest.
- **Floors are heuristics.** The scan floors (§7) are set well below current counts so ordinary churn
  and the ongoing SPM carve-up do not trip them. They catch a *broken* scan, not a scan that has
  narrowed by 20%. Per-root non-empty assertions cover the realistic failure (one root renamed).

---

## 7. Running it, and the numbers it sees today

```
xcodebuild test-without-building -workspace Fernlet.xcworkspace -scheme Fernlet \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:FernletTests/NoTrackingBoundaryTests
```

(Corrected 2026-09-24: this block had no `-project` — there is no project at the repo root since the
2026-08-12 restructure — and used the disk path `Tests/FernletTests/…`, which `-only-testing:` matches
to nothing, so the run "passed" having executed zero tests. `Docs/Verifiability.md` §2 explains both.
Since ProximityKit plan step A0.8 the root holds `Fernlet.xcworkspace`, which the block above names
with `-workspace`; the strict build and every gated run go through it, and it is kept for developing
ProximityKit beside Fernlet (plan step A1.5), so a run through `-project App/Fernlet.xcodeproj` reads
other derived data than that build made.)

It runs as part of `FernletTests`, needs no simulator state, and should be a **required status
check** alongside [`.github/workflows/s3-wall.yml`](../.github/workflows/s3-wall.yml) — the same
argument that makes the S3 grep-wall a gate applies here, and more so, because this wall has no
compiler half to fall back on.

Coverage at the time of writing (2026-08-09; the manifest and plist-family rows re-measured 2026-09-23, when the Messages extension — shipping since `a814ac4` — joined every scan here):

| Scan | Files seen | Floor | Result |
|---|---|---|---|
| All Swift, all targets | 536 | 400 | 0 banned SDKs, 0 banned symbols |
| Shipping Swift (app + package + extensions) | 345 | 250 | 5 hardcoded hosts, all allowlisted (6 since 2026-09-24: `world.openfoodfacts.org`; 7 since 2026-10-25: `weather-data.apple.com`; 8 since 2026-11-03: `www.openstreetmap.org`; 9 since 2026-11-13: `open.canada.ca`; 11 since 2026-11-19: `api.adsb.lol`, `www.adsb.lol`; 12 since 2026-11-30: `www.instagram.com`; 13 since 2026-12-27: `maps.fernlet.com`; 14 since 2027-01-01: `doi.org`, text only) |
| Raw HTTP clients in shipping code | 3 (4 since 2026-09-24; 5 since 2026-11-19; 6 since 2026-11-30; 7 since 2026-12-27) | pinned by name, hosts pinned per file | `FoodProductWebImporter.swift`, `RecipeWebImporter.swift`, `EphemeralWebSession.swift`, `OpenFoodFactsClient.swift`, `LiveAircraftClient.swift`, `RecipePostClient.swift`, and `MapStoreClient.swift` |
| Local-link Network.framework APIs in shipping code | 1 (since plan step A1.3) | pinned by name | `NetworkMeshFeasibilityProbe.swift` — disjoint from the row above; ProximityKit's radios are its repository's |
| `URLSession.shared` / `.default` / `.background` in shipping code | 0 | banned outright | every fetch goes through `EphemeralWebSession.shared` |
| Files constructing a `URLSession` | 1 | exact set | `EphemeralWebSession.swift`, on `.ephemeral`, with all 7 privacy settings present |
| WebKit web views in shipping code | 0 | forward rule | none exist; the first one must use `WKWebsiteDataStore.nonPersistent()` |
| Out-of-process in-app browsers | 1 | exact set | `FoodView.swift` (`SFSafariViewController`) |
| CloudKit sharing, subscriptions and the account's record id in shipping code (since 2026-12-03) | 1 | exact file per spelling, 10 spellings | `HouseholdCloudKitDatabase.swift` |
| Reading a CloudKit push (since 2026-12-03) | 1 | exact file per spelling, 3 spellings | `HouseholdPush.swift` |
| Other sharing, identity and push-registration spellings (since 2026-12-03) | 0 | 28 spellings banned outright | none; two of them are the app's push methods, still absent with households switched on |
| What a subscription's push may hold (since 2026-12-03) | 1 file makes one | exact set | `shouldSendContentAvailable` alone |
| Household files that read somebody's identity (since 2026-12-03) | 46 scanned | 35 | `userRecordID` alone, in `HouseholdCloudKitDatabase.swift` |
| Script runtimes in shipping code (since 2026-10-29, `ExerciseAnimationNoNetworkTests`) | 0 (since 2026-12-21) | 300 Swift files scanned | none: no JavaScriptCore import or `JSContext` in shipping Swift; the 3 approved scripts (bake and tests only) name no network API |
| Package manifests | 2 | must be non-empty | 2 dependencies: CryptoSwift and, since plan step A1.3, ProximityKit |
| `Package.resolved` (since plan step A1.3's review fixes) | 2 | exact set (`CIGateSelectorBoundaryTests`) | 2 pins each, `cryptoswift` and `proximitykit`, one revision of each |
| `PrivacyInfo.xcprivacy` | 4 | pinned by path | tracking `false`, 0 tracking domains, 0 collected data types |
| Info.plist + entitlements + manifests | 12 | 8 | no ATT key, no ad network, 2 iCloud containers (`iCloud.MBO.Fernlet`, `iCloud.MBO.Fernlet.Household`) |

> The two Swift file counts move with every commit (the SPM carve-up is ongoing and a concurrent
> branch was adding and removing app files while these were measured). They are reported for context;
> the *floors* are what the tests assert, and they sit far below on purpose — they catch a broken
> enumerator, not ordinary churn.

**Why there is no compiler half.** The S3 wall gets one for free: its forbidden edge is a *missing*
package dependency, which `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR` turns into a build error.
A tracking SDK arrives as a *new, honest* dependency — the DAG simply grows an edge and compiles
clean. There is nothing for the compiler to object to, so the grep wall is not a backstop here. It is
the whole enforcement, which is why it is deliberately broader than `S3BoundaryTests`: every target
including tests, three independent network checks rather than one, and both manifests plus every
plist.

---

## 8. Related

- [`Tests/FernletTests/NoTrackingBoundaryTests.swift`](../Tests/FernletTests/NoTrackingBoundaryTests.swift) — the enforcement.
- [`FernletKit/Sources/WebScrapingKit/EphemeralWebSession.swift`](../FernletKit/Sources/WebScrapingKit/EphemeralWebSession.swift) — the private-tab session itself, with the per-setting rationale (§2a).
- [`Tests/FernletTests/S3BoundaryTests.swift`](../Tests/FernletTests/S3BoundaryTests.swift) — the sibling wall, and the source of the matchers this one reuses so the two agree on what an `import` is.
- [`Docs/Privacy-Policy.md`](Privacy-Policy.md) — the user-facing statement this wall backs up.
- [`Docs/Verifiability.md`](Verifiability.md) — how anyone can verify this wall (and the rest of
  the privacy claims) themselves: the per-claim verification table, the standing traffic-audit
  invitation, the device-binding story, and the hardening items awaiting an owner decision.
- [`Tests/FernletTests/PrivacyWipeCoverageTests.swift`](../Tests/FernletTests/PrivacyWipeCoverageTests.swift) — the same enforcement pattern applied to deletion.
- [`Site/_headers`](../Site/_headers) — the marketing site's matching stance: `default-src 'none'`, no third-party script (one first-party `app.js`, see §1), no cookies, no third-party requests.
