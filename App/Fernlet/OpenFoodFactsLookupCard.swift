import FernletLook
import Foundation
import AIContext
import DiaryStore
import FernletDomainModel
import FernletFoundation

// The consent gate, audit trail, persistence and UI of the optional online UPC lookup (tracker
// §3.3). When a scanned barcode misses every local catalog, the not-found screen looks it up on Open
// Food Facts by itself, once (owner, 2026-12-23; before that, one tap per lookup). Nothing is fetched unless the web-nutrition-lookup consent
// is granted; nothing is saved until the user reviews the values on the naming screen and taps
// "Remember this food"; nothing is logged until they confirm the serving count.

// MARK: - Access

/// What the lookup card may offer, derived from the web-nutrition-lookup consent — the SAME
/// fail-closed predicates the typed-product web search reads, so the two paths can never disagree.
nonisolated enum OpenFoodFactsLookupAccess: Equatable, Sendable {
    /// Consent granted: opening the screen performs one lookup where the person said it may go without a
    /// tap (``BarcodeAutoLookupChoice``), and each tap one more.
    case permitted
    /// No decision yet (or re-requested in Settings): the screen first asks, exactly as the typed
    /// product search asks at its first eligible lookup. Nothing is sent unless the user allows.
    case askFirst
    /// AI features are off, which closes the whole web-nutrition lane.
    case offBecauseAIOff
    /// Declined or revoked: the card explains and points to Settings. Never fetches.
    case off

    /// The access `settings` grants right now.
    static func access(for settings: FernletSettings) -> OpenFoodFactsLookupAccess {
        if settings.allowsWebNutritionLookup { return .permitted }
        if settings.shouldOfferWebNutritionLookupConsent { return .askFirst }
        return settings.aiStatus == .off ? .offBecauseAIOff : .off
    }
}

// MARK: - Looking up without a tap

/// Whether a scanned barcode Fernlet doesn't know is looked up with no tap: the person's own answer, kept
/// on this iPhone. Web nutrition lookup can have been allowed by a question that never named barcodes (the
/// typed product search's), or while each lookup took a tap, and sending without a tap is a weaker promise,
/// so it needs its own yes (privacy policy §13). Cleared when the lookup is turned off in Settings and by
/// "Delete everything"; the next question asks again.
nonisolated enum BarcodeAutoLookupChoice {
    static let defaultsKey = "fernlet.barcodeLooksUpByItself.v1"

    /// The answer, or nil when nothing has been asked.
    static func answer(defaults: UserDefaults = .standard) -> Bool? {
        defaults.object(forKey: defaultsKey) as? Bool
    }

    static func set(_ allowed: Bool, defaults: UserDefaults = .standard) {
        defaults.set(allowed, forKey: defaultsKey)
    }

    static func clearAll(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }
}

/// What the lookup card does by itself when it opens after a scan.
nonisolated enum OpenFoodFactsOpening: Equatable, Sendable {
    /// Look the barcode up now.
    case lookUp
    /// Nothing decided: ask for the online lookup, which names barcodes and that they go without a tap.
    case askForLookup
    /// The lookup is allowed, but nobody has said it may go without a tap: ask that once.
    case askForNoTap
    /// Wait for the button, or explain that the lookup is off.
    case wait

    static func resolve(access: OpenFoodFactsLookupAccess, noTap: Bool?) -> OpenFoodFactsOpening {
        switch access {
        case .permitted:
            guard let noTap else { return .askForNoTap }
            return noTap ? .lookUp : .wait
        case .askFirst: return .askForLookup
        case .off, .offBecauseAIOff: return .wait
        }
    }
}

// MARK: - The audited lookup

