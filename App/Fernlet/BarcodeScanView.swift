import SwiftUI

#if canImport(UIKit)
import UIKit
import Vision
import VisionKit
import PhotosUI
import FernletDomainModel
import FernletFoundation
import FoodCatalog
import AppServices
import FernletUI

// MARK: - Scan → resolve → remember flow

/// Scan a product barcode and resolve it to a food item as one pushable flow:
/// user items (a previously paired product) → bundled catalog (when a future database carries UPC
/// data) → gentle not-found path that creates a user food item WITH the barcode remembered, so the
/// next scan of the same product hits instantly. Calls `onResolved` exactly once, with whose the food is and the others of the
/// person's household with the same barcode (`FoodScan`).
struct BarcodeResolveFlowView: View {
    var store: FernletStore
    /// The page Back returns to ("Log meal"), already resolved; nil says "Back".
    var backTitle: String? = nil
    /// When set, a photo added on the camera-off page goes here (the meal sheet's capture front door)
    /// instead of being searched for a barcode only.
    var onPhoto: ((UIImage) -> Void)? = nil
    var onResolved: (FoodScan) -> Void
    @State private var notFound: ScannedBarcode?

    var body: some View {
        BarcodeScanView(backTitle: backTitle, onPhoto: onPhoto) { code in
            if let scan = store.foodCatalog.scan(code) {
                onResolved(scan)
            } else {
                notFound = ScannedBarcode(code: code)
            }
        }
        .navigationDestination(item: $notFound) { scanned in
            BarcodeNotFoundView(store: store, barcode: scanned.code, backTitle: String(localized: "Scan a food"),
                                onCreated: { onResolved(FoodScan(food: $0, place: .own)) })
        }
    }
}

/// A scanned barcode payload wrapped for navigation-destination identity.
///
/// ``BarcodeResolveFlowView`` sets one when a code has no catalog match, driving the push to
/// ``BarcodeNotFoundView``; the code itself is the identity, so re-scanning the same code reuses the
/// same destination.
struct ScannedBarcode: Identifiable, Hashable {
    let code: String
    var id: String { code }
}

// MARK: - Scanner screen

/// "Scan a food" (`b3-barcode-off`, `b3-barcode-scan` draft 2): the live barcode viewfinder (VisionKit
/// `DataScannerViewController`) under the World scan window, with a graceful still-photo fallback
/// (`VNDetectBarcodesRequest` over the photo picker) where the live scanner is unsupported or the camera
/// is off. Delivers the raw payload string; callers normalize via `FoodCatalog.item(forBarcode:)` /
/// `FoodBarcode`.
///
/// Log meal reaches it only when its live camera can't run; there `onPhoto` hands an added photo to the
/// meal sheet's capture front door, which reads a barcode, a label, or keeps it as the meal photo. The
/// recipe editor's scan reaches it directly and keeps the barcode-only reading.
struct BarcodeScanView: View {
    var detector: any BarcodePayloadDetecting = VisionBarcodeDetector()
    /// The page Back returns to, already resolved; nil says "Back".
    var backTitle: String? = nil
    /// Takes an added photo instead of the barcode-only reading (Log meal's camera-off path).
    var onPhoto: ((UIImage) -> Void)? = nil
    var onCode: (String) -> Void

    @State private var showingCamera = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var stillImage: UIImage?
    @State private var isDetecting = false
    @State private var detectionNotice: String?
    /// Drives the library branch of the camera-off "Add a photo instead" menu. Presenting a
    /// `PhotosPicker` on demand (rather than from a bare label button) lets the moss primary offer
    /// camera + library while preserving the existing `selectedPhotoItem` → `handlePickedImage` path.
    @State private var isPhotoLibraryPickerActive = false
    /// Set when the live scanner reports it became unavailable at runtime (camera permission denied
    /// after the viewfinder presented) — flips us to the still-photo fallback so the user never
    /// stares at a frozen black viewfinder. Reset on foreground so enabling access in Settings retries.
    @State private var liveScannerUnavailable = false
    /// Latches the moment we hand a payload (or an empty hand-entry) to `onCode`, so a barcode the
    /// live scanner recognizes during/after the push can never fire a second `onCode` that would log an
    /// unchosen meal or swap the pushed screen out from under the user. The live scanner's own
    /// `delivered` guard resets when the viewfinder re-arms (`updateUIViewController`), so the guard has
    /// to live here at the View that owns the single delivery.
    @State private var handedOff = false
    /// The single in-flight still-photo detection (see `handlePickedImage`); cancelled when a new photo
    /// is picked and when the scanner goes away.
    @State private var detectionTask: Task<Void, Never>?
    @Environment(\.fernletFramedLook) private var look

    @Environment(\.scenePhase) private var scenePhase

