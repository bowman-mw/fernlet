// NoTrackingBoundaryTests.swift
// FernletTests
//
// The "no-tracking wall" (Docs/No-Tracking-Wall.md), a sibling of the S3 privacy wall.
//
// THE RULE: no user data may ever be sent to the DEVELOPER — or to any third party — for
// advertising, attribution, analytics, crash telemetry, or any other tracking purpose. The S3 wall
// answers "which code may touch sealed data"; this wall answers "where may bytes go at all".
//
// The S3 wall has a compiler half (DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR) and a grep half
// (S3BoundaryTests). This wall has NO compiler half available: a tracking SDK arrives as a NEW
// package dependency, so the dependency DAG would simply grow an honest edge and compile clean.
// Everything here is therefore the grep half — but it is the whole enforcement, so it is deliberately
// broader than S3BoundaryTests: it scans EVERY Swift file in every target, both package manifests,
// and every plist-family file, and it pins network reach in three independent ways (banned SDK,
// pinned HTTP-client files, exact destination allowlist) so no single check is load-bearing alone.
//
// Every scan DISCOVERS its inputs from the file system and carries a hard FLOOR, so a moved root or
// a broken enumerator fails loudly instead of passing vacuously over zero files (the S3BoundaryTests
// house rule). The pure matchers are exercised by planted-token fixtures below for the same reason.
//
// The matchers `S3BoundaryTests.importedModules(in:)` and
// `S3BoundaryTests.containsAtIdentifierBoundary(_:_:)` are REUSED rather than re-implemented: the two
// walls must agree on what an `import` is and on identifier-boundary matching, and a divergence
// between them would be a silent hole in one of the two.

import Foundation
import Testing

/// Grep-wall enforcing the no-tracking boundary: no advertising/attribution/analytics SDK anywhere in
/// the tree, no outbound network destination outside the reviewed allowlist, and privacy manifests
/// that keep declaring zero tracking.
///
/// Sixteen enforcement tests plus seven pure-matcher fixtures:
/// - ``noAdvertisingOrTrackingSDKIsReferencedAnywhere()`` — banned frameworks/symbols in any Swift file.
/// - ``packageDependenciesAreExactlyTheAllowedPackages()`` — the SPM/pbxproj dependency sets.
/// - ``hardcodedNetworkDestinationsAreExactlyTheAllowlist()`` — every hardcoded host in shipping code.
/// - ``onlyThePinnedWebImportersMayHoldAnHTTPClient()`` — where an HTTP client may exist at all.
/// - ``onlyThePinnedMeshTransportsMayHoldALocalLinkNetworkAPI()`` — where Network.framework's
///   peer-to-peer surface may exist at all. A SECOND marker family with its OWN permit set, because
///   TN3213's renamed API (`NetworkConnection`/`NetworkListener`/`NetworkBrowser`) passed through a
///   list that only knew `NWConnection`/`NWBrowser`.
/// - ``appleMapsPlaceLookupsAreExactlyTheReviewedOnes()`` — how many place lookups exist, and where.
/// - ``theTwoNetworkPermitSetsAreDisjoint()`` — no file holds both network permissions.
/// - ``sharedICloudAndItsPushesAreEachSpokenInOneFile()`` — CloudKit's sharing, subscription and
///   account-id calls (households) and the reading of a CloudKit push, one file each.
/// - ``noOtherWayToShareIdentifyOrBeNotifiedExists()`` — every other spelling of the same things, the
///   system's sharing screens, looking people up by who they are, and the app's push registration.
/// - ``aSubscriptionOfOursIsSilentAndCarriesNothing()`` — what a subscription may set on its push.
/// - ``householdFilesReadNobodysNameOrAddress()`` — of the people on a share, the record id alone.
/// - ``everyOutboundFetchUsesTheEphemeralPrivateTabSession()`` — HOW those clients fetch: no shared
///   cookie jar, cache, or credential store.
/// - ``noPersistentWebViewExistsAndInAppBrowsersArePinned()`` — the WebKit/Safari surface.
/// - ``privacyManifestsDeclareNoTrackingOrAdvertising()`` — the four `PrivacyInfo.xcprivacy` files.
/// - ``plistFamilyFilesDeclareNoTrackingPermissionOrForeignContainer()`` — Info.plist + entitlements.
/// - ``theRetiredRadiosBonjourTypesAreGoneFromThePlist()`` — the app's declared `NSBonjourServices`:
///   no retired radio's type is still declared, every live radio's type still is, and no declared
///   type is unclassified. §4c's table is the prose half of the same claim and is NOT read here —
///   keeping the two in step is a review rule, as it is for the rest of this wall.
///
/// Scope and honest limits are documented in Docs/No-Tracking-Wall.md; the short version is that this
/// stops accidental regression in THIS repo, not a determined fork.
struct NoTrackingBoundaryTests {

    // MARK: - Scan roots & floors

    /// Every root holding Swift source in this repo — app, package modules, all four extensions, and
    /// both test targets. Test code is included deliberately: an analytics SDK linked "only for tests"
    /// is still a dependency in the project file and still a thing a contributor can promote later.
    /// (ProximityKit's package tests, under `FernletKit/Tests` from plan step A0.8, left with the
    /// package at A1.3; its repository holds them, and their sources, to the same rules.)
    ///
    /// `App/FernletMessagesExtension` joined on 2026-09-23. It had shipped since `a814ac4` outside
    /// this wall — and outside the manifest pin below — while being the one extension a process
    /// Messages hosts runs; `PowerOfTenBoundaryTests.everyShippingCodeWallScansEveryShippingRoot()`
    /// now fails when a shipping root is missing from any wall.
    static let allSwiftRoots = [
        "App/Fernlet",
        "FernletKit/Sources",
        "App/FernletWidgets",
        "App/FernletShareExtension",
        "App/FernletMessagesExtension", "App/FernletFoodDownloader", "App/FernletWatch", "App/FernletWatchWidgets",
        "Tests/FernletTests",
        "Tests/FernletUITests"
    ]

    /// The roots that actually SHIP. The destination allowlist is enforced only here, because test
    /// fixtures legitimately name throwaway hosts (`example.com`, `www.costco.com`, RFC 1918 literals
    /// used by the SSRF-guard tests) that must not be mistaken for real destinations.
    static let shippingSwiftRoots = [
        "App/Fernlet",
        "FernletKit/Sources",
        "App/FernletWidgets",
        "App/FernletShareExtension",
        "App/FernletMessagesExtension", "App/FernletFoodDownloader", "App/FernletWatch", "App/FernletWatchWidgets"
    ]

    /// Floor for the all-target Swift scan (536 files at the time of writing). Set well below the real
    /// count so ordinary churn — including the ongoing SPM carve-up moving files BETWEEN these roots —
    /// never trips it, but a root that stops resolving does.
    private static let minimumSwiftFilesScanned = 400

    /// Floor for the shipping-only Swift scan (345 files at the time of writing).
    private static let minimumShippingFilesScanned = 250

    /// The five bundle roots that carry an Info.plist / entitlements / privacy manifest. A subset of
    /// ``shippingSwiftRoots`` (the package sources ship no bundle of their own). Not `private`:
    /// `PowerOfTenBoundaryTests.everyAppTargetIsInTheListsOfItsBundleFiles()` holds it to the `App/`
    /// directories on disk, so a new target cannot ship plists this wall never opens.
    static let bundleRoots = [
        "App/Fernlet", "App/FernletWidgets", "App/FernletShareExtension", "App/FernletMessagesExtension", "App/FernletFoodDownloader", "App/FernletWatch", "App/FernletWatchWidgets"
    ]

    /// Floor for the plist-family scan (15 files at the time of writing: 5 Info.plist, 5
    /// entitlements, 5 PrivacyInfo.xcprivacy).
    private static let minimumPlistFamilyFilesScanned = 8

    // MARK: - Banned SDKs & symbols

    /// Module names that may never be imported, in any target, by any file.
    ///
    /// Matched ONLY as an `import` declaration or a `canImport(...)` condition — never as free text.
    /// That distinction is load-bearing: several of these SDK names are ordinary English words that
    /// appear all over a health app's UI copy ("Adjust servings", "Branch", "Segment", "Singular"), so
    /// a plain substring rule would produce false CI hard-fails and get disabled — which is how walls
    /// die. `import Adjust` is unambiguous; the word "adjust" is not.
    ///
    /// Two Apple frameworks lead the list because they are the ONLY supported way to obtain the IDFA
    /// or ask for tracking permission on iOS: without them, App-Store-legal cross-app tracking is not
    /// merely forbidden here, it is not implementable.
    private static let bannedSDKModules = [
        // Apple's advertising/tracking frameworks — the IDFA and the ATT prompt.
        "AdSupport", "AppTrackingTransparency",
        // Google / Firebase.
        "Firebase", "FirebaseAnalytics", "FirebaseCore", "FirebaseCrashlytics", "FirebaseMessaging",
        "GoogleAnalytics", "GoogleMobileAds", "Crashlytics",
        // Product analytics.
        "Amplitude", "AmplitudeSwift", "Mixpanel", "Segment", "Analytics", "PostHog", "Flurry",
        "FlurryAnalytics", "Countly", "MatomoTracker", "TelemetryDeck", "TelemetryClient",
        // Attribution / install tracking.
        "AppsFlyerLib", "Adjust", "AdjustSdk", "Branch", "BranchSDK", "Kochava", "KochavaTracker",
        "Singular", "SingularSDK", "Umeng", "UMCommon",
        // Crash / APM telemetry.
        "Sentry", "Bugsnag", "Datadog", "DatadogCore", "DatadogRUM", "DatadogLogs",
        // Marketing automation / push-with-profiles.
        "OneSignal", "OneSignalFramework", "Appboy", "BrazeKit", "Iterable", "IterableSDK"
    ]

    /// Symbols that may never appear ANYWHERE — matched at identifier boundaries in any file of any
    /// kind (Swift, plist, entitlements, project file), including comments.
    ///
    /// Unlike the module names above these are unambiguous identifiers with exactly one meaning, so
    /// the stricter rule is safe. `identifierForVendor` is included even though it is not an
    /// advertising identifier: it is the standard substitute device ID once the IDFA is unavailable,
    /// and the app has no legitimate use for a stable device handle.
    private static let bannedTrackingSymbols = [
        "ASIdentifierManager",
        "advertisingIdentifier",
        "isAdvertisingTrackingEnabled",
        "ATTrackingManager",
        "requestTrackingAuthorization",
        "trackingAuthorizationStatus",
        "NSUserTrackingUsageDescription",
        "identifierForVendor",
        "SKAdNetwork",
        "SKAdNetworkItems",
        "NSAdvertisingAttributionReportEndpoint"
    ]

    // MARK: - Dependency allowlist

    /// The ONLY packages from outside this repository the project may depend on, in the local SPM
    /// manifest and in the Xcode project's remote-package references alike.
    ///
    /// CryptoSwift supplies the memory-hard Scrypt KDF behind `FernletLock`'s passphrase derivation —
    /// pure local computation, no network code — from Fernlet's fork since 2026-10-25: upstream 1.10.0
    /// with only `Package.swift`'s iOS floor raised, so the app image keeps class_ro_t signing
    /// (Docs/Enhanced-Security.md). ProximityKit is Fernlet's own peer-to-peer subsystem,
    /// moved with its history to a repository of its own at plan step A1.3 and pinned at exactly 0.5.0
    /// since the re-pin of 2026-12-24: it depends on nothing, and its repository's CI holds its code to
    /// the same rules (no tracking SDK or symbol, no HTTP client, and Network.framework's local-link API
    /// in its four radio files alone, the fourth a hosted session, which Fernlet only joins as a guest, to meet a coach, behind a switch that is off in every shipping build). That it names no internet host is its own no-tracking scan's to hold
    /// (`Scripts/no-tracking-scan.py` there, which refuses a `scheme://` literal on any code line of its
    /// sources): ``hardcodedNetworkDestinationsAreExactlyTheAllowlist()`` reads Fernlet's code only. Any
    /// other package URL fails here, whether or not its name is on ``bannedSDKModules``: the banned
    /// list can only catch SDKs someone thought to name, while this allowlist catches the ones nobody
    /// has heard of yet (and `CIGateSelectorBoundaryTests` refuses a third pin in either resolved file,
    /// where a dependency of a dependency would appear).
    private static let allowedPackageURLs: Set<String> = [
        "https://github.com/bowman-mw/CryptoSwift",
        "https://github.com/bowman-mw/proximitykit"
    ]

    // MARK: - Destination allowlist

    /// One permitted outbound destination: a host that may appear as a hardcoded URL in shipping code,
    /// and the reviewed reason it is there.
    ///
    /// Pure data — the reason string is never matched against, it exists so that a contributor reading
    /// a failure sees WHY each neighbour on the list was allowed, and has to write the same kind of
    /// justification for a new one.
    struct PermittedDestination: Sendable {
        /// Lowercased host exactly as it appears after the `https://` in source.
        let host: String
        /// Why this destination is permitted, and under which consent gate it is reached.
        let reason: String
    }

