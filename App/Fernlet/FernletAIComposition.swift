import AIContext
import AIProviders

/// Composition-root factory for the AI provider seam. Its sole job is to construct the concrete
/// `AIDeviceCapabilityProviding` — `SystemLanguageModelCapabilityProvider`, which wraps the on-device
/// `SystemLanguageModel.default.availability` check and is the single slot-in point for the iOS 27
/// PCC/BYOK adapters.
///
/// It lives in its own file ON PURPOSE: naming `SystemLanguageModel…` matches the S3 grep-wall's
/// AI-facing marker, so the type is kept OUT of `FernletStore.swift` (which references many sealed
/// `Private*` stores and must not be treated as an AI prompt builder). This file names no sealed
/// store — it is a clean AI-facing file — so the wall stays satisfied while the store just calls this
/// factory.
enum FernletAIComposition {
    /// The production device-capability provider. Injectable at the store so a test can substitute a
    /// `StaticAIDeviceCapabilityProvider` (incapable device, cloud-reachable, …).
    static func defaultCapabilityProvider() -> AIDeviceCapabilityProviding {
        SystemLanguageModelCapabilityProvider()
    }

    /// The reader that names the foods in a meal photo with the iPhone's own model (iOS 27 and later).
    /// Injectable at the store, so a test can hand in a stand-in; a DEBUG screenshot run gets one too,
    /// because the model never runs in the simulator (`FERNLET_UI_TEST_MEAL_PHOTO`).
    static func defaultMealPhotoReader() -> any MealPhotoReading {
        UITestSupport.mealPhotoReader ?? FoundationMealPhotoReader()
    }
}
