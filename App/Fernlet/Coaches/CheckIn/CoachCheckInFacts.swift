import FernletCoachPairing
import FernletDomainModel
import Foundation

/// Everything Fernlet could put in a check-in for one coach, before the person has switched anything off.
///
/// It is an allowlist: each fact is picked by hand in `CoachCheckInFacts+Store.swift`. The journal, periods, intimacy, friends and places have
/// no field here, so no switch and no mistake in one can send them.
nonisolated struct CoachCheckInFacts: Equatable, Sendable, CoachUnprinted {
    /// One area to work around, as the person set it.
    struct Area: Equatable, Sendable {
        let area: BodyArea
        let severity: InjurySeverity
    }

    /// The first and the last day it is about.
    var since: CalendarDay, until: CalendarDay
    /// How many days that is.
    var dayCount: Int
    /// What this phone calls its owner.
    var name: String?
    var usesImperial = true

    var workouts: [CheckIn.Workout] = []
    /// The ids of those ``workouts`` that another app saved to Apple Health. Shown to the person; the coach isn't told.
    var healthWorkouts: Set<UUID> = []
    var food: [CheckIn.FoodDay] = []
    var sleep: CheckIn.Sleep?
    /// Whether every night of ``sleep`` came from Apple Health.
    var isSleepFromHealth = false
    /// A day, on average, and the days it is worked out from.
    var water: Amount?
    var waterDays = 0
    var weight: Measured?
    /// Whether the weight was read on the day in ``weight``. False for the one typed into the profile, which has no day.
    var isWeightDated = true
    var age: Int?
    var goal: String?
    /// What the person keeps out of their workouts. Partly worked out from severe areas, so it can hint at an injury.
    var movements: [MovementPattern] = []
    var areas: [Area] = []
    var injuryNote: String?
    /// The coach's plans that are saved here, and their videos that arrived.
    var savedPlans: [UUID] = [], savedVideos: [UUID] = []

    /// Whether there is anything the person can pick from for "Injury notes".
    var hasInjuryNotes: Bool { !areas.isEmpty || injuryNote != nil }
}

/// What the person switched on, picked and typed for one check-in. Only in memory, but for the switches that are remembered
/// (``CoachCheckInMemory/switches``).
nonisolated struct CoachCheckInChoices: Equatable, Sendable, CoachUnprinted {
    /// What starts on for the first check-in.
    static let onAtFirst: Set<CheckIn.Part> = [.workouts, .food, .sleep, .water, .weight, .measurements, .goal, .note]
    /// What starts off every time, whatever was switched on the last time: both can tell of an injury.
    static let neverRemembered: Set<CheckIn.Part> = [.injuryNotes, .avoid]

    var switchedOn: Set<CheckIn.Part>
    /// The areas and the note that were picked one by one.
    var pickedAreas: Set<BodyArea> = []
    var picksInjuryNote = false
    /// As typed, in the person's own unit. They are kept nowhere else.
    var waist = "", upperArm = ""
    var note = ""

    /// - Parameter last: The switches of the last check-in for this coach; nil before the first.
    init(last: Set<CheckIn.Part>? = nil) {
        switchedOn = (last ?? Self.onAtFirst).subtracting(Self.neverRemembered).subtracting([.photos])
    }

    /// The switches to remember for the next time.
    var toRemember: Set<CheckIn.Part> { switchedOn.subtracting(Self.neverRemembered) }

    /// How many injury notes go in.
    var pickedCount: Int { pickedAreas.count + (picksInjuryNote ? 1 : 0) }
}
