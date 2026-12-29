// OwnerExerciseAdditionsTests.swift
// FernletTests
//
// The owner's additions of 2026-10-27: 22 more exercises (9 of their own and 13 of the suggestions
// they took with them; the rest were already in the catalog) join it as variations, and the names
// the owner uses for exercises the catalog spells differently ("ab roller" for the Ab wheel) find
// them in the picker, without changing what a name-first lookup resolves to.

import Foundation
import Testing
@testable import FernletDomainModel
@testable import Fernlet
@testable import FernletExerciseArt

/// What the additions suites compare between a day planned without and with the additions.
enum AdditionsComparison {
    /// The exercise names of a day planned without (`old`) and with (`new`) the additions, leaving out the
    /// picks that fill one of its sessions' extra slots (the leg days' Quads, Hamstrings, Glutes and hip
    /// pair, 2026-12-21 and 22: ``WorkoutSlotSpec/isExtra``). There staples and variations compete on score,
    /// so an addition may win one — the Hamstring slider curl over the advanced Nordic curl at home, the two
    /// hip machine lifts at a full gym — which displaces no staple from a slot of its own and is pinned by
    /// `LegIsolationSlotsTests`.
    ///
    /// The cool-down stretches the muscles the day's lifts work, so where the two days' extra picks work
    /// different muscles it is left out too: the hip pair turns a leg day's last stretch from the Lying
    /// hamstring stretch to the Wide-leg forward fold. Every other pick, and the cool-down of every other
    /// day, is compared.
    @MainActor
    static func namesOutsideExtras(
        _ plans: [WorkoutProgram.DayPlan], split: TrainingSplit, rotation: Int
    ) -> (old: [String], new: [String]) {
        let sessions = split.days.indices.contains(rotation) ? split.days[rotation].sessions : []
        let extras = sessions.flatMap(\.slots).filter(\.isExtra)
        let rows = extras.isEmpty ? [] : WorkoutExerciseCatalog.allExercises.filter { row in
            extras.contains { WorkoutProgram.isEligible(row, for: $0) }
        }
        let muscles = Dictionary(rows.map { ($0.name, $0.primaryMuscles) }, uniquingKeysWith: { first, _ in first })
        let days = plans.map { $0.sessions.flatMap(\.exercises) }
        let worked = days.map { day in
            day.compactMap { muscles[$0.name] }.reduce(into: Set<MuscleGroup>()) { $0.formUnion($1) }
        }
        let sameCoolDown = worked[0] == worked[1]
        let names = days.map { day in
            day.filter { muscles[$0.name] == nil && (sameCoolDown || $0.block != .coolDown) }.map(\.name)
        }
        return (names[0], names[1])
    }
}

@MainActor
struct OwnerExerciseAdditionsTests {

    static let added = [
        "V-up", "Weighted V-up", "Alternating knee tuck", "Tucked toe tap", "Reverse crunch", "Bicycle crunch",
        "Flutter kick", "Heel tap", "Hollow rock", "Plank shoulder tap", "Cable woodchopper",
        "Cable lat pullover", "Single-arm cable row", "Neutral-grip lat pulldown", "T-bar row",
        "Single-arm lat pulldown", "Cable curl",
        "Cable glute kickback", "Hip abduction machine", "Hip adduction machine", "Cable pull-through", "Donkey kick",
    ]