    private var liveScannerAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable && !liveScannerUnavailable
    }

    var body: some View {
        VStack(spacing: 0) {
            if liveScannerAvailable {
                liveScanner
            } else {
                cameraOffFallback
            }
        }
        .foodSheetBackground()
        .foodSheetPushedPage("Scan a food", back: backTitle)
        .onChange(of: scenePhase) { _, newPhase in
            // Returning from Settings (where the user may have just enabled camera access) retries
            // the live scanner; if it's still denied, becameUnavailable flips us back.
            if newPhase == .active, liveScannerUnavailable { liveScannerUnavailable = false }
        }
        .photoCapturePlumbing(
            showingCamera: $showingCamera,
            selection: $selectedPhotoItem,
            onCameraImage: handlePickedImage
        )
        .onDisappear { detectionTask?.cancel() }
    }

    // MARK: Live viewfinder (b3-barcode-scan)

    /// The DataScanner representable under the World scan window (dimmed surround, pixel corner
    /// brackets, the moss scan line, the caption on a dark plate) and the framed "Add by hand". The
    /// scanner + delivery behavior is untouched — this is presentation chrome over the live video.
    private var liveScanner: some View {
        ZStack {
            WorldPalette.rgb(0x221C17).ignoresSafeArea()

            BarcodeDataScannerView(
                // Once we've handed a code off (a real payload OR an empty hand-entry), pause the live
                // scanner so it can't recognize a second barcode behind the pushed screen.
                paused: handedOff,
                onPayload: { payload in deliver(payload) },
                onUnavailable: {
                    // Camera access was denied (or the scanner otherwise went unavailable) — drop
                    // to the still-photo fallback with a gentle hint instead of a dead viewfinder.
                    liveScannerUnavailable = true
                    detectionNotice = String(localized: "barcode.notice.cameraOff",
                                             defaultValue: "Camera access looks off — you can turn it on in Settings, or snap or choose a photo of the barcode below.",
                                             comment: "Barcode scanner: camera permission is off. Offers the photo fallback below the line.")
                }
            )
            .ignoresSafeArea()
            // Popping back into the scanner from the pushed name/lookup screen clears the hand-off
            // latch (and re-arms the paused scanner), so the user can scan a different product.
            .onAppear { handedOff = false }

            FoodScanWindow(caption: "Point the camera at the product's barcode.")

            // A kind way out, right on the frame: "Add by hand" pinned to the bottom, wired to the
            // same hand-entry path as the camera-off fallback so the user is never trapped waiting.
            VStack {
                Spacer()
                Button { deliver("") } label: {
                    HStack(spacing: 8) {
                        FernletIcon(.plus, scale: 2)
                        Text("Add by hand")
                    }
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .padding(.bottom, 32)
                .accessibilityIdentifier("barcodeAddByHand")
            }
        }
    }

    // MARK: Camera-off fallback (b3-barcode-off)

    /// Calm, non-blocking landing when the camera is unavailable: never a red error, just "no worries"
    /// with a photo path (existing `showingCamera` / `PhotosPicker`) and a hand-entry escape hatch.
    private var cameraOffFallback: some View {
        ScrollView {
            VStack(spacing: 18) {
                cameraOffHeader
                cameraOffActions

                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Text("Turn on camera in Settings")
                        .font(look == nil ? .fernlet(.label) : FernletFramedFont.button)
                        .foregroundStyle(look?.link ?? Color.slate)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)

                pickedPhotoStatus
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
    }

    /// The camera-off sign (a pixel camera on a gold tile) plus its two lines of copy.
    private var cameraOffHeader: some View {
        VStack(spacing: 14) {
            FernletIconTile(size: 84, fill: WorldPalette.rgb(0xF2D58A)) {
                WorldSpriteView(sprite: FoodSprites.cameraOff, scale: 5, tint: WorldPalette.rgb(0x3A2414))
            }
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Camera access is off")
                    .font(look == nil ? .fernlet(.header) : FernletFramedFont.cardTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .multilineTextAlignment(.center)

                Text("No worries — you can add a photo of the barcode, or just enter it by hand.")
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
            }
        }
    }

    /// The two ways out of a camera-off scanner: add a photo (camera or library) or enter by hand.
    private var cameraOffActions: some View {
        VStack(spacing: 12) {
            // Primary — wired to the existing photo path (camera → library fallback).
            FernletMenu {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    FernletMenuButton("Take a photo") { showingCamera = true } icon: {
                        WorldSpriteView(sprite: FoodSprites.camera, scale: 2)
                    }
                }
                FernletMenuButton("Choose from library") { isPhotoLibraryPickerActive = true } icon: {
                    WorldSpriteView(sprite: WorldSprites.photo, scale: 2)
                }
            } label: {
                HStack(spacing: 10) {
                    WorldSpriteView(sprite: FoodSprites.camera, scale: 2)
                    Text("Add a photo instead")
                }
                .frame(maxWidth: .infinity)
            }
            .menuStyle(.button)
            .buttonStyle(ActionPillButtonStyle(.primary))
            // The library branch is a PhotosPicker so we keep the exact existing selection path.
            .photosPicker(isPresented: $isPhotoLibraryPickerActive, selection: $selectedPhotoItem, matching: .images)

            // Secondary — enter the barcode's macros by hand (skips detection, opens the
            // remember-a-food naming screen for this scan with no payload found).
            Button { deliver("") } label: {
                Text("Enter details by hand").frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
        }
    }

    /// Preview + detection status for a picked photo, so the camera-off fallback stays a working flow.
    @ViewBuilder
    private var pickedPhotoStatus: some View {
        if let stillImage {
            Image(uiImage: stillImage)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(look?.ink ?? Color.bark.opacity(0.10), lineWidth: 2))
                .frame(maxWidth: .infinity)
                .padding(.top, 6)
                // T2-10: this is the camera-off fallback's only feedback on whether the barcode
                // was actually in frame. An inverted barcode is a barcode nobody can check.
                .accessibilityIgnoresInvertColors()
        }

        if isDetecting {
            HStack(spacing: 8) {
                FernletLoadingMark()
                Text("Looking for a barcode...")
                    .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
        }

        if let detectionNotice {
            Text(detectionNotice)
                .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.note)
                .foregroundStyle(look?.dim ?? Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
        }
    }

    /// The single guarded delivery point for every path that hands a code (or an empty hand-entry) to
    /// `onCode`. The latch makes a second delivery impossible once the flow has left the live scanner —
    /// a barcode recognized during/after the push can't log an unchosen meal or swap the pushed screen.
    private func deliver(_ code: String) {
        guard !handedOff else { return }
        handedOff = true
        // A10: "got it — the camera's done, move your hand". Only for a real code: "Add by hand"
        // delivers an empty one, and a tap that opens a form is not a capture.
        if !code.isEmpty { FernletFeedback.system.play(.captured) }
        onCode(code)
    }

    private func handlePickedImage(_ image: UIImage) {
        // Log meal's camera-off path: the meal sheet reads the photo (barcode, label, or meal photo).
        if let onPhoto {
            onPhoto(image)
            return
        }
        stillImage = image
        detectionNotice = nil
        isDetecting = true
        // R3: exactly one detection in flight — a second pick cancels the first rather than racing it,
        // so a stale completion can't clear `isDetecting` or post a notice for the previous photo.
        detectionTask?.cancel()
        detectionTask = Task {
            let payload = try? await detector.payload(in: image)
            guard !Task.isCancelled else { return }
            isDetecting = false
            // A found code is felt by `deliver` (`captured`), so only the miss plays here: B9, a
            // caveat beside the line that says how to try again — never an error.
            if let payload {
                deliver(payload)
            } else {
                detectionNotice = String(localized: "barcode.notice.noBarcodeInPhoto",
                                          defaultValue: "Fernlet couldn't spot a barcode in that photo — try moving closer so the code fills the frame.",
                                          comment: "Barcode scanner: a snapped or chosen photo showed no readable barcode")
                FernletFeedback.system.play(.caveat)
            }
        }
    }
}

// MARK: - Live viewfinder (VisionKit)

/// The `UIViewControllerRepresentable` wrapper around VisionKit's `DataScannerViewController` that
/// powers the live barcode viewfinder.
///
/// Delivers at most one payload per arming via the coordinator's `delivered` guard, pauses/re-arms
/// under the parent's `paused` latch (see ``BarcodeScanView``), and surfaces runtime unavailability
/// (camera permission revoked mid-session) through `onUnavailable` so the parent can drop to the
/// still-photo fallback. The symbology list is injectable — the QR verify ceremony reuses this exact
/// viewfinder with `[.qr]`.
///
/// **Continuous mode** (`continuous: true`, the household's codes, household step 2c): it never stops at a
/// code. Every payload a recognized code shows is handed to `onPayload` once, and again whenever that code
/// shows another (a moving code's next piece), and `onInView` hears whether any code is in view, so VoiceOver
/// can say so. The single-delivery latch is not used. Today's users leave it off and see no change.
///
/// The hosted view opts out of Smart Invert (`accessibilityIgnoresInvertColors`, T2-10) — an
/// inverted live preview does not decode — so every call site inherits that without repeating it.
struct BarcodeDataScannerView: UIViewControllerRepresentable {
    /// The parent latches this true the moment it hands any code off, pausing the live scanner so a
    /// second barcode can't be recognized behind the pushed screen. The parent clears it (re-arming
    /// the scanner) when the viewfinder reappears on pop-back.
    var paused: Bool = false
    /// Defaults to the food-barcode set; the QR verify ceremony (bitchat adoptions Increment 4)
    /// reuses this exact viewfinder with `[.qr]` instead of duplicating VisionKit plumbing.
    var symbologies: [VNBarcodeSymbology] = BarcodeScanner.symbologies
    /// Keeps scanning and hands over every new payload instead of the first one only (household codes).
    var continuous: Bool = false
    var onPayload: (String) -> Void
    var onUnavailable: () -> Void
    /// Continuous mode only: told whether any code is in view, each time that changes.
    var onInView: ((Bool) -> Void)? = nil

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: symbologies)],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        // T2-10: Smart Invert inverts the LIVE VIDEO too, and a barcode or QR read off an inverted
        // preview does not decode. Set on the UIKit view rather than as a SwiftUI modifier at each
        // call site so every user of this representable — the food scanner and both QR ceremonies —
        // inherits it and none can forget.
        scanner.view.accessibilityIgnoresInvertColors = true
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if continuous {
            // The parent's closures may close over newer state than the ones the coordinator was made with.
            context.coordinator.onPayload = onPayload
            context.coordinator.onInView = onInView
        }
        if paused {
            // A code has been handed off — stop recognizing so nothing fires behind the pushed screen.
            if scanner.isScanning { scanner.stopScanning() }
            return
        }
        guard !scanner.isScanning else { return }
        // Re-arm after a pop back into the scanner (delivery/pause stops scanning above). If arming
        // throws (e.g. permission just denied), surface it so the parent drops to the still-photo
        // fallback rather than leaving a frozen viewfinder.
        context.coordinator.delivered = false
        context.coordinator.forgetSeenPayloads()
        do {
            try scanner.startScanning()
        } catch {
            context.coordinator.reportUnavailable()
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onPayload: onPayload, onUnavailable: onUnavailable, continuous: continuous, onInView: onInView)
    }

    /// The `DataScannerViewControllerDelegate` for the live viewfinder: delivers the first recognized
    /// barcode payload exactly once per arming and reports scanner unavailability exactly once.
    ///
    /// `delivered` is reset by `updateUIViewController` on re-arm (pop back into the scanner), which
    /// is why the cross-push single-delivery latch lives up in ``BarcodeScanView`` instead.
    ///
    /// In continuous mode it remembers, for each code in view, the payload it last handed over, so a code that
    /// stays in view is handed over once and every new piece of a moving code is handed over as it appears.
    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onPayload: (String) -> Void
        let onUnavailable: () -> Void
        /// Keeps scanning and hands over every new payload (``BarcodeDataScannerView/continuous``).
        let continuous: Bool
        /// Continuous mode: told whether any code is in view.
        var onInView: ((Bool) -> Void)?
        var delivered = false
        private var reportedUnavailable = false
        /// Continuous mode: the payload last handed over for each code in view, by VisionKit's id for it.
        private var lastPayloads: [UUID: String] = [:]
        /// Continuous mode: whether a code was in view when last told.
        private var codesInView = false

        init(onPayload: @escaping (String) -> Void, onUnavailable: @escaping () -> Void, continuous: Bool = false,
             onInView: ((Bool) -> Void)? = nil) {
            self.onPayload = onPayload
            self.onUnavailable = onUnavailable
            self.continuous = continuous
            self.onInView = onInView
        }

        /// Continuous mode, on re-arming: every code in view is handed over again.
        func forgetSeenPayloads() {
            lastPayloads.removeAll()
        }

        func reportUnavailable() {
            guard !reportedUnavailable else { return }
            reportedUnavailable = true
            onUnavailable()
        }

        // VisionKit gives this a no-op default, so it MUST be implemented explicitly or a runtime
        // denial (camera access off) is silently swallowed and the viewfinder freezes.
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            reportUnavailable()
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            if continuous { return handOver(addedItems, allItems: allItems) }
            guard !delivered else { return }
            for item in addedItems {
                if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue {
                    delivered = true
                    dataScanner.stopScanning()
                    onPayload(payload)
                    return
                }
            }
        }

        // Continuous mode: a code whose payload changed in place (a moving code's next piece) comes here.
        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard continuous else { return }
            handOver(updatedItems, allItems: allItems)
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didRemove removedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard continuous else { return }
            handOver([], allItems: allItems)
        }

        /// Continuous mode: hands over each payload not handed over for its code yet, forgets codes no longer in
        /// view, and says whether any code is in view.
        private func handOver(_ items: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in items {
                guard case .barcode(let barcode) = item, let payload = barcode.payloadStringValue,
                      lastPayloads[item.id] != payload else { continue }
                lastPayloads[item.id] = payload
                onPayload(payload)
            }
            let inView = Set(allItems.map(\.id))
            lastPayloads = lastPayloads.filter { inView.contains($0.key) }
            let anyInView = !allItems.isEmpty
            guard anyInView != codesInView else { return }
            codesInView = anyInView
            onInView?(anyInView)
        }
    }
}

