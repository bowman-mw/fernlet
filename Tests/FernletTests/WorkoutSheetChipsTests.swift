import FernletLook
import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// The two workout sheets after the logging sheets' redesign (owner, 2026-12-02).
///
/// Log workout: the Recent lifts are text chips, and a chip whose exercise is already in the workout
/// reads as added (``WorkoutRecentChipRules``). Suggest workout: "How are you feeling?" is three framed
/// slots with a pixel icon each (``WorkoutFeelingSprites``), and "How long?" is one segmented row where a
/// dropdown was.
///
/// The wiring tests are source pins: a sheet's view cannot be pressed here, and a chip that went back to
/// a row, a slot that lost its tick, or a length left out would each compile and look plausible.
@MainActor
struct WorkoutSheetChipsTests {

    // MARK: - Recent chips: which are already added

    /// Each logged name is looked up once; a name the catalog does not know gets no exercise.
    @Test func eachLoggedNameResolvesToItsExerciseOnce() {
        var lookups: [String] = []
        let targets = WorkoutRecentChipRules.targets(forLoggedNames: ["rows", "Goblet squat", "made-up lift"]) { name in
            lookups.append(name)
            return ["rows": "Barbell row", "Goblet squat": "Goblet squat"][name]
        }
        #expect(targets == ["rows": "Barbell row", "Goblet squat": "Goblet squat"])
        #expect(lookups == ["rows", "Goblet squat", "made-up lift"], "one lookup per chip, in order")
        #expect(WorkoutRecentChipRules.targets(forLoggedNames: []) { _ in "x" }.isEmpty)
    }