    /// Every addition is a bundled row with its how-to page, and a variation: the planner reaches for
    /// it only where no staple fits, or as a mild injury's supported choice, so the plans people
    /// already follow, and the weight history behind them, stay as they were.
    @Test func everyAdditionIsAVariationWithItsHowTo() throws {
        #expect(Set(Self.added).count == 22)
        for name in Self.added {
            let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == name }, "\(name) is not bundled")
            #expect(row.variation, "\(name) would compete with the staples")
            #expect(row.modality == .strength && row.inputKind == .strength, "\(name) is not a lifting row")
            #expect(ExerciseHowToCatalog.entry(for: name) != nil, "\(name) has no how-to page")
        }
    }

    /// Without an injury the additions only fill slots that used to drop: across every split, the
    /// location templates and three narrow ones, each experience level and rotation, a plan made with
    /// them either matches the plan made without them or drops fewer slots and keeps every lift it had
    /// (measured 2026-10-27 over 215,460 cases: with no injury, only a Cable curl filling a cable-only
    /// location's empty biceps slot). A full gym's plans change in one way, the owner's call of 2026-12-22:
    /// an intermediate or advanced leg day gains the hip abduction and adduction machines, and its
    /// cool-down follows (``AdditionsComparison``). No lift leaves the day.
    @Test func withoutAnInjuryTheAdditionsOnlyFillDroppedSlots() {
        let all = WorkoutExerciseCatalog.allExercises
        let before = all.filter { !Self.added.contains($0.name) }
        let lifts = Set(all.filter { $0.modality == .strength && $0.inputKind == .strength }.map(\.name))
        let locations = LocationTemplate.all.map { $0.makeLocation() } + [
            WorkoutLocation(name: "Park", ownedEquipment: []),
            WorkoutLocation(name: "Cable", ownedEquipment: [.cableMachine]),
            WorkoutLocation(name: "Dumbbells", ownedEquipment: [.dumbbells]),
        ]
        var changed = 0
        for split in WorkoutSplitCatalog.all {
            for location in locations {
                for experience in ExperienceLevel.allCases {
                    for rotation in 0..<max(split.days.count, 1) {
                        let profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: experience)
                        let plans = [before, all].map { catalog in
                            WorkoutProgram.dayPlan(goal: .strength, intensity: .moderate, profile: profile, location: location,
                                                   context: "", split: split, rotationIndex: rotation, catalog: catalog)
                        }
                        let (old, new) = AdditionsComparison.namesOutsideExtras(plans, split: split, rotation: rotation)
                        guard old != new else { continue }
                        changed += 1
                        let what = "\(split.name), \(location.name), \(experience), day \(rotation)"
                        #expect(location.name != "Full gym", "\(what): \(old) became \(new)")
                        #expect(plans[1].droppedSlots.count < plans[0].droppedSlots.count, "\(what): \(old) became \(new)")
                        // A lift may leave only when it was a stand-in: a short session's fill from
                        // another body area (fix s3), which goes once an addition fills that session's
                        // own slot. A lift that fits one of its session's own slots is never displaced.
                        let templates = split.days.indices.contains(rotation) ? split.days[rotation].sessions : []
                        var displaced: [String] = []
                        for (index, session) in plans[0].sessions.enumerated() {
                            let slots = templates.indices.contains(index) ? templates[index].slots : []
                            let kept = Set(plans[1].sessions.indices.contains(index) ? plans[1].sessions[index].exercises.map(\.name) : [])
                            for name in session.exercises.map(\.name) where lifts.contains(name) && !kept.contains(name) {
                                guard let row = all.first(where: { $0.name == name }) else { continue }
                                if slots.contains(where: { WorkoutProgram.isEligible(row, for: $0) }) { displaced.append(name) }
                            }
                        }
                        #expect(displaced.isEmpty, "\(what): a lift was displaced")
                    }
                }
            }
        }
        #expect(changed > 0, "the cable-only biceps gap is no longer sampled")
    }

    /// A variation is a mild injury's supported choice only where no staple is supported already: a
    /// mild elbow at a full gym keeps the Preacher curl (a machine) rather than trading it for the
    /// Cable curl on the name tie-break, while with only dumbbells and a cable the Cable curl is the
    /// supported choice over the dumbbell Biceps curl.
    @Test func aVariationIsTheSupportedChoiceOnlyWhereNoStapleIsSupported() throws {
        var profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: .beginner)
        profile.injuryAreas = [.elbow: .mild]
        let slot = WorkoutSlotSpec(label: "Biceps", role: .accessory, movement: .isolation, muscles: [.biceps])
        func pick(at location: WorkoutLocation) -> String? {
            let feasible = WorkoutExerciseCatalog.allExercises.filter {
                WorkoutSafetyFilter.feasible($0, location: location, limits: profile.injuryLimits)
            }
            return WorkoutProgram.bestExercise(for: slot, in: feasible, excluding: [], biasTokens: [],
                                               experience: .beginner, location: location,
                                               limits: profile.injuryLimits)?.name
        }
        #expect(pick(at: .fullGym) == "Preacher curl")
        let hotel = WorkoutLocation(name: "Hotel", ownedEquipment: [.dumbbells, .cableMachine])
        #expect(pick(at: hotel) == "Cable curl")
    }

    /// The owner's own words find the exercise they mean, in any case.
    @Test func theOwnersNamesFindTheExerciseTheyMean() {
        let meant = [
            "ab roller": "Ab wheel", "quad extension": "Leg extension", "hamstring curl": "Leg curl",
            "laying leg raise": "Lying leg raise", "hanging tuck": "Hanging knee raise",
            "alt knee tuck": "Alternating knee tuck", "lat pull over": "Cable lat pullover",
            "mag grip": "Neutral-grip lat pulldown", "machine chest press": "Chest press machine",
        ]
        for (query, name) in meant {
            #expect(WorkoutExerciseCatalog.search(query).map(\.name).contains(name), "\"\(query)\" does not find \(name)")
            #expect(WorkoutExerciseCatalog.search(" \(query.uppercased()) ").map(\.name).contains(name),
                    "\"\(query)\" in capitals does not find \(name)")
        }
    }

    /// Every alias names a bundled exercise and is spelled as a query is compared (lowercase, trimmed),
    /// and none is already an exercise's own name, which would make it a second identity.
    @Test func everyAliasNamesABundledExerciseAndIsNeverAnExercisesName() {
        let names = Set(WorkoutExerciseCatalog.baseExercises.map(\.name))
        let lowercasedNames = Set(names.map { $0.lowercased() })
        for (name, aliases) in WorkoutExerciseCatalog.searchAliases {
            #expect(names.contains(name), "\(name) is not a bundled exercise")
            for alias in aliases {
                #expect(alias == alias.lowercased() && alias == alias.trimmingCharacters(in: .whitespaces), "\(alias)")
                #expect(!lowercasedNames.contains(alias), "\(alias) is an exercise's own name")
                #expect(WorkoutExerciseCatalog.search(alias).contains { $0.name == name }, "\(alias) does not find \(name)")
            }
        }
    }

    /// An alias only adds results after every exercise a query finds directly, so a caller taking the
    /// first result (a Recent chip, a logged line read back) resolves as it did before the aliases.
    @Test func anAliasOnlyAddsResultsAfterTheDirectOnes() throws {
        let tuck = WorkoutExerciseCatalog.search("tuck").map(\.name)
        let direct = try #require(tuck.firstIndex(of: "Alternating knee tuck"))
        let aliased = try #require(tuck.firstIndex(of: "Hanging knee raise"))
        #expect(direct < aliased, "\(tuck)")
        #expect(WorkoutExerciseCatalog.search("Ab wheel").first?.name == "Ab wheel")
        #expect(WorkoutExerciseCatalog.search("Leg curl").first?.name == "Leg curl")
    }
}