// MARK: - Not-found: pair the barcode with a new user food

/// Gentle landing for a barcode Fernlet doesn't know: name the product, optionally scan its
/// nutrition label (the existing `NutritionLabelScanner` flow), and it becomes a user `FoodItem`
/// with the barcode remembered — the next scan resolves instantly via `FoodCatalog.item(forBarcode:)`.
///
/// **Optional online lookup (tracker §3.3).** For a valid barcode the screen also offers
/// ``OpenFoodFactsLookupCard``: one explicit tap per lookup, only behind the web-nutrition-lookup
/// consent, sending only the barcode digits to Open Food Facts. Scanning itself stays offline. A
/// found product PREFILLS this screen (`applyOnlineImport(_:)`) rather than saving anything, so the
/// screen's own review gate — the fix-1.14 plausibility and completeness nudges on "Remember this
/// food" — runs over Open Food Facts' values exactly as over a scanned label. Remembering then saves
/// a `.openFoodFacts` user food (`rememberOnlineImport(_:confirmedAlcoholGrams:)`); rescanning the
/// label first hands the numbers back to the user, and the save is an ordinary `.manual` food.
///
/// **Alcohol (owner's choice, 2026-11-30).** A drink's calories sit above what its protein, carbs
/// and fat add up to. A product record that states its strength is checked, and saved, with that
/// alcohol counted, and nothing is asked. Otherwise "Remember this food" asks "Is this an alcoholic
/// drink?" in place of the warning the gap used to draw, and only "Yes, count the alcohol" stores
/// the grams. They are never shown. Which dialog a tap leads to is ``RememberProductSaveGate``'s
/// decision, so it is tested without this screen.
struct BarcodeNotFoundView: View {
    var store: FernletStore
    let barcode: String
    /// When the auto-router already parsed a nutrition label from the captured photo, the macros
    /// arrive pre-filled here so the naming screen opens with the rings populated (no rescan needed).
    /// nil for the ordinary barcode not-found handoff.
    var prefilledScan: NutritionLabelResult? = nil
    /// The page Back returns to ("Log meal", "Scan a food"), already resolved; nil says "Back".
    var backTitle: String? = nil
    var onCreated: (FoodItem) -> Void

