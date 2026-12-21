import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Recipe step tags on screen (owner 2026-11-30): `RecipeStepTagText`'s one line, "Bake · 50–60 min ·
/// 350°F", and its spoken twin; the data export's step lines; the walker's tags looked up from the
/// recipe by position (`CookingStepTags`); and the editor timer's minute ladder (`StepTimerMath`).
/// Units and locale are passed in, so nothing here depends on the simulator's settings.
@MainActor
struct RecipeStepTagTextTests {
    private let us = Locale.MeasurementSystem.us
    private let metric = Locale.MeasurementSystem.metric
    private let english = Locale(identifier: "en_US")

    private func line(_ step: RecipeStep, _ system: Locale.MeasurementSystem = .us) -> String? {
        RecipeStepTagText.line(for: step, measurementSystem: system, locale: english)
    }

    private func spoken(_ step: RecipeStep, _ system: Locale.MeasurementSystem = .us) -> String? {
        RecipeStepTagText.spoken(for: step, measurementSystem: system, locale: english)
    }

    // MARK: - The written line

    @Test func theBriefsExamplesReadAsWritten() {
        #expect(line(RecipeStep(text: "Bake", durationSeconds: 50 * 60, durationUpToSeconds: 60 * 60, method: .bake,
                                heat: RecipeStepHeat(fahrenheit: 350))) == "Bake · 50–60 min · 350°F")
        #expect(line(RecipeStep(text: "Simmer", durationSeconds: 20 * 60, method: .simmer,
                                heat: RecipeStepHeat(hob: .mediumLow))) == "Simmer · 20 min · Medium-low")
        #expect(line(RecipeStep(text: "Chill", durationSeconds: 8 * 3600, method: .chill)) == "Chill · 8 hr")
        #expect(line(RecipeStep(text: "Seal", durationSeconds: 25 * 60, method: .pressureCook,
                                heat: RecipeStepHeat(appliance: .high))) == "Pressure cook · 25 min · High")
    }

    @Test func everyMethodHasAName() {
        let expected: [RecipeStepMethod: String] = [
            .simmer: "Simmer", .boil: "Boil", .bake: "Bake", .fry: "Fry", .grill: "Grill", .steam: "Steam",
            .pressureCook: "Pressure cook", .slowCook: "Slow cook", .flambe: "Flambé", .microwave: "Microwave",
            .chill: "Chill", .freeze: "Freeze", .soak: "Soak", .mix: "Mix"
        ]
        #expect(expected.count == RecipeStepMethod.allCases.count)
        for method in RecipeStepMethod.allCases {
            #expect(line(RecipeStep(text: "x", method: method)) == expected[method])
        }
    }

    @Test func absentPartsAreLeftOutAndNothingIsNil() {
        #expect(line(RecipeStep(text: "Stir in the herbs")) == nil)
        #expect(spoken(RecipeStep(text: "Stir in the herbs")) == nil)
        #expect(line(RecipeStep(text: "x", durationSeconds: 10 * 60)) == "10 min")
        #expect(line(RecipeStep(text: "x", heat: RecipeStepHeat(hob: .high))) == "High")
        #expect(line(RecipeStep(text: "x", method: .boil, heat: RecipeStepHeat(hob: .high))) == "Boil · High")
        #expect(line(RecipeStep(text: "x", durationSeconds: 0, method: .mix)) == "Mix")
    }

    @Test func rangesKeepBothEndsAndSayASharedUnitOnce() {
        #expect(line(RecipeStep(text: "x", durationSeconds: 2 * 3600, durationUpToSeconds: 3 * 3600)) == "2–3 hr")
        #expect(line(RecipeStep(text: "x", durationSeconds: 45 * 60, durationUpToSeconds: 90 * 60)) == "45–90 min")
        #expect(line(RecipeStep(text: "x", durationSeconds: 45 * 60, durationUpToSeconds: 3 * 3600)) == "45 min–3 hr")
        #expect(line(RecipeStep(text: "x", durationSeconds: 3600, durationUpToSeconds: 90 * 60)) == "1 hr–1 hr, 30 min")
        // A long end with no short end (as another build might send it) shows on its own.
        #expect(line(RecipeStep(text: "x", durationUpToSeconds: 30 * 60)) == "30 min")
    }

    @Test func hobAndApplianceSettingsHaveNames() {
        let hobs: [RecipeStepHobHeat: String] = [.low: "Low", .mediumLow: "Medium-low", .medium: "Medium",
                                                 .mediumHigh: "Medium-high", .high: "High"]
        for (hob, name) in hobs {
            #expect(line(RecipeStep(text: "x", heat: RecipeStepHeat(hob: hob))) == name)
        }
        #expect(line(RecipeStep(text: "x", method: .slowCook, heat: RecipeStepHeat(appliance: .low))) == "Slow cook · Low")
    }

    // MARK: - °F or °C

    @Test func aUSPersonSeesFahrenheitWhenTheRecipeGaveIt() {
        let both = RecipeStep(text: "x", method: .bake, heat: RecipeStepHeat(fahrenheit: 350, celsius: 180))
        #expect(line(both, us) == "Bake · 350°F")
        #expect(line(both, metric) == "Bake · 180°C")
        #expect(line(both, .uk) == "Bake · 180°C")
    }

    @Test func theOnlyUnitGivenIsShownWhateverThePersonUses() {
        let celsiusOnly = RecipeStep(text: "x", heat: RecipeStepHeat(celsius: 200))
        let fahrenheitOnly = RecipeStep(text: "x", heat: RecipeStepHeat(fahrenheit: 425))
        #expect(line(celsiusOnly, us) == "200°C")
        #expect(line(fahrenheitOnly, metric) == "425°F")
    }

    // MARK: - Spoken

    @Test func theSpokenPhraseUsesFullWords() {
        let bake = RecipeStep(text: "Bake the bread.", durationSeconds: 50 * 60, durationUpToSeconds: 60 * 60,
                              method: .bake, heat: RecipeStepHeat(fahrenheit: 350))
        #expect(spoken(bake) == "Bake, 50 to 60 minutes, 350 degrees Fahrenheit")
        let roast = RecipeStep(text: "x", durationSeconds: 3600, method: .bake, heat: RecipeStepHeat(celsius: 200))
        #expect(spoken(roast, metric) == "Bake, 1 hour, 200 degrees Celsius")
        let simmer = RecipeStep(text: "x", method: .simmer, heat: RecipeStepHeat(hob: .mediumLow))
        #expect(spoken(simmer) == "Simmer, Medium-low")
    }

    @Test func theSpokenStepJoinsWordsAndTagsWithOneFullStop() {
        let tagged = RecipeStep(text: "Bake the bread.", durationSeconds: 50 * 60, method: .bake)
        #expect(RecipeStepTagText.spokenStep(tagged, measurementSystem: us, locale: english)
                == "Bake the bread. Bake, 50 minutes")
        let unpunctuated = RecipeStep(text: "Chill it", durationSeconds: 8 * 3600, method: .chill)
        #expect(RecipeStepTagText.spokenStep(unpunctuated, measurementSystem: us, locale: english)
                == "Chill it. Chill, 8 hours")
        #expect(RecipeStepTagText.spokenStep(RecipeStep(text: "Serve."), measurementSystem: us, locale: english) == "Serve.")
    }

    // MARK: - Data export

    @Test func theExportEndsAStepWithItsTagsInParentheses() throws {
        let recipe = RecipeDefinition(name: "Bread", servings: 1, ingredients: [], source: "manual",
                                      createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0), steps: [
            RecipeStep(text: "Mix the dough"),
            RecipeStep(text: "Bake it", durationSeconds: 50 * 60, durationUpToSeconds: 60 * 60, method: .bake,
                       heat: RecipeStepHeat(fahrenheit: 350, celsius: 180))
        ])
        let usLines = try #require(FernletStore.recipeStepLines(recipe, measurementSystem: us, locale: english))
        #expect(usLines == ["Mix the dough", "Bake it (Bake · 50–60 min · 350°F)"])
        let metricLines = try #require(FernletStore.recipeStepLines(recipe, measurementSystem: metric, locale: english))
        #expect(metricLines.last == "Bake it (Bake · 50–60 min · 180°C)")
    }

    /// The export is the person's own readable copy, so a step's time follows their locale exactly as the
    /// recipe page writes it (owner's rule, 2026-11-30), not a fixed English form: en_CA's "10 mins" and
    /// en_US's "10 min" each reach the export unchanged.
    @Test func theExportWritesAStepsTimeInThePersonsLocale() throws {
        let simmer = RecipeStep(text: "Simmer gently", durationSeconds: 10 * 60)
        let recipe = RecipeDefinition(name: "Ragù", servings: 1, ingredients: [], source: "manual",
                                      createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0),
                                      steps: [simmer])
        for identifier in ["en_US", "en_CA", "de_DE"] {
            let locale = Locale(identifier: identifier)
            let pageLine = try #require(RecipeStepTagText.line(for: simmer, measurementSystem: us, locale: locale))
            let exported = try #require(FernletStore.recipeStepLines(recipe, measurementSystem: us, locale: locale))
            #expect(exported == ["Simmer gently (\(pageLine))"], "\(identifier)")
        }
        #expect(RecipeStepTagText.line(for: simmer, measurementSystem: us, locale: english) == "10 min")
    }

    // MARK: - Cooking mode

    @Test func theWalkerTakesEachStepsTagsFromTheRecipeByPosition() {
        let recipe = [
            RecipeStep(text: "Preheat the oven", method: nil, heat: RecipeStepHeat(fahrenheit: 350)),
            RecipeStep(text: "Bake", durationSeconds: 50 * 60, durationUpToSeconds: 60 * 60, method: .bake,
                       heat: RecipeStepHeat(fahrenheit: 350))
        ]
        let run = [CookingRunState.Step(text: "Preheat the oven"),
                   CookingRunState.Step(text: "Bake", durationSeconds: 50 * 60)]
        let walked = CookingStepTags.steps(run, recipeSteps: recipe)
        #expect(walked.map(\.heat) == recipe.map(\.heat))
        #expect(walked[1].method == .bake)
        #expect(walked[1].durationUpToSeconds == 60 * 60)
        // The countdown is the run's own timer, the short end.
        #expect(walked[1].durationSeconds == 50 * 60)
    }

    @Test func aStepWhoseWordsChangedSinceTheRunBeganWalksWithoutTags() {
        let recipe = [RecipeStep(text: "Bake for an hour", durationSeconds: 3600, method: .bake)]
        let run = [CookingRunState.Step(text: "Bake", durationSeconds: 1800), CookingRunState.Step(text: "Serve")]
        let walked = CookingStepTags.steps(run, recipeSteps: recipe)
        #expect(walked.map(\.text) == ["Bake", "Serve"])
        #expect(walked.allSatisfy { $0.method == nil && $0.heat == nil && $0.durationUpToSeconds == nil })
        #expect(walked[0].durationSeconds == 1800)
    }

    @Test func aLongEndTheRunsTimerNoLongerSitsUnderIsDropped() {
        let recipe = [RecipeStep(text: "Rest", durationSeconds: 10 * 60, durationUpToSeconds: 15 * 60)]
        let run = [CookingRunState.Step(text: "Rest", durationSeconds: 20 * 60)]
        #expect(CookingStepTags.steps(run, recipeSteps: recipe).first?.durationUpToSeconds == nil)
    }

    // MARK: - The editor's timer ladder

    @Test func theTimerStepsByTheMinuteUnderAnHourThenInBiggerSteps() {
        #expect(StepTimerMath.up(from: 1) == 2)
        #expect(StepTimerMath.up(from: 59) == 60)
        #expect(StepTimerMath.up(from: 60) == 65)
        #expect(StepTimerMath.up(from: 62) == 65)
        #expect(StepTimerMath.up(from: 180) == 195)
        #expect(StepTimerMath.up(from: 720) == 780)
        #expect(StepTimerMath.down(from: 65) == 60)
        #expect(StepTimerMath.down(from: 60) == 59)
        #expect(StepTimerMath.down(from: 195) == 180)
        #expect(StepTimerMath.down(from: 780) == 720)
        #expect(StepTimerMath.down(from: 1) == 1)
    }

    @Test func theTimerStopsAtFortyEightHours() {
        #expect(StepTimerMath.maxMinutes == 48 * 60)
        #expect(StepTimerMath.up(from: StepTimerMath.maxMinutes) == StepTimerMath.maxMinutes)
        #expect(StepTimerMath.up(from: StepTimerMath.maxMinutes - 1) == StepTimerMath.maxMinutes)
        // Bounded walk: the ladder reaches the top in well under the 2 880 one-minute presses.
        var minutes = 1
        var presses = 0
        for _ in 0..<500 where minutes < StepTimerMath.maxMinutes {
            minutes = StepTimerMath.up(from: minutes)
            presses += 1
        }
        #expect(minutes == StepTimerMath.maxMinutes)
        #expect(presses < 200)
    }
}
