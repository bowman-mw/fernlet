import FernletDomainModel
import FernletFoundation
import Foundation
import WorldMapStore

/// Where the person arrived, for the Apple Watch's Start plate (watch plan step 10b, pick P). On this iPhone only: the
/// watch hears its kind alone (``WatchContext/Arrival``).
struct WatchArrivalNow: Equatable {
    let place: WatchContext.Arrival.Place
    /// The workout space the suggestion is for; nil at a gym that isn't one of the person's spaces.
    let spaceID: UUID?
}

/// The workout suggested for an arrival, held in memory while the arrival lasts, so making it again (which mints new ids)
/// doesn't offer the watch another one each time.
struct WatchSuggestion {
    /// What the suggestion was made for. A change of any makes a new one.
    struct Basis: Equatable {
        let arrival: WatchArrivalNow
        let dayKey: String
        let location: WorkoutLocation
        let profile: WorkoutProfile
        let preferences: WorkoutExercisePreferences
        let intensity: WorkoutIntensity
    }

    let basis: Basis
    let session: WorkoutProgram.SessionSuggestion
}

/// The arrival offer (pick P): the blue button's own rules decide (6r at a gym, 6h at a home with a workout space), and the
/// watch gets one ready workout with the word "gym" or "home", never a place, a name or a point.
///
/// - **Which workout**: today's when one is due, which the watch has already, so only the word is added. Otherwise a
///   suggestion for that space, through the same single offer (``WatchDesk/offer(_:)``): the watch holds one plan and one
///   grant at a time. The suggestion never becomes today's plan here, approves nothing, and leaves the workout space the
///   person picked as it is.
/// - **Not** on a resting or unwell day, in a decoy, or while a workout is under way.
/// - **It goes** when the arrival ends here (left, a workout logged), and the watch lets it go itself once the person is
///   well away (``WatchArrivalHolder``).
extension FernletStore {
    /// An older reading than this says nothing about being at home or at the gym now, in seconds. Without background mapping
    /// the last one can be hours old, and each time the watch comes near it is told again.
    static let watchArrivalFreshness: TimeInterval = 3_600

    /// Whether today is for resting: the blue button's rule (``worldQuickStartContext(spaceID:arrivalSpaceID:includingPlans:)``).
    var isRestingForWatch: Bool { needsRestToday || isSick(on: todayKey) }

    /// The arrival the watch may hear of now, or nil.
    func watchArrivalNow(now: Date = Date()) -> WatchArrivalNow? {
        guard !duressSessionActive, !isRestingForWatch, guidedRunState?.isDone != false,
              let location = worldLocationIfStarted else { return nil }
        if let base = worldQuickStartBase(at: location.latest) {
            guard !base.isHotel, day.workouts.isEmpty, let fix = location.latest,
                  now.timeIntervalSince(fix.at) <= Self.watchArrivalFreshness,
                  let space = worldHomeSpace(at: fix, standingAt: nil) else { return nil }
            return WatchArrivalNow(place: .home, spaceID: space.id)
        }
        guard let offer = worldArrivalOffer, offer.kind == .gym,
              now.timeIntervalSince(max(offer.since, location.latest?.at ?? offer.since)) <= Self.watchArrivalFreshness else { return nil }
        return WatchArrivalNow(place: .gym, spaceID: WorldMapMarker.space(atArrival: offer, in: worldSpaceMarkers(near: nil)))
    }

    /// The suggestion for the arrival now: the one held while it still fits, else a new one. Nil without an arrival, or
    /// when there is nothing to guide.
    func watchSuggestion(now: Date = Date()) -> WatchSuggestion? {
        guard let arrival = watchArrivalNow(now: now) else {
            watchLink.suggestion = nil
            return nil
        }
        let here = arrival.spaceID.flatMap { id in trainingSettings.workoutLocations.first { $0.id == id } }
        let basis = WatchSuggestion.Basis(
            arrival: arrival, dayKey: todayKey, location: here ?? trainingSettings.activeWorkoutLocation,
            profile: settings.workoutProfile, preferences: settings.workoutExercisePreferences,
            intensity: recommendedWorkoutIntensity() ?? .moderate)
        if let held = watchLink.suggestion, held.basis == basis { return held }
        let plan = workoutDayPlan(intensity: basis.intensity, context: "", location: basis.location)
        let session = GuidedWorkoutAvailability.firstGuidable(in: plan, excluding: guidedCompletedSessionIDs,
                                                              loggedGuidedWorkoutNames: loggedGuidedWorkoutNamesToday)
        watchLink.suggestion = session.map { WatchSuggestion(basis: basis, session: $0) }
        return watchLink.suggestion
    }

    /// The suggestion as a run that has not begun, on today and at the space it was made for.
    func suggestedRunForWatch() -> GuidedWorkoutRunState? {
        guard let suggestion = watchSuggestion(),
              var run = newGuidedRun(for: suggestion.session, unfueled: false, location: suggestion.basis.location) else { return nil }
        // Not a session of today's plan, whose day and effort `newGuidedRun` reads.
        run.committedDayKey = suggestion.basis.dayKey
        run.intensityRaw = suggestion.basis.intensity.rawValue
        return run
    }

    /// The word that goes with the plan now on offer. Nil without an arrival or a plan.
    func arrivalForWatch() -> WatchContext.Arrival? {
        guard let offered = watchLink.desk?.offered, let arrival = watchArrivalNow() else { return nil }
        let isSuggestion = watchLink.suggestion?.session.id == offered.sessionID
        return WatchContext.Arrival(placeRaw: arrival.place.rawValue, isSuggestion: isSuggestion ? true : nil)
    }

    /// Something an arrival hangs on may have changed (a reading, an offer found or gone, a workout logged or begun): the
    /// watch's offer is worked out again only when it did, so a reading a second costs a few comparisons.
    func watchArrivalMayHaveChanged() {
        guard watchLink.isOn, !duressSessionActive, let location = worldLocationIfStarted else { return }
        let base = worldQuickStartBase(at: location.latest)
        let seen = WatchArrivalSeen(gymSince: worldArrivalOffer.flatMap { $0.kind == .gym ? $0.since : nil },
                                    isAtHome: base?.isHotel == false, workouts: day.workouts.count,
                                    isResting: isRestingForWatch, isBusy: guidedRunState?.isDone == false)
        guard watchLink.arrivalSeen != seen else { return }
        let before = watchLink.arrivalSeen ?? WatchArrivalSeen()
        watchLink.arrivalSeen = seen
        // Nothing to say before and nothing now: the usual day.
        guard before.isArrived || seen.isArrived else { return }
        offerTodaysPlanToWatch()
    }
}

/// What ``FernletStore/watchArrivalMayHaveChanged()`` last looked at.
struct WatchArrivalSeen: Equatable {
    var gymSince: Date?
    var isAtHome = false
    var workouts = 0
    var isResting = false
    var isBusy = false

    var isArrived: Bool { gymSince != nil || isAtHome }
}
