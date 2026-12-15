import Foundation

#if canImport(UIKit)
import UIKit
import AIContext
import AIProviders
import FernletDomainModel
import FernletFoundation
import FoodCatalog
import AppServices

/// Read-side context the photo recognizer needs from the app store.
///
/// The ``MealResolutionContext`` host-protocol pattern again, so tests can drive the flow with a fake
/// host instead of a full `FernletStore` (the production conformer, via the extension below).
@MainActor
protocol MealPhotoRecognitionHost: AnyObject {
    var settings: FernletSettings { get }
    func resolveMeals(from description: String, type: MealType?, date: String?) async -> MealResolution
}

extension FernletStore: MealPhotoRecognitionHost {}

/// The result of an "Identify from photo" run — what ``MealPhotoRecognizer`` hands back to the meal
/// sheet.
///
/// Distinguishes AI-off (the entry point shouldn't even be offered) from nothing-recognized (offer
/// the gentle typed fallback) from a resolved description + resolution (always reviewed, never
/// silently committed).
enum MealPhotoRecognitionOutcome {
    /// Inference is off (`settings.aiStatus == .off`) — the entry point should not even be offered.
    case aiOff
    /// The classifier saw nothing food-like — offer the gentle "want to type it?" fallback.
    case nothingRecognized
    /// The composed description and the cascade's resolution — always shown in the review sheet.
    case resolved(description: String, resolution: MealResolution)
}

/// "Identify from photo": on-device Vision classification filtered to food labels composes a short
/// text description that feeds the EXISTING `resolveMeals` cascade; the result always pauses at the
/// normal pre-log review sheet (a photo guess never commits silently).
///
/// Gated on `aiStatus` like the other inference paths. The image never leaves the device. Here only the
/// composed text enters the already-audited cascade; on iOS 27 and later ``readMeal(_:type:host:)`` first
/// hands the one picture to the iPhone's own model (``reader``), and falls back to this Vision path when
/// the model gives no answer. The classifier and the reader are injectable so tests can fake both.
@MainActor
struct MealPhotoRecognizer {
    /// The Vision-backed food classifier — injectable so tests can fake image classification.
    var classifier: any FoodImageClassifying = VisionFoodImageClassifier()
    /// The on-device model's photo reader; nil where only Vision reads (iOS 26, no picture input).
    var reader: (any MealPhotoReading)?

    /// Classifies `photo`, composes a text description from any food labels, and runs it through the
    /// host's normal `resolveMeals` cascade.
    /// - Returns: `.aiOff` when inference is disabled, `.nothingRecognized` when no food labels were
    ///   found, or `.resolved` carrying the description plus the cascade's resolution for review.
    func identify(photo: UIImage, type: MealType?, host: any MealPhotoRecognitionHost) async -> MealPhotoRecognitionOutcome {
        guard host.settings.aiStatus != .off else { return .aiOff }
        let classifications: [FoodImageClassification]
        do {
            classifications = try await classifier.classifications(in: photo)
        } catch {
            // Recovery: the same gentle "want to type it?" path as an empty plate — but a broken
            // classifier is named in the audit log instead of looking like "nothing recognized".
            FernletAuditLog.log(
                "mealPhoto.classification.failed",
                context: ["error": error.localizedDescription]
            )
            return .nothingRecognized
        }
        guard let description = FoodImageTaxonomy.mealDescription(from: classifications) else {
            return .nothingRecognized
        }
        let resolution = await host.resolveMeals(from: description, type: type, date: nil)
        return .resolved(description: description, resolution: resolution)
    }

