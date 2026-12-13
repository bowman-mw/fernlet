#if DEBUG
import AIContext
import AIProviders
import CoreGraphics
import Foundation
import UIKit

/// A stand-in for the iPhone's own model, for screenshots and UI tests: the model never runs in the
/// simulator. DEBUG only; a Release build holds no stand-in and no scene.
///
/// `FERNLET_UI_TEST_MEAL_PHOTO=<scene>` picks what it says. The scene names are test tokens. The answers are
/// what an iPhone 17 Pro Max really said of the 2026-12-12 test photos, so the sheet is seen with real
/// names and real grams.
struct MealPhotoStandInReader: MealPhotoReading {
    /// What the stand-in does with any photo.
    enum Scene: String, CaseIterable {
        /// A named tikka masala: three sure foods.
        case named
        /// Ramen, nobody's name on it: eight foods, seaweed unsure.
        case ramen
        /// A Caesar salad at 150 g of everything, which the limit on amounts catches.
        case salad
        /// An empty plate.
        case empty
        /// Never answers, so "Identifying..." stays up.
        case slow
        /// Fails, so the Vision reader answers.
        case fails
        /// This iPhone's model can't read pictures: today's Log meal.
        case unable
    }

    let scene: Scene
    var canReadPhotos: Bool { scene != .unable }

    func read(_ image: CGImage, payload: MealPhotoPayload, gate: FernletAIGate) async throws -> MealPhotoAnswer? {
        switch scene {
        case .named:
            return Self.answer("tikka masala", [("rice", 150, false), ("chicken", 120, false), ("tomato sauce", 100, false)])
        case .ramen:
            return Self.answer("ramen with meat sauce", [
                ("noodles", 150, false), ("meat", 100, false), ("egg", 40, false), ("corn", 50, false),
                ("seaweed", 30, true), ("green onions", 20, false), ("spinach", 25, false), ("broth", 120, false)
            ])
        case .salad:
            return Self.answer("salad", [
                ("lettuce", 150, false), ("chicken", 150, false), ("breadcrumbs", 150, false),
                ("cheese", 150, false), ("croutons", 150, false), ("dressing", 150, false)
            ])
        case .empty:
            return MealPhotoAnswer(showsFood: false, dish: "leftover meal", foods: [])
        case .slow:
            try await Task.sleep(for: .seconds(600))
            return nil
        case .fails:
            throw AIModelTimedOut(budget: AIModelDeadline.quickAnswer)
        case .unable:
            return nil
        }
    }

    private static func answer(_ dish: String, _ foods: [(String, Double, Bool)]) -> MealPhotoAnswer {
        MealPhotoAnswer(showsFood: true, dish: dish, foods: foods.map { MealPhotoFood(name: $0.0, grams: $0.1, isUnsure: $0.2) })
    }
}

extension UITestSupport {
    /// The stand-in `FERNLET_UI_TEST_MEAL_PHOTO` names, or nil on every other launch.
    static var mealPhotoReader: (any MealPhotoReading)? {
        ProcessInfo.processInfo.environment["FERNLET_UI_TEST_MEAL_PHOTO"]
            .flatMap(MealPhotoStandInReader.Scene.init(rawValue:))
            .map(MealPhotoStandInReader.init(scene:))
    }

    /// The photo Log meal opens with on such a launch: the file at `FERNLET_UI_TEST_MEAL_PHOTO_FILE` (a
    /// simulator can read the Mac's), else a plain drawn plate. Nil on every other launch.
    static var mealPhotoPicture: UIImage? {
        guard mealPhotoReader != nil else { return nil }
        let path = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_MEAL_PHOTO_FILE"]
        return path.flatMap(UIImage.init(contentsOfFile:)) ?? drawnPlate
    }

    /// A plate on a table, for a launch with no photo file.
    private static var drawnPlate: UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 640, height: 480)).image { context in
            UIColor(red: 0.55, green: 0.40, blue: 0.28, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
            UIColor(red: 0.97, green: 0.95, blue: 0.90, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 130, y: 50, width: 380, height: 380))
            UIColor(red: 0.85, green: 0.45, blue: 0.20, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 220, y: 130, width: 200, height: 200))
        }
    }
}
#else
import AIProviders
import UIKit

extension UITestSupport {
    /// Nil in Release: the stand-in exists only in DEBUG builds.
    static var mealPhotoReader: (any MealPhotoReading)? { nil }
    /// Nil in Release: the stand-in exists only in DEBUG builds.
    static var mealPhotoPicture: UIImage? { nil }
}
#endif