/// The additions of 2026-11-13: nine more variations (the trap-bar and sumo deadlifts, the slider
/// curl, the landmine press, the single-leg hip thrust, the tibialis raise, the sled push and pull,
/// and the 90/90 hip switch), two pieces of gear for them, and four more search aliases.
@MainActor
struct CatalogAdditions20261113Tests {

    static let added = [
        "Trap-bar deadlift", "Sumo deadlift", "Hamstring slider curl", "Landmine press", "Single-leg hip thrust",
        "Tibialis raise", "Sled push", "Sled pull", "90/90 hip switch",
    ]

    @Test func everyAdditionIsAVariationWithItsHowToAndAnimation() throws {
        #expect(Set(Self.added).count == 9)
        for name in Self.added {
            let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == name }, "\(name) is not bundled")
            #expect(row.variation, "\(name) would compete with the staples")
            #expect(ExerciseHowToCatalog.entry(for: name) != nil, "\(name) has no how-to page")
            #expect(ExerciseAnimationCatalog.entry(forExerciseName: name) != nil, "\(name) has no animation")
        }
        let gear = Dictionary(WorkoutExerciseCatalog.baseExercises.map { ($0.name, $0.requiredGear) },
                              uniquingKeysWith: { first, _ in first })
        #expect(gear["Trap-bar deadlift"] == [.trapBar, .weightPlates])
        #expect(gear["Sled push"] == [.sled] && gear["Sled pull"] == [.sled])
    }

    /// Without an injury the additions never move a plan that had no gap: across every split, the
    /// presets and three narrow spaces, each level and rotation, a plan made with them matches the
    /// plan made without them, or drops fewer slots. A full gym's plans, cool-downs included, never
    /// change (the 90/90 hip switch is a variation stretch, drawn only where no staple stretch is).
    @Test func withoutAnInjuryTheAdditionsOnlyFillDroppedSlots() {
        let all = WorkoutExerciseCatalog.allExercises
        let before = all.filter { !Self.added.contains($0.name) }
        let locations = LocationTemplate.all.map { $0.makeLocation() } + [
            WorkoutLocation(name: "Park", ownedEquipment: []),
            WorkoutLocation(name: "Bench", ownedEquipment: [.weightBench]),
            WorkoutLocation(name: "Barbell", ownedEquipment: [.barbell, .weightPlates, .trapBar, .sled]),
        ]
        for split in WorkoutSplitCatalog.all {
            for location in locations {
                for experience in ExperienceLevel.allCases {
                    for rotation in 0..<max(split.days.count, 1) {
                        let profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: experience)
                        let plans = [before, all].map { catalog in
                            WorkoutProgram.dayPlan(goal: .strength, intensity: .moderate, profile: profile, location: location,
                                                   context: "", split: split, rotationIndex: rotation, catalog: catalog)
                        }
                        let (old, new) = AdditionsComparison.namesOutsideExtras(plans, split: split, rotation: rotation)
                        guard old != new else { continue }
                        let what = "\(split.name), \(location.name), \(experience), day \(rotation)"
                        #expect(location.name != "Full gym", "\(what): \(old) became \(new)")
                        #expect(plans[1].droppedSlots.count < plans[0].droppedSlots.count, "\(what): \(old) became \(new)")
                    }
                }
            }
        }
    }

    /// The names people use find the exercise meant.
    @Test func theNewAliasesFindTheirExercise() {
        let meant = [
            "lateral lunge": "Side lunge", "modified push-up": "Knee push-up",
            "overhead dumbbell triceps extension": "Dumbbell overhead triceps extension",
            "hex bar deadlift": "Trap-bar deadlift",
        ]
        for (query, name) in meant {
            #expect(WorkoutExerciseCatalog.search(query).map(\.name).contains(name), "\"\(query)\" does not find \(name)")
        }
    }
}

