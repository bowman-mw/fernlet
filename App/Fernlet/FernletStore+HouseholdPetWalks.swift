// FernletStore+HouseholdPetWalks.swift
// Fernlet
//
// Who came along on a walk or a run (household step 4b), and the walk line ("Biscuit had a walk today").
//
// WHO CAME ALONG is the person's own: the pets' names as shown when ticked, on the logged workout (``Workout/cameAlong``), in their
// log like the walk itself; nobody else sees it. It changes no distance, score or coins. The chips are the household's pets, so
// there are none without a house here (no household, the part off, a decoy, the age pause, the gate shut).
//
// THE WALK LINE goes up only from the walker's device, only with this device's switch on and iCloud here (no `.noICloud`), for
// today: once the walk's note can no longer be undone, and on Save in Move for a workout dated today. Undo before that writes
// nothing. Names are matched to the pets there now, by name (the first that has it).

import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

extension FernletStore {
    // MARK: - The chips

    /// The household's pets as chips ("Coming along?"), in their order: none where there is no house here, and none in a decoy.
    var householdWalkPets: [HouseholdPetChipEntry] {
        guard !duressSessionActive, let board = household.pets else { return [] }
        return board.pets.map {
            HouseholdPetChipEntry(id: $0.id.hex, name: Self.shownName($0.look, isReported: $0.isReported), look: $0.look)
        }
    }

    /// The names of the ticked chips (by id), in the pets' order; ticks of pets no longer there are left out.
    func householdWalkNames(ticked: Set<String>) -> [String] {
        Workout.cameAlongNames(householdWalkPets.filter { ticked.contains($0.id) }.map(\.name)) ?? []
    }

    /// Move's chips for `workout` ("Came along"): for a walk or a run, the pets there now and the names the workout already has
    /// that are none of them (a pet since removed, drawn with the paw); none for anything else, or with neither, or in a decoy.
    /// A chip is keyed by its name, as the workout keeps it, so two pets shown with the same word (two reported dogs) are one chip.
    func householdCameAlongChips(for workout: Workout) -> [HouseholdPetChipEntry] {
        guard !duressSessionActive, Self.mayComeAlong(workout.activityType) else { return [] }
        var chips: [HouseholdPetChipEntry] = []
        // R2: bounded by HouseholdBounds.maxPets pets.
        for pet in householdWalkPets where !chips.contains(where: { $0.id == pet.name }) {
            chips.append(HouseholdPetChipEntry(id: pet.name, name: pet.name, look: pet.look))
        }
        // R2: bounded by Workout.maxCameAlong names.
        for name in workout.cameAlong ?? [] where !chips.contains(where: { $0.id == name }) {
            chips.append(HouseholdPetChipEntry(id: name, name: name, look: nil))
        }
        return chips
    }

    /// Who came along as Move's Save keeps it on a workout of `activity`: the ticked chips' names on a walk or a run (the names it
    /// had where there are no chips), and none on anything else, so a walk changed to a ride keeps no names.
    nonisolated static func savedCameAlong(_ kept: [String]?, chips: [HouseholdPetChipEntry], ticked: Set<String>,
                                           activity: WorkoutActivityType?) -> [String]? {
        guard mayComeAlong(activity) else { return nil }
        guard !chips.isEmpty else { return kept }
        return Workout.cameAlongNames(chips.map(\.id).filter(ticked.contains))
    }

    /// Whether pets may come along on a workout of this activity: walks and runs.
    nonisolated static func mayComeAlong(_ activity: WorkoutActivityType?) -> Bool {
        activity == .walking || activity == .running
    }

    // MARK: - On the logged workout

    /// Writes who came along on the workout `id` of `dayKey` at once (the walk's note: "Did someone come along?"). Nothing for a
    /// workout that is gone, one from Apple Health, or in a decoy.
    func setCameAlong(workoutID id: UUID, dayKey: String, names: [String]) {
        guard !duressSessionActive, !dayKey.isEmpty,
              var workout = diary.loadDay(for: dayKey).workouts.first(where: { $0.id == id }),
              !workout.isHealthImported else { return }
        let kept = Workout.cameAlongNames(names)
        guard workout.cameAlong != kept else { return }
        workout.cameAlong = kept
        // Only the names change: the row keeps its Health sample as it is (nothing of this goes to Health).
        if !diary.updateWorkout(workout, date: dayKey) { FernletAuditLog.log("household.pets.cameAlongNotWritten") }
    }

    // MARK: - The walk line

    /// The walk's note went without Undo: the pets on the logged workout had a walk today. Nothing for a walk that was undone
    /// (its workout is gone), one of another day, or one kept nowhere (a decoy's).
    func householdWalkNoteEnded(_ walk: WorldLoggedWalk) {
        guard walk.isKept, walk.dayKey == todayKey,
              let workout = diary.loadDay(for: walk.dayKey).workouts.first(where: { $0.id == walk.id }) else { return }
        householdPetsWalked(names: workout.cameAlong ?? [])
    }

    /// Move's Save of `workout` dated `date`: on a walk or run of today, the pets ticked on it had a walk today.
    func householdWorkoutSaved(_ workout: Workout, date: String) {
        guard date == todayKey, Self.mayComeAlong(workout.activityType) else { return }
        householdPetsWalked(names: workout.cameAlong ?? [])
    }

    /// The pets named had a walk today: only where the switch shows and is on here (somebody else lives there, iCloud is here),
    /// and where the pets may be written to now (not paused, the household writable and read).
    func householdPetsWalked(names: [String]) {
        let model = household.model
        guard !names.isEmpty, let desk = writablePets,
              Self.walkSwitch(people: model.people.count, notices: model.notices, isOn: householdPetsRecord?.walkLine == true) == .on
        else { return }
        let reported = Set(householdPetsRecord?.reported ?? [])
        let pets = desk.shelf.pets
        var walked: [HouseholdItemID] = []
        // R2: bounded by Workout.maxCameAlong names and HouseholdBounds.maxPets pets.
        for name in names.prefix(Workout.maxCameAlong) {
            let match = pets.first { Self.shownName($0.look, isReported: reported.contains($0.id.hex)) == name }
            if let match, !walked.contains(match.id) { walked.append(match.id) }
        }
        guard !walked.isEmpty else { return }
        desk.walked(walked)
        householdDidEdit()
    }
}