    @State private var name = ""
    @State private var scanResult: NutritionLabelResult?
    @State private var showingLabelScanner = false
    /// A gentle nudge shown when "Remember this food" is tapped with no macros yet — a 0g food logs a
    /// meal that counts for nothing. We offer to scan the label first, but never hard-block: the user
    /// can still choose "Remember it anyway".
    @State private var showingEmptyMacroNudge = false
    /// A second gentle nudge (fix 1.14) shown when the scanned panel's numbers CONTRADICT each other —
    /// calories that don't match the macros, a fat breakdown bigger than the total fat, a decimal point
    /// the OCR lost — or, more softly, when a value trips the outer ceiling guard. Same contract as
    /// the empty-macro nudge: offer a rescan, never hard-block.
    @State private var showingPlausibilityReview = false
    /// The question asked in place of either nudge when the calories sit well above what the grams
    /// add up to, by an amount alcohol would explain: "Is this an alcoholic drink?". Same contract
    /// again: nothing is blocked, and "Remember it anyway" saves the food as it always was saved.
    @State private var showingAlcoholQuestion = false
    /// The whole grams of alcohol the person confirmed with "Yes, count the alcohol", for the
    /// numbers now on screen. Counted in the review gate's facts and stored on the saved food;
    /// never shown. Cleared when the numbers change (a rescan, an online lookup), because the
    /// figure was worked out from the old ones.
    @State private var confirmedAlcoholGrams: Int?
    /// Set by "Yes, count the alcohol" when something else about the numbers still needs a look, and
    /// consumed once the question has gone away: a dialog opened from inside a dismissing dialog's
    /// button is the same trap as ``pendingLabelScan`` describes, so the review dialog waits too.
    @State private var pendingPlausibilityReview = false
    /// Set by a dialog button that wants the label scanner, and consumed once the dialog has actually
    /// gone away. Assigning `showingLabelScanner` from INSIDE a dismissing confirmation dialog is this
    /// project's documented covered-destination trap: the push is swallowed and the button does
    /// nothing. Both nudges route through this flag rather than setting the destination directly.
    ///
    /// - Note: NOT covered by a UI test, and the reason is structural rather than an oversight.
    ///   `BarcodeNotFoundView` is a navigation destination reached only after a live camera scan
    ///   returns an unrecognised payload, which XCUITest cannot synthesise on a simulator. The one
    ///   place it is constructed with an injectable `prefilledScan` is `FoodView.swift`, and every
    ///   route to it on launch would need a new `FernletSheet` case presented from there or from
    ///   `ContentView` — both outside this change. The follow-up is small and specific: add a
    ///   `FERNLET_UI_TEST_OPEN_BARCODE_NOT_FOUND` hook to `UITestSupport` in the same shape as
    ///   `shouldOpenJournalEditor`, present `BarcodeNotFoundView(prefilledScan:)` from it with a
    ///   contradictory synthetic scan, and assert that "Rescan the nutrition label" reaches the
    ///   label camera. Until then the handoff above is order-independent by construction rather
    ///   than by test.
    @State private var pendingLabelScan = false
    /// Once the food is saved we show the "Remembered" (11c) confirmation and hold the item; the
    /// user's "Done" tap fires `onCreated`, so the create logic itself is unchanged — we only give
    /// the confirmation its moment before the flow dismisses.
    @State private var rememberedItem: FoodItem?
    /// Set when the save comes back empty, so a failed "Remember this food" tap says something instead
    /// of leaving the screen unchanged.
    @State private var saveNotice: String?
    /// The Open Food Facts product this screen was prefilled from, if the user looked the barcode up.
    /// Cleared when they rescan the label, because the numbers are then their own.
    @State private var onlineImport: OpenFoodFactsProduct?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Group {
            if let rememberedItem {
                // b3-remembered: Done top right is the way on (the serving step), no Back.
                RememberedConfirmationView(item: rememberedItem) {
                    onCreated(rememberedItem)
                }
                .toolbar(.hidden, for: .navigationBar)
            } else {
                namingScreen
                    .foodSheetPushedPage("Remember product", back: backTitle)
            }
        }
        .foodSheetBackground()
        // Always pushed (the meal sheet's or the recipe editor's stack), so the name field's
        // keyboard "Done" is declared on the page: a Done outside the stack never reaches it.
        .keyboardDoneToolbar()
        .onAppear {
            // Seed the macros the auto-router already read (once — don't clobber a rescan).
            if scanResult == nil, let prefilledScan {
                scanResult = prefilledScan
                if trimmedName.isEmpty, let servingSize = prefilledScan.servingSize, servingSize.isEmpty == false {
                    name = ScannedItemName.prefill(servingSize: servingSize)
                }
            }
        }
        // Pushed inside a tab's stack (the recipe editor's barcode flow): a re-tap of the tab asks
        // before it pops a named or scanned food that has not been remembered yet.
        .tabReselectDraft(isDirty: hasUnrememberedInput)
    }

    /// Whether the screen holds a name or scanned macros that "Remember this food" has not saved.
    private var hasUnrememberedInput: Bool {
        rememberedItem == nil && (!trimmedName.isEmpty || scanResult != nil)
    }

    // MARK: Naming screen (11b)

    /// The scrolling half of the naming screen (`b3-remember` draft 2, "quieter"): the one-line header
    /// beside a small companion, the name first, Open Food Facts as one button, the optional label
    /// scan, then the macro tiles. Split out of ``namingScreen`` so both stay inside the 60-line body
    /// budget (R4).
    private var namingFormBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                namingHeader

                FoodSheetField("What should we call it?") {
                    TextField("Hazelnut oat bar", text: $name, prompt: .fieldPrompt("Hazelnut oat bar"))
                        .sheetTextInput()
                }

                if let lookupBarcode = OpenFoodFactsBarcode(scanned: barcode) {
                    OpenFoodFactsLookupCard(store: store, barcode: lookupBarcode, onFound: applyOnlineImport)
                }

                labelScanButton

                macroSection
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
    }

    /// The naming screen with everything a tap on "Remember this food" can lead to. Split in three
    /// (``namingStack``, ``namingStackWithNudges``, this) so each stays inside the 60-line body
    /// budget (R4).
    private var namingScreen: some View {
        namingStackWithNudges
            .fernletPrompt(
                "Is this an alcoholic drink?",
                isPresented: $showingAlcoholQuestion,
                tone: .serious
            ) {
                alcoholQuestionButtons
            } message: {
                Text("Its calories are higher than its protein, carbs and fat add up to. Alcohol would explain the difference.")
            }
            // Every dialog hands the label scanner over through `pendingLabelScan`, consumed once
            // the dialog is gone (see the flag's declaration), and the question hands the review
            // dialog over through `pendingPlausibilityReview` the same way. Every binding is watched
            // because whichever of "the action ran" and "the dialog dismissed" happens second is
            // what completes the handoff.
            .onChange(of: pendingLabelScan) { _, _ in consumePendingLabelScan() }
            .onChange(of: showingEmptyMacroNudge) { _, _ in consumePendingLabelScan() }
            .onChange(of: showingPlausibilityReview) { _, _ in consumePendingLabelScan() }
            .onChange(of: showingAlcoholQuestion) { _, _ in
                consumePendingLabelScan()
                consumePendingPlausibilityReview()
            }
            .onChange(of: pendingPlausibilityReview) { _, _ in consumePendingPlausibilityReview() }
            .navigationDestination(isPresented: $showingLabelScanner) {
                NutritionLabelCameraSheet(showCalories: store.settings.showCalories,
                                          backTitle: String(localized: "Remember")) { result in
                    scanResult = result
                    // The user's own scan replaces Open Food Facts' numbers, so the save is theirs,
                    // and a "Yes" about the old numbers says nothing about the new ones.
                    onlineImport = nil
                    confirmedAlcoholGrams = nil
                    if trimmedName.isEmpty, let servingSize = result.servingSize, servingSize.isEmpty == false {
                        name = ScannedItemName.prefill(servingSize: servingSize)
                    }
                }
            }
    }

    /// The form, the line a failed save leaves, and the save bar.
    private var namingStack: some View {
        VStack(spacing: 0) {
            namingFormBody

            if let saveNotice {
                FernletNotice(text: Text(saveNotice), tone: .warn) { EmptyView() }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 8)
            }

            SheetSaveBar(label: "Remember this food", disabled: trimmedName.isEmpty) {
                attemptSave()
            }
        }
    }

    /// ``namingStack`` with the two older nudges: "No macros yet" and the plausibility review.
    private var namingStackWithNudges: some View {
        namingStack
            .fernletPrompt(
                "No macros yet",
                isPresented: $showingEmptyMacroNudge,
                tone: .ask
            ) {
                FernletPromptButton("Scan the nutrition label") { pendingLabelScan = true }
                FernletPromptButton("Remember it anyway") { rememberFood(countingAlcohol: confirmedAlcoholGrams) }
                FernletPromptButton("Cancel", role: .cancel) { }
            } message: {
                Text(verbatim: emptyMacroMessage)
            }
            .fernletPrompt(
                reviewTitle,
                isPresented: $showingPlausibilityReview,
                tone: .serious
            ) {
                FernletPromptButton("Rescan the nutrition label") { pendingLabelScan = true }
                // After "Yes, count the alcohol" this is the food WITH its alcohol: the person
                // answered that question, and this dialog is about what else is wrong.
                FernletPromptButton("Remember it anyway") { rememberFood(countingAlcohol: confirmedAlcoholGrams) }
                FernletPromptButton("Cancel", role: .cancel) { }
            } message: {
                // Already-localized copy from the gate's findings, so it goes through verbatim rather
                // than being looked up a second time as a key.
                Text(verbatim: reviewMessage)
            }
    }

    /// The four answers to "Is this an alcoholic drink?". "No" is the review dialog's own rescan,
    /// and "Remember it anyway" is the save as it was before the question existed: no alcohol.
    @FernletPromptButtons private var alcoholQuestionButtons: [FernletPromptButton] {
        FernletPromptButton("Yes, count the alcohol") { countConfirmedAlcohol() }
        FernletPromptButton("No, rescan the nutrition label") { pendingLabelScan = true }
        FernletPromptButton("Remember it anyway") { rememberFood(countingAlcohol: nil) }
        FernletPromptButton("Cancel", role: .cancel) { }
    }

    /// A tap on "Remember this food". Saving here also logs the meal (via `onCreated`), so the
    /// numbers are looked at first, softly: every dialog offers a rescan and none is a wall
    /// (``RememberProductSaveGate`` says which applies).
    private func attemptSave() {
        switch saveDecision {
        case .noMacrosNudge:
            // An all-zero food would quietly log a meal that counts for nothing.
            showingEmptyMacroNudge = true
        case .alcoholQuestion:
            // The figure is worked out again on "Yes" (`countConfirmedAlcohol`), from the numbers
            // on screen at that moment; it is never shown, so nothing is held for the dialog.
            showingAlcoholQuestion = true
        case .review:
            // The numbers are present but disagree with each other (fix 1.14).
            showingPlausibilityReview = true
        case .save:
            rememberFood(countingAlcohol: confirmedAlcoholGrams)
        }
    }

    /// "Yes, count the alcohol": keeps the proposed grams for the numbers on screen, then saves,
    /// unless something else about them still needs a look. In that case the review dialog follows
    /// (once the question has gone, through `pendingPlausibilityReview`) instead of a silent save.
    private func countConfirmedAlcohol() {
        // Nothing to count if the numbers changed under the dialog (an online lookup landing):
        // the next tap on "Remember this food" decides afresh.
        guard case .alcoholQuestion(let grams) = saveDecision else { return }
        confirmedAlcoholGrams = grams
        // Decided from the figure itself, not from the state just written.
        let counted = Self.reviewFacts(scan: scanResult, imported: onlineImport, confirmedAlcoholGrams: grams)
        let next = RememberProductSaveGate.decision(
            for: counted, servingMilliliters: reviewServingMilliliters, macrosAreEmpty: macrosAreEmpty
        )
        guard next == .review else {
            rememberFood(countingAlcohol: grams)
            return
        }
        pendingPlausibilityReview = true
    }

    /// The one-line header beside a small companion (draft 2: "We haven't met this one").
    private var namingHeader: some View {
        HStack(spacing: 12) {
            FernletIconTile(size: 48) { headerCompanion }
                .accessibilityHidden(true)
            Text("We haven't met this one")
                .font(look == nil ? .fernlet(.header) : FernletFramedFont.cardTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// The companion beside the header: its pixel sprite, still, in the World look (`b3-remember`);
    /// today's face without it.
    @ViewBuilder private var headerCompanion: some View {
        if look != nil {
            let state = store.liveCompanionState
            let companion = WorldCompanionLook(appearance: store.settings.companionAppearance, state: state, asleep: false)
            WorldCompanionCanvas(grid: WorldCompanionPainter.paint(state: state, look: companion, pose: WorldCompanionPose()),
                                 scale: 2)
                .frame(width: WorldCompanionSprite.size(scale: 2).width, height: WorldCompanionSprite.size(scale: 2).height)
        } else {
            CompanionFace().frame(width: 36, height: 36)
        }
    }

    /// The optional "scan the nutrition label" row, a dashed framed card wired to the label scanner.
    private var labelScanButton: some View {
        Button {
            showingLabelScanner = true
        } label: {
            HStack(spacing: 14) {
                FernletIconTile(size: 44) { WorldSpriteView(sprite: FoodSprites.doc, scale: 3) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(scanResult == nil ? "Scan the nutrition label" : "Rescan the nutrition label")
                        .font(FoodFont.rowName)
                        .foregroundStyle(look?.text ?? Color.bark)
                    Text("optional — we'll read the macros for you")
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FernletIcon(.chevron, scale: 2)
            }
            .padding(14)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(look?.ink ?? Color.moss.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Macros, per serving — grams only, NEVER a calorie value: three framed tiles with the pixel
    /// drumstick, wheat and drop, each over its macro's colour bar.
    private var macroSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Macros, per serving")
                Spacer(minLength: 8)
                Text("grams — no calories here")
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.softTaupe)
            }

            HStack(spacing: 10) {
                FoodMacroTile(kind: .protein, grams: scanResult?.protein ?? 0)
                FoodMacroTile(kind: .carbs, grams: scanResult?.carbs ?? 0)
                FoodMacroTile(kind: .fat, grams: scanResult?.fat ?? 0)
            }

            if let servingSize = scanResult?.servingSize, servingSize.isEmpty == false {
                Text("Per serving: \(servingSize)")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The fix-1.14 plausibility + completeness report for the current scan, computed over the OCR
    /// result with its optionals INTACT — a label line the scanner never read stays `nil` here
    /// instead of becoming a claim that the product contains none of that nutrient.
    ///
    /// Taken from ``reviewFacts(scan:imported:confirmedAlcoholGrams:)``, which is the scan's own
    /// facts plus the alcohol the food is known to carry, so a drink whose alcohol is counted is
    /// not told its calories disagree with its grams.
    private var plausibility: NutritionPlausibilityReport {
        NutritionPlausibility.report(for: reviewFacts)
    }

    /// The numbers the save gate checks, for what is on screen now.
    private var reviewFacts: NutritionFacts {
        Self.reviewFacts(scan: scanResult, imported: onlineImport, confirmedAlcoholGrams: confirmedAlcoholGrams)
    }

    /// The serving the proposed alcohol must fit in, when the numbers on screen are a product
    /// record's.
    private var reviewServingMilliliters: Double? {
        Self.reviewServingMilliliters(scan: scanResult, imported: onlineImport)
    }

    /// Which dialog, if any, a tap on "Remember this food" leads to right now.
    private var saveDecision: RememberProductSaveGate.Decision {
        RememberProductSaveGate.decision(
            for: reviewFacts, servingMilliliters: reviewServingMilliliters, macrosAreEmpty: macrosAreEmpty
        )
    }

    /// The numbers the save gate checks: the facts of what is about to be saved, with its alcohol.
    ///
    /// * **An Open Food Facts product whose values are still the lookup's** (the save that keeps
    ///   its provenance, ``savesAsOnlineImport(scan:imported:)``) is checked from
    ///   `OpenFoodFactsProduct.nutritionFacts`. Those are the scan model's numbers plus the one
    ///   thing the scan model cannot carry: the grams of alcohol the record's stated strength
    ///   gives, which the saved food gets too. Checking the scan model instead told a lager that
    ///   states 5.5 % vol that its numbers "don't add up".
    /// * **Anything else** (a label the camera read, or one scanned again after a lookup) is
    ///   checked from the scan itself and carries no alcohol. A rescan makes the numbers the
    ///   label's, on the label's serving, which is not the basis the record's grams were worked
    ///   out for, so the record's alcohol is not carried across; if the label's calories show the
    ///   gap, the question is asked about it. A missing scan is an empty one, as in
    ///   ``plausibility(ofScan:)``.
    ///
    /// `confirmedAlcoholGrams`, the person's "Yes, count the alcohol", is then counted in place of
    /// whatever the facts carried, exactly as the save stores it.
    static func reviewFacts(
        scan: NutritionLabelResult?,
        imported: OpenFoodFactsProduct?,
        confirmedAlcoholGrams: Int? = nil
    ) -> NutritionFacts {
        let scanned = (scan ?? NutritionLabelResult()).nutritionFacts
        guard let imported, savesAsOnlineImport(scan: scan, imported: imported) else {
            return RememberProductSaveGate.counting(confirmedAlcoholGrams, in: scanned)
        }
        return RememberProductSaveGate.counting(confirmedAlcoholGrams, in: imported.nutritionFacts ?? scanned)
    }

    /// The size of the serving the numbers describe, in millilitres, for the fit test on the
    /// proposed alcohol: the record's, while the values on screen are still an Open Food Facts
    /// product's; nil for a label the camera read, whose serving line is free text.
    static func reviewServingMilliliters(scan: NutritionLabelResult?, imported: OpenFoodFactsProduct?) -> Double? {
        guard let imported, savesAsOnlineImport(scan: scan, imported: imported) else { return nil }
        return imported.servingMilliliters
    }

    /// The same report for a scan that MAY NOT HAVE HAPPENED YET, which on this screen is the
    /// ordinary case rather than the edge one.
    ///
    /// The nil branch substitutes an EMPTY `NutritionLabelResult` rather than a `.clean` report, and
    /// the difference is the whole point. `.clean` names no missing fields, so the "Still missing: …"
    /// line vanished in the dominant trigger of the empty-macro nudge: this screen has no manual
    /// macro entry, so "nothing scanned yet" IS the four-silent-zeros case the nudge exists to warn
    /// about. An empty result reports every core field as missing, which is the truth. Nothing is
    /// reported, so no arithmetic finding can fire either way — which is exactly why the regression
    /// was invisible, and why it is pinned by a test rather than left to review.
    ///
    /// No food name is passed, deliberately. The name would resolve the 21 CFR 101.9(j)(4)
    /// insignificant-nutrient exemption, and that exemption is for a food bearing no nutrition
    /// information — a barcoded packaged product with a Nutrition Facts panel is outside it by
    /// definition. Its home is the hand-typed custom-food seam, not this screen.
    static func plausibility(ofScan scan: NutritionLabelResult?) -> NutritionPlausibilityReport {
        (scan ?? NutritionLabelResult()).plausibilityReport()
    }

    /// The findings the review dialog speaks about. Arithmetic contradictions outrank the outer
    /// ceiling guard, so they are shown alone when present; a ceiling on its own gets the softer
    /// wording instead. (`allReportedValuesZero` never reaches here — every reported value being
    /// zero implies empty macros, which `macrosAreEmpty` catches first with copy written for it.)
    /// The rule itself lives with the gate, which decides from the same list whether to show it.
    private var reviewFindings: [NutritionPlausibilityFinding] {
        RememberProductSaveGate.reviewFindings(in: plausibility)
    }

    /// The dialog's title, which must match the CLASS of finding being shown: a curve-fitted ceiling
    /// is a "have another look", never a claim that the user's arithmetic is broken.
    private var reviewTitle: LocalizedStringKey {
        reviewFindings.contains(where: { !$0.isAdvisory })
            ? "These numbers don't add up"
            : "Worth a second look"
    }

    /// Up to three findings (with an honest "and N more" tail), plus the completeness line naming
    /// what was never filled in.
    private var reviewMessage: String {
        [NutritionPlausibilityReport.message(for: reviewFindings, limit: 3), missingMacrosMessage]
            .compactMap { $0 }
            .joined(separator: "\n\n")
    }

    /// The empty-macro nudge's copy, plus the same completeness line — so the user is TOLD which
    /// values are about to be stored as zero before they choose "Remember it anyway".
    private var emptyMacroMessage: String {
        let lead = String(localized: "Without macros this logs as 0g, so it won't count toward your day. Scan the label to add them — or remember it now and fill them in later.")
        guard let missingMacrosMessage else { return lead }
        return lead + "\n\n" + missingMacrosMessage
    }

    /// "Still missing: …" for the fields this screen can meaningfully name.
    ///
    /// Calories are dropped: this screen states outright that it deals in grams and shows no calorie
    /// figure, and Fernlet derives energy from the macros anyway, so naming it would point at a box
    /// that does not exist here. Serving size and the three macros are exactly the values that would
    /// otherwise be stored as a silent zero, which is what §26 asks to be named.
    private var missingMacrosMessage: String? {
        Self.missingMacrosMessage(forScan: scanResult)
    }

    /// The same line for an arbitrary (possibly absent) scan, so the copy the user actually reads is
    /// reachable from a test — including the no-scan case, where it must name serving size and all
    /// three macros rather than saying nothing at all.
    static func missingMacrosMessage(forScan scan: NutritionLabelResult?) -> String? {
        NutritionPlausibilityReport.missingFieldsMessage(
            for: plausibility(ofScan: scan).missingFields.filter { $0 != .calories }
        )
    }

    /// True when nothing has filled in the macros yet (no label scanned, or a scan that read all
    /// zeros) — the case where remembering-and-logging would contribute nothing to the day.
    ///
    /// - Note: no insignificant-nutrient exemption here, and that is deliberate. Wiring 21 CFR
    ///   101.9(j)(4) into this screen was wrong twice over: the exemption is for a food that bears no
    ///   nutrition information, which a barcoded product is not, and keying it off the typed name
    ///   silently disabled this nudge for anyone who happened to call their unscanned product
    ///   "coffee" — saving 0 g with no warning at all.
    private var macrosAreEmpty: Bool {
        (scanResult?.protein ?? 0) == 0 && (scanResult?.carbs ?? 0) == 0 && (scanResult?.fat ?? 0) == 0
    }

    /// Pushes the label scanner once the flag is set AND no nudge dialog is still on screen.
    ///
    /// Deliberately order-independent: SwiftUI does not promise whether a confirmation dialog's
    /// button action runs before or after its `isPresented` binding flips, so this is watched from
    /// the flag and every dialog's binding and simply fires on whichever change makes all the
    /// conditions true.
    private func consumePendingLabelScan() {
        guard pendingLabelScan, !showingEmptyMacroNudge, !showingPlausibilityReview,
              !showingAlcoholQuestion else { return }
        pendingLabelScan = false
        showingLabelScanner = true
    }

    /// Shows the review dialog once "Yes, count the alcohol" has asked for it AND the question has
    /// gone. Order-independent for the same reason as ``consumePendingLabelScan()``.
    private func consumePendingPlausibilityReview() {
        guard pendingPlausibilityReview, !showingAlcoholQuestion else { return }
        pendingPlausibilityReview = false
        showingPlausibilityReview = true
    }

    /// Persist the named product as a user `FoodItem` and hand off to the "Remembered" confirmation
    /// (whose "Done" fires `onCreated`, logging the meal). Shared by the save bar and every dialog's
    /// "Remember it anyway" so the create logic stays in one place.
    ///
    /// - Parameter alcoholGrams: the alcohol the person confirmed with "Yes, count the alcohol",
    ///   stored on the food and counted in its calories; nil when they did not (the food is then
    ///   saved as it always was: a scanned label with none, a product record with its own).
    private func rememberFood(countingAlcohol alcoholGrams: Int?) {
        // Open Food Facts' numbers, still unchanged since the lookup, are saved with their provenance
        // (and their licence notice) rather than as a hand-entered food.
        if let onlineImport, Self.savesAsOnlineImport(scan: scanResult, imported: onlineImport) {
            rememberOnlineImport(onlineImport, confirmedAlcoholGrams: alcoholGrams)
            return
        }
        // The `?? 0`s in `manualInput` are the collapse the gate exists to warn about — and they stay, because
        // `ManualRecipeIngredientInput` and `Macros` store the macros as non-optional grams (the scan
        // itself reads whole grams) and this round does not change that schema. What the gate buys is that the collapse is no longer
        // SILENT: whichever nudge applies has already named the fields about to be stored as zero
        // (`missingMacrosMessage`) and the user chose "Remember it anyway". Naming-then-storing is
        // what §26 asks for; making absence representable all the way to disk is a schema question
        // for the ledger, not a change to make behind a save button.
        let input = Self.manualInput(
            named: trimmedName, scan: scanResult, barcode: barcode, confirmedAlcoholGrams: alcoholGrams
        )
        // Scanned, or added by hand on this page: a food of its own, so it starts in the household (owner, 2026-12-12).
        guard let item = store.saveCustomIngredient(input, start: .shared()) else {
            // Recovery: tell the user rather than swallowing the failed save silently.
            reportSaveFailure(String(localized: "barcode.rememberFood.saveFailed",
                                     defaultValue: "Fernlet couldn't save that food — give it a name and try again.",
                                     comment: "Barcode name-it screen: remembering the scanned food failed"))
            FernletAuditLog.log(
                "barcode.rememberFood.failed",
                context: ["reason": "saveCustomIngredient returned nil"]
            )
            return
        }
        reportRemembered(item)
    }

    /// The hand-entered food a scanned label is saved as: one serving with the label's three
    /// macros, its micronutrients, the barcode, and the alcohol the person confirmed, if any.
    ///
    /// The alcohol rides as the row's unseen grams (`ManualRecipeIngredientInput.alcohol`), which
    /// the saved food counts in its calories at 7 kcal a gram and shows nowhere. Without it a beer
    /// label that reads 150 kcal is saved as the 60 its carbohydrate and protein add up to. A
    /// figure below zero counts as none.
    static func manualInput(
        named name: String,
        scan: NutritionLabelResult?,
        barcode: String,
        confirmedAlcoholGrams: Int?
    ) -> ManualRecipeIngredientInput {
        let micros = scan?.micronutrients()
        return ManualRecipeIngredientInput(
            name: name,
            quantity: 1,
            unit: RecipeUnit.serving.rawValue,
            protein: Double(scan?.protein ?? 0),
            carbs: Double(scan?.carbs ?? 0),
            fat: Double(scan?.fat ?? 0),
            scannedMicronutrients: micros?.hasAnyValue == true ? micros : nil,
            barcode: barcode,
            alcohol: Double(max(confirmedAlcoholGrams ?? 0, 0)),
            servingDescription: scan?.servingSize.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    // MARK: Optional online lookup (tracker §3.3)

    /// Prefills the screen from a product Open Food Facts knows: its name when the user has not typed
    /// one, and its values as this screen's scan model so the review gate runs over them. Nothing is
    /// saved here — the user still has to tap "Remember this food".
    private func applyOnlineImport(_ product: OpenFoodFactsProduct) {
        onlineImport = product
        if trimmedName.isEmpty, let suggested = product.suggestedName {
            name = suggested
        }
        if let imported = product.labelResult() {
            scanResult = imported
            // A "Yes" given about the numbers this replaces says nothing about the record's.
            confirmedAlcoholGrams = nil
        }
    }

    /// Saves the reviewed Open Food Facts product under the name on screen, as a `.openFoodFacts`
    /// user food, and hands off to the "Remembered" confirmation (whose "Done" leads to the serving
    /// step — the meal is logged only there).
    ///
    /// `confirmedAlcoholGrams` is the person's "Yes, count the alcohol" for a record that states no
    /// strength; nil keeps the alcohol the record's own strength gives (none, for most products).
    private func rememberOnlineImport(_ product: OpenFoodFactsProduct, confirmedAlcoholGrams: Int?) {
        guard let item = store.saveOpenFoodFactsFood(
            product, named: trimmedName, confirmedAlcoholGrams: confirmedAlcoholGrams
        ) else {
            reportSaveFailure(String(localized: "barcode.onlineImport.saveFailed",
                                     defaultValue: "Fernlet couldn't save that food — give it a name and try again.",
                                     comment: "Shown under the barcode naming screen when saving a product found on Open Food Facts failed."))
            FernletAuditLog.log(
                "barcode.rememberOnlineImport.failed",
                context: ["reason": "saveOpenFoodFactsFood returned nil"]
            )
            return
        }
        reportRemembered(item)
    }

    /// A remembered food hands off to the "Remembered" confirmation, felt as `done` (§7): a save the
    /// person asked for that nothing else confirms in place.
    private func reportRemembered(_ item: FoodItem) {
        saveNotice = nil
        rememberedItem = item
        FernletFeedback.system.play(.done)
    }

    /// A failed "Remember this food" says so three ways (A6): the line under the field, the error
    /// haptic, and VoiceOver — which used to hear nothing, because nothing moves focus to the line.
    private func reportSaveFailure(_ message: String) {
        saveNotice = message
        FernletFeedback.system.play(.failed)
        FernletAnnouncer.system.announce(.error, resolved: message)
    }

    /// Whether a save should keep Open Food Facts provenance: only while the values on screen are
    /// still exactly the ones the lookup produced. A label the user scanned since then makes the
    /// numbers theirs; a product that had no usable nutrition never carries OFF provenance.
    static func savesAsOnlineImport(scan: NutritionLabelResult?, imported: OpenFoodFactsProduct) -> Bool {
        guard let scan, let importedScan = imported.labelResult() else { return false }
        return scan == importedScan
    }
}

// MARK: - Remembered confirmation (b3-remembered)

/// The soft "Remembered" success state (`b3-remembered`, approved 2026-10-24): Done top right (the way
/// on to the serving step), a framed moss medal with a pixel tick, a warm line naming the food, and the
/// food on a framed card with its macros as coloured tags in grams (never calories). The Open Food Facts
/// credit shows when the numbers came from there.
struct RememberedConfirmationView: View {
    let item: FoodItem
    var onDone: () -> Void

    @State private var appeared = false
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(.plain)
                    .font(FernletFramedFont.sheetControl)
                    .foregroundStyle(look?.link ?? Color.moss)
                    .fernletTapTarget()
                    .accessibilityIdentifier("sheet.done")
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            ScrollView {
                VStack(spacing: 18) {
                    checkMedallion
                    messageBlock
                    foodChip
                    attribution
                }
                .padding(.horizontal, 18)
                .padding(.top, 40)
                .padding(.bottom, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.7)) { appeared = true }
        }
    }

    /// The framed moss medal with the pixel tick, scaling in on appear (still under Reduce Motion).
    private var checkMedallion: some View {
        ZStack {
            Circle().fill(look?.mark ?? Color.moss)
            Circle().strokeBorder(look?.ink ?? Color.clear, lineWidth: 3)
            WorldSpriteView(sprite: WorldSprites.check, scale: 6, tint: WorldPalette.gameCream)
        }
        .frame(width: 96, height: 96)
        .background { Circle().fill(look?.shadow ?? Color.clear).offset(y: 4) }
        .scaleEffect(appeared || reduceMotion ? 1 : 0.6)
        .opacity(appeared || reduceMotion ? 1 : 0)
        .accessibilityHidden(true)
    }

    /// "Remembered" plus the warm line naming the food.
    private var messageBlock: some View {
        VStack(spacing: 10) {
            Text("Remembered")
                .font(.custom(FernletFontName.frauncesSemiBold, size: 40, relativeTo: .largeTitle))
                .foregroundStyle(look?.text ?? Color.bark)
                .accessibilityAddTraits(.isHeader)

            Text("\(FoodNames.shown(item)) is in your foods now — scan it again and it'll log in a tap.")
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
        }
    }

    /// The licence notice for a food whose numbers came from an attributed source (Open Food Facts,
    /// ODbL) — already localized by the domain model.
    @ViewBuilder private var attribution: some View {
        if let attribution = item.source.attributionLine {
            Text(verbatim: attribution)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(look?.dim ?? Color.slate)
                .multilineTextAlignment(.center)
        }
    }

    /// The food on a framed card: the basket on a gold tile, its name, and P / C / F as tags.
    private var foodChip: some View {
        FernletCard {
            HStack(spacing: 13) {
                FernletIconTile(size: 44, fill: WorldPalette.rgb(0xF2D58A)) {
                    WorldSpriteView(sprite: WorldSprites.basket, scale: 2)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: FoodNames.shown(item))
                        .font(FoodFont.rowName)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .lineLimit(2)
                    FoodMacroTagRow(macros: item.macros)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(FoodNames.shown(item)), \(item.macros.protein) grams protein, \(item.macros.carbs) grams carbs, \(item.macros.fat) grams fat")
    }
}

// MARK: - Small pieces

/// One macro on Remember product (`b3-remember` draft 2): a framed tile with the macro's pixel icon
/// (drumstick, wheat, drop), the grams in bold, the name, and a bar in the macro's colour. Grams
/// only — this tile never renders or computes calories.
private struct FoodMacroTile: View {
    let kind: FoodMacroKind
    let grams: Int
    @Environment(\.fernletFramedLook) private var look

    private var name: LocalizedStringKey {
        switch kind {
        case .protein: "Protein"
        case .carbs: "Carbs"
        case .fat: "Fat"
        }
    }

    private var sprite: WorldSprite {
        switch kind {
        case .protein: FoodSprites.drumstick
        case .carbs: FoodSprites.wheat
        case .fat: FoodSprites.fatDrop
        }
    }

    var body: some View {
        FernletCard {
            VStack(spacing: 6) {
                WorldSpriteView(sprite: sprite, scale: 3)
                Text(verbatim: "\(grams)g")
                    .font(.custom(FernletFontName.dmSansBold, size: 22, relativeTo: .title3))
                    .foregroundStyle(look?.text ?? Color.bark)
                    .monospacedDigit()
                Text(name)
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
                kind.colour
                    .frame(height: 8)
                    .overlay(Rectangle().strokeBorder(look?.ink ?? Color.clear, lineWidth: 1.5))
            }
            .frame(maxWidth: .infinity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(Text(name)): \(grams) grams"))
    }
}

/// A small, friendly companion face for the "New to Fernlet" header (nice-to-have, decorative).
private struct CompanionFace: View {
    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [Color.fern, Color.moss],
                    center: UnitPoint(x: 0.36, y: 0.3), startRadius: 2, endRadius: 34
                )
            )
            .overlay {
                VStack(spacing: 5) {
                    HStack(spacing: 14) {
                        eye
                        eye
                    }
                    Capsule()
                        .fill(Color.bark.opacity(0.5))
                        .frame(width: 11, height: 5)
                }
            }
            .shadow(color: Color.moss.opacity(0.3), radius: 6, y: 4)
    }

    private var eye: some View {
        Capsule()
            .fill(Color.cream)
            .frame(width: 6, height: 8)
            .overlay(alignment: .bottom) {
                Circle()
                    .fill(Color.bark)
                    .frame(width: 3.5, height: 3.5)
                    .offset(y: -1)
            }
    }
}

#endif