/// The owner's additions of 2026-11-29: the Rotary torso machine (a seated oblique machine, with the
/// machine as gear of its own) and Squish the bug (a one-sided cable glute move: hinge over the front
/// leg while the back foot pivots, then turn back to stand), both variations logged set by set, and
/// the names the owner picked for search.
@MainActor
struct CatalogAdditions20261129Tests {

    static let added = ["Rotary torso machine", "Squish the bug"]

    @Test func everyAdditionIsAVariationLiftWithItsHowToAndAnimation() throws {
        for name in Self.added {
            let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == name }, "\(name) is not bundled")
            #expect(row.variation, "\(name) would compete with the staples")
            #expect(row.modality == .strength && row.inputKind == .strength, "\(name) is not logged set by set")
            #expect(ExerciseHowToCatalog.entry(for: name) != nil, "\(name) has no how-to page")
            #expect(ExerciseAnimationCatalog.entry(forExerciseName: name) != nil, "\(name) has no animation")
        }
        let rows = Dictionary(WorkoutExerciseCatalog.baseExercises.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let torso = try #require(rows["Rotary torso machine"])
        #expect(torso.equipment == .machine && torso.requiredGear == [.rotaryTorso])
        #expect(torso.primaryMuscles == [.obliques])
        let bug = try #require(rows["Squish the bug"])
        #expect(bug.equipment == .cable && bug.requiredGear.isEmpty && bug.unilateral)
        #expect(bug.primaryMuscles == [.glutes])
    }

    /// The machine is gear only a full gym ticks, and only it unlocks the exercise.
    @Test func theRotaryTorsoMachineIsGearOfItsOwn() throws {
        #expect(GymEquipment.rotaryTorso.category == .machines && GymEquipment.rotaryTorso.capability == .machine)
        #expect(GymEquipment.rotaryTorso.displayName == "Rotary torso")
        let torso = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == "Rotary torso machine" })
        #expect(WorkoutSafetyFilter.hasEquipment(for: torso, at: .fullGym))
        #expect(!WorkoutSafetyFilter.hasEquipment(for: torso, at: WorkoutLocation(name: "Machines", ownedEquipment: [.chestPress, .legPress, .cableMachine])))
        #expect(LocationTemplate.all.filter { $0.equipment.contains(.rotaryTorso) }.map(\.id) == ["full-gym"])
    }

    /// Without an injury the additions never move a plan that had no gap, and a full gym's plans never
    /// change (see the 2026-11-13 suite).
    @Test func withoutAnInjuryTheAdditionsOnlyFillDroppedSlots() {
        let all = WorkoutExerciseCatalog.allExercises
        let before = all.filter { !Self.added.contains($0.name) }
        let locations = LocationTemplate.all.map { $0.makeLocation() } + [
            WorkoutLocation(name: "Park", ownedEquipment: []),
            WorkoutLocation(name: "Cable", ownedEquipment: [.cableMachine]),
            WorkoutLocation(name: "Torso", ownedEquipment: [.rotaryTorso, .cableMachine]),
        ]
        for split in WorkoutSplitCatalog.all {
            for location in locations {
                for experience in ExperienceLevel.allCases {
                    for rotation in 0..<max(split.days.count, 1) {
                        let profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: experience)
                        let plans = [before, all].map { catalog in
                            WorkoutProgram.dayPlan(goal: .strength, intensity: .moderate, profile: profile, location: location,
                                                   context: "", split: split, rotationIndex: rotation, catalog: catalog)
                        }
                        let (old, new) = AdditionsComparison.namesOutsideExtras(plans, split: split, rotation: rotation)
                        guard old != new else { continue }
                        let what = "\(split.name), \(location.name), \(experience), day \(rotation)"
                        #expect(location.name != "Full gym", "\(what): \(old) became \(new)")
                        #expect(plans[1].droppedSlots.count < plans[0].droppedSlots.count, "\(what): \(old) became \(new)")
                    }
                }
            }
        }
    }

    /// Each exercise is found by its own name and by every name the owner picked for it, in any case.
    @Test func eachNameTheOwnerPickedFindsItsExercise() {
        let meant = [
            "rotary torso machine": "Rotary torso machine", "rotary torso": "Rotary torso machine",
            "torso rotation": "Rotary torso machine", "oblique machine": "Rotary torso machine",
            "squish the bug": "Squish the bug", "bug squish": "Squish the bug", "squash the bug": "Squish the bug",
        ]
        for (query, name) in meant {
            #expect(WorkoutExerciseCatalog.search(query).map(\.name).contains(name), "\"\(query)\" does not find \(name)")
            #expect(WorkoutExerciseCatalog.search(" \(query.uppercased()) ").map(\.name).contains(name),
                    "\"\(query)\" in capitals does not find \(name)")
        }
        // Squish the bug is not the Dead bug: neither name finds the other.
        #expect(!WorkoutExerciseCatalog.search("dead bug").map(\.name).contains("Squish the bug"))
        #expect(!WorkoutExerciseCatalog.search("squish").map(\.name).contains("Dead bug"))
    }
}