    /// Reads one photo for "Check this meal": the on-device model first, with the name the person gave it,
    /// then the Vision path when the model gave no answer (it declined, failed, ran out of time, or today's
    /// uses are gone). "No food" from the model is an answer, so Vision is not asked to disagree.
    ///
    /// Cancelling the calling task (Cancel, or the photo taken off) ends the read as `.stopped`, whatever
    /// the readers say afterwards.
    func readMeal(_ request: MealPhotoRequest, host: any MealPhotoRecognitionHost) async -> MealPhotoReadOutcome {
        guard host.settings.aiStatus != .off else { return .aiOff }
        if let answer = await modelAnswer(for: request) {
            guard !Task.isCancelled else { return .stopped }
            guard answer.showsFood else { return .nothingRecognized }
            if let draft = MealPhotoBinder.draft(
                from: answer, typedName: request.typedName, mealType: request.mealType,
                catalog: request.catalog, namesDish: request.language == .english
            ) { return .read(draft) }
            // The model saw food, but nothing Fernlet can count: one more try with today's reader.
        }
        guard !Task.isCancelled else { return .stopped }
        let outcome = await identify(photo: request.photo, type: request.mealType, host: host)
        guard !Task.isCancelled else { return .stopped }
        switch outcome {
        case .aiOff: return .aiOff
        case .nothingRecognized: return .nothingRecognized
        case .resolved(_, let resolution):
            return MealPhotoDraft(resolution: resolution, typedName: request.typedName).map(MealPhotoReadOutcome.read)
                ?? .matched(Self.forReview(resolution, typedName: request.typedName))
        }
    }

    /// A Vision meal for the typed meal's sheet: under the name the person typed, and with no recipe
    /// offered, because an amount guessed from a picture is too rough to keep.
    private static func forReview(_ resolution: MealResolution, typedName: String?) -> MealResolution {
        var resolution = resolution
        resolution.suggestedRecipe = nil
        resolution.offeredRecipes = []
        if let typedName, !resolution.meals.isEmpty { resolution.meals[0].name = typedName }
        return resolution
    }

    /// The model's answer about the photo, or nil when it gave none. A failure is named in the audit log
    /// and goes on to the Vision path; the person sees the same sheet either way (owner, 2026-12-12).
    private func modelAnswer(for request: MealPhotoRequest) async -> MealPhotoAnswer? {
        guard let reader, let picture = request.photo.uprightPicture(longestSide: Self.longestSide) else { return nil }
        let payload = MealPhotoPayload(
            mealName: request.typedName, place: request.place, promptLanguage: AIPromptLanguage(language: request.language)
        )
        do {
            return try await reader.read(picture, payload: payload, gate: request.gate)
        } catch {
            guard !Task.isCancelled else { return nil }
            FernletAuditLog.log("mealPhoto.modelRead.failed", context: ["error": error.localizedDescription])
            return nil
        }
    }

    /// The longest side, in pixels, of the picture the model reads: the size it was tested with.
    private static let longestSide: CGFloat = 1280
}

/// One "Identify from photo" tap: the picture, the name the person gave it, the place they are at, and
/// what the read needs of the app, all taken at the tap.
struct MealPhotoRequest {
    /// The meal's photo, as Log meal holds it.
    let photo: UIImage
    /// What the person calls the meal; nil when the field was empty.
    let typedName: String?
    /// The slot chosen; nil lets the name and the clock choose.
    let mealType: MealType?
    /// The food list the names bind to.
    let catalog: FoodCatalog
    /// The routing gate, which spends one of today's AI uses when the model runs.
    let gate: FernletAIGate
    /// The app's language: what the name may be typed in, and whether the dish's English name may be used.
    var language = FernletLanguage.app
    /// The place the person is at, as a hint for the model only (owner, 2026-12-14; `FernletStore.mealPhotoPlaceHint`).
    /// Never shown, never saved, and never given to the Vision path.
    var place: MealPhotoPlaceHint?
}

/// How one photo read for "Check this meal" ended.
enum MealPhotoReadOutcome {
    /// The person stopped it; there is nothing to show.
    case stopped
    /// AI features are off.
    case aiOff
    /// No food in the picture that Fernlet could name.
    case nothingRecognized
    /// The foods to check, tick by tick.
    case read(MealPhotoDraft)
    /// The Vision path's meal when it has no foods behind its numbers, so there is nothing to tick: it is
    /// checked on the sheet a typed meal uses.
    case matched(MealResolution)
}

private extension UIImage {
    /// The picture as it is seen: its rotation applied and its longest side at most `longestSide` pixels.
    /// A camera photo's `cgImage` is the sensor's, often lying on its side.
    func uprightPicture(longestSide: CGFloat) -> CGImage? {
        let longest = max(size.width, size.height) * scale
        guard longest > 0, longestSide > 0 else { return nil }
        let factor = min(1, longestSide / longest) * scale
        let target = CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }.cgImage
    }
}

#endif
