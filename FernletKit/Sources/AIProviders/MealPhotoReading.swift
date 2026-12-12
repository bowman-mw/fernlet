import CoreGraphics
import Foundation
import AIContext

/// One food the on-device model saw in a meal photo: a name and a rough weight, never nutrition.
///
/// Untrusted model output. The app binds ``name`` to the food catalog, limits ``grams``, and shows
/// the result on "Check this meal"; every calorie and macro comes from the catalog.
public nonisolated struct MealPhotoFood: Sendable, Equatable {
    /// The food's plain English name ("white rice"), matched against the catalog and never drawn as is.
    public let name: String
    /// The model's guess of the edible grams for one person.
    public let grams: Double
    /// The model said "low": the review sheet shows the food unticked, with "Not sure".
    public let isUnsure: Bool

    /// A food as the model named it.
    public init(name: String, grams: Double, isUnsure: Bool = false) {
        self.name = name
        self.grams = grams
        self.isUnsure = isUnsure
    }
}

/// What the on-device model said about one meal photo.
public nonisolated struct MealPhotoAnswer: Sendable, Equatable {
    /// False when the picture shows no food left to eat. That is an answer, not a failure: the caller
    /// must not go on to ask another reader about the same picture.
    public let showsFood: Bool
    /// The dish in plain English menu words ("beef stew"); empty when there is none.
    public let dish: String
    /// The foods, biggest first, at most ``maximumFoods``.
    public let foods: [MealPhotoFood]

    /// The most foods one photo may name.
    public static let maximumFoods = 8

    /// An answer, its foods capped at ``maximumFoods`` and blank names dropped.
    public init(showsFood: Bool, dish: String, foods: [MealPhotoFood]) {
        let named = foods.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        self.showsFood = showsFood && !named.isEmpty
        self.dish = dish.trimmingCharacters(in: .whitespacesAndNewlines)
        self.foods = Array(named.prefix(Self.maximumFoods))
    }
}

/// Reads the foods in one meal photo, on this device.
///
/// The app holds one behind `FernletStore.mealPhotoReader`: ``FoundationMealPhotoReader`` in
/// production, a stand-in in tests and in the simulator, where the model never runs.
@MainActor
public protocol MealPhotoReading {
    /// Whether this iPhone's own model can read a picture right now. Not a budget check: Log meal asks
    /// "What do you call it?" whenever this is true, however many AI uses are left today.
    var canReadPhotos: Bool { get }

    /// The foods in `image`, an upright picture handed in by the caller for this one call.
    ///
    /// - Returns: The model's answer, or nil when it did not run (AI off, no uses left today, a model
    ///   that cannot read pictures), which sends the caller to the Vision reader.
    /// - Throws: The model's error, ``AIModelTimedOut``, or `CancellationError` when the person
    ///   stopped the read.
    func read(_ image: CGImage, payload: MealPhotoPayload, gate: FernletAIGate) async throws -> MealPhotoAnswer?
}