/// The owner's additions of 2026-12-13: six machine exercises, each on a machine that is gear of its own, and
/// the one-arm Dumbbell preacher curl on the preacher pad; all seven variations, logged set by set, and the
/// names people call them by for search.
@MainActor
struct CatalogAdditions20261213Tests {

    /// Each machine exercise with its machine, and the machine's English name on screen.
    static let machines: [(name: String, gear: GymEquipment, label: String)] = [
        ("Machine biceps curl", .bicepsCurlMachine, "Biceps curl machine"),
        ("Machine lateral raise", .lateralRaiseMachine, "Lateral raise machine"),
        ("Machine shrug", .shrugMachine, "Shrug machine"),
        ("Machine high row", .highRowMachine, "High row machine"),
        ("Machine glute kickback", .gluteKickbackMachine, "Glute kickback machine"),
        ("Machine triceps extension", .tricepsExtensionMachine, "Triceps extension machine"),
    ]
    static let added = machines.map(\.name) + ["Dumbbell preacher curl"]

    @Test func everyAdditionIsAVariationLiftWithItsHowToAndAnimation() throws {
        for name in Self.added {
            let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == name }, "\(name) is not bundled")
            #expect(row.variation, "\(name) would compete with the staples")
            #expect(row.modality == .strength && row.inputKind == .strength, "\(name) is not logged set by set")
            #expect(!row.perHand, "\(name) is not done with a dumbbell in each hand")
            #expect(row.unilateral == ["Dumbbell preacher curl", "Machine glute kickback"].contains(name), "\(name)")
            #expect(ExerciseHowToCatalog.entry(for: name) != nil, "\(name) has no how-to page")
            #expect(ExerciseAnimationCatalog.entry(forExerciseName: name) != nil, "\(name) has no animation")
        }
        let preacher = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == "Dumbbell preacher curl" })
        #expect(preacher.equipment == .dumbbell && preacher.requiredGear == [.preacherCurl])
    }

    /// Each machine is gear only a full gym ticks, and only it unlocks its exercise.
    @Test func eachMachineIsGearOfItsOwn() throws {
        for (name, gear, label) in Self.machines {
            let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == name })
            #expect(row.equipment == .machine && row.requiredGear == [gear], "\(name)")
            #expect(gear.category == .machines && gear.capability == .machine && gear.displayName == label)
            #expect(GymEquipment.catalogAdditionPieces.contains(gear))
            #expect(WorkoutSafetyFilter.hasEquipment(for: row, at: .fullGym))
            let others = WorkoutLocation(name: "Every other machine", ownedEquipment: Set(GymEquipment.allCases).subtracting([gear]))
            #expect(!WorkoutSafetyFilter.hasEquipment(for: row, at: others), "\(name) is unlocked without its machine")
            #expect(LocationTemplate.all.filter { $0.equipment.contains(gear) }.map(\.id) == ["full-gym"])
        }
    }

    /// Without an injury the additions never move a plan that had no gap, and a full gym's plans never
    /// change (see the 2026-11-13 suite).
    @Test func withoutAnInjuryTheAdditionsOnlyFillDroppedSlots() {
        let all = WorkoutExerciseCatalog.allExercises
        let before = all.filter { !Self.added.contains($0.name) }
        let locations = LocationTemplate.all.map { $0.makeLocation() } + [
            WorkoutLocation(name: "New machines", ownedEquipment: Set(Self.machines.map(\.gear))),
            WorkoutLocation(name: "Preacher", ownedEquipment: [.dumbbells, .preacherCurl]),
        ]
        for split in WorkoutSplitCatalog.all {
            for location in locations {
                for experience in ExperienceLevel.allCases {
                    for rotation in 0..<max(split.days.count, 1) {
                        let profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: experience)
                        let plans = [before, all].map { catalog in
                            WorkoutProgram.dayPlan(goal: .strength, intensity: .moderate, profile: profile, location: location,
                                                   context: "", split: split, rotationIndex: rotation, catalog: catalog)
                        }
                        let (old, new) = AdditionsComparison.namesOutsideExtras(plans, split: split, rotation: rotation)
                        guard old != new else { continue }
                        let what = "\(split.name), \(location.name), \(experience), day \(rotation)"
                        #expect(location.name != "Full gym", "\(what): \(old) became \(new)")
                        #expect(plans[1].droppedSlots.count < plans[0].droppedSlots.count, "\(what): \(old) became \(new)")
                    }
                }
            }
        }
    }

    /// Each exercise is found by its own name and by what people call it, in any case.
    @Test func eachNamePeopleUseFindsItsExercise() {
        let meant = [
            "seated curl machine": "Machine biceps curl", "biceps curl machine": "Machine biceps curl",
            "preacher curl dumbbell": "Dumbbell preacher curl", "preacher curl": "Dumbbell preacher curl",
            "lateral raise machine": "Machine lateral raise", "shrug machine": "Machine shrug",
            "high row": "Machine high row", "glute kickback machine": "Machine glute kickback",
            "triceps extension machine": "Machine triceps extension",
        ]
        for (query, name) in meant {
            #expect(WorkoutExerciseCatalog.search(query).map(\.name).contains(name), "\"\(query)\" does not find \(name)")
            #expect(WorkoutExerciseCatalog.search(" \(query.uppercased()) ").map(\.name).contains(name),
                    "\"\(query)\" in capitals does not find \(name)")
        }
        // The older exercises still come first for the names they share.
        #expect(WorkoutExerciseCatalog.search("preacher curl").first?.name == "Preacher curl")
        #expect(WorkoutExerciseCatalog.search("shrug").first?.name == "Shrug")
    }
}

