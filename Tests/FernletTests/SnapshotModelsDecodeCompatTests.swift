// SnapshotModelsDecodeCompatTests.swift
// Forward-compatibility of the remaining synced-blob enum carriers: CompanionAppearance (settings),
// UserNutritionProfile / UserNutritionPreferences (settings), WorkoutProfile (settings), FoodItem
// (foodItems), DailyHealthScore (dailyScores), and TextureEntry (workshop). A raw value only a
// NEWER build knows must freeze to the field default and park in a side channel instead of throwing
// (a throw bricks the whole store into read-only recovery), survive re-save, re-adopt on upgrade,
// and clear on an explicit local edit.

import Foundation
import Testing
import FernletDomainModel

struct SnapshotModelsDecodeCompatTests {
    // MARK: - CompanionAppearance (the closet enums — settings, last-writer-wins synced)

    /// Glasses used to be one of the head accessory's choices, so a hat and glasses were exclusive. A blob
    /// written then decodes with glasses on the face and no hat; a new one keeps a hat and a face piece
    /// together, and a face piece only a newer build knows parks and survives a re-save.
    @Test func legacyGlassesAccessoryBecomesAFaceAccessory() throws {
        let legacy = try decode(CompanionAppearance.self, #"{"accessory": "glasses"}"#)
        #expect(legacy.accessory == .none && legacy.faceAccessory == .glasses)
        let tinted = try decode(CompanionAppearance.self, #"{"accessory": "glasses", "accessoryColor": "sun"}"#)
        #expect(tinted.faceAccessoryColor == .sun, "the glasses keep the colour they were worn in")
        let both = try decode(CompanionAppearance.self, #"{"accessory": "flower", "faceAccessory": "glasses"}"#)
        #expect(both.accessory == .flower && both.faceAccessory == .glasses)
        let resaved = try decode(CompanionAppearance.self, String(decoding: JSONEncoder().encode(both), as: UTF8.self))
        #expect(resaved.accessory == .flower && resaved.faceAccessory == .glasses)
        let newer = try decode(CompanionAppearance.self, #"{"accessory": "sprout", "faceAccessory": "monocle"}"#)
        #expect(newer.faceAccessory == .none && newer.unknownFaceAccessoryToken == "monocle")
        let kept = try encodeToObject(newer)
        #expect(kept["faceAccessory"] as? String == "none" && kept["unknownFaceAccessoryToken"] as? String == "monocle")
    }

    @Test func unknownAppearanceTokensFreezeAndParkPerField() throws {
        let appearance = try decode(CompanionAppearance.self, """
        {
          "bodyStyle": "hexagon",
          "palette": "fern",
          "bodyColor": "moss",
          "accessory": "crown",
          "accessoryColor": "sun",
          "clothing": "raincoat",
          "clothingColor": "aurora",
          "sideItem": "umbrella",
          "sideItemColor": "bark"
        }
        """)

        #expect(appearance.bodyStyle == .circle)
        #expect(appearance.unknownBodyStyleToken == "hexagon")
        #expect(appearance.palette == .fern)          // known values untouched
        #expect(appearance.unknownPaletteToken == nil)
        #expect(appearance.bodyColor == .moss)
        #expect(appearance.accessory == .sprout)
        #expect(appearance.unknownAccessoryToken == "crown")
        #expect(appearance.accessoryColor == .sun)
        #expect(appearance.clothing == CompanionClothing.none)
        #expect(appearance.unknownClothingToken == "raincoat")
        #expect(appearance.clothingColor == .terracotta)
        #expect(appearance.unknownClothingColorToken == "aurora")
        #expect(appearance.sideItem == CompanionSideItem.none)
        #expect(appearance.unknownSideItemToken == "umbrella")
        #expect(appearance.sideItemColor == .bark)
        #expect(appearance.unknownSideItemColorToken == nil)

        // Round trip: main keys carry old-strict-decodable values, tokens ride the side channels.
        let object = try encodeToObject(appearance)
        #expect(CompanionBodyStyle(rawValue: object["bodyStyle"] as? String ?? "") == .circle)
        #expect(object["unknownBodyStyleToken"] as? String == "hexagon")
        #expect(object["unknownClothingToken"] as? String == "raincoat")

        let second = try decode(CompanionAppearance.self, JSONEncoder().encode(appearance))
        #expect(second == appearance)
    }

    @Test func parkedAppearanceTokenThisBuildKnowsIsReadopted() throws {
        let appearance = try decode(CompanionAppearance.self, """
        {"bodyStyle": "circle", "unknownBodyStyleToken": "pear", "clothing": "none", "unknownClothingToken": "scarf"}
        """)
        #expect(appearance.bodyStyle == .pear)
        #expect(appearance.unknownBodyStyleToken == nil)
        #expect(appearance.clothing == .scarf)
        #expect(appearance.unknownClothingToken == nil)
    }

    @Test func wardrobeStyleKeyPathWriteClearsThePark() throws {
        var appearance = try decode(CompanionAppearance.self, """
        {"bodyStyle": "hexagon"}
        """)
        #expect(appearance.unknownBodyStyleToken == "hexagon")
        // The wardrobe bindings mutate via WritableKeyPath subscripts — those go through the
        // property setter, so the didSet clears the park like any explicit edit.
        let keyPath: WritableKeyPath<CompanionAppearance, CompanionBodyStyle> = \.bodyStyle
        appearance[keyPath: keyPath] = .softBlob
        #expect(appearance.bodyStyle == .softBlob)
        #expect(appearance.unknownBodyStyleToken == nil)
    }

    @Test func absentBodyColorStillDerivesFromPalette() throws {
        // Legacy behavior guard: with the bodyColor key absent, the default derives from the
        // (tolerantly decoded) palette exactly as before.
        let appearance = try decode(CompanionAppearance.self, """
        {"palette": "rose"}
        """)
        #expect(appearance.bodyColor == .rose)
    }

    // MARK: - UserNutritionProfile / UserNutritionPreferences (settings)

    @Test func unknownNutritionProfileTokensFreezeAndPark() throws {
        let profile = try decode(UserNutritionProfile.self, """
        {"age": 41, "weightPounds": 180, "heightInches": 70, "sex": "intersex", "activityLevel": "athlete"}
        """)
        #expect(profile.age == 41)
        #expect(profile.sex == .male)
        #expect(profile.unknownSexToken == "intersex")
        #expect(profile.activityLevel == .moderate)
        #expect(profile.unknownActivityLevelToken == "athlete")

        let second = try decode(UserNutritionProfile.self, JSONEncoder().encode(profile))
        #expect(second.unknownSexToken == "intersex")
        #expect(second.unknownActivityLevelToken == "athlete")

        var edited = profile
        edited.activityLevel = .active
        #expect(edited.unknownActivityLevelToken == nil)
        #expect(edited.unknownSexToken == "intersex")  // other field's park untouched
    }

    /// A new profile starts at Light (owner, 2026-12-12). Nobody who already has a profile moves: a saved
    /// Moderate stays Moderate, settings saved without a profile keep the earlier start, and an untouched
    /// older profile still reads as one nobody entered.
    @Test func aNewProfileStartsAtLightAndASavedOneKeepsItsLevel() throws {
        #expect(UserNutritionProfile().activityLevel == .light)
        let saved = try decode(UserNutritionProfile.self, Data("""
        {"age": 30, "weightPounds": 170, "heightInches": 68, "sex": "male", "activityLevel": "moderate"}
        """.utf8))
        #expect(saved.activityLevel == .moderate)
        #expect(saved.holdsTheDefaultValues)
        #expect(UserNutritionProfile().holdsTheDefaultValues)
        var edited = saved
        edited.activityLevel = .active
        #expect(!edited.holdsTheDefaultValues)

        let written = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FernletSettings()))
        var blob = try #require(written as? [String: Any])
        blob["userProfile"] = nil
        let older = try decode(FernletSettings.self, JSONSerialization.data(withJSONObject: blob))
        #expect(older.userProfile.activityLevel == .moderate)
    }

    /// The five meanings are all there and all different.
    @Test func everyActivityLevelSaysWhatItMeans() {
        let details = ActivityLevel.allCases.map(\.detail)
        #expect(details.allSatisfy { !$0.isEmpty })
        #expect(Set(details).count == ActivityLevel.allCases.count)
    }

    /// A fresh profile has no weight, height or sex until the person gives them (TestFlight review,
    /// 2026-12); a profile saved before the flags existed keeps its values as given.
    @Test func weightHeightAndSexStartNotGiven() throws {
        var fresh = UserNutritionProfile()
        #expect(fresh.givenWeightPounds == nil && fresh.givenHeightInches == nil && fresh.givenSex == nil)
        let round = try decode(UserNutritionProfile.self, JSONEncoder().encode(fresh))
        #expect(round.givenWeightPounds == nil && round.givenHeightInches == nil && round.givenSex == nil)

        fresh.weightPounds = 150
        fresh.sex = .female
        #expect(fresh.givenWeightPounds == 150 && fresh.givenSex == .female && fresh.givenHeightInches == nil)
        fresh.givenSex = nil
        #expect(fresh.givenSex == nil)

        let legacy = try decode(UserNutritionProfile.self, """
        {"age": 41, "weightPounds": 180, "heightInches": 70, "sex": "female", "activityLevel": "light"}
        """)
        #expect(legacy.givenWeightPounds == 180 && legacy.givenHeightInches == 70 && legacy.givenSex == .female)
    }

    /// With sex not given the targets sit between the two: neither the male nor the female numbers.
    @Test func anUnsetSexTakesTheMidpointOfTheTargets() {
        func targets(_ sex: BiologicalSex?) -> NutritionTargets {
            var settings = FernletSettings()
            settings.userProfile = UserNutritionProfile(age: 30, weightPounds: 170, heightInches: 68, sex: sex)
            return NutritionTargetCalculator.targets(for: settings)
        }
        let male = targets(.male), female = targets(.female), unset = targets(nil)
        #expect(female.calories < unset.calories && unset.calories < male.calories)
        #expect(unset.fiber >= 28)
    }

    @Test func unknownNutritionPreferenceTokensFreezeAndPark() throws {
        let preferences = try decode(UserNutritionPreferences.self, """
        {"dietaryPattern": "keto", "guidanceIntensity": "coachy"}
        """)
        #expect(preferences.dietaryPattern == .balanced)
        #expect(preferences.unknownDietaryPatternToken == "keto")
        #expect(preferences.guidanceIntensity == .steady)
        #expect(preferences.unknownGuidanceIntensityToken == "coachy")

        let readopted = try decode(UserNutritionPreferences.self, """
        {"dietaryPattern": "balanced", "unknownDietaryPatternToken": "lowerCarb", "guidanceIntensity": "steady"}
        """)
        #expect(readopted.dietaryPattern == .lowerCarb)
        #expect(readopted.unknownDietaryPatternToken == nil)
    }

    // MARK: - WorkoutProfile (settings; avoided sets are a safety field)

    @Test func unknownWorkoutProfileTokensParkWithoutThrowing() throws {
        let profile = try decode(WorkoutProfile.self, """
        {
          "avoidedMuscles": ["quads", "neckFlexors"],
          "avoidedMovements": ["hinge", "plyometric"],
          "experience": "elite",
          "trainingDaysPerWeek": 4
        }
        """)
        #expect(profile.avoidedMuscles == [.quads])
        #expect(profile.unknownAvoidedMuscleTokens == ["neckFlexors"])
        #expect(profile.avoidedMovements == [.hinge])
        #expect(profile.unknownAvoidedMovementTokens == ["plyometric"])
        #expect(profile.experience == .beginner)
        #expect(profile.unknownExperienceToken == "elite")
        #expect(profile.trainingDaysPerWeek == 4)

        // Re-save can't strip the newer build's avoided selections (un-avoiding is unsafe).
        let second = try decode(WorkoutProfile.self, JSONEncoder().encode(profile))
        #expect(second.unknownAvoidedMuscleTokens == ["neckFlexors"])
        #expect(second.unknownAvoidedMovementTokens == ["plyometric"])
        #expect(second.unknownExperienceToken == "elite")

        var edited = profile
        edited.experience = .intermediate  // WorkoutSetupView assigns the field directly
        #expect(edited.unknownExperienceToken == nil)
    }

    @Test func parkedAvoidedMuscleTokenIsReadopted() throws {
        let profile = try decode(WorkoutProfile.self, """
        {"avoidedMuscles": ["quads"], "unknownAvoidedMuscleTokens": ["calves"]}
        """)
        #expect(profile.avoidedMuscles == [.quads, .calves])
        #expect(profile.unknownAvoidedMuscleTokens.isEmpty)
    }

    // MARK: - FoodItem (blob foodItems)

    @Test func unknownFoodItemTokensFreezeAndPark() throws {
        // The unknown source is a token no build knows. This fixture used "openFoodFacts" until that
        // became a real `FoodItemSource` case (2026-09-24, the Open Food Facts barcode lookup) —
        // which is exactly how an older build still reads such a row, and is pinned at the end.
        let item = try decode(FoodItem.self, """
        {
          "name": "Mystery bar",
          "servingSize": 1,
          "servingUnit": "bar",
          "macros": {"protein": 10, "carbs": 20, "fat": 5},
          "category": "Snacks",
          "source": "futureSource",
          "dataType": "fortified",
          "tags": []
        }
        """)
        // Unknown source must not falsely claim USDA or AI provenance.
        #expect(item.source == .manual)
        #expect(item.unknownSourceToken == "futureSource")
        #expect(item.dataType == .srLegacy)
        #expect(item.unknownDataTypeToken == "fortified")

        let second = try decode(FoodItem.self, JSONEncoder().encode(item))
        #expect(second.unknownSourceToken == "futureSource")
        #expect(second.unknownDataTypeToken == "fortified")

        let readopted = try decode(FoodItem.self, """
        {
          "name": "Mystery bar", "servingSize": 1, "servingUnit": "bar",
          "macros": {"protein": 10, "carbs": 20, "fat": 5}, "category": "Snacks",
          "source": "manual", "unknownSourceToken": "usda", "tags": []
        }
        """)
        #expect(readopted.source == .usda)
        #expect(readopted.unknownSourceToken == nil)

        // The once-unknown token is a known one now: it decodes as its case and parks nothing.
        let openFoodFacts = try decode(FoodItem.self, """
        {
          "name": "Oat bar", "servingSize": 1, "servingUnit": "bar",
          "macros": {"protein": 4, "carbs": 30, "fat": 6}, "category": "Snacks",
          "source": "openFoodFacts", "tags": []
        }
        """)
        #expect(openFoodFacts.source == .openFoodFacts)
        #expect(openFoodFacts.unknownSourceToken == nil)
    }

    // MARK: - FoodItem.preciseMacros (decimal ingredient grams, 2026-09-29)

    @Test func anOlderWholeGramFoodItemDecodesWithNoFraction() throws {
        let item = try decode(FoodItem.self, """
        {
          "name": "House granola", "servingSize": 40, "servingUnit": "g",
          "macros": {"protein": 3, "carbs": 24, "fat": 5}, "category": "custom ingredient",
          "source": "manual", "tags": ["recipe", "custom"]
        }
        """)
        #expect(item.preciseMacros == nil)
        #expect(item.exactMacros == PreciseMacros(protein: 3, carbs: 24, fat: 5))
        #expect(try encodeToObject(item)["preciseMacros"] == nil)
    }

    @Test func aFractionRoundTripsAndOnlyAnAgreeingValidOneIsKept() throws {
        let kept = try decode(FoodItem.self, foodItemJSON(protein: 3, precise: #"{"protein":3.4,"carbs":24,"fat":5}"#))
        #expect(kept.exactMacros.protein == 3.4)
        #expect(try decode(FoodItem.self, JSONEncoder().encode(kept)) == kept)

        // Disagrees with `macros` (7.4 rounds to 7, not 3): dropped, the whole grams stand.
        let disagreeing = try decode(FoodItem.self, foodItemJSON(protein: 3, precise: #"{"protein":7.4,"carbs":24,"fat":5}"#))
        #expect(disagreeing.preciseMacros == nil)
        #expect(disagreeing.exactMacros.protein == 3)
        // Negative, whole, or over the ceiling: dropped too, never a decode failure.
        let negative = try decode(FoodItem.self, foodItemJSON(protein: 0, precise: #"{"protein":-0.4,"carbs":24,"fat":5}"#))
        #expect(negative.preciseMacros == nil)
        let whole = try decode(FoodItem.self, foodItemJSON(protein: 3, precise: #"{"protein":3,"carbs":24,"fat":5}"#))
        #expect(whole.preciseMacros == nil)
        let huge = try decode(FoodItem.self, foodItemJSON(protein: 20000, precise: #"{"protein":20000.4,"carbs":24,"fat":5}"#))
        #expect(huge.preciseMacros == nil)
        #expect(huge.macros.protein == 20000)
    }

    @Test func aDecodedFractionIsKeptAtTenthsAndCheckedBeforeRounding() throws {
        // 3.44 is kept as the 3.4 a field shows; it still rounds to the stored 3.
        let tenths = try decode(FoodItem.self, foodItemJSON(protein: 3, precise: #"{"protein":3.44,"carbs":24,"fat":5}"#))
        #expect(tenths.preciseMacros == PreciseMacros(protein: 3.4, carbs: 24, fat: 5))
        // 2.46 would SHOW as 2.5 and so count 3, not the stored 2: dropped, the whole grams stand.
        let disagreeingAtTenths = try decode(FoodItem.self, foodItemJSON(protein: 2, precise: #"{"protein":2.46,"carbs":24,"fat":5}"#))
        #expect(disagreeingAtTenths.preciseMacros == nil)
        #expect(disagreeingAtTenths.exactMacros.protein == 2)
        // A small negative would round to 0 at tenths (and 24.4 agrees with the stored 24), but validity
        // is checked on the raw value first.
        let negative = try decode(FoodItem.self, foodItemJSON(protein: 0, precise: #"{"protein":-0.04,"carbs":24.4,"fat":5}"#))
        #expect(negative.preciseMacros == nil)
    }

    private func foodItemJSON(protein: Int, precise: String) -> String {
        """
        {
          "name": "House granola", "servingSize": 40, "servingUnit": "g",
          "macros": {"protein": \(protein), "carbs": 24, "fat": 5}, "category": "custom ingredient",
          "source": "manual", "tags": [], "preciseMacros": \(precise)
        }
        """
    }

    // MARK: - DailyHealthScore (blob dailyScores; recomputable)

    @Test func unknownCompanionStateFreezesAndParks() throws {
        let score = try decode(DailyHealthScore.self, """
        {"dateKey": "2026-07-10", "score": 0.8, "companionState": "Sparkling"}
        """)
        #expect(score.companionState == .okay)
        #expect(score.unknownCompanionStateToken == "Sparkling")

        let second = try decode(DailyHealthScore.self, JSONEncoder().encode(score))
        #expect(second.unknownCompanionStateToken == "Sparkling")

        // Recomputing on this device assigns a known state, which clears the park.
        var recomputed = score
        recomputed.companionState = .thriving
        #expect(recomputed.unknownCompanionStateToken == nil)
    }

    // MARK: - TextureEntry.tags (blob workshop)

    @Test func unknownTextureTagsParkWithoutThrowing() throws {
        let entry = try decode(TextureEntry.self, """
        {"body": "note", "tags": ["tension", "sparkle"]}
        """)
        #expect(entry.tags == [.tension])
        #expect(entry.unknownTagTokens == ["sparkle"])

        let second = try decode(TextureEntry.self, JSONEncoder().encode(entry))
        #expect(second.tags == [.tension])
        #expect(second.unknownTagTokens == ["sparkle"])
    }

    // MARK: - Helpers

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try decode(type, Data(json.utf8))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }

    private func encodeToObject<T: Encodable>(_ value: T) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }
}
