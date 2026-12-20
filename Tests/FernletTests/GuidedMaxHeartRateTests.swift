// GuidedMaxHeartRateTests.swift
// FernletTests
//
// The finish screen's higher maximum heart rate (watch plan step 5, B): raised once, together with its card, and
// the ways back.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

@MainActor
@Suite(.serialized) struct GuidedMaxHeartRateTests {
    private typealias Run = GuidedWorkoutRunState

    /// A store three hard days into it, its own defaults with the heart rate switch on, and its fake Health.
    @MainActor private struct Fixture {
        let store: FernletStore
        let cache: InMemoryDeviceHealthResidueStore
        let health: HealthCopies
        let defaults: UserDefaults
        /// The age estimate in use.
        let estimate: Int
        let now = Date()

        var learned: LearnedMaxHeartRate { cache.learnedMaxHeartRate }
        func note(_ run: GuidedWorkoutRunState) { store.noteMaxHeartRate(after: run, now: now, defaults: defaults) }
    }

    /// - Parameter typed: The person's own maximum, as beats over the age estimate; nil for none.
    private func fixture(typed: Int? = nil) throws -> Fixture {
        let cache = InMemoryDeviceHealthResidueStore()
        let health = HealthCopies()
        let store = makeTestStore(deviceHealthResidueStore: cache, healthKitService: health)
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.maxHeartRate.\(UUID().uuidString)"))
        WorkoutZonePreferences.save(WorkoutZonePreferences(liveHeartRate: true, zoneNudges: false, fullUseAgreed: true), in: defaults)
        let estimate = Int(HeartRateZones.tanakaMaximum(age: store.effectiveUserProfile.age).rounded())
        WorkoutZonePreferences.saveMaxHeartRate(typed.map { estimate + $0 }, in: defaults)
        let made = Fixture(store: store, cache: cache, health: health, defaults: defaults, estimate: estimate)
        addThreeDays(to: made, above: estimate + (typed ?? 0))
        return made
    }

    /// Three days at 6, 8 and 10 beats above `maximum`: the rule answers 8.
    private func addThreeDays(to fixture: Fixture, above maximum: Int) {
        var learned = fixture.learned
        for (daysAgo, over) in [(1.0, 6), (3.0, 8), (5.0, 10)] {
            let date = fixture.now.addingTimeInterval(-daysAgo * 86_400)
            learned.add(CardioHeartRateEvidence(date: date, highestSustainedBPM: maximum + over, sustainedSeconds: 20,
                                                effectiveMaximum: maximum, source: .phone), now: fixture.now)
        }
        #expect(fixture.cache.recordLearnedMaxHeartRate(learned))
    }

    private func run(cardio: Bool = true, finished: Bool = true) -> Run {
        let segment = Run.Segment(paceRaw: "hard", round: nil, rounds: nil, descriptor: "Bike")
        let step = Run.Exercise(name: "Bike", sets: 1, reps: "", roleRaw: "main", fromCatalog: false, restSeconds: 0,
                                holdSeconds: cardio ? 60 : nil, blockRaw: cardio ? "cardio" : "lifting", segment: cardio ? segment : nil)
        return Run(sessionID: UUID(), committedDayKey: "2026-12-19", intensityRaw: "moderate", title: "Ride", suggestionExercisesText: "",
                   suggestionNotes: "", sessionKindRaw: "cardio", exercises: [step], phase: .done, completedNaturally: finished)
    }

    @Test func theEstimateIsRaisedTogetherWithItsCardOnce() throws {
        let made = try fixture()
        let run = run()
        made.note(run)
        let card = try #require(made.store.maxHeartRateCard(after: run))
        #expect(card.kind == .raised(previous: nil))
        #expect(card.current == made.estimate && card.higher == made.estimate + 8)
        #expect(made.learned.learned == card.higher)

        made.note(run)
        #expect(made.store.maxHeartRateCard(after: run) == card, "a redraw changes nothing")
        made.store.acceptMaxHeartRate(card, defaults: made.defaults)
        made.note(run)
        #expect(made.store.maxHeartRateCard(after: run) == nil, "answered, it stays away")
        #expect(made.learned.learned == card.higher)

        let next = self.run()
        made.note(next)
        #expect(made.store.maxHeartRateCard(after: next) == nil, "the same days say nothing new")
    }