/// The owner's addition of 2026-12-21: the Glute push-through (the reference video calls it a glute press-through).
/// One foot is strapped to a hip-high cable and the person stands on a low step facing the machine, hinged forward
/// on the frame with a neutral spine; the cable brings the knee to hip height, the heel presses down, then the leg
/// drives back past the step. Not the Cable
/// glute kickback (a straight leg swung back) and not the Cable pull-through (a two-footed hinge with the
/// rope between the legs). A one-sided variation, logged set by set, with a motion of its own.
@MainActor
struct CatalogAdditions20261221Tests {

    static let name = "Glute push-through"

    @Test func itIsAOneSidedCableVariationWithItsHowToAndOwnMotion() throws {
        let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == Self.name }, "not bundled")
        #expect(row.variation, "it would compete with the staples")
        #expect(row.modality == .strength && row.inputKind == .strength, "not logged set by set")
        #expect(row.equipment == .cable && row.requiredGear.isEmpty && row.unilateral)
        #expect(row.primaryMuscles == [.glutes])
        // A heavy move (the reference video's words), one step up from the other glute isolation moves, so a
        // lifter who tops out on a kickback is offered it as the harder variation.
        #expect(row.difficulty == .standard)
        let others = WorkoutExerciseCatalog.baseExercises.filter {
            $0.name != Self.name && $0.movementPattern == .isolation && $0.primaryMuscles.contains(.glutes) && $0.modality == .strength
        }
        #expect(!others.isEmpty && others.allSatisfy { $0.difficulty < row.difficulty }, "\(others.map(\.name))")
        #expect(ExerciseHowToCatalog.entry(for: Self.name)?.cues.count == 5)
        let entry = try #require(ExerciseAnimationCatalog.entry(forExerciseName: Self.name))
        #expect(entry.id == "exercise-218")
    }

    /// Without an injury it never moves a plan that had no gap, and a full gym's plans never change (see
    /// the 2026-11-13 suite).
    @Test func withoutAnInjuryItOnlyFillsDroppedSlots() {
        let all = WorkoutExerciseCatalog.allExercises
        let before = all.filter { $0.name != Self.name }
        let locations = LocationTemplate.all.map { $0.makeLocation() } + [
            WorkoutLocation(name: "Park", ownedEquipment: []),
            WorkoutLocation(name: "Cable", ownedEquipment: [.cableMachine]),
        ]
        for split in WorkoutSplitCatalog.all {
            for location in locations {
                for experience in ExperienceLevel.allCases {
                    for rotation in 0..<max(split.days.count, 1) {
                        let profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: experience)
                        let plans = [before, all].map { catalog in
                            WorkoutProgram.dayPlan(goal: .strength, intensity: .moderate, profile: profile, location: location,
                                                   context: "", split: split, rotationIndex: rotation, catalog: catalog)
                        }
                        let (old, new) = AdditionsComparison.namesOutsideExtras(plans, split: split, rotation: rotation)
                        guard old != new else { continue }
                        let what = "\(split.name), \(location.name), \(experience), day \(rotation)"
                        #expect(location.name != "Full gym", "\(what): \(old) became \(new)")
                        #expect(plans[1].droppedSlots.count < plans[0].droppedSlots.count, "\(what): \(old) became \(new)")
                    }
                }
            }
        }
    }

    /// The owner's own words find it in the picker, spaced or hyphenated, one or many, in any case, and
    /// the older glute moves still come first for the names they own.
    @Test func theOwnersNameFindsIt() {
        for query in ["glute push-through", "glute push through", "glute push throughs", "push-through", "push through",
                      "cable push through", "glute press-through", "glute press throughs"] {
            #expect(WorkoutExerciseCatalog.search(query).map(\.name).contains(Self.name), "\"\(query)\" does not find it")
            #expect(WorkoutExerciseCatalog.search(" \(query.uppercased()) ").map(\.name).contains(Self.name),
                    "\"\(query)\" in capitals does not find it")
        }
        #expect(WorkoutExerciseCatalog.search("glute kickback").first?.name == "Cable glute kickback")
        #expect(!WorkoutExerciseCatalog.search("pull-through").map(\.name).contains(Self.name))
    }

    /// A pasted plan that writes it the owner's way gets this exercise, and the neighbouring cable glute
    /// moves keep their own names.
    @Test func aPastedPlanReadsTheOwnersSpellings() {
        let matcher = CoachPlanExerciseMatcher(catalog: WorkoutExerciseCatalog.baseExercises)
        #expect(matcher.match("Glute push-through") == .known)
        for written in ["Glute push throughs", "glute push-throughs", "Cable glute push-through", "Glute press throughs"] {
            #expect(matcher.match(written) == .same(as: Self.name), "\(written)")
        }
        #expect(matcher.match("Cable glute kickback") == .known)
        #expect(matcher.match("Cable pull-through") == .known)
    }
}