    /// The complete set of hardcoded network destinations allowed in shipping code.
    ///
    /// Notably ABSENT and intentionally so: `fernlet.com`. The developer's own domain hosts the static
    /// marketing/privacy site (`Site/`) and, eventually, universal-link landing pages — it is never a
    /// destination the app POSTs to. If a row for a developer-operated host ever appears below, that
    /// is the moment to ask what it carries. One has since 2026-12-27, `maps.fernlet.com`, and its row
    /// says what it carries.
    ///
    /// Apple-operated services (CloudKit, WeatherKit, push, the App Store) reach the network through
    /// system frameworks with no host in our source, so they cannot appear in this list; the mesh
    /// (MultipeerConnectivity/NearbyInteraction) is link-local and never leaves the room. Both are
    /// covered in Docs/No-Tracking-Wall.md rather than here.
    private static let permittedDestinations: [PermittedDestination] = [
        PermittedDestination(
            host: "html.duckduckgo.com",
            reason: """
            One of the five hosts the app itself chooses to contact. DuckDuckGo's no-JS HTML search \
            endpoint, behind the web-nutrition-lookup opt-in: it receives the typed product query and \
            nothing else — no account, no identifier, no health data (Fernlet/FoodProductWebImporter.swift).
            """
        ),
        PermittedDestination(
            host: "world.openfoodfacts.org",
            reason: """
            Another host the app itself chooses to contact: Open Food Facts' read-only product API \
            (v3.4), for the optional online UPC lookup when a scanned barcode misses every local catalog. \
            Behind the SAME web-nutrition-lookup consent (webNutritionLookupEnabled + the recorded \
            .accepted decision); without a tap only after the person's own yes to that (BarcodeAutoLookupChoice). It receives the barcode digits \
            in the path, a fixed field list, Accept, Accept-Language: en, and a User-Agent naming the \
            app, its version and the project site — no account, no email, no identifier, no health data; \
            plus the IP address and TLS metadata any HTTPS request carries. Fetched through \
            EphemeralWebSession with redirects refused, a 128 KB cap and a 20 s deadline \
            (Fernlet/OpenFoodFactsClient.swift). Data is ODbL; every surface showing it carries the \
            attribution line.
            """
        ),
        PermittedDestination(
            host: "api.adsb.lol",
            reason: """
            The third host the app itself chooses to contact (owner 2026-11-19, the live-planes build): \
            adsb.lol's community flight-tracking API, `GET /v2/point/{lat}/{lon}/50`, for "Live planes nearby" \
            on Home's map. Behind its own off-by-default switch (WorldMapPreferences.showsLivePlanes), asked in \
            onboarding and Settings with the owner's approved disclosure; fetched only while Home's map is in \
            front and the app is active, every 30 s at most, at most 400 times a day, resting after a 429. It \
            receives the centre of the 0.5° grid cell under the map's centre (never a finer point: the client \
            takes only a LiveAircraftCell), a fixed 50 NM radius, Accept and a User-Agent naming the app and its \
            version — no key, account, identifier or query; plus the IP address and TLS metadata any HTTPS \
            request carries. Fetched through EphemeralWebSession with redirects refused, a 1 MB cap and a 15 s \
            deadline (Fernlet/World/Map/LiveAircraft/LiveAircraftClient.swift). Nothing it returns is saved. \
            Data is ODbL; the map carries "© adsb.lol contributors" while the switch is on.
            """
        ),
        PermittedDestination(
            host: "www.instagram.com",
            reason: """
            The fourth host the app itself chooses to contact (owner picks 2026-11-30, Instagram / TikTok post \
            reading). Fernlet builds exactly one address on it: a shared Instagram photo post's embed page, \
            `/p/<code>/embed/captioned/`, asked for only when the person shared that post into Fernlet and its \
            caption held no recipe, to learn the post's slide pictures. It receives the post's code (from the \
            link the person shared), Accept, Accept-Language: en and the iPhone Safari client name the product \
            importer sends (the owner's explicit call) — no cookie, no referrer, no account, no identifier, no \
            share parameter; plus the IP address and TLS metadata any HTTPS request carries. At most 40 posts a \
            day, an hour's rest after any refusal, never a retry, never the comments, never the video. Fetched \
            through EphemeralWebSession, redirects followed only within the site and never to a login page, a \
            3 MB cap and a 30 s deadline (Fernlet/RecipePostClient.swift). Instagram's terms (4.2) forbid \
            automated reading; the owner accepted that on 2026-11-30 (Docs/No-Tracking-Wall.md §6). The shared \
            post's own address, on Instagram or TikTok, is the person's and is not a row here (§4b).
            """
        ),
        PermittedDestination(
            host: "maps.fernlet.com",
            reason: """
            The fifth host the app itself chooses to contact, and the first of the developer's own (owner \
            2026-12-27, downloaded maps): a Cloudflare R2 bucket that hands out encrypted map files of one size \
            with meaningless names and runs no code. Behind the person's own "Download maps" (MapsChoice): \
            unanswered or "Use standard maps" makes no client, so no request. It receives the edition's folder and \
            a file name in the path, and four fixed headers, the same on every phone: no place, account, identifier, \
            version or language; plus the IP address and TLS metadata any HTTPS request carries. It is never POSTed \
            to. The key is in every phone, so Cloudflare could work out which area a file is; the owner accepted \
            that on 2026-12-27, and copy never claims otherwise (Docs/No-Tracking-Wall.md §6). Fetched through \
            EphemeralWebSession with redirects refused, a fixed size and a 15 s idle timeout \
            (Fernlet/World/MapStore/MapStoreClient.swift). Data is ODbL; the map carries "© OpenStreetMap".
            """
        ),
        PermittedDestination(
            host: "www.adsb.lol",
            reason: """
            Not fetched. adsb.lol's privacy and licence page, which the map's "© adsb.lol contributors" credit \
            links for the ODbL attribution. A `Link` hands it to Safari when the user taps the credit (Home's map \
            while live planes are on; Acknowledgments); the app sends it nothing and holds no client for it \
            (Fernlet/World/Map/LiveAircraft/LiveAircraftLayer.swift, LiveAircraftCredit).
            """
        ),
        PermittedDestination(
            host: "duckduckgo.com",
            reason: """
            Not fetched. Used only as the relative-URL base that unwraps `uddg=` redirect links out of \
            the search page's HTML so the real product page can be opened directly \
            (FoodProductWebSearch.resultURL).
            """
        ),
        PermittedDestination(
            host: "weather-data.apple.com",
            reason: """
            Not fetched. Apple's legal attribution page of WeatherKit's data sources, which Apple's \
            WeatherKit terms ask an app showing anything made from its weather data to link. A `Link` \
            hands it to Safari when the user taps "Weather data sources" (Settings → AI & data sources, \
            under the weather switch; Acknowledgments); the app sends it nothing and holds no client \
            for it (Fernlet/AppleWeatherAttribution.swift).
            """
        ),
        PermittedDestination(
            host: "www.openstreetmap.org",
            reason: """
            Not fetched. OpenStreetMap's copyright page, which the OSMF's attribution guideline asks a map \
            credit to link. A `Link` hands it to Safari when the user taps the small "© OpenStreetMap" on a \
            map drawing a shore pack or a downloaded map region; the app sends it nothing and \
            holds no client for it \
            (Fernlet/World/Map/WorldOpenStreetMapCredit.swift). The basic shore pack ships inside the app and is \
            never fetched; the full one is an Apple-hosted asset pack that iOS itself brings \
            (Docs/World-Shore-Pack.md); the regions come from maps.fernlet.com.
            """
        ),
        PermittedDestination(
            host: "open.canada.ca",
            reason: """
            Not fetched. The Open Government Licence – Canada's page, which the Canadian Nutrient File's \
            licence asks its attribution to name. A `Link` hands it to Safari when the user taps the \
            licence's name under Food data on Settings → Privacy & data → Acknowledgments; the app sends \
            it nothing and holds no client for it (Fernlet/AcknowledgmentsView.swift). The CNF foods ship \
            inside the app (FoodCatalogCNF.sqlite) and are never fetched.
            """
        ),
        PermittedDestination(
            host: "doi.org",
            reason: """
            Not fetched, and not a link. The address at the end of NOAA's citation for ETOPO 2022, the source \
            of the land heights, shown word for word as selectable text under Map data on Settings → Privacy & \
            data → Acknowledgments (`etopoCitation`, Fernlet/AcknowledgmentsView.swift). Nothing opens it and \
            the app holds no client for it. The heights ship inside the app (WorldHeights.pack) or come in \
            land files from maps.fernlet.com.
            """
        ),
        PermittedDestination(
            host: "example.com",
            reason: """
            RFC 2606 reserved documentation domain. Appears as UI placeholder TEXT in the product-import \
            field (Fernlet/FoodView.swift) and as fixture URLs in the DEBUG-only LinkPresentation \
            prototype. Never a live destination.
            """
        ),
        PermittedDestination(
            host: "www.apple.com",
            reason: """
            Apple-operated. A DEBUG-only fixture in Fernlet/LinkMetadataPrototypeView.swift — the \
            matrix needs one real page with rich Open Graph tags. Delete this row with the prototype.
            """
        ),
        PermittedDestination(
            host: "fernlet-prototype.invalid",
            reason: """
            RFC 2606 `.invalid` TLD — guaranteed never to resolve. A DEBUG-only fixture in \
            Fernlet/LinkMetadataPrototypeView.swift testing the unfetchable-domain row. Delete this \
            row with the prototype.
            """
        )
    ]

    /// The six files in shipping code that may PERFORM an outbound fetch.
    ///
    /// This closes the gap the host allowlist cannot: a host assembled at runtime from string pieces
    /// (`"api." + "tracker.io"`) has no `https://` literal to find. Pinning WHERE an HTTP client may
    /// exist means such a call site has to live in one of these reviewed files — each behind a
    /// switch the user turned on, whose destinations are an allowlisted host or a URL the user supplied:
    /// the two web importers are SSRF-guarded and consent-gated, the Open Food Facts client
    /// talks to exactly one fixed host with every redirect refused, behind the same consent, and the
    /// live-planes client talks to exactly one fixed host with every redirect refused, behind its own
    /// off-by-default switch, sending only a 0.5° grid cell. The Instagram / TikTok post client (owner
    /// picks 2026-11-30) asks only for a post the person shared into Fernlet, at that post's own address
    /// with its share parameters cut, and builds one address itself, the Instagram embed page's; it
    /// follows a redirect only within the site and never to a login page, and it is paced (40 posts a
    /// day per site, an hour's rest after a refusal, no retry). The map store client talks to exactly one
    /// fixed host with every redirect refused, and exists only once the person chose "Download maps".
    private static let pinnedWebImporterFiles: Set<String> = [
        "FoodProductWebImporter.swift",  // product-page lookup (opt-in web nutrition lookup)
        "RecipeWebImporter.swift",       // recipe import from a URL the user pasted/shared
        "OpenFoodFactsClient.swift",     // barcode lookup on Open Food Facts (same opt-in, one tap each)
        "LiveAircraftClient.swift",      // live planes on Home's map (its own off-by-default switch, 2026-11-19)
        "RecipePostClient.swift",        // a shared Instagram / TikTok post, on the person's own share (2026-11-30)
        "MapStoreClient.swift"           // downloaded maps, only after "Download maps" (2026-12-27)
    ]

    /// The hosts each HTTP-client file may hardcode — an exact set PER FILE, so a destination
    /// allowlisted for one client cannot quietly move into another (the global allowlist alone would
    /// accept, say, the Open Food Facts host turning up inside the recipe importer). The keys must be
    /// exactly ``permittedHTTPClientFiles``.
    private static let expectedHostsPerClientFile: [String: Set<String>] = [
        "FoodProductWebImporter.swift": ["duckduckgo.com", "html.duckduckgo.com"],
        "RecipeWebImporter.swift": [],
        "OpenFoodFactsClient.swift": ["world.openfoodfacts.org"],
        "LiveAircraftClient.swift": ["api.adsb.lol"],
        "RecipePostClient.swift": ["www.instagram.com"],
        "MapStoreClient.swift": ["maps.fernlet.com"],
        "EphemeralWebSession.swift": []
    ]

    /// The one file that may CONSTRUCT a `URLSession` — `WebScrapingKit`'s private-browsing factory.
    ///
    /// Separated from ``pinnedWebImporterFiles`` because the two rules are different: the importers
    /// may *fetch* but must not build their own session, and this file builds the session but never
    /// fetches. Splitting them is what lets ``everyOutboundFetchUsesTheEphemeralPrivateTabSession()``
    /// say "exactly one file constructs a session, and it is the ephemeral one".
    private static let ephemeralSessionFactoryFile = "EphemeralWebSession.swift"

    /// Every file allowed to name a raw HTTP-client API: the pinned fetchers plus the session factory.
    private static let permittedHTTPClientFiles: Set<String> =
        pinnedWebImporterFiles.union([ephemeralSessionFactoryFile])

    /// Markers naming a raw HTTP/socket client API. Matched at identifier boundaries with comment
    /// lines stripped, so a file that merely DISCUSSES `URLSession` in prose is not pinned.
    ///
    /// `NWConnection` and `NWBrowser` are the LEGACY Network.framework spellings and stay here, on
    /// the internet-egress list, deliberately: nothing in this repo may use them, and moving them
    /// to the local-link family below would hand them the mesh transport's permission.
    private static let httpClientMarkers = [
        "URLSession", "URLRequest", "NSURLConnection", "NWConnection", "NWBrowser",
        "CFURLRequest", "WKWebView"
    ]

    // MARK: - Local-link API allowlist

    /// Markers naming Network.framework's **local-link** surface — the TN3213 API ProximityKit's
    /// radios are built on (`NetworkConnection` / `NetworkListener` / `NetworkBrowser`), plus the
    /// parameter and TXT-record types that come with it.
    ///
    /// A SECOND, SEPARATE family from ``httpClientMarkers``, with its own permit set, and the
    /// separation is the whole design. These names passed straight through the wall: the HTTP list
    /// bans the legacy `NWConnection`/`NWBrowser` spellings, and TN3213 renamed the API, so every
    /// shipping line of the new one was unmatched by anything. The fix is *not* to append these to
    /// the HTTP list — that list's permit set is three internet-egress files, and permitting a
    /// ProximityKit transport file there would silently also permit it a `URLSession`. Two families,
    /// two permit sets, no file holding both permissions.
    ///
    /// `NWListener` and `NWParameters` match nothing today and are listed anyway, in the same spirit
    /// as ``webViewMarkers``: the rule is written while the answer is "there are none", so the first
    /// one to appear is a deliberate edit here rather than a diff nobody questions.
    private static let localLinkMarkers = [
        "NetworkConnection", "NetworkListener", "NetworkBrowser",
        "NWListener", "NWParameters", "NWParametersBuilder", "NWTXTRecord"
    ]