/// Runs one consent-gated, audited lookup — the only caller of `OpenFoodFactsClient`.
///
/// Follows the web-nutrition lane's contract exactly: the consent predicate is checked first (and
/// again inside the client), the egress is recorded in the device-local AI activity log at
/// DISPATCH with a provisional outcome — so a crash mid-lookup still leaves the "this left my
/// device" record — and settled with the real outcome at completion. A failure also leaves a
/// device-local audit line naming its kind (never the barcode).
enum OpenFoodFactsBarcodeLookup {
    /// The app's marketing version, for the User-Agent.
    static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// Looks `barcode` up once. Returns `.notPermitted` — having recorded nothing and sent
    /// nothing — when `settings` does not grant the web-nutrition lane.
    static func run(
        _ barcode: OpenFoodFactsBarcode,
        settings: FernletSettings,
        auditLog: AIAuditLog = .shared,
        transport: any OpenFoodFactsTransporting = EphemeralOpenFoodFactsTransport()
    ) async -> OpenFoodFactsLookupOutcome {
        guard settings.allowsWebNutritionLookup else { return .notPermitted }
        let payload = BarcodeLookupPayload(barcode: barcode.lookupCode)
        let auditID = await auditLog.record(
            payloadKind: payload.payloadKind,
            destination: .webNutritionLookup,
            includedFields: payload.includedFieldNames,
            outcome: .fellBack
        )
        let outcome = await OpenFoodFactsClient.lookUp(
            barcode, under: settings, appVersion: appVersion, transport: transport
        )
        await auditLog.updateOutcome(id: auditID, to: outcome.succeeded ? .succeeded : .fellBack)
        if case .failed(let failure) = outcome {
            FernletAuditLog.log("openFoodFacts.lookup.failed", context: ["reason": failure.rawValue])
        }
        return outcome
    }
}

// MARK: - Persistence

extension FernletStore {
    /// Saves a reviewed Open Food Facts product as a local USER food, under the name the user
    /// settled on — never into the bundled catalog. Upserts by barcode among earlier OFF imports
    /// (``OpenFoodFactsImport``), so the row keeps its id across a repeat lookup, and the next scan
    /// of the same code resolves locally with no network at all. Logs nothing: the caller hands the
    /// returned food to the serving step, where the user confirms before a meal exists.
    ///
    /// The food carries the drink's alcohol in its calories (never shown): what the record's stated
    /// strength gives, unless `confirmedAlcoholGrams` is passed. That is the naming screen's
    /// "Yes, count the alcohol" for a record that states no strength, and it replaces the record's
    /// own figure (`OpenFoodFactsProduct.foodItem(named:verifiedAt:confirmedAlcoholGrams:)`). `nil`,
    /// the default, keeps the record's, so every other caller saves exactly as before. `start` says whether
    /// a new one starts in the person's household.
    ///
    /// - Returns: The stored food, or `nil` for a blank name or a product without usable nutrition.
    func saveOpenFoodFactsFood(
        _ product: OpenFoodFactsProduct,
        named name: String,
        confirmedAlcoholGrams: Int? = nil,
        start: HouseholdFoodStart = .shared()
    ) -> FoodItem? {
        guard let item = product.foodItem(
            named: name, verifiedAt: Date(), confirmedAlcoholGrams: confirmedAlcoholGrams
        ) else { return nil }
        var items = foodItems
        let stored = OpenFoodFactsImport.upsert(item, into: &items)
        return notingNewFood(start) {
            notingCorrectedFoods { diary.storeFoods([stored]) }
            return stored
        }
    }
}

#if canImport(UIKit)
import SwiftUI
import FernletUI

// MARK: - The card

/// Where the lookup card is in its lookup cycle.
enum OpenFoodFactsLookupPhase: Equatable {
    /// Nothing asked yet (or the last attempt was refused for lack of consent).
    case idle
    /// A request is in flight.
    case looking
    /// Open Food Facts knows the product; `hasNutrition` says whether it had usable values.
    case found(hasNutrition: Bool)
    /// Open Food Facts has no product under this code.
    case notFound
    /// The request failed; `rateLimited` picks the calmer "busy" copy.
    case failed(rateLimited: Bool)
}

/// The "look it up online" card on the barcode not-found screen.
///
/// Starts one lookup by itself when the screen opens after a scan (owner, 2026-12-23), only behind the
/// web-nutrition-lookup consent and the person's yes to going without a tap; while either is undecided it
/// asks first (``OpenFoodFactsOpening``), and a no sends nothing. When the lane is off it explains why
/// and where to turn it on, and has no button at all. A found product is handed to `onFound`, which
/// prefills the naming screen so the screen's existing review gate runs over OFF's values; the card
/// then carries the ODbL attribution. Retries are manual and capped per visit
/// (``maxAttemptsPerVisit``), so a failing lookup cannot become a retry storm.
struct OpenFoodFactsLookupCard: View {
    var store: FernletStore
    let barcode: OpenFoodFactsBarcode
    /// Handed the product when Open Food Facts knows it, with or without nutrition.
    var onFound: (OpenFoodFactsProduct) -> Void