/// The first exercise added through the workout pack (2026-12-21, build step 5, pack version 2): the Reverse
/// curl, a barbell curl with the palms down. A variation for the forearms, logged set by set, drawn with the
/// approved Barbell curl motion (the owner's pick).
@MainActor
struct WorkoutPackFirstAdditionTests {

    static let name = "Reverse curl"

    @Test func itIsABarbellForearmVariationWithItsHowToAndTheBarbellCurlsMotion() throws {
        let row = try #require(WorkoutExerciseCatalog.baseExercises.first { $0.name == Self.name }, "not bundled")
        #expect(row.variation, "it would compete with the staples")
        #expect(row.modality == .strength && row.inputKind == .strength, "not logged set by set")
        #expect(row.equipment == .barbell && row.requiredGear == [.weightPlates] && !row.unilateral)
        #expect(row.primaryMuscles == [.forearms] && row.secondaryMuscles == [.biceps])
        #expect(ExerciseHowToCatalog.entry(for: Self.name)?.cues.count == 4)

        let pack = try #require(WorkoutPack.bundled)
        let own = try #require(ExerciseAnimationCatalog.entry(forExerciseName: Self.name))
        let source = try #require(ExerciseAnimationCatalog.entry(forExerciseName: "Barbell curl"))
        #expect(own.id == "exercise-219")
        let motions = try [own, source].map { entry in
            var motion = try #require(JSONSerialization.jsonObject(with: pack.motionData(entry.id)) as? [String: Any])
            motion["id"] = nil
            return motion as NSDictionary
        }
        #expect(motions[0] == motions[1], "it no longer moves as the Barbell curl does")
    }

