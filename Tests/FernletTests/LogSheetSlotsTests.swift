import FernletLook
import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// The logging sheets' framed slots (owner, 2026-12-02): the sprites they add are well formed, an
/// all-white sprite never vanishes on a slot's paper, each sleep quality has its own moon, and Plan
/// goals' three steps rise.
///
/// The last test is a source pin: a sheet that went back to chips compiles and looks plausible, so
/// only a scan sees it.
@MainActor
struct LogSheetSlotsTests {

    /// Every row of a sprite is as wide as its first, and every key but "." has a colour.
    @Test func theNewSpritesAreWellFormed() {
        #expect(LogSheetSprites.all.count == 7)
        for sprite in LogSheetSprites.all {
            #expect(sprite.width > 0 && sprite.height > 0)
            for row in sprite.rows {
                #expect(row.count == sprite.width, "a row of \(row.count) in a sprite \(sprite.width) wide")
                for key in row where key != "." {
                    #expect(sprite.palette[key] != nil, "key \(key) has no colour")
                }
            }
        }
    }

    /// The sprites are the sizes the design drew: 11 × 11 moons, a 9 × 5 sunrise, a 6 × 6 pin, 8 × 2 dots.
    @Test func theNewSpritesAreTheDesignsSizes() {
        for moon in [LogSheetSprites.moonPoor, LogSheetSprites.moonOk, LogSheetSprites.moonGood, LogSheetSprites.moonGreat] {
            #expect(moon.width == 11 && moon.height == 11)
        }
        #expect(LogSheetSprites.sunrise.width == 9 && LogSheetSprites.sunrise.height == 5)
        #expect(LogSheetSprites.pushPin.width == 6 && LogSheetSprites.pushPin.height == 6)
        #expect(LogSheetSprites.dots.width == 8 && LogSheetSprites.dots.height == 2)
        #expect(LogSheetSprites.dots.isMonoInk, "the dots take the icon ink, so they show on dark paper")
    }

    /// A better night lights more of the moon: the lit pixels only ever grow from Poor to Great.
    @Test func aBetterNightLightsMoreOfTheMoon() {
        let lit = SleepQuality.allCases.map { quality in
            SleepSheet.moon(for: quality).rows.joined().filter { $0 == "y" }.count
        }
        #expect(SleepQuality.allCases == [.poor, .ok, .good, .great])
        #expect(lit == lit.sorted() && Set(lit).count == lit.count, "the moons do not fill in order: \(lit)")
        #expect(!SleepSheet.moon(for: .great).rows.joined().contains("n"), "the full moon has an unlit pixel")
    }

    /// An all-white sprite (drawn for an accent fill) takes the icon ink on a slot; the rest keep their colours.
    @Test func aWhiteSpriteTakesTheIconInkOnASlot() {
        #expect(LogSheetSprites.isWhiteOnly(WorldSprites.dumbbell))
        #expect(LogSheetSlot.tint(for: WorldSprites.dumbbell) != nil)
        #expect(!LogSheetSprites.isWhiteOnly(WorldSprites.shoe))
        #expect(LogSheetSlot.tint(for: WorldSprites.shoe) == nil)
        #expect(LogSheetSlot.tint(for: LogSheetSprites.moonGood) == nil)
        #expect(!LogSheetSprites.isWhiteOnly(WorldSprite(rows: [], palette: [:])))
    }

    /// A slot is a full touch target at every text size.
    @Test func aSlotIsAFullTouchTarget() {
        #expect(LogSheetSlot.tileHeight >= 44)
        #expect(LogSheetSlot.stackedMinHeight >= 44)
    }

    /// Plan goals' steps rise by the same amount, and the tallest leaves room for the flag.
    @Test func theLevelStepsRise() {
        let heights = ExperienceLevel.allCases.map(GoalLevelSteps.blockHeight(for:))
        #expect(ExperienceLevel.allCases == [.beginner, .intermediate, .advanced])
        #expect(heights == [18, 38, 58])
        #expect(GoalLevelSteps.stageHeight >= 58 + 20, "the flag does not fit on the Advanced step")
    }

    /// Sleep draws its quality as slots and Plan goals its level as steps, each with the chips' own
    /// selection feedback, and both keep their chips for the paths the design leaves alone.
    @Test func theSheetsUseTheSlotsAndSteps() throws {
        let sheets = try RepoRoot.source("App/Fernlet/SharedSheets.swift")
        #expect(sheets.contains("LogSheetSlot(sprite: Self.moon(for: option), label: Text(verbatim: option.label),"))
        #expect(sheets.contains("GoalLevelSteps(selected: level) { option in"))
        #expect(sheets.components(separatedBy: "FernletFeedback.system.select(option, in: &quality)").count - 1 == 2,
                "the moons and the chips no longer share the quality's selection feedback")
        #expect(sheets.components(separatedBy: "FernletFeedback.system.select(option.rawValue, in: &level)").count - 1 == 2,
                "the steps and the chips no longer share the level's selection feedback")
        #expect(sheets.contains("if goalsLook != nil, !dynamicTypeSize.isAccessibilitySize {"),
                "the steps no longer give way to chips at the accessibility text sizes")
    }
}