    /// A chip is added exactly when the exercise its tap adds is one of the workout's rows.
    @Test func aChipIsAddedWhenItsExerciseIsListed() {
        let targets = ["rows": "Barbell row", "Goblet squat": "Goblet squat"]
        let rows: Set<String> = ["Barbell row", "Plank"]
        #expect(WorkoutRecentChipRules.isAdded(loggedName: "rows", targets: targets, rowExerciseNames: rows),
                "matched by the exercise the tap adds, not by the logged spelling")
        #expect(!WorkoutRecentChipRules.isAdded(loggedName: "Goblet squat", targets: targets, rowExerciseNames: rows))
        #expect(!WorkoutRecentChipRules.isAdded(loggedName: "rows", targets: targets, rowExerciseNames: []),
                "removing the row frees the chip")
    }

    /// A chip the catalog cannot place is never shown as added, even if a row carries its spelling.
    @Test func aChipWithNoExerciseIsNeverAdded() {
        #expect(!WorkoutRecentChipRules.isAdded(loggedName: "made-up lift", targets: [:],
                                                rowExerciseNames: ["made-up lift"]))
    }

    /// Two logged spellings of one exercise both read as added once it is listed: a tap on either
    /// would add the same lift again.
    @Test func twoSpellingsOfOneExerciseAreAddedTogether() {
        let targets = ["bb row": "Barbell row", "barbell rows": "Barbell row"]
        for name in ["bb row", "barbell rows"] {
            #expect(WorkoutRecentChipRules.isAdded(loggedName: name, targets: targets, rowExerciseNames: ["Barbell row"]))
        }
    }

    /// The rule and the sheet's tap pick the exercise the same way, so "added" means what a tap would add.
    @Test func theRuleResolvesAsTheSheetsTapDoes() throws {
        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        #expect(move.contains("guard let target = WorkoutExerciseCatalog.exercise(named: entry.name)\n                ?? WorkoutExerciseCatalog.search(entry.name).first else { return }"),
                "prefillDraft picks differently now: make WorkoutRecentChipRules.catalogTarget match it")
        let chips = try RepoRoot.source("App/Fernlet/World/Move/WorkoutSheetChips.swift")
        #expect(chips.contains("(WorkoutExerciseCatalog.exercise(named: name) ?? WorkoutExerciseCatalog.search(name).first)?.name")
                && WorkoutRecentChipRules.catalogTarget(forLoggedName: "Calf raise") == "Calf raise")
    }

    // MARK: - Recent chips: the sheet's wiring

    /// The World look's Recent section is the chips card, fed the workout's rows and the sheet's own add.
    @Test func theLogSheetsRecentLiftsAreTheChipsCard() throws {
        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        #expect(move.contains("WorkoutRecentChipsCard(entries: recentEntries,"))
        #expect(move.contains("rowExerciseNames: Set(exerciseRows.map(\\.exercise.name)),"))
        #expect(move.contains("onAdd: addRecent)"))
        #expect(!move.contains("MoveRecentLiftRow"), "a Recent lift went back to a full row")
        #expect(move.contains("FernletFeedback.system.play(.done)"), "adding a recent lift lost its feedback")
        #expect(move.contains("recentEntries = Array(store.exerciseHistoryEntries().prefix(5))"), "still five at most")
    }

    /// A chip is the framed chip with no icon but the added check; an added chip's tap does nothing; it
    /// keeps the identifier, the Voice Control name and the hint the row had.
    @Test func aRecentChipIsATextChipThatAnAddedLiftSwitchesOff() throws {
        let chips = try RepoRoot.source("App/Fernlet/World/Move/WorkoutSheetChips.swift")
        #expect(chips.contains(".buttonStyle(ChipButtonStyle(selected: isAdded))"))
        #expect(chips.contains("if !isAdded { action() }"))
        #expect(chips.components(separatedBy: "WorldSpriteView(").count - 1 == 1, "the check is the chip's only icon")
        #expect(chips.contains("WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: onChosen)"))
        #expect(chips.contains("identifier: \"workout.recentExercise.\\(entry.name)\""))
        #expect(chips.contains(".accessibilityInputLabels([Text(verbatim: name)])"))
        #expect(chips.contains("Text(\"Add \\(name), \\(recall)\")"))
        #expect(chips.contains(".accessibilityValue(isAdded ? Text(\"Added\") : Text(verbatim: \"\"))"))
        #expect(chips.contains("Text(\"Adds it with last time's sets.\")"))
        #expect(chips.contains("SectionLabel(\"Recent\")"))
        #expect(chips.contains("Text(\"Tap to add\")"))
    }

    // MARK: - Suggest workout

    /// Light is a leaf, Moderate a shoe, Hard a dumbbell, and every offered intensity has an icon.
    @Test func eachFeelingHasItsPixelIcon() {
        #expect(WorkoutFeelingSprites.sprite(for: .light) == WorldSprites.leaf)
        #expect(WorkoutFeelingSprites.sprite(for: .moderate) == WorldSprites.shoe)
        #expect(WorkoutFeelingSprites.sprite(for: .hard) == WorldSprites.dumbbell)
        let icons = WorkoutIntensity.allCases.map { WorkoutFeelingSprites.sprite(for: $0) }
        #expect(icons.allSatisfy { $0.width > 0 && $0.height > 0 })
        #expect(icons.count == 3, "the slot row is laid out for three columns")
    }

    /// The dumbbell is drawn white for accent fills; on a slot's paper it has to take the icon ink.
    @Test func theDumbbellIsInkedOnASlot() {
        #expect(LogSheetSlot.tint(for: WorkoutFeelingSprites.sprite(for: .hard)) != nil)
        #expect(LogSheetSlot.tint(for: WorkoutFeelingSprites.sprite(for: .light)) == nil, "the leaf keeps its greens")
    }

    /// The feeling slots come from the same offered list as the chips, with the chips' names and tick;
    /// without the World look the chips are still drawn.
    @Test func theFeelingChoiceIsSlotsInTheWorldLook() throws {
        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        let slots = try Self.slice(of: move, from: "private var feelingSlots: some View {", to: "/// Seeds the intensity chips")
        #expect(slots.contains("Self.offeredIntensities(needsRest: store.needsRestToday)"))
        #expect(slots.contains("LogSheetSlotRow {"))
        #expect(slots.contains("LogSheetSlot(sprite: WorkoutFeelingSprites.sprite(for: intensity),"))
        #expect(slots.contains("label: Text(intensity.displayWord.localizedCapitalized),"))
        #expect(slots.contains("isSelected: energy == intensity) {"))
        #expect(slots.contains("FernletFeedback.system.select(intensity, in: &energy)"))
        let choice = try Self.slice(of: move, from: "private var feelingChoices: some View {", to: "private var feelingSlots")
        #expect(choice.contains("if suggestLook != nil {"))
        #expect(choice.contains("feelingChips"), "the build without the World look lost its chips")
        #expect(move.components(separatedBy: "feelingChoices\n").count - 1 == 2,
                "the section draws the choice at the standard sizes and at AX5")
    }

    /// "How long?" is one framed segmented row of all five session lengths under the World look (the
    /// owner approved one row with every length in view), and no dropdown; without the look it is still
    /// the menu picker. The segmented control ticks through the shared helper inside FernletUI.
    @Test func howLongIsOneSegmentedRowInTheWorldLook() throws {
        let move = try RepoRoot.source("App/Fernlet/MoveView.swift")
        let field = try Self.slice(of: move, from: "private var sessionLengthField: some View {",
                                   to: "private var plainSessionLengthField")
        #expect(field.contains("SectionLabel(\"How long?\")"))
        #expect(field.contains("FernletSegmentedPicker(\"How long?\", selection: $sessionLength,"))
        #expect(field.contains("options: WorkoutSessionLength.allCases) { length in"))
        #expect(field.contains("Text(length.displayName)"))
        #expect(field.contains(".accessibilityIdentifier(\"workout.suggest.length\")"))
        #expect(!field.contains("FernletDropdown("), "How long? went back to a dropdown")
        #expect(!field.contains("FlowLayout("), "How long? went back to chips, which wrap onto a second row")
        #expect(field.contains("plainSessionLengthField"))
        let controls = try RepoRoot.source("FernletKit/Sources/FernletUI/FernletFramedControls.swift")
        #expect(controls.contains("FernletFeedback.system.select(option, in: &selection)"),
                "the segmented control no longer ticks when a segment is chosen")
        #expect(WorkoutSessionLength.allCases.count == 5)
        #expect(Set(WorkoutSessionLength.allCases.map(\.displayName)).count == 5, "two chips would read the same")
        // "What kind?" (main, #285) sits in the same guard, before the length.
        #expect(move.contains("if !store.needsRestToday {\n            workoutKindField\n            sessionLengthField"),
                "a rest day asks no length")
    }

    // MARK: - Helpers

    /// The text of `source` from `start` up to `end`; throws when either marker is gone, so a rename
    /// fails here instead of every `contains` passing against nothing.
    private static func slice(of source: String, from start: String, to end: String) throws -> String {
        let head = try #require(source.range(of: start), "missing: \(start)")
        let tail = try #require(source.range(of: end, range: head.upperBound..<source.endIndex), "missing: \(end)")
        return String(source[head.lowerBound..<tail.lowerBound])
    }
}