    @Test func undoGoesBackToWhatWasInUseAndForgetsTheDays() throws {
        let made = try fixture()
        let first = run()
        made.note(first)
        made.store.acceptMaxHeartRate(try #require(made.store.maxHeartRateCard(after: first)), defaults: made.defaults)
        let raised = made.estimate + 8
        addThreeDays(to: made, above: raised)
        let second = run()
        made.note(second)
        let card = try #require(made.store.maxHeartRateCard(after: second))
        #expect(card.kind == .raised(previous: raised) && card.current == raised)

        made.store.declineMaxHeartRate(card, now: made.now, defaults: made.defaults)
        #expect(made.store.maxHeartRateCard(after: second) == nil)
        #expect(made.learned.learned == raised && made.learned.evidence.isEmpty)
        #expect(made.learned.countsAfter == made.now)
    }

    @Test func aTypedMaximumIsOnlySuggested() throws {
        let made = try fixture(typed: 2)
        let typed = made.estimate + 2
        let run = run()
        made.note(run)
        let card = try #require(made.store.maxHeartRateCard(after: run))
        #expect(card.kind == .suggested && card.current == typed && card.higher == typed + 8)
        #expect(made.learned.learned == nil, "nothing changed yet")

        made.store.acceptMaxHeartRate(card, defaults: made.defaults)
        #expect(WorkoutZonePreferences.maxHeartRate(in: made.defaults) == typed + 8)
        #expect(made.learned.learned == nil)
    }

    @Test func keepingTheTypedMaximumTakesThreeNewDaysToAskAgain() throws {
        let made = try fixture(typed: 2)
        let run = run()
        made.note(run)
        made.store.declineMaxHeartRate(try #require(made.store.maxHeartRateCard(after: run)), now: made.now, defaults: made.defaults)
        #expect(WorkoutZonePreferences.maxHeartRate(in: made.defaults) == made.estimate + 2)
        addThreeDays(to: made, above: made.estimate + 2)   // days before the answer
        let next = self.run()
        made.note(next)
        #expect(made.store.maxHeartRateCard(after: next) == nil)
    }

    @Test func nothingHappensWhereItMayNot() throws {
        for block in 0..<6 {
            let made = try fixture()
            var run = run()
            switch block {
            case 0: made.store.duressSessionActive = true
            case 1: made.health.sharing = false
            case 2: WorkoutZonePreferences.save(WorkoutZonePreferences(liveHeartRate: false, zoneNudges: false, fullUseAgreed: true), in: made.defaults)
            case 3: run = self.run(cardio: false)
            case 4: WorkoutZonePreferences.answerFullUse(false, in: made.defaults)
            default: run = self.run(finished: false)
            }
            made.note(run)
            #expect(made.store.maxHeartRateNotice == nil, "case \(block)")
            #expect(made.learned.learned == nil, "case \(block)")
        }
    }

    /// A decoy never shows or answers the real person's card, and it is there again afterwards.
    @Test func aDecoyHidesTheCardAndCannotAnswerIt() throws {
        let made = try fixture()
        let run = run()
        made.note(run)
        let card = try #require(made.store.maxHeartRateCard(after: run))
        made.store.duressSessionActive = true
        #expect(made.store.maxHeartRateCard(after: run) == nil)
        #expect(made.store.learnedMaxHeartRateInUse == nil)
        made.store.useEstimatedMaxHeartRate()
        #expect(made.learned.learned == card.higher)
        made.store.duressSessionActive = false
        #expect(made.store.maxHeartRateCard(after: run) == card)
    }

    @Test func setupNamesTheLearnedMaximumAndGoesBack() throws {
        let made = try fixture()
        #expect(made.store.learnedMaxHeartRateInUse == nil)
        made.note(run())
        #expect(made.store.learnedMaxHeartRateInUse == made.estimate + 8)
        made.store.useEstimatedMaxHeartRate(now: made.now)
        #expect(made.store.learnedMaxHeartRateInUse == nil)
        #expect(made.learned.learned == nil && made.learned.countsAfter == made.now)
    }
}