    /// The one file in this repository's shipping code that may name a local-link Network.framework
    /// API.
    ///
    /// It is link-local by construction and cannot reach a host at all: it advertises and browses a
    /// Bonjour service type over QUIC with `prohibitedInterfaceTypes = [.cellular]`. It does not appear
    /// in ``permittedHTTPClientFiles``, and may not — see ``theTwoNetworkPermitSetsAreDisjoint()``.
    /// ProximityKit's three radios (the QUIC mesh transport, the presence radio and the pair session's
    /// radio), listed here until plan step A1.3, are its repository's since, where its own local-link
    /// scan permits them and nothing else; the app's declared Bonjour types stay this wall's
    /// (``theRetiredRadiosBonjourTypesAreGoneFromThePlist()``).
    private static let permittedLocalLinkFiles: Set<String> = [
        // The DEBUG-only feasibility spike, compiled out of Release entirely.
        "NetworkMeshFeasibilityProbe.swift"
    ]

    // MARK: - Private-tab session policy

    /// Session/configuration APIs that carry PROCESS-WIDE, PERSISTENT state, and so may not appear in
    /// shipping code at all.
    ///
    /// `URLSession.shared` is backed by `HTTPCookieStorage.shared`, `URLCache.shared`, and
    /// `URLCredentialStorage.shared` — one jar for the whole process, persisted across launches. A
    /// site could set a cookie during a recipe import and read it back weeks later during an unrelated
    /// product import: cross-request tracking with no code that looks like tracking. The two web
    /// importers used exactly this until the private-tab change; the ban is what stops it coming back.
    ///
    /// `.default` is the same storage under a different name. `.background(withIdentifier:)` is
    /// necessarily persistent (the whole point is surviving app death) and has no place here.
    private static let forbiddenSessionConfigurations = [
        "URLSession.shared",
        "URLSessionConfiguration.default",
        "URLSessionConfiguration.background"
    ]

    /// Every privacy setting ``ephemeralSessionFactoryFile`` must still name in CODE (comment lines are
    /// stripped before matching, so documenting a setting is not the same as setting it).
    ///
    /// Some of these are redundant under `.ephemeral` — that is precisely why they are asserted.
    /// A privacy guarantee that relies on the reader knowing what `.ephemeral` implies is one line
    /// away from silently regressing when someone swaps the base configuration; each knob is set
    /// explicitly so the guarantee survives that edit, and this list is what makes deleting one a
    /// failing test rather than a diff nobody questions.
    ///
    /// The eighth entry, `timeoutIntervalForResource`, is the one that is NOT a privacy knob — it is
    /// the whole-transfer ceiling (2026-08-18). It is pinned here because it lives in the same
    /// factory and is equally easy to delete without anyone questioning the diff; the *value* is
    /// pinned separately by `ephemeralSessionBoundsWholeTransferNotJustIdleTime`, since a name-only
    /// check would happily accept a regression to the 7-day platform default.
    private static let requiredEphemeralSessionSettings = [
        "URLSessionConfiguration.ephemeral",             // the base: nothing on disk
        "httpCookieAcceptPolicy",                        // .never — refuse Set-Cookie outright
        "httpCookieStorage",                             // nil — not even an in-memory jar
        "httpShouldSetCookies",                          // false — never attach a cookie outbound
        "urlCache",                                      // nil — no ETag/Last-Modified replay
        "requestCachePolicy",                            // reload-ignoring — belt to that brace
        "reloadIgnoringLocalAndRemoteCacheData",
        "urlCredentialStorage",                          // nil — no silent auth replay
        "timeoutIntervalForResource"                     // whole-transfer ceiling; the callers' 15 s is idle-only
    ]

    // MARK: - Web view / in-app browser surface

    /// WebKit markers. A `WKWebView` carries its own cookie/localStorage/IndexedDB jar which, by
    /// default, is `WKWebsiteDataStore.default()` — persistent on disk and shared between every web
    /// view in the app. There are none today; the rule below is written so that the first one to
    /// appear has to be non-persistent.
    private static let webViewMarkers = [
        "WKWebView", "WKWebViewConfiguration", "WKProcessPool", "WKHTTPCookieStore"
    ]

    /// The call that makes a web view's data store amnesiac — the WebKit equivalent of
    /// `URLSessionConfiguration.ephemeral`.
    private static let nonPersistentDataStoreMarker = "WKWebsiteDataStore.nonPersistent"

    /// Out-of-process in-app browsers. These are NOT WebKit views the app configures: `SFSafariViewController`
    /// runs in Safari's own process against Safari's own storage, which the app cannot read, cannot
    /// write, and — importantly — cannot make ephemeral (there is no public API for it). So the rule
    /// here is not "configure it privately", it is "there is exactly one of these and we know where".
    private static let inAppBrowserMarkers = ["SFSafariViewController", "ASWebAuthenticationSession"]

    /// The one shipping file that may present an out-of-process browser: the product-import review
    /// sheet's "view source page" affordance, which opens the page the user is already looking at.
    /// Pinned in BOTH directions — a second one is a review moment, and losing this one means the
    /// scan broke rather than the code got cleaner.
    private static let permittedInAppBrowserFiles: Set<String> = [
        "FoodView.swift"  // FoodProductReviewSheet -> SafariView(url: preview.sourceURL)
    ]

    /// The privacy manifests that must exist and must keep declaring zero tracking. Pinned by path: a
    /// manifest that is deleted or renamed is a HARD failure, not a silently smaller scan.
    ///
    /// Not `private`: `PowerOfTenBoundaryTests.everyAppTargetIsInTheListsOfItsBundleFiles()` requires one
    /// for every `App/` target.
    static let privacyManifestPaths = [
        "App/Fernlet/PrivacyInfo.xcprivacy",
        "App/FernletShareExtension/PrivacyInfo.xcprivacy",
        "App/FernletWidgets/PrivacyInfo.xcprivacy",
        "App/FernletMessagesExtension/PrivacyInfo.xcprivacy",
        "App/FernletFoodDownloader/PrivacyInfo.xcprivacy",
        "App/FernletWatch/PrivacyInfo.xcprivacy",
        "App/FernletWatchWidgets/PrivacyInfo.xcprivacy"
    ]

    /// Declared-purpose values that mean "this data feeds advertising or developer-side measurement".
    /// A collected data type carrying any of these contradicts the guarantee even when
    /// `NSPrivacyCollectedDataTypeTracking` is false, because tracking-as-Apple-defines-it (linking
    /// across apps/sites) is narrower than what this wall forbids.
    private static let bannedCollectedDataPurposes: Set<String> = [
        "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
        "NSPrivacyCollectedDataTypePurposeDeveloperAdvertising",
        "NSPrivacyCollectedDataTypePurposeAnalytics"
    ]

    /// The two iCloud containers the app may use, both in the user's own Apple Account: Fernlet's, and the
    /// households' (2026-12-11). A different identifier would mean sync had been repointed at somebody
    /// else's CloudKit container.
    private static let allowedICloudContainers: Set<String> = ["iCloud.MBO.Fernlet", "iCloud.MBO.Fernlet.Household"]

    // MARK: - Enforcement