    @State private var phase: OpenFoodFactsLookupPhase = .idle
    @State private var attempts = 0
    /// Whether this visit's automatic start has happened, so coming back from the label scanner never
    /// repeats it.
    @State private var startedByItself = false
    @State private var showingConsent = false
    @State private var askingForNoTap = false
    /// The single in-flight lookup; cancelled when a new one starts and when the card goes away.
    @State private var lookupTask: Task<Void, Never>?
    /// The user's term of address (the app root sets it from the body profile), which the two
    /// failure lines' "name it yourself" agrees with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// Whether the ⓘ's explanation shows under the button (b3-remember draft 2).
    @State private var showsAbout = false
    @Environment(\.fernletFramedLook) private var look

    /// Most lookups one visit to the screen may start (the first try plus two manual retries) —
    /// well inside Open Food Facts' 15-reads-per-minute limit.
    static let maxAttemptsPerVisit = 3

    var body: some View {
        // b3-remember draft 2 ("very busy screen"): no card. Open Food Facts is one framed button with
        // its explanation behind a pixel ⓘ; every other state shows as a short line after the tap.
        VStack(alignment: .leading, spacing: 8) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fernletPrompt("Look products up online?", isPresented: $showingConsent, tone: .serious) {
            FernletPromptButton("Not now", role: .cancel) { store.declineWebNutritionLookupConsent() }
            FernletPromptButton("Allow online lookup") {
                store.acceptWebNutritionLookupConsent()
                BarcodeAutoLookupChoice.set(true)
                startLookup()
            }
        } message: {
            Text("Fernlet will send only this barcode's number to Open Food Facts, a free, open food database, and show you what it finds before anything is saved. From then on, it looks up a barcode it doesn't know as soon as you scan it. Allowing this turns on Web nutrition lookup, which also lets a product you search for by name go to DuckDuckGo. No account, cookies or health data are sent. You can turn it off in Settings at any time, and each lookup is noted only on this device, in the AI activity log.")
        }
        .fernletPrompt("Look up barcodes without a tap?", isPresented: $askingForNoTap, tone: .serious) {
            FernletPromptButton("Keep the button", role: .cancel) { BarcodeAutoLookupChoice.set(false) }
            FernletPromptButton("Look them up") {
                BarcodeAutoLookupChoice.set(true)
                startLookup()
            }
        } message: {
            Text("When you scan a barcode Fernlet doesn't know, it can look it up on Open Food Facts, a free, open food database, right away. Only the barcode's number is sent. Turning Web nutrition lookup off in Settings stops it.")
        }
        // No identifier on this container: a container's `.accessibilityIdentifier` propagates DOWN
        // and overrides the button's and the attribution's own ids, which UI tests key on.
        .onAppear(perform: startByItself)
        .onDisappear(perform: stopLookup)
    }

    /// Cancels an in-flight lookup when the card leaves the screen (a pushed label scanner, a pop)
    /// and returns it to the offer, so it can never come back stuck on "Checking…". The spent
    /// attempt stays spent — the request may already have left.
    private func stopLookup() {
        lookupTask?.cancel()
        lookupTask = nil
        if phase == .looking { phase = .idle }
    }

