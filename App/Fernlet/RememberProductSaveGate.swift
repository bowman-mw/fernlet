import Foundation
import FernletDomainModel

/// What a tap on "Remember this food" leads to on the barcode naming screen
/// (`BarcodeNotFoundView`): one of its three dialogs, or the save.
///
/// The choice is made here, away from the view, so it can be tested without a camera: the screen is
/// reached only after a live scan, which no UI test can stage. The view hands over the numbers it is
/// about to save and does what the answer says.
///
/// Why there is a question about alcohol at all (owner's choice, 2026-11-30). A drink's calories
/// sit well above what its protein, carbohydrate and fat add up to, because alcohol carries 7 kcal
/// a gram and no label line states it. A real beer label (150 kcal, 13 g of carbohydrate, 2 g of
/// protein) was told "These numbers don't add up" and saved as 60 kcal; a spirit (97 kcal, nothing
/// else) was told "No macros yet" and saved as 0. A gap like that can also be a misread, so the
/// alcohol is never added silently: the screen asks "Is this an alcoholic drink?", and only "Yes"
/// stores the grams (`NutritionPlausibility.alcoholGramsExplainingEnergy` proposes them). The grams
/// are never shown, in the question or after it.
nonisolated enum RememberProductSaveGate {
    /// Where the tap goes.
    nonisolated enum Decision: Equatable, Sendable {
        /// "No macros yet": nothing filled in the macros, so the food would log as nothing.
        case noMacrosNudge
        /// "Is this an alcoholic drink?": the calories sit above the grams by what `grams` of
        /// alcohol would explain. The figure is for storing on "Yes", never for showing.
        case alcoholQuestion(grams: Int)
        /// "These numbers don't add up" (or "Worth a second look"): the review dialog, over
        /// ``reviewFindings(in:)``.
        case review
        /// Nothing to ask: save.
        case save
    }

    /// Decides where the tap goes, for the numbers about to be saved.
    ///
    /// In order:
    ///
    /// 1. **The alcohol question**, when `NutritionPlausibility.alcoholGramsExplainingEnergy`
    ///    proposes a figure. It comes first because it stands in for both older dialogs: for
    ///    "These numbers don't add up" (the beer), and for "No macros yet" when protein,
    ///    carbohydrate and fat are all zero but calories are stated (the spirit), where "this logs
    ///    as 0g" would send the person off to rescan a label that was read correctly.
    /// 2. **"No macros yet"**, when the macros are empty and the food carries no alcohol. A drink
    ///    whose alcohol is known (a product record's stated strength, or the person's "Yes") does
    ///    count toward the day, so it is not told that it will not.
    /// 3. **The review dialog**, when a contradiction or a ceiling is left.
    /// 4. **Save.**
    ///
    /// Without a proposed figure, steps 2 to 4 are the screen's behaviour from before the question
    /// existed, for every food that carries no alcohol.
    ///
    /// The same call decides what follows "Yes": pass the facts with the confirmed grams counted
    /// (``counting(_:in:)``). A record that carries alcohol is never asked again, so the answer is
    /// then `.review` when something else is still wrong and `.save` otherwise.
    ///
    /// - Parameters:
    ///   - facts: the numbers as the review gate sees them, with the alcohol the food is already
    ///     known to carry.
    ///   - servingMilliliters: the serving's size when it is known (a barcode product); nil for a
    ///     label read by the camera. The proposed grams must fit in it.
    ///   - macrosAreEmpty: whether protein, carbohydrate and fat are all missing or zero.
    static func decision(
        for facts: NutritionFacts,
        servingMilliliters: Double?,
        macrosAreEmpty: Bool
    ) -> Decision {
        if let grams = NutritionPlausibility.alcoholGramsExplainingEnergy(
            facts, servingMilliliters: servingMilliliters
        ) {
            return .alcoholQuestion(grams: grams)
        }
        if macrosAreEmpty, facts.alcoholEnergyKcal == 0 {
            return .noMacrosNudge
        }
        guard reviewFindings(in: NutritionPlausibility.report(for: facts)).isEmpty else { return .review }
        return .save
    }

    /// `facts` with `grams` of confirmed alcohol counted in place of whatever they carried; `facts`
    /// unchanged when `grams` is nil (the person has not said "Yes"). A figure below zero counts
    /// as none, the way `Macros` stores it.
    static func counting(_ grams: Int?, in facts: NutritionFacts) -> NutritionFacts {
        guard let grams else { return facts }
        var counted = facts
        counted.alcohol = Double(max(grams, 0))
        return counted
    }

    /// The findings the review dialog speaks about. Arithmetic contradictions outrank the outer
    /// ceiling guard, so they are shown alone when present; a ceiling on its own gets the softer
    /// wording instead. "Everything here is zero" is left out: empty macros have a dialog of their
    /// own, with copy written for it.
    static func reviewFindings(in report: NutritionPlausibilityReport) -> [NutritionPlausibilityFinding] {
        let contradictions = report.contradictions.filter { $0 != .allReportedValuesZero }
        return contradictions.isEmpty ? report.advisories : contradictions
    }
}
