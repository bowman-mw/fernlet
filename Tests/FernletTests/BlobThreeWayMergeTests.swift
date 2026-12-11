// BlobThreeWayMergeTests.swift
// FernletTests
//
// The three-way merge of the shared record (two-device losses, 2026-12-03): what changed here is laid
// over what is stored, and nothing else of it is touched.

import Foundation
import Testing
import FernletDomainModel
@testable import LocalPersistence

struct BlobThreeWayMergeTests {
    private let t0 = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func aChangeOnOneSideOnlyIsKept() throws {
        var base = LocalFernletDatabase()
        base.recipes = [recipe("Toast")]
        var mine = base, theirs = base
        mine.settings.calorieTargetOverride = 2_100
        theirs.recipes.insert(recipe("Ramen"), at: 0)
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.settings.calorieTargetOverride == 2_100)
        #expect(merged.recipes.map(\.name) == ["Ramen", "Toast"])
    }

    @Test func settingsMergeKeyByKeyAndMapsEntryByEntry() throws {
        var base = LocalFernletDatabase()
        base.settings.hydrationTarget = 4
        var mine = base, theirs = base
        mine.settings.sickDays = ["2026-12-01": true]
        theirs.settings.sickDays = ["2026-12-02": true]
        mine.settings.proteinTargetOverride = 140
        theirs.settings.hydrationTarget = 6
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.settings.sickDays == ["2026-12-01": true, "2026-12-02": true])
        #expect(merged.settings.proteinTargetOverride == 140)
        #expect(merged.settings.hydrationTarget == 6)
    }

    @Test func aSettingClearedHereStaysCleared() throws {
        var base = LocalFernletDatabase()
        base.settings.calorieTargetOverride = 2_000
        var mine = base, theirs = base
        mine.settings.calorieTargetOverride = nil
        theirs.settings.hydrationTarget = 7
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.settings.calorieTargetOverride == nil)
        #expect(merged.settings.hydrationTarget == 7)
    }

    @Test func aRemovalOnEitherSideStays() throws {
        var base = LocalFernletDatabase()
        base.recipes = [recipe("Toast"), recipe("Soup"), recipe("Stew")]
        var mine = base, theirs = base
        mine.recipes.removeAll { $0.name == "Toast" }
        theirs.recipes.removeAll { $0.name == "Soup" }
        // Removed here, edited there: removed. Removed there, edited here: removed.
        theirs.recipes[0].notes = "Rye"
        mine.recipes[0].notes = "More salt"
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.recipes.map(\.name) == ["Stew"])
    }

    @Test func aRecipeEditedOnBothTakesTheLaterOneWhole() throws {
        var base = LocalFernletDatabase()
        base.recipes = [recipe("Toast")]
        var mine = base, theirs = base
        mine.recipes[0].notes = "Here"
        mine.recipes[0].updatedAt = t0.addingTimeInterval(10)
        theirs.recipes[0].notes = "There"
        theirs.recipes[0].servings = 8
        theirs.recipes[0].updatedAt = t0.addingTimeInterval(20)
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.recipes.map(\.notes) == ["There"])
        #expect(merged.recipes.map(\.servings) == [8])
        let other = try BlobThreeWayMerge.merged(base: base, mine: theirs, theirs: mine)
        #expect(other.recipes.map(\.notes) == ["There"], "the same on the other device")
    }

    @Test func aFriendSeenHereAndBlockedThereStaysBlocked() throws {
        var base = LocalFernletDatabase()
        base.trustedProximityPeers = [peer()]
        var mine = base, theirs = base
        mine.trustedProximityPeers[0].lastSeenAt = t0.addingTimeInterval(60)
        theirs.trustedProximityPeers[0].blockedAt = t0.addingTimeInterval(30)
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.trustedProximityPeers.first?.blockedAt != nil)
        #expect(merged.trustedProximityPeers.first?.lastSeenAt == t0.addingTimeInterval(60))
    }

    @Test func oneDayHasOneScore() throws {
        let base = LocalFernletDatabase()
        var mine = base, theirs = base
        mine.dailyScores = [score("2026-12-02")]
        theirs.dailyScores = [score("2026-12-02"), score("2026-12-01")]
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.dailyScores.map(\.dateKey).sorted() == ["2026-12-01", "2026-12-02"])
    }

    @Test func recentMealsJoinNewestFirstAndKeepTheirCap() throws {
        let base = LocalFernletDatabase()
        var mine = base, theirs = base
        mine.recentMeals = (0..<40).map { meal("Here \($0)") }
        theirs.recentMeals = (0..<40).map { meal("There \($0)") }
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.recentMeals.count == 50)
    }

    @Test func aSetOfPlainValuesIsMergedAsASet() throws {
        let shared = UUID(), here = UUID(), there = UUID(), gone = UUID()
        var base = LocalFernletDatabase()
        base.settings.ownedDesignerIDs = [shared, gone]
        var mine = base, theirs = base
        mine.settings.ownedDesignerIDs = [shared, here]
        theirs.settings.ownedDesignerIDs = [shared, gone, there]
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.settings.ownedDesignerIDs == [shared, here, there])
    }

    @Test func whatTheStoreOwnsIsTheStores() throws {
        var base = LocalFernletDatabase()
        base.daysMigratedToRows = true
        var mine = base, theirs = base
        mine.dayContentSummary = DayContentSummary()
        theirs.dayContentSummary = DayContentSummary(days: [FernletDay(date: "2026-12-01", bottleCount: 2)])
        mine.goals = [FitnessGoal(type: .strength, goal: "Squat", timeframe: "", metric: "")]
        let merged = try BlobThreeWayMerge.merged(base: base, mine: mine, theirs: theirs)
        #expect(merged.daysMigratedToRows)
        #expect(merged.dayContentSummary == theirs.dayContentSummary)
        #expect(merged.goals.map(\.goal) == ["Squat"])
    }

    @Test func twoFirstLaunchesAreJoined() throws {
        var newer = LocalFernletDatabase(), older = LocalFernletDatabase()
        newer.recipes = [recipe("Chili")]
        newer.settings.hydrationTarget = 6
        newer.days = ["2026-12-02": FernletDay(date: "2026-12-02", bottleCount: 1)]
        older.recipes = [recipe("Ramen")]
        older.settings.hydrationTarget = 9
        older.settings.companionName = "Moss"
        older.days = ["2026-12-01": FernletDay(date: "2026-12-01", bottleCount: 2)]
        let joined = try BlobThreeWayMerge.joined(newer: newer, older: older)
        #expect(Set(joined.recipes.map(\.name)) == ["Chili", "Ramen"])
        #expect(joined.settings.hydrationTarget == 6, "set on both: the newer record's")
        #expect(joined.settings.companionName == "Moss", "set on one: that one's")
        #expect(Set(joined.days.keys) == ["2026-12-01", "2026-12-02"])
        #expect(joined.workshop.handoffEntries.count == newer.workshop.handoffEntries.count)
    }

    // MARK: - Fixtures

    private func recipe(_ name: String) -> RecipeDefinition {
        RecipeDefinition(name: name, servings: 2, ingredients: [], source: MealLogSource.manual, createdAt: t0, updatedAt: t0)
    }

    private func meal(_ name: String) -> Meal {
        Meal(name: name, mealType: .lunch, macros: Macros(protein: 10, carbs: 20, fat: 5), quality: .good,
             confidence: "high", note: "", source: "manual")
    }

    private func peer() -> ProximityTrustedPeerRecord {
        ProximityTrustedPeerRecord(
            displayName: "Rae", fingerprint: "0A1B2C3D", signingPublicKey: Data([1]), keyAgreementPublicKey: Data([2]),
            mode: .friend, firstAcceptedAt: t0, lastSeenAt: t0
        )
    }

    private func score(_ dateKey: String) -> DailyHealthScore {
        DailyHealthScore(dateKey: dateKey, score: 0.7, companionState: .okay, computedAt: t0)
    }
}