    /// Without an injury it never moves a plan that had no gap, and a full gym's plans never change (see
    /// the 2026-11-13 suite). With only a barbell and plates it also takes the place of a stand-in: a Plank or
    /// a Push-up from another body area that filled a short session. A lift that fits one of its session's
    /// own slots is never displaced.
    @Test func withoutAnInjuryItOnlyFillsDroppedSlots() {
        let all = WorkoutExerciseCatalog.allExercises
        let before = all.filter { $0.name != Self.name }
        #expect(before.count == all.count - 1)
        let lifts = Set(all.filter { $0.modality == .strength }.map(\.name))
        let locations = LocationTemplate.all.map { $0.makeLocation() } + [
            WorkoutLocation(name: "Park", ownedEquipment: []),
            WorkoutLocation(name: "Barbell", ownedEquipment: [.barbell, .weightPlates]),
        ]
        for split in WorkoutSplitCatalog.all {
            for location in locations {
                for experience in ExperienceLevel.allCases {
                    for rotation in 0..<max(split.days.count, 1) {
                        let profile = WorkoutProfile(trainingDaysPerWeek: 4, experience: experience)
                        let plans = [before, all].map { catalog in
                            WorkoutProgram.dayPlan(goal: .strength, intensity: .moderate, profile: profile, location: location,
                                                   context: "", split: split, rotationIndex: rotation, catalog: catalog)
                        }
                        let (old, new) = AdditionsComparison.namesOutsideExtras(plans, split: split, rotation: rotation)
                        guard old != new else { continue }
                        let what = "\(split.name), \(location.name), \(experience), day \(rotation)"
                        #expect(location.name != "Full gym", "\(what): \(old) became \(new)")
                        #expect(Set(new).subtracting(old).intersection(lifts) == [Self.name], "\(what): \(old) became \(new)")
                        let templates = split.days.indices.contains(rotation) ? split.days[rotation].sessions : []
                        let displaced = Self.displacedLifts(from: plans[0], to: plans[1], templates: templates, lifts: lifts)
                        #expect(displaced.isEmpty, "\(what): \(displaced) displaced")
                        if location.name != "Barbell" {
                            #expect(plans[1].droppedSlots.count < plans[0].droppedSlots.count, "\(what): \(old) became \(new)")
                        }
                    }
                }
            }
        }
    }

    /// The lifts of `old` that are gone from the same session of `new` though they fit one of its own slots.
    static func displacedLifts(from old: WorkoutProgram.DayPlan, to new: WorkoutProgram.DayPlan,
                               templates: [WorkoutSessionTemplate], lifts: Set<String>) -> [String] {
        let rows = WorkoutExerciseCatalog.allExercises
        return old.sessions.enumerated().flatMap { index, session -> [String] in
            let slots = templates.indices.contains(index) ? templates[index].slots : []
            let kept = Set(new.sessions.indices.contains(index) ? new.sessions[index].exercises.map(\.name) : [])
            return session.exercises.map(\.name).filter { name in
                guard lifts.contains(name), !kept.contains(name), let row = rows.first(where: { $0.name == name }) else { return false }
                return slots.contains { WorkoutProgram.isEligible(row, for: $0) }
            }
        }
    }

    /// Its own names find it in the picker and in a pasted plan, and the other curls keep theirs.
    @Test func theNamesPeopleUseFindIt() {
        let matcher = CoachPlanExerciseMatcher(catalog: WorkoutExerciseCatalog.baseExercises)
        #expect(matcher.match(Self.name) == .known)
        for query in ["reverse barbell curl", "Reverse-grip curl", "overhand curl", "EZ-bar reverse curl"] {
            #expect(WorkoutExerciseCatalog.search(query).map(\.name).contains(Self.name), "\"\(query)\" does not find it")
            #expect(matcher.match(query) == .same(as: Self.name), "\(query)")
        }
        #expect(WorkoutExerciseCatalog.search("barbell curl").first?.name == "Barbell curl")
        #expect(matcher.match("Barbell curl") == .known && matcher.match("EZ-bar curl") == .same(as: "Barbell curl"))
        #expect(matcher.match("Hammer curl") == .known)
    }
}
