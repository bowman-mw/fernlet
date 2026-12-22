import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Leg days carry isolation work as upper-body days do (the owner's call, 2026-12-21): Quads and
/// Hamstrings for everyone, as extras a space may have nothing for, and Glutes only for a person who
/// asks for it. An intermediate or advanced lifter also gets the hip machine's two lifts, where there is
/// one (the owner's call, 2026-12-22).
///
/// Before, a Lower or Legs day was Squat, Hinge, Lunge, Calves and Core, so Leg extension, Leg curl
/// and every glute isolation move were never planned.
@MainActor
struct LegIsolationSlotsTests {

    // MARK: - Fixtures

    private static let park = WorkoutLocation(name: "Park", ownedEquipment: [])
    private static let bands = WorkoutLocation(name: "Bands", ownedEquipment: [.resistanceBands])
    private static let cable = WorkoutLocation(name: "Cable", ownedEquipment: [.cableMachine])
    private static let kickbackMachine = WorkoutLocation(name: "Kickback", ownedEquipment: [.gluteKickbackMachine])
    private static let glutesMoves: Set<String> = [
        "Cable glute kickback", "Machine glute kickback", "Donkey kick", "Squish the bug", "Glute push-through",
        "Lateral band walk",
    ]

    private func plan(
        _ session: WorkoutSessionTemplate = WorkoutSessions.lower,
        at location: WorkoutLocation = .fullGym,
        experience: ExperienceLevel = .intermediate,
        interests: [String] = [],
        note: String = "",
        options: WorkoutSessionOptions = WorkoutSessionOptions(),
        intensity: WorkoutIntensity = .moderate
    ) -> WorkoutProgram.DayPlan {
        let split = TrainingSplit(id: "probe", name: "Probe", specificity: .balanced, goalFit: [.strength],
                                  days: [WorkoutSplitDay(title: "Day", sessions: [session])])
        return WorkoutProgram.dayPlan(
            goal: .strength, intensity: intensity,
            profile: WorkoutProfile(interests: interests, trainingDaysPerWeek: 4, experience: experience),
            location: location, context: note, split: split, rotationIndex: 0, options: options
        )
    }

    /// The lifting block's catalog picks, in run order, once each.
    private func lifts(_ plan: WorkoutProgram.DayPlan) -> [String] {
        var names: [String] = []
        for step in plan.sessions.flatMap(\.exercises) where step.block == .lifting && step.fromCatalog && !names.contains(step.name) {
            names.append(step.name)
        }
        return names
    }

    private func slot(_ label: String, in session: WorkoutSessionTemplate = WorkoutSessions.lower) -> WorkoutSlotSpec? {
        session.slots.first { $0.label == label }
    }

    // MARK: - The templates

    /// Lower and Legs run their compound lifts, then Quads, Hamstrings, Calves, the hip pair, Core and the
    /// asked-for Glutes, in that order; the new slots are accessory isolation slots.
    @Test func lowerAndLegsCarryTheIsolationSlotsInOrder() throws {
        for session in [WorkoutSessions.lower, WorkoutSessions.legs] {
            #expect(session.slots.map(\.label) == ["Squat", "Hinge", "Lunge", "Quads", "Hamstrings", "Calves",
                                                       "Adductors", "Abductors", "Core", "Glutes"])
            for label in ["Quads", "Hamstrings", "Adductors", "Abductors", "Glutes"] {
                let spec = try #require(slot(label, in: session))
                #expect(spec.role == .accessory && spec.movement == .isolation && spec.isExtra, "\(label)")
            }
            #expect(slot("Glutes", in: session)?.askedFor == ["glute"])
            #expect(slot("Quads", in: session)?.askedFor.isEmpty == true)
        }
    }

    /// Counting lifting slots only changes no other session: every other template plans exactly what
    /// the old all-slot prefix did, at every level.
    @Test func theCapPlansEveryOtherSessionAsBefore() {
        var seen: Set<String> = []
        for split in WorkoutSplitCatalog.all {
            for session in split.days.flatMap(\.sessions) where !["Lower", "Legs"].contains(session.title) {
                guard seen.insert(session.title).inserted else { continue }
                for experience in ExperienceLevel.allCases {
                    let planned = WorkoutProgram.plannedSlots(session.slots, experience: experience, words: ["glute"])
                    let old = session.slots.prefix(experience.maxSlotsPerDay)
                    #expect(planned.map(\.label) == old.map(\.label), "\(session.title) [\(experience)]")
                }
            }
        }
        #expect(seen.count > 10, "the sweep found only \(seen)")
    }

    /// The cap counts lifting slots: a beginner's leg day keeps Quads and Hamstrings and leaves Calves
    /// out; an intermediate or advanced one plans all six lifting slots, the hip pair past the cap and the core.
    @Test func theCapKeepsTheCoreAndCountsLiftingSlots() {
        let slots = WorkoutSessions.lower.slots
        let beginner = WorkoutProgram.plannedSlots(slots, experience: .beginner, words: [])
        #expect(beginner.map(\.label) == ["Squat", "Hinge", "Lunge", "Quads", "Hamstrings", "Core"])
        for experience in [ExperienceLevel.intermediate, .advanced] {
            let planned = WorkoutProgram.plannedSlots(slots, experience: experience, words: [])
            #expect(planned.map(\.label) == ["Squat", "Hinge", "Lunge", "Quads", "Hamstrings", "Calves",
                                                "Adductors", "Abductors", "Core"], "\(experience)")
        }
        let asked = WorkoutProgram.plannedSlots(slots, experience: .beginner, words: ["glute"])
        #expect(asked.last?.label == "Glutes", "an asked-for slot is planned past the cap")
    }

    // MARK: - Quads and Hamstrings

    /// A full gym's leg day takes Leg extension and Leg curl, after the Lunge and before the calves,
    /// at every level, and reports nothing dropped.
    @Test func aFullGymLegDayTakesLegExtensionAndLegCurl() {
        for session in [WorkoutSessions.lower, WorkoutSessions.legs] {
            for experience in ExperienceLevel.allCases {
                let day = plan(session, experience: experience)
                let picked = lifts(day)
                let what = "\(session.title) [\(experience)]: \(picked)"
                #expect(picked.count == (experience == .beginner ? 5 : 8), "\(what)")
                #expect(Array(picked.dropFirst(3).prefix(2)) == ["Leg extension", "Leg curl"], "\(what)")
                #expect(day.droppedSlots.isEmpty, "\(what) dropped \(day.droppedSlots)")
                #expect(picked.allSatisfy { !Self.glutesMoves.contains($0) }, "nobody asked for glutes: \(what)")
            }
        }
    }

    /// Where the space has no quads isolation, the Quads slot is left out without a word: not reported
    /// dropped, not named in the note, and not stood in for by another area's lift.
    @Test func aSpaceWithoutAQuadsMachineLeavesTheSlotOutQuietly() {
        for location in [Self.park, Self.bands, WorkoutLocation(name: "Dumbbells", ownedEquipment: [.dumbbells])] {
            for experience in ExperienceLevel.allCases {
                let day = plan(at: location, experience: experience)
                let what = "\(location.name) [\(experience)]"
                #expect(!day.droppedSlots.contains("Quads"), "\(what): \(day.droppedSlots)")
                let notes = day.sessions.map(\.suggestion.notes).joined(separator: " ")
                #expect(!notes.contains("Quads"), "\(what): \(notes)")
                #expect(!lifts(day).contains("Leg extension"), "\(what)")
            }
        }
    }

    /// An extra the space cannot fill takes no place under the cap: a beginner at home plans Squat,
    /// Hinge, Lunge, Hamstrings and Calves — not an empty Quads slot in place of the calf raise.
    @Test func anUnfillableExtraTakesNoPlaceUnderTheCap() {
        let home = lifts(plan(at: Self.park, experience: .beginner))
        #expect(home.count == 5, "\(home)")
        #expect(home.contains("Hamstring slider curl") && home.contains("Calf raise"), "\(home)")
        let slots = WorkoutSessions.lower.slots
        let planned = WorkoutProgram.plannedSlots(slots, experience: .beginner, words: []) { $0.label != "Quads" }
        #expect(planned.map(\.label) == ["Squat", "Hinge", "Lunge", "Hamstrings", "Calves", "Core"])
        let asked = WorkoutProgram.plannedSlots(slots, experience: .beginner, words: ["glute"]) { _ in false }
        #expect(asked.last?.label == "Glutes", "an asked-for slot is planned, and its drop named, even when nothing fits")
    }

    /// At home the Hamstrings slot takes the Hamstring slider curl, never the advanced Nordic curl the
    /// staple-first rule would force on a beginner; with the machine it takes the Leg curl.
    @Test func aHomeHamstringsSlotTakesTheSliderCurlNotTheNordicCurl() {
        for experience in ExperienceLevel.allCases {
            let home = lifts(plan(at: Self.park, experience: experience))
            #expect(home.contains("Hamstring slider curl"), "[\(experience)]: \(home)")
            #expect(!home.contains("Nordic curl"), "[\(experience)]: \(home)")
            let machine = lifts(plan(at: WorkoutLocation(name: "Curl", ownedEquipment: [.legCurl]), experience: experience))
            #expect(machine.contains("Leg curl"), "[\(experience)]: \(machine)")
        }
    }

    // MARK: - The hip pair

    private static let hips = ["Hip adduction machine", "Hip abduction machine"]

    /// With the hip machine, an intermediate or advanced leg day takes both its lifts, last, as a superset
    /// with drop sets, and the session is longer for it; a beginner's leg day has neither.
    @Test func aTrainedLegDayTakesTheHipPairWithDropSets() throws {
        let without = WorkoutLocation(name: "No hip machine",
                                      ownedEquipment: Set(GymEquipment.allCases).subtracting([.hipAbductionAdduction]))
        for session in [WorkoutSessions.lower, WorkoutSessions.legs] {
            #expect(lifts(plan(session, experience: .beginner)).allSatisfy { !Self.hips.contains($0) })
            for experience in [ExperienceLevel.intermediate, .advanced] {
                let day = plan(session, experience: experience)
                #expect(Array(lifts(day).suffix(2)) == Self.hips, "\(lifts(day))")
                let steps = day.sessions.flatMap(\.exercises)
                let pair = steps.filter { Self.hips.contains($0.name) }
                #expect(pair.allSatisfy { $0.dropSet == WorkoutDropSet() && $0.superset != nil }, "\(pair.map(\.line))")
                #expect(Set(pair.compactMap(\.superset)).count == 1)
                let shorter = plan(session, at: without, experience: experience)
                #expect(lifts(shorter) == Array(lifts(day).dropLast(2)), "nothing stands in for the pair")
                #expect(shorter.droppedSlots.isEmpty)
                let minutes = [shorter, day].map { WorkoutSessionTime.minutes(of: $0.sessions.flatMap(\.exercises), goal: .strength) }
                #expect(minutes[0] < minutes[1], "\(minutes)")
            }
        }
    }

    /// A light day keeps the pair and leaves the drop sets, which go to failure, out.
    @Test func aLightDayPlansTheHipPairWithoutDropSets() {
        for experience in [ExperienceLevel.intermediate, .advanced] {
            let day = plan(experience: experience, intensity: .light)
            let pair = day.sessions.flatMap(\.exercises).filter { Self.hips.contains($0.name) }
            #expect(pair.count == 2 && pair.allSatisfy { $0.superset != nil && $0.dropSet == nil }, "\(pair.map(\.line))")
        }
    }

    /// A lift eased for a sore hip is never taken to failure: the pair, where it is still planned, has no drop.
    @Test func aSoreHipGetsNoDropSet() {
        let split = TrainingSplit(id: "probe", name: "Probe", specificity: .balanced, goalFit: [.strength],
                                  days: [WorkoutSplitDay(title: "Day", sessions: [WorkoutSessions.lower])])
        for area in [BodyArea.hip, .knee] {
            let day = WorkoutProgram.dayPlan(
                goal: .strength, intensity: .moderate,
                profile: WorkoutProfile(trainingDaysPerWeek: 4, experience: .intermediate, injuryAreas: [area: .mild]),
                location: .fullGym, context: "", split: split, rotationIndex: 0
            )
            #expect(day.sessions.flatMap(\.exercises).allSatisfy { $0.dropSet == nil }, "\(area)")
        }
    }

    // MARK: - Glutes, when asked

    /// An interest in "Glutes" (the singular rule makes it meet the slot's "glute") plans the Glutes
    /// slot last, with a move that suits the space: a cable kickback (or push-through) in a full gym or at a cable, the
    /// kickback machine where that is all there is, a Donkey kick with a band or nothing — never the
    /// Lateral band walk.
    @Test func askingForGlutesPlansAGluteMoveThatSuitsTheSpace() {
        // The Glute push-through (cable, difficulty 2, its own PR) outscores the kickback for trained
        // lifters once it is in the catalog; either is a cable glute move.
        let cableMoves: Set<String> = ["Cable glute kickback", "Glute push-through"]
        let expected: [(WorkoutLocation, Set<String>)] = [
            (.fullGym, cableMoves), (Self.cable, cableMoves),
            (Self.kickbackMachine, ["Machine glute kickback"]), (Self.bands, ["Donkey kick"]), (Self.park, ["Donkey kick"]),
        ]
        for (location, moves) in expected {
            for experience in ExperienceLevel.allCases {
                let picked = lifts(plan(at: location, experience: experience, interests: ["Glutes"]))
                #expect(picked.last.map(moves.contains) == true, "\(location.name) [\(experience)]: \(picked)")
                #expect(!picked.contains("Lateral band walk"), "\(location.name) [\(experience)]: \(picked)")
            }
        }
    }

    /// The ask can come from the interests, the sport or today's note, in any of its spellings; a
    /// note that reads as a complaint asks for nothing, and no other word plans the slot.
    @Test func onlyAWordForGlutesPlansTheSlot() {
        let asks: [(interests: [String], note: String)] = [
            (["glute"], ""), (["Glute work", "running"], ""), (["glutes!"], ""), ([], "more glutes today"),
        ]
        for ask in asks {
            let picked = lifts(plan(interests: ask.interests, note: ask.note))
            #expect(picked.contains { Self.glutesMoves.contains($0) }, "\(ask): \(picked)")
        }
        let none: [(interests: [String], note: String)] = [
            ([], ""), (["kettlebells", "mobility"], ""), (["running"], "legs please"), ([], "sore glutes"),
        ]
        for ask in none {
            let picked = lifts(plan(interests: ask.interests, note: ask.note))
            #expect(!picked.contains { Self.glutesMoves.contains($0) }, "\(ask): \(picked)")
        }
    }

    /// Only leg days carry the slot: asking for glutes adds nothing to an upper-body or full-body day.
    @Test func askingForGlutesChangesNoOtherDay() {
        for session in [WorkoutSessions.upper, WorkoutSessions.push, WorkoutSessions.fullBodyA, WorkoutSessions.arms] {
            #expect(lifts(plan(session, interests: ["glutes"])).allSatisfy { !Self.glutesMoves.contains($0) }, "\(session.title)")
        }
    }

    // MARK: - The time budget

    /// A time budget drops accessory lifts from the last one up, so what survives is always the
    /// untrimmed session's lifts in order with a tail cut off: Glutes first, then the hip pair, then Calves, then the
    /// isolation slots — and never a main lift.
    @Test func aTimeBudgetTrimsTheIsolationFromTheLastUp() {
        let full = lifts(plan(interests: ["glutes"]))
        #expect(full.count == 9, "\(full)")
        for length in WorkoutSessionLength.allCases where length.minutes != nil {
            let trimmed = lifts(plan(interests: ["glutes"], options: WorkoutSessionOptions(length: length)))
            #expect(Array(full.prefix(trimmed.count)) == trimmed, "\(length): \(trimmed) from \(full)")
            #expect(trimmed.count >= 2, "\(length): the main lifts stay")
        }
    }

    // MARK: - Names

    /// The new slot labels are frozen tokens drawn through ``WorkoutSlotNames``, in English as is.
    @Test func theNewSlotLabelsHaveDisplayNames() {
        for label in ["Quads", "Hamstrings", "Adductors", "Abductors", "Glutes"] {
            #expect(WorkoutSlotNames.drawn(label) == label)
        }
    }
}