    /// No advertising, attribution, analytics, or crash-telemetry SDK is imported anywhere, and no
    /// tracking-identifier symbol is named anywhere.
    ///
    /// This is the check a well-meaning "let's add Firebase to see what's crashing" commit must fail.
    /// Scans EVERY Swift file in every target (including tests), skipping only this file — which names
    /// every banned token as data and would otherwise indict itself.
    @Test func noAdvertisingOrTrackingSDKIsReferencedAnywhere() throws {
        let repoRoot = Self.repoRoot()
        let selfName = URL(fileURLWithPath: #filePath).lastPathComponent

        var scanned = 0
        for root in Self.allSwiftRoots {
            var scannedInRoot = 0
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                guard url.lastPathComponent != selfName else { continue }
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                scannedInRoot += 1

                let sdks = Self.bannedSDKs(in: source)
                #expect(
                    sdks.isEmpty,
                    "\(url.lastPathComponent) imports tracking/analytics SDK(s) \(sdks). Fernlet sends no user data to the developer or any third party — see Docs/No-Tracking-Wall.md."
                )

                let symbols = Self.bannedSymbols(in: source)
                #expect(
                    symbols.isEmpty,
                    "\(url.lastPathComponent) names tracking symbol(s) \(symbols). Advertising identifiers and the ATT prompt are forbidden — see Docs/No-Tracking-Wall.md."
                )
            }
            // Per-root floor: one broken root must not be masked by the other roots still finding files.
            #expect(scannedInRoot > 0, "Scanned zero Swift files under '\(root)' — the root moved and the no-tracking scan is silently narrower.")
        }
        #expect(
            scanned >= Self.minimumSwiftFilesScanned,
            "Scanned only \(scanned) Swift files (floor \(Self.minimumSwiftFilesScanned)) — discovery is broken; the wall would pass vacuously."
        )
    }

    /// The project depends on no package outside ``allowedPackageURLs``, in both manifests.
    ///
    /// The banned-name list catches SDKs someone thought to enumerate; this catches the rest. Adding
    /// ANY package — to `FernletKit/Package.swift` or as an `XCRemoteSwiftPackageReference` in the
    /// pbxproj — fails until it is deliberately allowlisted here, which is the review moment.
    @Test func packageDependenciesAreExactlyTheAllowedPackages() throws {
        let repoRoot = Self.repoRoot()
        for relativePath in ["FernletKit/Package.swift", "App/Fernlet.xcodeproj/project.pbxproj"] {
            let url = repoRoot.appendingPathComponent(relativePath)
            guard let manifest = try? String(contentsOf: url, encoding: .utf8) else {
                Issue.record("Could not read \(relativePath) — renamed or moved? The dependency allowlist is unenforced.")
                continue
            }

            let declared = Self.declaredPackageURLs(in: manifest)
            #expect(
                !declared.isEmpty,
                "Found zero package URLs in \(relativePath) — the parser or the file changed shape; the dependency allowlist is passing vacuously."
            )
            let unexpected = declared.subtracting(Self.allowedPackageURLs).sorted()
            #expect(
                unexpected.isEmpty,
                "\(relativePath) declares package dependencies \(unexpected) outside the allowlist. A new dependency needs a deliberate entry + a line in Docs/No-Tracking-Wall.md."
            )

            // Belt-and-braces: a banned SDK could also arrive as a product/target reference (e.g. a
            // `packageProductDependencies` entry) with no URL of its own.
            let named = Self.bannedSDKModules.filter { Self.namesSymbol(manifest, $0) }
            #expect(named.isEmpty, "\(relativePath) names tracking/analytics SDK product(s) \(named).")
            let symbols = Self.bannedSymbols(in: manifest)
            #expect(symbols.isEmpty, "\(relativePath) names tracking symbol(s) \(symbols).")
        }
    }

    /// The set of hardcoded network destinations in shipping code is EXACTLY the reviewed allowlist.
    ///
    /// Both directions are asserted for different reasons. An UNEXPECTED host is the wall breach: a new
    /// endpoint — most of all a developer-operated one — cannot land without someone writing it down
    /// and saying why. A STALE allowlist entry is hygiene: it means the wall is claiming to permit
    /// something the code no longer does, and the list must shrink so it keeps describing reality.
    ///
    /// User-supplied URLs are NOT destinations in this sense and do not appear here: the recipe and
    /// product importers fetch whatever URL the user pasted or shared, which is the feature working.
    /// ``hardcodedHosts(in:)`` sees a literal host only, so `URL(string: "https://\(userText)")` and
    /// `URL(string: pastedString)` contribute nothing — see
    /// ``hostExtractorSeparatesHardcodedDestinationsFromUserSuppliedURLs()``.
    @Test func hardcodedNetworkDestinationsAreExactlyTheAllowlist() throws {
        let repoRoot = Self.repoRoot()

        var found: [String: [String]] = [:]   // host -> the file names that hardcode it (failure evidence)
        var scanned = 0
        for root in Self.shippingSwiftRoots {
            var scannedInRoot = 0
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                scannedInRoot += 1
                for host in Self.hardcodedHosts(in: source) {
                    found[host, default: []].append(url.lastPathComponent)
                }
            }
            #expect(scannedInRoot > 0, "Scanned zero Swift files under '\(root)' — the destination allowlist is silently narrower.")
        }
        #expect(
            scanned >= Self.minimumShippingFilesScanned,
            "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken."
        )
        // Discovery must find the allowlisted hosts it is supposed to find; an empty result would mean
        // the extractor stopped working and every future endpoint would sail through.
        #expect(!found.isEmpty, "Found zero hardcoded hosts in shipping code — the host extractor is broken, not the code clean.")

        let allowed = Set(Self.permittedDestinations.map(\.host))
        let unexpected = Set(found.keys).subtracting(allowed).sorted()
        let evidence = unexpected
            .map { host in host + " (in " + (found[host] ?? []).sorted().joined(separator: ", ") + ")" }
            .joined(separator: "; ")
        #expect(
            unexpected.isEmpty,
            "Unallowlisted network destination(s): \(evidence). Fernlet talks to a fixed, reviewed set of hosts. To add one, add a PermittedDestination with a reason here AND a row in Docs/No-Tracking-Wall.md, in the same commit."
        )

        let stale = allowed.subtracting(Set(found.keys)).sorted()
        #expect(
            stale.isEmpty,
            "Allowlisted destination(s) \(stale) no longer appear in shipping code — remove them here and in Docs/No-Tracking-Wall.md so the allowlist keeps describing reality."
        )
    }

    /// A raw HTTP client may exist only in the pinned fetchers (the two web importers, the Open
    /// Food Facts client, the live-planes client, the Instagram / TikTok post client and the map store client) and the
    /// session factory they share, and each of those files may hardcode exactly its own hosts: the
    /// DuckDuckGo search endpoint and its redirect base in the product importer,
    /// `world.openfoodfacts.org` in the Open Food Facts client, `api.adsb.lol` in the live-planes
    /// client, `www.instagram.com` (the embed page) in the post client, `maps.fernlet.com` in the map store
    /// client, and none in the others.
    ///
    /// The host allowlist alone can be evaded by assembling a hostname at runtime; this cannot. A new
    /// `URLSession` anywhere else in shipping code — a "telemetry uploader", a "config fetcher" — fails
    /// here regardless of how its URL is built.
    ///
    /// This test governs WHERE a client may live. ``everyOutboundFetchUsesTheEphemeralPrivateTabSession()``
    /// governs HOW it must fetch; neither implies the other.
    @Test func onlyThePinnedWebImportersMayHoldAnHTTPClient() throws {
        let repoRoot = Self.repoRoot()

        var clients: Set<String> = []
        var hostsByClient: [String: Set<String>] = [:]
        var scanned = 0
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                guard Self.namesHTTPClientAPI(in: source) else { continue }
                clients.insert(url.lastPathComponent)
                hostsByClient[url.lastPathComponent, default: []].formUnion(Self.hardcodedHosts(in: source))
            }
        }
        #expect(scanned >= Self.minimumShippingFilesScanned, "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken.")

        let unexpected = clients.subtracting(Self.permittedHTTPClientFiles).sorted()
        #expect(
            unexpected.isEmpty,
            "\(unexpected) hold(s) a raw HTTP client. Outbound HTTP lives in exactly \(Self.permittedHTTPClientFiles.sorted()) — see Docs/No-Tracking-Wall.md."
        )
        let missing = Self.permittedHTTPClientFiles.subtracting(clients).sorted()
        #expect(
            missing.isEmpty,
            "Pinned HTTP-client file(s) \(missing) no longer match the client markers — renamed/moved, or the markers went stale. Coverage dropped."
        )

        #expect(
            Set(Self.expectedHostsPerClientFile.keys) == Self.permittedHTTPClientFiles,
            "expectedHostsPerClientFile covers \(Self.expectedHostsPerClientFile.keys.sorted()), but the permitted HTTP-client files are \(Self.permittedHTTPClientFiles.sorted()) — every pinned client needs its exact host set."
        )
        for file in Self.permittedHTTPClientFiles.sorted() {
            let found = hostsByClient[file, default: []]
            let expected = Self.expectedHostsPerClientFile[file, default: []]
            #expect(
                found == expected,
                "\(file) hardcodes \(found.sorted()), expected exactly \(expected.sorted()). A client's destinations are pinned per file — adding one is a new PermittedDestination AND an entry here AND a row in Docs/No-Tracking-Wall.md §3, in the same commit."
            )
        }
    }

    /// Network.framework's local-link API lives in exactly the pinned files (the DEBUG feasibility
    /// probe, since ProximityKit's three radios left with it at plan step A1.3), and nowhere else.
    ///
    /// The second marker family, and the reason it is a family of its own: TN3213 renamed the API
    /// this repo's peer-to-peer mesh is being migrated onto, so `NetworkConnection` /
    /// `NetworkListener` / `NetworkBrowser` passed through a wall that only knew the old
    /// `NWConnection` / `NWBrowser` spellings. Appending them to ``httpClientMarkers`` would have
    /// closed the hole and opened a worse one — that list's permit set is the three internet-egress
    /// files, so a ProximityKit transport permitted there would have been permitted a `URLSession`
    /// in the same breath.
    ///
    /// Pinned in BOTH directions, for the two different failure modes: a NEW file naming this API is
    /// a new local-network capability and a review moment; a MISSING one means the scan stopped
    /// working, not that the code got cleaner.
    ///
    /// What this does not claim: that these files cannot reach the internet *at all*. That is
    /// argued in Docs/No-Tracking-Wall.md §4c from what the code does — Bonjour advertise/browse over
    /// QUIC with `prohibitedInterfaceTypes = [.cellular]` and no host anywhere in the source — and
    /// enforced from the other side by ``hardcodedNetworkDestinationsAreExactlyTheAllowlist()``,
    /// which would catch a host literal appearing in either of them.
    @Test func onlyThePinnedMeshTransportsMayHoldALocalLinkNetworkAPI() throws {
        let repoRoot = Self.repoRoot()
        let selfName = URL(fileURLWithPath: #filePath).lastPathComponent

        var holders: Set<String> = []
        var scanned = 0
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                guard url.lastPathComponent != selfName else { continue }
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                guard Self.namesLocalLinkAPI(in: source) else { continue }
                holders.insert(url.lastPathComponent)
            }
        }
        #expect(
            scanned >= Self.minimumShippingFilesScanned,
            "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken; the local-link rule would pass vacuously."
        )

        let unexpected = holders.subtracting(Self.permittedLocalLinkFiles).sorted()
        #expect(
            unexpected.isEmpty,
            "\(unexpected) name(s) a local-link Network.framework API. That surface lives in exactly \(Self.permittedLocalLinkFiles.sorted()) — the DEBUG probe; ProximityKit's radios are its own repository's. A new one needs an entry here AND a row in Docs/No-Tracking-Wall.md §4c, in the same commit."
        )
        let missing = Self.permittedLocalLinkFiles.subtracting(holders).sorted()
        #expect(
            missing.isEmpty,
            "Pinned local-link file(s) \(missing) no longer match the markers — renamed/moved, or the markers went stale. Coverage dropped."
        )
    }

    /// Apple Maps' points-of-interest requests, each a reviewed purpose (Docs/No-Tracking-Wall.md §4a, "Apple Maps
    /// (MapKit)"): the requests a file may make, with why. MapKit reaches Apple through the system framework with no
    /// host in our source, so the destination allowlist cannot see it; this pins how many place lookups exist and
    /// where, so a new one is a review moment like a new host.
    private static let permittedAppleMapsPlaceRequests: [String: (count: Int, reasons: [String])] = [
        "AppleMutedBaseMap.swift": (2, [
            // ApplePlaceLookup: the stop and solo-photo lookup, within 300 m, in the foreground.
            "Where you've been's stops and a solo photo's place: Apple's points of interest round where the person stands",
            // AppleNearbyFinder (owner 2026-11-15): the drive-end lookup, within 150 m, widened (owner 2026-11-27, N1-B
            // and N7-A) from the hotel kind to hotels, restaurants and gyms, only the kinds whose switch is on, in the
            // same one request; and, through the same request (2026-11-20), a tapped subway hop's stations, within
            // 400 m of each end.
            "When a drive ends: hotels, restaurants and gyms within 150 m of where it ended, for the arrival offers; only the point and the kind go"
        ])
    ]

    /// `MKLocalPointsOfInterestRequest` appears exactly where ``permittedAppleMapsPlaceRequests`` says, as many times.
    @Test func appleMapsPlaceLookupsAreExactlyTheReviewedOnes() throws {
        let repoRoot = Self.repoRoot()
        var found: [String: Int] = [:]
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                let calls = source.split(separator: "\n")
                    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                    .reduce(0) { $0 + $1.components(separatedBy: "MKLocalPointsOfInterestRequest(").count - 1 }
                if calls > 0 { found[url.lastPathComponent] = calls }
            }
        }
        let expected = Self.permittedAppleMapsPlaceRequests.mapValues(\.count)
        #expect(found == expected,
                "Apple Maps place lookups \(found) differ from the reviewed \(expected). A new lookup needs an entry here AND a line in Docs/No-Tracking-Wall.md §4a and the privacy policy, in the same commit.")
        for (file, entry) in Self.permittedAppleMapsPlaceRequests {
            #expect(entry.reasons.count == entry.count, "\(file): one reason per lookup")
        }
    }

    /// Apple Maps' search by typed words (Docs/No-Tracking-Wall.md §4a, "Apple Maps (MapKit)", item 8; owner's pick 1,
    /// 2027-01-01): the one request that sends Apple something the person typed, so it is pinned apart from the
    /// points-of-interest lookups. Where it may be made, how often, and why.
    private static let permittedAppleMapsSearches: [String: (count: Int, reasons: [String])] = [
        "AppleMutedBaseMap.swift": (1, [
            // ApplePlaceSearch: Settings › Home map › Offline maps › Add a place, on Return in its search field.
            "Add a place: the words the person typed and submitted, with the area that screen's map shows; nothing of the answer is kept"
        ])
    ]

    /// `MKLocalSearch.Request(` appears exactly where ``permittedAppleMapsSearches`` says, as many times, and no file
    /// reaches Apple's other ways of searching or naming a point (search completions, geocoding).
    @Test func appleMapsSearchesAreExactlyTheReviewedOnes() throws {
        let repoRoot = Self.repoRoot()
        var found: [String: Int] = [:], others: Set<String> = []
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                let code = source.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                let calls = code.reduce(0) { $0 + $1.components(separatedBy: "MKLocalSearch.Request(").count - 1 }
                if calls > 0 { found[url.lastPathComponent] = calls }
                // Bounded: the four spellings.
                for spelling in ["MKLocalSearchCompleter", "MKGeocodingRequest", "MKReverseGeocodingRequest", "CLGeocoder"]
                where code.contains(where: { $0.contains(spelling) }) {
                    others.insert("\(url.lastPathComponent): \(spelling)")
                }
            }
        }
        let expected = Self.permittedAppleMapsSearches.mapValues(\.count)
        #expect(found == expected,
                "Apple Maps searches \(found) differ from the reviewed \(expected). A new search needs an entry here AND a line in Docs/No-Tracking-Wall.md §4a and the privacy policy, in the same commit.")
        #expect(others.isEmpty, "\(others.sorted()): search completions send every keystroke to Apple, and geocoding sends it a point to name. Neither has a reviewed use.")
        for (file, entry) in Self.permittedAppleMapsSearches {
            #expect(entry.reasons.count == entry.count, "\(file): one reason per search")
        }
    }

    // MARK: - Shared iCloud, subscriptions and pushes (households)

    /// The one file that speaks CloudKit for households: sharing a zone, joining one, hearing of changes,
    /// and the account's own record id (Docs/No-Tracking-Wall.md §4a, the shared-database row).
    private static let householdCloudFile = "HouseholdCloudKitDatabase.swift"

    /// The one file that reads a CloudKit push, and only to tell whether it is the household's.
    private static let householdPushFile = "HouseholdPush.swift"

    /// Spellings that appear in exactly one shipping file each: the file, and what the spelling reaches.
    /// Matched as plain substrings of code (so `CKShare` also sees `CKShareMetadata`), pinned in BOTH
    /// directions like the rest of this wall. iCloud has no host in our source, so the destination
    /// allowlist cannot see a share or a subscription; this does.
    private static let spellingsInOneFile: [String: (file: String, reaches: String)] = [
        "sharedCloudDatabase": (householdCloudFile, "what other accounts share with this one"),
        "CKShare": (householdCloudFile, "letting another account read a zone of one's own"),
        "shareMetadata(for": (householdCloudFile, "where a share's link leads, looked at before it is joined"),
        "container.accept(": (householdCloudFile, "joining somebody else's share"),
        "shareParticipants(for": (householdCloudFile, "finding a person by the record id Apple made for them in this app"),
        "userRecordID": (householdCloudFile, "the record id of this account, or of somebody on a share"),
        "CKDatabaseSubscription": (householdCloudFile, "hearing that something shared changed"),
        "CKRecordZoneSubscription": (householdCloudFile, "hearing that a zone of one's own changed"),
        "modifySubscriptions(": (householdCloudFile, "saving and removing subscriptions"),
        "NotificationInfo": (householdCloudFile, "what a subscription's push may say"),
        "CKNotification": (householdPushFile, "reading a push as CloudKit's"),
        "CKDatabaseNotification": (householdPushFile, "reading which database changed"),
        "CKRecordZoneNotification": (householdPushFile, "reading which zone changed")
    ]

    /// Spellings no shipping file may hold, with why. The first group is the same reach by another name;
    /// the rest is reach nobody has reviewed.
    private static let spellingsNowhere: [String: String] = [
        // Other ways to say what the one file says.
        "CKFetchShareMetadataOperation": "a second way to open a share's link",
        "CKAcceptSharesOperation": "a second way to join a share",
        "CKFetchShareParticipantsOperation": "a second way to look people up",
        "fetchShareParticipant": "a second way to look people up",
        "fetchShareMetadata": "a second way to open a share's link",
        "CKModifySubscriptionsOperation": "a second way to save a subscription",
        "CKQuerySubscription": "a subscription whose push may carry record fields",
        "CKQueryNotification": "reading record fields from a push",
        "fetchUserRecordID": "a second way to this account's record id",
        "CKSyncEngine": "an engine that subscribes and fetches by itself",
        // The system's own sharing screens and links: they show and send who somebody is.
        "UICloudSharingController": "Apple's sharing screen",
        "CKSystemSharingUIObserver": "Apple's sharing screen",
        "userDidAcceptCloudKitShare": "a share link handed over by the system, outside a hangout",
        "SystemFieldKey": "a title, picture or type on a share, which everyone on it would see",
        "allowsAccessRequests": "requests to be let in, which show the asker's account",
        "oneTimeURL": "one-time links, which need an entitlement that shows owner details",
        // Finding people by who they are.
        "isDiscoverable": "whether other people can find this account",
        "userDiscoverability": "whether other people can find this account",
        "requestApplicationPermission": "asking to be found by other people",
        "discoverUserIdentity": "finding an account by address, number or id",
        "discoverAllIdentities": "finding the accounts of everyone in Contacts",
        "CKDiscover": "finding accounts by address, number, id or in Contacts",
        "lookupInfo": "the address or number an account was found by",
        // Pushes. CloudKit's are APNs', and the device token is never ours to read. The last two stay
        // banned with households switched on (2026-12-17): the app delegate's method would need a wall of its own,
        // and until then iOS must not hand Fernlet the mirror's pushes (a method that exists is called for every one).
        "didRegisterForRemoteNotificationsWithDeviceToken": "the device token",
        "didFailToRegisterForRemoteNotifications": "registering for pushes",
        "unregisterForRemoteNotifications": "ending the pushes the mirror relies on",
        "registerForRemoteNotifications": "registering for pushes (not before household step 2e)",
        "didReceiveRemoteNotification": "being handed pushes (not before household step 2e)"
    ]

    /// Everything a subscription may put on the push CloudKit writes for it. All of it but
    /// `shouldSendContentAvailable` makes the push visible, loud, or a carrier of record fields.
    private static let notificationProperties: Set<String> = [
        "alertBody", "alertLocalizationKey", "alertLocalizationArgs", "title", "titleLocalizationKey",
        "titleLocalizationArgs", "subtitle", "subtitleLocalizationKey", "subtitleLocalizationArgs",
        "alertActionLocalizationKey", "alertLaunchImage", "soundName", "desiredKeys", "shouldBadge",
        "shouldSendContentAvailable", "shouldSendMutableContent", "category", "collapseIDKey"
    ]

    /// What CloudKit can tell about a person besides the record id Apple made for them in this app. Matched
    /// without regard to case, in the household's own files only.
    private static let identitySpellings = [
        "lookupInfo", "nameComponents", "emailAddress", "phoneNumber", "contactIdentifier",
        "hasiCloudAccount", "PersonNameComponents"
    ]

    /// Where the household's files are; each is named `Household…`.
    private static let householdRoots = [
        "FernletKit/Sources/CloudKitSync", "FernletKit/Sources/FernletHousehold", "FernletKit/Sources/FernletDomainModel"
    ]

    /// Floor for the household-file scan (46 at the time of writing).
    private static let minimumHouseholdFilesScanned = 35

    /// Each of CloudKit's sharing, subscription and account-id calls, and the reading of a CloudKit push,
    /// lives in exactly one shipping file.
    ///
    /// Why it is pinned: a share is the first thing in this app that lets another iCloud account read a zone
    /// of the person's own, and a subscription is the first push the app asks for itself. Neither names a
    /// host, so no other rule of this wall sees them. With one file each, what Apple is told and what is read
    /// off somebody's account can be read in one place.
    @Test func sharedICloudAndItsPushesAreEachSpokenInOneFile() throws {
        let repoRoot = Self.repoRoot()
        var found: [String: Set<String>] = [:]
        var scanned = 0
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                for spelling in Self.spellings(Set(Self.spellingsInOneFile.keys), in: source) {
                    found[spelling, default: []].insert(url.lastPathComponent)
                }
            }
        }
        #expect(scanned >= Self.minimumShippingFilesScanned, "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken.")
        for (spelling, entry) in Self.spellingsInOneFile.sorted(by: { $0.key < $1.key }) {
            #expect(
                found[spelling, default: []] == [entry.file],
                "\(spelling) (\(entry.reaches)) is in \(found[spelling, default: []].sorted()), expected exactly \(entry.file). A second file is a new way to reach other people's iCloud, or to hear from it: it needs a line here AND in Docs/No-Tracking-Wall.md §4a, in the same commit. None at all means the spelling moved and this pin sees nothing."
            )
        }
    }

    /// No other door to the same things exists: another spelling of a sharing call, the system's sharing
    /// screens, finding people by who they are, a push the app registers for or is handed.
    @Test func noOtherWayToShareIdentifyOrBeNotifiedExists() throws {
        let repoRoot = Self.repoRoot()
        var offenders: [String] = []
        var scanned = 0
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                offenders += Self.spellings(Set(Self.spellingsNowhere.keys), in: source)
                    .map { "\(url.lastPathComponent): \($0) (\(Self.spellingsNowhere[$0] ?? ""))" }
            }
        }
        #expect(scanned >= Self.minimumShippingFilesScanned, "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken.")
        #expect(
            offenders.isEmpty,
            "\(offenders.sorted()). Household step 2e moves the two push spellings here, with its own wall on the handler's file; the rest have no reviewed use. See Docs/No-Tracking-Wall.md §4a and §6."
        )
    }

    /// A subscription of ours makes a silent push with nothing in it.
    ///
    /// With `shouldSendContentAvailable` alone CloudKit writes a push that shows nothing, plays nothing and
    /// holds no field of any record: the container, the subscription's id, and which database or zone.
    @Test func aSubscriptionOfOursIsSilentAndCarriesNothing() throws {
        let repoRoot = Self.repoRoot()
        var makers: [String] = []
        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let source = try String(contentsOf: url, encoding: .utf8)
                guard !Self.spellings(["NotificationInfo("], in: source).isEmpty else { continue }
                makers.append(url.lastPathComponent)
                #expect(Self.notificationPropertiesSet(in: source) == ["shouldSendContentAvailable"], "\(url.lastPathComponent) sets \(Self.notificationPropertiesSet(in: source).sorted()) on a subscription's push. Anything but shouldSendContentAvailable makes it visible, loud, or a carrier of record fields.")
                #expect(!Self.makesANotificationWithContent(source), "\(url.lastPathComponent) makes a subscription's push with content in its initialiser")
            }
        }
        #expect(makers == [Self.householdCloudFile], "\(makers) make(s) a subscription's push, expected exactly \(Self.householdCloudFile)")
    }

    /// Of the people on a share, the household's files read the record id Apple made for them in this app:
    /// never a name, an address or a number.
    @Test func householdFilesReadNobodysNameOrAddress() throws {
        let repoRoot = Self.repoRoot()
        var scanned = 0
        for root in Self.householdRoots {
            var scannedInRoot = 0
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) where url.lastPathComponent.hasPrefix("Household") {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                scannedInRoot += 1
                #expect(Self.identitiesRead(in: source).isEmpty, "\(url.lastPathComponent) reads \(Self.identitiesRead(in: source)) of somebody. Only `userRecordID` may be read of a person on a share.")
            }
            #expect(scannedInRoot > 0, "Scanned no household file under '\(root)' — the identity rule is silently narrower.")
        }
        #expect(scanned >= Self.minimumHouseholdFilesScanned, "Scanned only \(scanned) household files (floor \(Self.minimumHouseholdFilesScanned)) — discovery is broken.")
        // The rule sees the one file that has identities in its hands.
        let cloud = try RepoRoot.source("FernletKit/Sources/CloudKitSync/\(Self.householdCloudFile)")
        #expect(Self.identityMembers(in: cloud) == ["userRecordID"], "the scan no longer sees what is read off a person on a share")
    }

    /// The two network permit sets share no file, and the two marker families share no marker.
    ///
    /// The invariant that makes two families worth having. If one file were on both lists it would
    /// hold both permissions, and the whole point of splitting them is that a mesh transport must
    /// never inherit permission to open an HTTP client — nor a web importer permission to open a
    /// listener on the local network.
    @Test func theTwoNetworkPermitSetsAreDisjoint() {
        let sharedFiles = Self.permittedHTTPClientFiles.intersection(Self.permittedLocalLinkFiles)
        #expect(
            sharedFiles.isEmpty,
            "\(sharedFiles.sorted()) hold(s) BOTH the HTTP-client and the local-link permission. Each permit set exists to grant exactly one capability; a file on both lists has silently been granted the other."
        )
        let sharedMarkers = Set(Self.httpClientMarkers).intersection(Set(Self.localLinkMarkers))
        #expect(
            sharedMarkers.isEmpty,
            "Marker(s) \(sharedMarkers.sorted()) are on both families' lists, so a file permitted by one is judged by the other's rule too. Keep the legacy NWConnection/NWBrowser spellings on the HTTP list only."
        )
    }

    /// Every outbound fetch in shipping code goes through the shared ephemeral "private tab" session:
    /// no cookie jar, no URL cache, no credential store, nothing that survives one request to be read
    /// back on the next.
    ///
    /// Four independent assertions, because each one alone has an obvious way around it:
    /// 1. **No process-wide session anywhere.** `URLSession.shared`, `URLSessionConfiguration.default`,
    ///    and `.background` are banned in ALL shipping code — not just the pinned files — because the
    ///    ban has to hold for whatever file holds the *next* fetch.
    /// 2. **Exactly one file constructs a session, and it uses `.ephemeral`.** Otherwise rule 1 is
    ///    trivially satisfied by `URLSession(configuration: someConfigVariable)`.
    /// 3. **The factory still sets every privacy knob.** Otherwise `.ephemeral` alone would pass while
    ///    quietly keeping an in-memory cookie jar and credential store for the process lifetime.
    /// 4. **Every pinned fetcher actually references the factory** (both web importers and the Open
    ///    Food Facts client). Otherwise deleting the call site and
    ///    reverting to `URLSession.shared` would fail rule 1 — but deleting the fetch and reintroducing
    ///    it as, say, an `NWConnection` would not, and coverage would silently drop to zero.
    ///
    /// What this deliberately does NOT check: timeouts, `User-Agent`, `Accept`, redirect delegates,
    /// content-type checks, and body caps. Those differ between the fetchers on purpose (see
    /// Docs/No-Tracking-Wall.md §2a) and flattening them would be a behaviour change dressed as a
    /// privacy rule.
    @Test func everyOutboundFetchUsesTheEphemeralPrivateTabSession() throws {
        let repoRoot = Self.repoRoot()

        var scanned = 0
        var offenders: [String: [String]] = [:]        // banned token -> files naming it
        var sessionConstructors: Set<String> = []      // files calling URLSession(configuration:)
        var ephemeralConstructors: Set<String> = []    // ...of which name .ephemeral
        var factoryReferences: Set<String> = []        // files naming EphemeralWebSession

        for root in Self.shippingSwiftRoots {
            var scannedInRoot = 0
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let code = Self.codeOnly(try String(contentsOf: url, encoding: .utf8))
                let name = url.lastPathComponent
                scanned += 1
                scannedInRoot += 1

                for token in Self.forbiddenSessionConfigurations where Self.namesSymbol(code, token) {
                    offenders[token, default: []].append(name)
                }
                if code.contains("URLSession(configuration:") {
                    sessionConstructors.insert(name)
                    if Self.namesSymbol(code, "URLSessionConfiguration.ephemeral") {
                        ephemeralConstructors.insert(name)
                    }
                }
                if Self.namesSymbol(code, "EphemeralWebSession") {
                    factoryReferences.insert(name)
                }
            }
            #expect(scannedInRoot > 0, "Scanned zero Swift files under '\(root)' — the private-tab scan is silently narrower.")
        }
        #expect(
            scanned >= Self.minimumShippingFilesScanned,
            "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken; the private-tab rule would pass vacuously."
        )

        // 1) No shared/persistent session anywhere in shipping code.
        let evidence = offenders
            .sorted { $0.key < $1.key }
            .map { "\($0.key) (in \($0.value.sorted().joined(separator: ", ")))" }
            .joined(separator: "; ")
        #expect(
            offenders.isEmpty,
            "Persistent/shared URL session(s) in shipping code: \(evidence). Every fetch must go through WebScrapingKit's EphemeralWebSession — URLSession.shared carries the process-wide cookie jar, URL cache, and credential store, which is cross-request tracking by another name. See Docs/No-Tracking-Wall.md §2a."
        )

        // 2) Exactly one file builds a session, and it is the ephemeral factory.
        #expect(
            sessionConstructors == [Self.ephemeralSessionFactoryFile],
            "Files constructing a URLSession are \(sessionConstructors.sorted()), expected exactly [\(Self.ephemeralSessionFactoryFile)]. A session built anywhere else is a session nobody has reviewed the storage policy of."
        )
        #expect(
            ephemeralConstructors == sessionConstructors,
            "\(sessionConstructors.subtracting(ephemeralConstructors).sorted()) construct a URLSession without naming URLSessionConfiguration.ephemeral — the private-tab guarantee starts with the ephemeral base configuration."
        )

        // 3) The factory still sets every knob, in code rather than only in prose.
        let factoryURL = Self.locate(Self.ephemeralSessionFactoryFile, under: Self.shippingSwiftRoots, repoRoot: repoRoot)
        if let factoryURL {
            let factoryCode = Self.codeOnly(try String(contentsOf: factoryURL, encoding: .utf8))
            let missingSettings = Self.requiredEphemeralSessionSettings.filter { !Self.namesSymbol(factoryCode, $0) }
            #expect(
                missingSettings.isEmpty,
                "\(Self.ephemeralSessionFactoryFile) no longer sets \(missingSettings). Each of these is part of the private-tab guarantee — several are redundant under .ephemeral and are set anyway so the guarantee survives a change of base configuration. Removing one needs a deliberate edit here and in Docs/No-Tracking-Wall.md §2a."
            )
        } else {
            Issue.record("Could not find \(Self.ephemeralSessionFactoryFile) under \(Self.shippingSwiftRoots) — the private-browsing session factory was renamed or deleted, and this whole rule is unenforced.")
        }

        // 4) Every pinned fetcher actually routes through it (coverage cannot silently drop to zero).
        let importersMissingFactory = Self.pinnedWebImporterFiles.subtracting(factoryReferences).sorted()
        #expect(
            importersMissingFactory.isEmpty,
            "Pinned web importer(s) \(importersMissingFactory) no longer reference EphemeralWebSession. They fetch the web; they must do it through the private-tab session."
        )
    }

    /// No `WKWebView` exists in shipping code today — and if one ever appears it must use a
    /// non-persistent data store. Out-of-process in-app browsers are pinned to the one file that has
    /// one.
    ///
    /// A `WKWebView` is a second, entirely separate storage jar from `URLSession`'s: its default
    /// `WKWebsiteDataStore.default()` persists cookies, localStorage, and IndexedDB to disk and is
    /// shared by every web view in the app. Making the URL sessions ephemeral while leaving a web view
    /// on the default store would move the tracking channel rather than close it, so the rule is
    /// written now, while the answer is "there are none", instead of after the first one lands.
    ///
    /// `SFSafariViewController` is a different thing and is treated differently on purpose: it runs
    /// out of process against Safari's own storage, which this app can neither read nor make
    /// ephemeral — there is no API. It is the user's browser, opened on a page the user is already
    /// looking at. So the rule for it is locational: exactly one file may present one.
    @Test func noPersistentWebViewExistsAndInAppBrowsersArePinned() throws {
        let repoRoot = Self.repoRoot()

        var scanned = 0
        var webViewFiles: [String: [String]] = [:]   // file -> markers found (failure evidence)
        var browserFiles: Set<String> = []

        for root in Self.shippingSwiftRoots {
            for url in Self.swiftFiles(under: root, repoRoot: repoRoot) {
                let code = Self.codeOnly(try String(contentsOf: url, encoding: .utf8))
                let name = url.lastPathComponent
                scanned += 1

                let webViewHits = Self.webViewMarkers.filter { Self.namesSymbol(code, $0) }
                if !webViewHits.isEmpty {
                    webViewFiles[name] = webViewHits
                    // The forward-compatible half: a web view that DOES opt into a non-persistent
                    // store is not a wall breach, it is the correct way to add one.
                    #expect(
                        Self.namesSymbol(code, Self.nonPersistentDataStoreMarker),
                        "\(name) creates a web view (\(webViewHits)) without \(Self.nonPersistentDataStoreMarker)(). A WKWebView defaults to WKWebsiteDataStore.default() — an on-disk cookie/localStorage jar shared across the app, which is exactly the cross-request state the ephemeral URLSession exists to prevent."
                    )
                }
                if Self.inAppBrowserMarkers.contains(where: { Self.namesSymbol(code, $0) }) {
                    browserFiles.insert(name)
                }
            }
        }
        #expect(
            scanned >= Self.minimumShippingFilesScanned,
            "Scanned only \(scanned) shipping Swift files (floor \(Self.minimumShippingFilesScanned)) — discovery is broken."
        )

        // Today the answer is zero. Asserting that (rather than only the conditional rule above) makes
        // the FIRST web view a deliberate decision, since it must edit this expectation as well.
        #expect(
            webViewFiles.isEmpty,
            "Shipping code now contains WebKit web view(s): \(webViewFiles.keys.sorted()). Fernlet renders no remote web content in-process. If that changes, the view needs \(Self.nonPersistentDataStoreMarker)() AND a row in Docs/No-Tracking-Wall.md §2a explaining what it loads."
        )

        // The out-of-process browser surface is pinned in both directions. The non-empty side is also
        // this scan's floor: an empty result here means the matcher broke, not that the code got
        // cleaner (unlike the web-view scan above, which is legitimately empty).
        #expect(
            browserFiles == Self.permittedInAppBrowserFiles,
            "In-app browser presentation lives in \(browserFiles.sorted()), expected \(Self.permittedInAppBrowserFiles.sorted()). SFSafariViewController hands the user's browsing to Safari's own storage, which this app cannot make ephemeral — so a NEW presentation site is a decision, and a MISSING one means this scan stopped working."
        )
    }

    /// Every `PrivacyInfo.xcprivacy` keeps declaring zero tracking: `NSPrivacyTracking` false, no
    /// tracking domains, and no collected data type flagged for tracking or advertising/analytics.
    ///
    /// The manifest is what Apple publishes on the App Store product page as the privacy label, so a
    /// drift here is a public claim changing without anyone noticing. Manifests are pinned by path, so
    /// deleting one fails rather than shrinking the scan.
    @Test func privacyManifestsDeclareNoTrackingOrAdvertising() throws {
        let repoRoot = Self.repoRoot()
        var checked = 0

        for relativePath in Self.privacyManifestPaths {
            let url = repoRoot.appendingPathComponent(relativePath)
            guard let data = try? Data(contentsOf: url),
                  let manifest = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                Issue.record("Privacy manifest '\(relativePath)' is missing or unreadable — deleted, renamed, or malformed. Every shipping target must declare one.")
                continue
            }
            checked += 1

            #expect(
                manifest["NSPrivacyTracking"] as? Bool == false,
                "\(relativePath): NSPrivacyTracking must be explicitly false — Fernlet does not track."
            )

            let trackingDomains = manifest["NSPrivacyTrackingDomains"] as? [String] ?? []
            #expect(
                trackingDomains.isEmpty,
                "\(relativePath): NSPrivacyTrackingDomains must stay empty, found \(trackingDomains)."
            )

            let collected = manifest["NSPrivacyCollectedDataTypes"] as? [[String: Any]] ?? []
            for entry in collected {
                let type = entry["NSPrivacyCollectedDataType"] as? String ?? "<unnamed>"
                #expect(
                    entry["NSPrivacyCollectedDataTypeTracking"] as? Bool != true,
                    "\(relativePath): collected data type '\(type)' is flagged as used for TRACKING."
                )
                let purposes = Set(entry["NSPrivacyCollectedDataTypePurposes"] as? [String] ?? [])
                let banned = purposes.intersection(Self.bannedCollectedDataPurposes).sorted()
                #expect(
                    banned.isEmpty,
                    "\(relativePath): collected data type '\(type)' declares advertising/analytics purpose(s) \(banned)."
                )
            }
        }

        #expect(
            checked == Self.privacyManifestPaths.count,
            "Read \(checked) of \(Self.privacyManifestPaths.count) privacy manifests — coverage dropped."
        )
    }

    /// No Info.plist or entitlements file asks for tracking permission, declares an attribution
    /// endpoint, or points iCloud at a container other than the user's own.
    ///
    /// The ATT prompt (`NSUserTrackingUsageDescription`) and `SKAdNetworkItems` are plist-only surfaces
    /// the Swift scan cannot see; a repointed `com.apple.developer.icloud-container-identifiers` is how
    /// synced data would end up somewhere other than the user's private CloudKit database.
    @Test func plistFamilyFilesDeclareNoTrackingPermissionOrForeignContainer() throws {
        let repoRoot = Self.repoRoot()

        var scanned = 0
        var sawContainerDeclaration = false
        for root in Self.bundleRoots {
            let rootURL = repoRoot.appendingPathComponent(root)
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate '\(root)' — the plist-family scan is unenforced.")
                continue
            }
            for case let url as URL in enumerator {
                let isPlistFamily = url.pathExtension == "plist"
                    || url.pathExtension == "entitlements"
                    || url.pathExtension == "xcprivacy"
                guard isPlistFamily else { continue }
                scanned += 1

                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    let symbols = Self.bannedSymbols(in: text)
                    #expect(
                        symbols.isEmpty,
                        "\(url.lastPathComponent) declares tracking key(s) \(symbols). Fernlet never shows the ATT prompt and registers no ad network."
                    )
                }

                guard let data = try? Data(contentsOf: url),
                      let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                      let containers = plist["com.apple.developer.icloud-container-identifiers"] as? [String] else {
                    continue
                }
                sawContainerDeclaration = true
                let foreign = Set(containers).subtracting(Self.allowedICloudContainers).sorted()
                #expect(
                    foreign.isEmpty,
                    "\(url.lastPathComponent) declares iCloud container(s) \(foreign). Sync goes to the user's own Apple container only."
                )
            }
        }

        #expect(
            scanned >= Self.minimumPlistFamilyFilesScanned,
            "Scanned only \(scanned) plist-family files (floor \(Self.minimumPlistFamilyFilesScanned)) — discovery is broken."
        )
        #expect(
            sawContainerDeclaration,
            "No entitlements file declared an iCloud container — the container pin matched nothing and is passing vacuously."
        )
    }

    /// The Bonjour service types of radios that no longer exist are gone from the app's plist, and
    /// the five live QUIC ones are still declared.
    ///
    /// `NSBonjourServices` is a **public claim about what this app does on the local network** — it
    /// is what the OS shows behind the Local Network prompt and what §4c's table is written
    /// against — so a type nothing advertises is an overclaim, not dead weight. P9 items 2 and 3
    /// moved presence to `_fernlet-near2._udp` and recipe share to `_fernlet-recipe2._udp`; the
    /// four MC types they left behind are retired here (P9 item 4's `[SPLIT: NOW]` half).
    ///
    /// Pinned in BOTH directions, because the failure mode that actually ships is a deleted line,
    /// not a surviving one: a plist that lost every entry would satisfy the absence half alone, and
    /// a missing service type kills discovery silently on device — no log, no observable state.
    ///
    /// `_fernlet-friend._tcp` / `._udp` were in the **live** set through the flip (the fix round's
    /// F1; a DEBUG bisect launch still browsed them) and moved to ``retiredBonjourServiceTypes`` in
    /// the deletion round (2026-09-22), in the same commit that removed `MeshMultipeerSession.swift`
    /// and the plist entries — the rule this docstring had carried since the cutover, kept to the
    /// letter. The live set is now the QUIC types and nothing else (a fourth, `_fernlet-workout._udp`, since
    /// finished workouts nearby, 2026-12-12, retired on 2026-12-17 when workouts moved onto the recipe radio and
    /// now in ``retiredBonjourServiceTypes``, and `_fernlet-catchup._udp`, with a household's phones
    /// catching up nearby, step 3a, 2026-12-13, whose radio nothing starts yet, and `_fernlet-trainee._udp`, meeting a coach's
    /// device, 2026-12-26, whose radio starts only behind `CoachMeetingFeature`); deleting one of those is
    /// exactly the silent death this cell's presence half exists to catch — no log, no observable
    /// state, no other test.
    ///
    /// `_fernlet-coach._tcp` / `._udp` are ``heldBonjourServiceTypes``: declared, recorded in §4c,
    /// backed by no radio. No code names the `fernlet-coach` type at all: `PeerTransport`'s discovery
    /// doors take no service type (the shared radio sessions own discovery, on their namespace's
    /// types), the coordinator's trainer mode is reached only from `TrainerProximityService`, which
    /// exists only under `Tests/`, and the coach channel's own type arrives with its radio profile.
    /// So they are NOT live (pinning them would assert an advertiser this app does not have) and NOT
    /// pinned present (deleting an overclaim is legitimate cleanup, and plan §18 decision 4 is the
    /// owner's). The held set's one job is the partition below: a declared type in none of the three
    /// sets is a local-network radio nobody reviewed.
    @Test func theRetiredRadiosBonjourTypesAreGoneFromThePlist() throws {
        let declared = try Self.declaredBonjourServiceTypes()
        guard !declared.isEmpty else {
            Issue.record("App/Fernlet/Info.plist declared no NSBonjourServices at all — the scan is broken, not the plist clean.")
            return
        }

        let stale = Self.retiredBonjourServiceTypes.intersection(declared).sorted()
        #expect(
            stale.isEmpty,
            "Info.plist still declares \(stale) — service type(s) no radio has advertised or browsed since P9 items 2 and 3 crossed to QUIC. Removing one needs the matching §4c row in Docs/No-Tracking-Wall.md in the same commit."
        )
        let missing = Self.liveBonjourServiceTypes.subtracting(declared).sorted()
        #expect(
            missing.isEmpty,
            "Info.plist no longer declares \(missing) — the type(s) a shipping radio advertises or browses. Discovery dies silently on device with no log and no observable state; this is the bug a retirement must not cause."
        )
        let unclassified = declared
            .subtracting(Self.liveBonjourServiceTypes)
            .subtracting(Self.heldBonjourServiceTypes)
            .sorted()
        #expect(
            unclassified.isEmpty,
            "Info.plist declares \(unclassified), which none of the live/held/retired sets classifies — a local-network radio nobody reviewed, or a spelling that drifted. Classify it here and give it a §4c row in Docs/No-Tracking-Wall.md in the same commit."
        )
    }

    /// The MC Bonjour service types retired with the radios that used them: near and recipe when P9
    /// items 2 and 3 crossed to QUIC, friend when the deletion round (2026-09-22) removed the mesh's
    /// MultipeerConnectivity radio. Frozen automation tokens, never display strings.
    private static let retiredBonjourServiceTypes: Set<String> = [
        "_fernlet-near._tcp",
        "_fernlet-near._udp",
        "_fernlet-recipe._tcp",
        "_fernlet-recipe._udp",
        "_fernlet-friend._tcp",
        "_fernlet-friend._udp",
        // Not an MC type: the workout share's own QUIC radio (2026-12-12), retired on 2026-12-17 when workouts
        // moved onto the recipe radio.
        "_fernlet-workout._udp"
    ]

    /// The service types that must stay declared: the five QUIC radios (mesh, presence, recipe
    /// share, which carries workouts too since 2026-12-17, household catch-up, and meeting a coach), and nothing else since the deletion round. Frozen automation tokens, never display
    /// strings.
    private static let liveBonjourServiceTypes: Set<String> = [
        "_fernlet-mesh2._udp",
        "_fernlet-near2._udp",
        "_fernlet-recipe2._udp",
        "_fernlet-catchup._udp",
        "_fernlet-trainee._udp"
    ]

    /// Declared, but backed by no radio in this app: the coach channel's pair (plan §18 decision 4,
    /// the owner's, still open). Pinned in NEITHER direction — presence is not required, absence is
    /// not a regression — but classified, so the partition check can tell a held type apart from a
    /// new one nobody reviewed.
    private static let heldBonjourServiceTypes: Set<String> = [
        "_fernlet-coach._tcp",
        "_fernlet-coach._udp"
    ]

    /// `NSBonjourServices` from the app target's Info.plist, parsed rather than grepped so the
    /// assertion is about declared entries and not about substrings of neighbouring ones.
    ///
    /// Returns an empty set only when the key is absent or not a string array; the caller treats
    /// that as a broken scan rather than a clean plist.
    ///
    /// Internal, not private: P9 item 9's `MeshP9McRetirementAcceptanceTests` shares the READER and
    /// keeps its own retired/live/held partition, which is the right seam to share — parsing is
    /// mechanics, the partition is the claim.
    static func declaredBonjourServiceTypes() throws -> Set<String> {
        let data = try Data(contentsOf: RepoRoot.url("App/Fernlet/Info.plist"))
        let parsed = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let plist = parsed as? [String: Any],
              let services = plist["NSBonjourServices"] as? [String] else {
            return []
        }
        return Set(services)
    }

    // MARK: - Fixtures (the matchers must actually catch a planted violation)

    /// Fixture: the SDK matcher flags planted imports, tolerates the ordinary English words several SDK
    /// names collide with, and is not fooled by a mention in prose or a longer module name.
    @Test func bannedSDKMatcherFlagsPlantedImportsOnly() {
        // Real imports of banned modules — flagged.
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "import FirebaseAnalytics").contains("FirebaseAnalytics"))
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "@preconcurrency import Mixpanel").contains("Mixpanel"))
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "import AdSupport.ASIdentifierManager").contains("AdSupport"))
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "#if canImport(AppTrackingTransparency)").contains("AppTrackingTransparency"))

        // The ambiguous-name guard: these are UI copy and ordinary identifiers, not SDKs.
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: #"Text("Adjust servings")"#).isEmpty)
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "// the Branch of the DAG that Segment-ed the day").isEmpty)
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "let analytics = localOnlyAnalytics()").isEmpty)

        // Mentions in prose or strings, and unrelated modules — clean.
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "/// We deliberately do not use Firebase.").isEmpty)
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: #"let s = "import Sentry""#).isEmpty)
        #expect(NoTrackingBoundaryTests.bannedSDKs(in: "import Foundation\nimport SwiftUI").isEmpty)
    }

    /// Fixture: the symbol matcher catches the tracking identifiers as whole symbols and does not fire
    /// on a longer, unrelated identifier that merely contains one.
    @Test func bannedSymbolMatcherFlagsWholeIdentifiersOnly() {
        #expect(NoTrackingBoundaryTests.bannedSymbols(in: "ASIdentifierManager.shared().advertisingIdentifier")
            .contains("advertisingIdentifier"))
        #expect(NoTrackingBoundaryTests.bannedSymbols(in: "await ATTrackingManager.requestTrackingAuthorization { _ in }")
            .contains("requestTrackingAuthorization"))
        #expect(NoTrackingBoundaryTests.bannedSymbols(in: "<key>NSUserTrackingUsageDescription</key>")
            .contains("NSUserTrackingUsageDescription"))

        // Longer identifiers that merely CONTAIN a banned token — no hit (no false CI hard-fails).
        #expect(NoTrackingBoundaryTests.bannedSymbols(in: "let x = advertisingIdentifierPolicyDoc").isEmpty)
        #expect(NoTrackingBoundaryTests.bannedSymbols(in: "struct ATTrackingManagerShimTests {}").isEmpty)
    }

    /// Fixture: the host extractor separates a HARDCODED destination (a literal host the app chose)
    /// from a USER-SUPPLIED one (a URL built at runtime from what the user pasted or shared).
    ///
    /// This is the distinction that keeps the recipe/product web import legitimate: those importers
    /// fetch arbitrary user URLs by design, and must not trip the allowlist.
    @Test func hostExtractorSeparatesHardcodedDestinationsFromUserSuppliedURLs() {
        // Hardcoded destinations — extracted, and normalized to a bare lowercased host.
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: #"URL(string: "https://api.tracker.io/v1/events")"#) == ["api.tracker.io"])
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: #"URLComponents(string: "https://HTML.DuckDuckGo.com/html/")"#) == ["html.duckduckgo.com"])
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: #"let u = "https://example.com:8443/x?q=1""#) == ["example.com"])

        // User-supplied at runtime — NOT destinations this wall governs.
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: ###"URL(string: "https://\(trimmed)")"###).isEmpty)
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: "URL(string: pastedString)").isEmpty)
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: #"URL(string: "https://" + host)"#).isEmpty)

        // Prose is not a destination.
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: "// see https://github.com/krzyzanowskim/CryptoSwift").isEmpty)
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: "/// Docs at https://developer.apple.com/documentation").isEmpty)
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: " * https://example.org/legacy").isEmpty)

        // A destination on a line that merely ENDS in a comment is still a destination.
        #expect(NoTrackingBoundaryTests.hardcodedHosts(in: #"let u = URL(string: "https://metrics.evil.test/i") // harmless, honest"#)
            == ["metrics.evil.test"])
    }

    /// Fixture: the private-tab matchers catch a planted shared/persistent session, tolerate the
    /// *documentation* of one (which both importers and the factory contain by the paragraph), and
    /// recognise a correctly configured web view.
    ///
    /// Without this, the whole private-tab rule could rot into a matcher that returns nothing — the
    /// classic way a grep wall dies quietly while still reporting green.
    @Test func privateTabMatchersFlagPlantedSharedSessionsOnly() {
        // Planted violations — caught.
        let leaky = NoTrackingBoundaryTests.codeOnly("let (d, _) = try await URLSession.shared.data(for: request)")
        #expect(NoTrackingBoundaryTests.namesSymbol(leaky, "URLSession.shared"))
        let defaulted = NoTrackingBoundaryTests.codeOnly("let s = URLSession(configuration: .default)\nlet c = URLSessionConfiguration.default")
        #expect(NoTrackingBoundaryTests.namesSymbol(defaulted, "URLSessionConfiguration.default"))
        #expect(defaulted.contains("URLSession(configuration:"))
        let backgrounded = NoTrackingBoundaryTests.codeOnly(#"URLSessionConfiguration.background(withIdentifier: "sync")"#)
        #expect(NoTrackingBoundaryTests.namesSymbol(backgrounded, "URLSessionConfiguration.background"))

        // Documentation of the very thing being banned — NOT a violation. Both importers and the
        // factory explain at length why they do not use URLSession.shared; a matcher that indicted
        // them for saying so would be disabled within a week.
        let documented = NoTrackingBoundaryTests.codeOnly("""
        /// Transport is EphemeralWebSession, never URLSession.shared: that one carries the
        /// process-wide cookie jar.
        // was: URLSessionConfiguration.default
         * WKWebsiteDataStore.default() persists to disk.
        """)
        #expect(!NoTrackingBoundaryTests.namesSymbol(documented, "URLSession.shared"))
        #expect(!NoTrackingBoundaryTests.namesSymbol(documented, "URLSessionConfiguration.default"))
        #expect(!NoTrackingBoundaryTests.namesSymbol(documented, "WKWebsiteDataStore"))

        // A trailing comment does not launder a real call.
        let sneaky = NoTrackingBoundaryTests.codeOnly("let s = URLSession.shared // just for one metric")
        #expect(NoTrackingBoundaryTests.namesSymbol(sneaky, "URLSession.shared"))

        // The ephemeral factory's own shape passes every required-setting check.
        let factory = NoTrackingBoundaryTests.codeOnly("""
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = maxResourceSeconds
        return URLSession(configuration: configuration)
        """)
        let missingFromFactory = NoTrackingBoundaryTests.requiredEphemeralSessionSettings
            .filter { !NoTrackingBoundaryTests.namesSymbol(factory, $0) }
        #expect(missingFromFactory.isEmpty, "required-setting matcher missed \(missingFromFactory)")
        // Drop one knob and the check must notice.
        let weakened = factory.replacingOccurrences(of: "configuration.urlCredentialStorage = nil", with: "")
        #expect(!NoTrackingBoundaryTests.namesSymbol(weakened, "urlCredentialStorage"))
        // Same for the liveness knob — deleting the whole-transfer ceiling must fail the check, not
        // pass because the doc comment above it still mentions the word.
        let untimed = factory.replacingOccurrences(
            of: "configuration.timeoutIntervalForResource = maxResourceSeconds", with: ""
        )
        #expect(!NoTrackingBoundaryTests.namesSymbol(untimed, "timeoutIntervalForResource"))

        // Web views: the marker fires on a real one, and the non-persistent opt-in is detected.
        let badWebView = NoTrackingBoundaryTests.codeOnly("let view = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())")
        let badWebViewHits = NoTrackingBoundaryTests.webViewMarkers
            .filter { NoTrackingBoundaryTests.namesSymbol(badWebView, $0) }
        #expect(badWebViewHits.contains("WKWebView"))
        #expect(badWebViewHits.contains("WKWebViewConfiguration"))
        #expect(!NoTrackingBoundaryTests.namesSymbol(badWebView, NoTrackingBoundaryTests.nonPersistentDataStoreMarker))
        let goodWebView = NoTrackingBoundaryTests.codeOnly("""
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        """)
        #expect(NoTrackingBoundaryTests.namesSymbol(goodWebView, NoTrackingBoundaryTests.nonPersistentDataStoreMarker))

        // Identifier-boundary discipline: a longer, unrelated identifier is not a hit.
        #expect(!NoTrackingBoundaryTests.namesSymbol("struct URLSessionSharedFake {}", "URLSession.shared"))
        #expect(!NoTrackingBoundaryTests.namesSymbol("let x = WKWebViewController()", "WKWebView"))
    }

    /// Fixture: the HTTP-client marker sees a real API use and not a file that only discusses one, and
    /// the package-URL parser reads both manifest dialects.
    @Test func httpClientMarkerAndPackageURLParserSeeOnlyRealDeclarations() {
        #expect(NoTrackingBoundaryTests.namesHTTPClientAPI(in: "let (data, _) = try await URLSession.shared.data(for: request)"))
        #expect(NoTrackingBoundaryTests.namesHTTPClientAPI(in: "var request = URLRequest(url: url, timeoutInterval: 15)"))
        #expect(!NoTrackingBoundaryTests.namesHTTPClientAPI(in: "/// URLSession invokes this delegate off the main actor."))
        #expect(!NoTrackingBoundaryTests.namesHTTPClientAPI(in: "// A URLRequest never leaves this module."))
        // Identifier-boundary matching: a longer, unrelated identifier is not an HTTP client.
        #expect(!NoTrackingBoundaryTests.namesHTTPClientAPI(in: "struct URLSessionFakeHelper {}"))

        #expect(NoTrackingBoundaryTests.declaredPackageURLs(in: #"        .package(url: "https://github.com/krzyzanowskim/CryptoSwift", .upToNextMinor(from: "1.10.0")),"#)
            == ["https://github.com/krzyzanowskim/CryptoSwift"])
        #expect(NoTrackingBoundaryTests.declaredPackageURLs(in: #"        .package(url: "https://github.com/bowman-mw/proximitykit", exact: "0.1.1"),"#)
            == ["https://github.com/bowman-mw/proximitykit"])
        #expect(NoTrackingBoundaryTests.declaredPackageURLs(in: #"\#t\#t\#trepositoryURL = "https://github.com/firebase/firebase-ios-sdk";"#)
            == ["https://github.com/firebase/firebase-ios-sdk"])
        #expect(NoTrackingBoundaryTests.declaredPackageURLs(in: #"// .package(url: "https://example.com/commented-out"),"#).isEmpty)
        #expect(NoTrackingBoundaryTests.declaredPackageURLs(in: "let x = 1").isEmpty)
    }

    /// Fixture: the local-link marker fires on the TN3213 spellings that used to pass straight
    /// through this wall, and on nothing else.
    ///
    /// The first three assertions are the whole reason the family exists — before it, each of these
    /// lines was invisible to every check in this file, in every target, forever.
    @Test func localLinkMarkerSeesTheTN3213SpellingsAndNotProse() {
        #expect(NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: #"let listener = try NetworkListener(for: .bonjour(name: n, type: t), using: p)"#))
        #expect(NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "let browser = NetworkBrowser(for: .bonjour(serviceType, includeTxtRecord: true))"))
        #expect(NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "let connection = NetworkConnection(to: endpoint, using: parameters).start()"))
        #expect(NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "let record = NWTXTRecord(advertisedFields)"))
        #expect(NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "func parameters() -> NWParametersBuilder<QUIC> { .parameters { QUIC(alpn: a) } }"))

        // Prose about the API is not the API — the two permitted files document it at length, and a
        // rule that indicted them for saying so would be disabled within a week.
        #expect(!NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "/// A second conformer over a NetworkConnection slots in beside the MC one."))
        #expect(!NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: " * NetworkListener replaces MCNearbyServiceAdvertiser."))
        // Identifier-boundary discipline: a longer, unrelated name is not the API.
        #expect(!NoTrackingBoundaryTests.namesLocalLinkAPI(in: "struct NetworkListenerFake {}"))
        #expect(!NoTrackingBoundaryTests.namesLocalLinkAPI(in: "let x = NetworkConnectionInspector()"))
        // A real call followed by a comment is still a real call.
        #expect(NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "let l = try NetworkListener(for: p, using: q) // just for diagnostics"))
        // And the family really is separate: an HTTP client is not a local-link API, and the
        // legacy Network spellings stay judged by the HTTP rule alone.
        #expect(!NoTrackingBoundaryTests.namesLocalLinkAPI(
            in: "let (d, _) = try await EphemeralWebSession.shared.data(for: URLRequest(url: u))"))
        #expect(!NoTrackingBoundaryTests.namesLocalLinkAPI(in: "let c = NWConnection(to: e, using: p)"))
        #expect(NoTrackingBoundaryTests.namesHTTPClientAPI(in: "let c = NWConnection(to: e, using: p)"))
    }

    /// The household matchers catch what they were written for, see through other names for it, and leave
    /// the one file's real code and everyone's prose alone.
    @Test func householdCloudMatchersFlagPlantedViolationsOnly() {
        typealias Wall = NoTrackingBoundaryTests
        // A second door, in the spellings somebody would really write.
        #expect(Wall.spellings(["CKShare"], in: "func scene(_ s: UIScene, with m: CKShareMetadata) {}") == ["CKShare"])
        #expect(Wall.spellings(["sharedCloudDatabase"], in: "let db = CKContainer.default().sharedCloudDatabase") == ["sharedCloudDatabase"])
        #expect(Wall.spellings(["registerForRemoteNotifications"], in: "UIApplication.shared.registerForRemoteNotifications()").count == 1)
        #expect(Wall.spellings(["CKDiscover"], in: "let op = CKDiscoverAllUserIdentitiesOperation()") == ["CKDiscover"])
        // Prose about a call is not the call; an ordinary `accept` is not CloudKit's.
        #expect(Wall.spellings(["CKShare", "didReceiveRemoteNotification"], in: """
            /// `didReceiveRemoteNotification` waits for step 2e.
            // A CKShare is made elsewhere.
            """).isEmpty)
        #expect(Wall.spellings(["container.accept("], in: "guard replica.accept(key) else { return }").isEmpty)
        #expect(Wall.spellings(["container.accept("], in: "let r = try await container.accept([metadata])").count == 1)

        // A push that says something.
        let silent = """
            let info = CKSubscription.NotificationInfo()
            info.shouldSendContentAvailable = true
            made.notificationInfo = info
            """
        #expect(Wall.notificationPropertiesSet(in: silent) == ["shouldSendContentAvailable"])
        #expect(!Wall.makesANotificationWithContent(silent))
        #expect(Wall.notificationPropertiesSet(in: silent + "\ninfo.alertBody = \"Something changed\"").contains("alertBody"))
        #expect(Wall.notificationPropertiesSet(in: "info.desiredKeys = [\"payload\"]") == ["desiredKeys"])
        #expect(Wall.notificationPropertiesSet(in: "if info.shouldBadge == true { }").isEmpty, "a comparison sets nothing")
        #expect(Wall.notificationPropertiesSet(in: "desiredKeys: namesOnly ? [] : keys,").isEmpty, "an argument's label sets nothing")
        #expect(Wall.makesANotificationWithContent("let info = CKSubscription.NotificationInfo(alertBody: text)"))
        #expect(Wall.makesANotificationWithContent("let info = CKSubscription.NotificationInfo(\n    shouldBadge: true)"))

        // Somebody's name or address.
        #expect(Wall.identitiesRead(in: "let id = participant.userIdentity.userRecordID?.recordName").isEmpty)
        #expect(Wall.identitiesRead(in: "let n = participant.userIdentity.nameComponents?.givenName").contains("nameComponents"))
        #expect(Wall.identitiesRead(in: "let a = metadata.ownerIdentity.lookupInfo").contains("lookupInfo"))
        #expect(Wall.identitiesRead(in: "let p = try await c.shareParticipants(forEmailAddresses: [a])").contains("emailAddress"))
        #expect(Wall.identitiesRead(in: "/// Never a name, an emailAddress or a phoneNumber.").isEmpty)
    }

    // MARK: - Pure matchers

    /// The banned SDK modules `source` actually IMPORTS — as an `import` declaration or a
    /// `canImport(...)` condition. Never a free-text match: several SDK names are ordinary words.
    ///
    /// Reuses ``S3BoundaryTests/importedModules(in:)`` so both walls agree on what an import is.
    static func bannedSDKs(in source: String) -> [String] {
        let modules = S3BoundaryTests.importedModules(in: source)
            .union(conditionallyImportedModules(in: source))
        return bannedSDKModules.filter { modules.contains($0) }.sorted()
    }

    /// The banned tracking symbols present in `source`, matched at identifier boundaries so a token
    /// never fires as a substring of a longer, unrelated identifier.
    ///
    /// Reuses ``S3BoundaryTests/containsAtIdentifierBoundary(_:_:)`` for the same reason as above.
    static func bannedSymbols(in source: String) -> [String] {
        bannedTrackingSymbols.filter { namesSymbol(source, $0) }.sorted()
    }

    /// ``S3BoundaryTests/containsAtIdentifierBoundary(_:_:)`` behind a cheap substring pre-filter.
    ///
    /// The S3 grep-wall boundary-matches ~30 tokens against ~20 AI-facing files; this wall matches
    /// ~11 symbols against ~530 files across every target, and the boundary matcher rebuilds a
    /// `[Character]` of the whole source on each call. Boundary hits are a strict SUBSET of plain
    /// substring hits, so short-circuiting when the substring is absent cannot change any verdict —
    /// it only skips the walk. Semantics identical, roughly an order of magnitude less work.
    static func namesSymbol(_ source: String, _ token: String) -> Bool {
        source.contains(token) && S3BoundaryTests.containsAtIdentifierBoundary(source, token)
    }

    /// Module names appearing in a `canImport(<Module>)` condition.
    ///
    /// `#if canImport(AdSupport)` is a real linkage decision that ``S3BoundaryTests/importedModules(in:)``
    /// cannot see (it is not an `import` line), and it is exactly how an optional tracking dependency
    /// would be introduced "safely".
    static func conditionallyImportedModules(in source: String) -> Set<String> {
        var modules: Set<String> = []
        let characters = Array(source)
        let marker = Array("canImport(")
        var index = 0
        while index + marker.count <= characters.count {
            guard Array(characters[index..<(index + marker.count)]) == marker else {
                index += 1
                continue
            }
            var cursor = index + marker.count
            while cursor < characters.count, characters[cursor] == " " { cursor += 1 }
            var name = ""
            while cursor < characters.count, characters[cursor].isLetter || characters[cursor].isNumber || characters[cursor] == "_" {
                name.append(characters[cursor])
                cursor += 1
            }
            if !name.isEmpty { modules.insert(name) }
            index = max(cursor, index + 1)
        }
        return modules
    }

    /// The hardcoded hosts in `source`: the literal host of every `http://` / `https://` URL written
    /// into the code, lowercased, with comment-only lines skipped.
    ///
    /// A host is read as the run of `[A-Za-z0-9.-]` immediately after `://`. That single rule is what
    /// distinguishes a HARDCODED destination from a USER-SUPPLIED one: Swift interpolation
    /// (`"https://\(host)"`), concatenation (`"https://" + host`) and a plain variable
    /// (`URL(string: pasted)`) all yield an empty run and contribute nothing — the app did not choose
    /// that destination, the user did. Ports, paths, and query strings terminate the run and are
    /// dropped. Pure + testable.
    static func hardcodedHosts(in source: String) -> Set<String> {
        var hosts: Set<String> = []
        for line in source.components(separatedBy: "\n") {
            // Cheap pre-filter first: the overwhelming majority of lines hold no URL at all, and the
            // character-array walk below is the expensive part of this whole wall.
            guard line.contains("://") else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("*"), !trimmed.hasPrefix("/*") else { continue }
            let characters = Array(line)
            var index = 0
            while index < characters.count {
                guard let hostStart = schemeSeparatorEnd(characters, at: index) else {
                    index += 1
                    continue
                }
                var cursor = hostStart
                var host = ""
                while cursor < characters.count, isHostCharacter(characters[cursor]) {
                    host.append(characters[cursor])
                    cursor += 1
                }
                let normalized = host.lowercased()
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
                if !normalized.isEmpty { hosts.insert(normalized) }
                index = max(cursor, index + 1)
            }
        }
        return hosts
    }

    /// Index just past the `://` of an `http`/`https` scheme starting at `index`, or nil.
    ///
    /// The left-boundary check keeps a scheme embedded in a longer word (`xhttps://`) from counting.
    private static func schemeSeparatorEnd(_ characters: [Character], at index: Int) -> Int? {
        for scheme in ["https://", "http://"] {
            let marker = Array(scheme)
            guard index + marker.count <= characters.count,
                  Array(characters[index..<(index + marker.count)]) == marker else {
                continue
            }
            if index > 0, characters[index - 1].isLetter || characters[index - 1].isNumber { continue }
            return index + marker.count
        }
        return nil
    }

    /// Whether `character` may appear in a hostname. Everything else — `/`, `"`, `\`, `(`, `:`, `?`,
    /// whitespace — terminates the host run.
    private static func isHostCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "." || character == "-"
    }

    /// `source` with comment-only lines removed, so every network rule below matches what the file
    /// DOES rather than what it says.
    ///
    /// This matters more here than anywhere else in the wall: these files document their own network
    /// policy at length, naming `URLSession.shared` and `WKWebsiteDataStore` in prose precisely to
    /// explain why they do not use them. A rule that could not tell code from commentary would either
    /// hard-fail on its own documentation or have to be written so loosely it caught nothing.
    ///
    /// Line-based and deliberately simple (leading `//`, `*`, `/*`), matching the comment handling in
    /// ``hardcodedHosts(in:)`` and ``declaredPackageURLs(in:)`` so all three agree. A trailing comment
    /// on a code line is NOT stripped — a real call followed by `// harmless` is still a real call.
    static func codeOnly(_ source: String) -> String {
        source
            .components(separatedBy: "\n")
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.hasPrefix("//") && !trimmed.hasPrefix("*") && !trimmed.hasPrefix("/*")
            }
            .joined(separator: "\n")
    }

    /// Whether `source` uses a raw HTTP/socket client API in CODE (comment lines stripped first, so a
    /// file that only documents `URLSession` is not treated as a client). Pure + testable.
    static func namesHTTPClientAPI(in source: String) -> Bool {
        let code = codeOnly(source)
        return httpClientMarkers.contains { namesSymbol(code, $0) }
    }

    /// Whether `source` uses Network.framework's local-link API in CODE. Same comment handling and
    /// same identifier-boundary rule as ``namesHTTPClientAPI(in:)``, over the other family's
    /// markers. Pure + testable.
    static func namesLocalLinkAPI(in source: String) -> Bool {
        let code = codeOnly(source)
        return localLinkMarkers.contains { namesSymbol(code, $0) }
    }

    /// Which of `needles` appear in the CODE of `source`, as plain substrings. Pure + testable.
    static func spellings(_ needles: Set<String>, in source: String) -> [String] {
        // The raw bytes first: comment lines can only take hits away, most files have none, and a byte
        // search is a hundredth of `String.contains` in a debug build.
        let bytes = Data(source.utf8)
        let candidates = needles.filter { bytes.range(of: Data($0.utf8)) != nil }
        guard !candidates.isEmpty else { return [] }
        let code = codeOnly(source)
        return candidates.filter { code.contains($0) }.sorted()
    }

    /// The properties of a CloudKit push `source` assigns, by name, whatever the value is called. Only
    /// meaningful for a file that makes one. Pure + testable.
    static func notificationPropertiesSet(in source: String) -> Set<String> {
        let assigned = codeOnly(source).matches(of: /\.([A-Za-z]+)\s*=[^=]/).map { String($0.1) }
        return notificationProperties.intersection(assigned)
    }

    /// Whether `source` makes a CloudKit push with anything between its parentheses. Pure + testable.
    static func makesANotificationWithContent(_ source: String) -> Bool {
        codeOnly(source).components(separatedBy: "NotificationInfo(").dropFirst().contains { rest in
            rest.first(where: { !$0.isWhitespace }) != ")"
        }
    }

    /// What `source` reads off a person's CloudKit identity, by member name. Pure + testable.
    static func identityMembers(in source: String) -> Set<String> {
        Set(codeOnly(source).matches(of: /(?:userIdentity|ownerIdentity)\??\.([A-Za-z]+)/).map { String($0.1) })
    }

    /// The identity spellings in the code of `source`, and any member read off an identity besides
    /// `userRecordID`. Pure + testable.
    static func identitiesRead(in source: String) -> [String] {
        let code = codeOnly(source).lowercased()
        let named = identitySpellings.filter { code.contains($0.lowercased()) }
        return (named + identityMembers(in: source).subtracting(["userRecordID"])).sorted()
    }

    /// The package repository URLs declared in a manifest — SwiftPM's `.package(url: "…")` and the
    /// pbxproj's `repositoryURL = "…";`, which are the only two ways a dependency enters this project.
    ///
    /// Line-scoped (the URL is the first double-quoted run on a declaring line) and comment-aware, so a
    /// commented-out dependency is not counted. Pure + testable.
    static func declaredPackageURLs(in manifest: String) -> Set<String> {
        var urls: Set<String> = []
        for line in manifest.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("*"), !trimmed.hasPrefix("/*") else { continue }
            guard trimmed.contains(".package(url:") || trimmed.contains("repositoryURL") else { continue }
            let quoted = trimmed.components(separatedBy: "\"")
            guard quoted.count >= 2, quoted[1].contains("://") else { continue }
            urls.insert(quoted[1])
        }
        return urls
    }

    // MARK: - Discovery helpers

    /// The repo root, via the shared ``RepoRoot`` locator.
    private static func repoRoot() -> URL {
        RepoRoot.url
    }

    /// Every `.swift` file under `root`, sorted for deterministic failure output. An unreachable root
    /// yields an empty array; callers assert their own floor on top (a silently empty root is the one
    /// failure mode a grep-wall must never tolerate).
    private static func swiftFiles(under root: String, repoRoot: URL) -> [URL] {
        let rootURL = repoRoot.appendingPathComponent(root)
        guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
            return []
        }
        var files: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append(url)
        }
        return files.sorted { $0.path < $1.path }
    }

    /// The first file named `filename` under any of `roots`, or nil. Callers decide whether absence is
    /// a hard failure — for a pinned file it always is.
    private static func locate(_ filename: String, under roots: [String], repoRoot: URL) -> URL? {
        for root in roots {
            for url in swiftFiles(under: root, repoRoot: repoRoot) where url.lastPathComponent == filename {
                return url
            }
        }
        return nil
    }
}