    /// The body for the current phase.
    @ViewBuilder private var content: some View {
        switch phase {
        case .looking:
            HStack(spacing: 8) {
                FernletLoadingMark()
                Text("Checking Open Food Facts…")
            }
            .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.note)
            .foregroundStyle(look?.dim ?? Color.slate)
        case .found(let hasNutrition):
            foundContent(hasNutrition: hasNutrition)
        case .notFound:
            message("Open Food Facts doesn't know this barcode yet. You can still name it and scan the label below.")
        case .failed(let rateLimited):
            failedContent(rateLimited: rateLimited)
        case .idle:
            idleContent
        }
    }

    /// The offer (or, when the lane is closed, the explanation — with no button).
    @ViewBuilder private var idleContent: some View {
        switch OpenFoodFactsLookupAccess.access(for: store.settings) {
        case .permitted, .askFirst:
            HStack(spacing: 10) {
                lookUpButton(title: "Look it up on Open Food Facts")
                aboutButton
            }
            if showsAbout {
                message("Fernlet can check Open Food Facts, a free, open food database. Only this barcode's number is sent — nothing about you.")
            }
        case .offBecauseAIOff:
            message("Looking barcodes up online needs AI features and Web nutrition lookup turned on in Settings.")
        case .off:
            message("Looking barcodes up online is off. You can turn on Web nutrition lookup in Settings.")
        }
    }

    /// What was found, and the licence notice for it.
    @ViewBuilder private func foundContent(hasNutrition: Bool) -> some View {
        if hasNutrition {
            message("Found on Open Food Facts. Check the name and macros below before you remember it — they come from a shared, community-built database.")
        } else {
            message("Open Food Facts knows this product but has no nutrition facts for it yet. Scan the label below to add them.")
        }
        // The ODbL attribution, already localized in the domain model's catalog.
        Text(verbatim: FoodItemSource.openFoodFactsAttribution)
            .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
            .foregroundStyle(look?.dim ?? Color.slate)
            .accessibilityIdentifier("openFoodFactsAttribution")
    }

    /// The failure line, plus a manual retry while attempts remain.
    @ViewBuilder private func failedContent(rateLimited: Bool) -> some View {
        if rateLimited {
            message(Text(AddressedCopy.attributed("Open Food Facts is busy right now. Give it a minute, or name it yourself below.", addressing: termOfAddress)))
        } else {
            message(Text(AddressedCopy.attributed("Couldn't reach Open Food Facts right now. You can try again, or name it yourself below.", addressing: termOfAddress)))
        }
        if attempts < Self.maxAttemptsPerVisit {
            lookUpButton(title: "Try again")
        }
    }

    /// One calm line of card copy.
    private func message(_ text: LocalizedStringKey) -> some View {
        message(Text(text))
    }

    /// One calm line the caller resolved: the two failure lines say "name it yourself", which Spanish
    /// agrees with the user (*tú mismo*, *tú misma*), so they arrive through `AddressedCopy`.
    private func message(_ text: Text) -> some View {
        text
            .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.note)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
    }

    /// The single tap that starts (or asks permission for) one lookup: one framed button, the pixel
    /// globe and the words.
    private func lookUpButton(title: LocalizedStringKey) -> some View {
        Button(action: lookUpTapped) {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: FoodSprites.globe, scale: 2)
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
        .accessibilityIdentifier("openFoodFactsLookupButton")
    }

    /// The pixel ⓘ beside the button: shows or hides what the lookup sends.
    private var aboutButton: some View {
        Button { withAnimation(FernletMotion.ui) { showsAbout.toggle() } } label: {
            FernletIconTile(size: 44) { WorldSpriteView(sprite: FoodSprites.info, scale: 3) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About Open Food Facts")
        .accessibilityAddTraits(showsAbout ? .isSelected : [])
    }

    /// What a scan starts with no tap, once per visit (``OpenFoodFactsOpening``).
    private func startByItself() {
        guard !startedByItself else { return }
        startedByItself = true
        let access = OpenFoodFactsLookupAccess.access(for: store.settings)
        switch OpenFoodFactsOpening.resolve(access: access, noTap: BarcodeAutoLookupChoice.answer()) {
        case .lookUp: startLookup()
        case .askForLookup: showingConsent = true
        case .askForNoTap: askingForNoTap = true
        case .wait: break
        }
    }

    /// Routes a tap through the consent state: look up, ask first, or (defensively — the button is
    /// not shown then) stay put.
    private func lookUpTapped() {
        switch OpenFoodFactsLookupAccess.access(for: store.settings) {
        case .permitted: startLookup()
        case .askFirst: showingConsent = true
        case .off, .offBecauseAIOff: phase = .idle
        }
    }

    /// Starts one lookup, unless one is running or this visit's attempts are spent.
    private func startLookup() {
        guard phase != .looking, attempts < Self.maxAttemptsPerVisit else { return }
        attempts += 1
        phase = .looking
        let settings = store.settings
        let code = barcode
        lookupTask?.cancel()
        lookupTask = Task {
            let outcome = await OpenFoodFactsBarcodeLookup.run(code, settings: settings)
            guard !Task.isCancelled else { return }
            apply(outcome)
        }
    }

    /// Moves the card to the outcome's phase and hands a found product to the screen.
    private func apply(_ outcome: OpenFoodFactsLookupOutcome) {
        if let event = Self.feedbackEvent(for: outcome) { FernletFeedback.system.play(event) }
        switch outcome {
        case .found(let product):
            phase = .found(hasNutrition: product.hasNutrition)
            onFound(product)
        case .notFound:
            phase = .notFound
        case .notPermitted:
            phase = .idle
        case .failed(let failure):
            phase = .failed(rateLimited: failure == .rateLimited)
        }
    }

    /// What a finished lookup feels like (§7): the person scanned and waited, so a product found is
    /// `done` and a lookup that couldn't reach Open Food Facts is `failed`. "Not found" is an answer,
    /// not an error, and plays nothing — nor does a lookup the consent never let start.
    static func feedbackEvent(for outcome: OpenFoodFactsLookupOutcome) -> FernletFeedbackEvent? {
        switch outcome {
        case .found: .done
        case .failed: .failed
        case .notFound, .notPermitted: nil
        }
    }
}
#endif
