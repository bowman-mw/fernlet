// HouseholdState.swift
// Fernlet
//
// The household as the screens read it (household step 2c): one `HouseholdScreenModel`, rebuilt after every
// refresh and every edit, and the device-only line marks behind it. Memory only, like the road trip's
// `RoadTripMeshState`: the store holds it (`FernletStore.household`), its own rules decide when it is
// rebuilt (`FernletStore+Household.swift`), and a decoy and every wipe drop it (``forget()``).
//
// No view ever waits on the household's session: a rebuild reads the session and the carrier in a task of
// its own and swaps the finished model in at once.

import CloudKitSync
import FernletHousehold
import Foundation
import Observation

/// What the household screens show, and the marks behind their lines.
@MainActor
@Observable
final class HouseholdState {
    /// The model the screens draw.
    private(set) var model = HouseholdScreenModel.notInOne(device: .unknown, canMeetPeople: true)
    /// Whether ``model`` is a DEBUG test scene's fixture, which nothing real replaces.
    @ObservationIgnored private(set) var isStaged = false
    /// Whether the carrier last found another Apple Account signed in: the account's switch stays off then.
    @ObservationIgnored private(set) var carrierSaysAnotherAccount = false
    /// The gate's inputs last applied (``FernletStore/applyHouseholdGate(force:)``), so an unchanged edge
    /// does nothing.
    @ObservationIgnored var appliedGate: HouseholdGateInputs?
    /// The line marks of the household open here, read once from its folder.
    @ObservationIgnored private(set) var marks = HouseholdLineMarks()
    /// Where the marks are written; `nil` while no household is open (a fixture's marks live in memory).
    @ObservationIgnored private var marksPlace: HouseholdPlace?
    /// Whether ``marks`` were read from ``marksPlace``.
    @ObservationIgnored private var marksAreRead = false
    /// The rebuild under way (its handle is kept: a newer rebuild or a decoy cancels it).
    @ObservationIgnored private var buildTask: Task<Void, Never>?
    /// Whether the keychain was asked, in this launch, if it holds the household's item with no store folder.
    @ObservationIgnored private var hasProbedKeychain = false

    isolated deinit {
        buildTask?.cancel()
    }

    // MARK: - Building

    /// Rebuilds the model from `runtime` in a task of its own; a rebuild under way gives way to it. `local`
    /// is what this device knows, read when this is called. `onBuilt` hears the carrier's health once the new
    /// model is in.
    func rebuild(from runtime: HouseholdRuntime, local: HouseholdLocalFacts,
                 onBuilt: @escaping @MainActor (HouseholdCloudHealth) -> Void = { _ in }) {
        guard !isStaged else { return }
        readMarks(at: runtime.place)
        buildTask?.cancel()
        let marks = marks
        let previousNames = shownNames
        buildTask = Task { [weak self] in
            let replica = await runtime.session.replica
            let health = await runtime.health()
            let inputs = HouseholdSnapshotInputs(replica: replica, health: health, local: local, marks: marks,
                                                 previousNames: previousNames, now: Date())
            let built = await HouseholdScreenModel.building(inputs)
            guard !Task.isCancelled, let self else { return }
            self.carrierSaysAnotherAccount = health.waiting == .anotherAccount
            self.show(built, now: inputs.now)
            onBuilt(health)
        }
    }

    /// Puts `built` on the screens and notes the lines seen for the first time.
    func show(_ built: HouseholdScreenModel, now: Date = Date()) {
        model = built
        if marks.noteShown(built.lines, now: now) { writeMarks() }
    }

    /// No household here: the "No household yet" page for this device.
    func showNone(device: HouseholdDeviceKind, canMeetPeople: Bool) {
        guard !isStaged else { return }
        buildTask?.cancel()
        model = .notInOne(device: device, canMeetPeople: canMeetPeople)
    }

    /// Still in, without keys this device can use (`o_keys`). Nothing real replaces it until a household
    /// opens here, or it is forgotten.
    func showNeedsKeys(device: HouseholdDeviceKind, canMeetPeople: Bool) {
        guard !isStaged else { return }
        buildTask?.cancel()
        var model = HouseholdScreenModel.notInOne(device: device, canMeetPeople: canMeetPeople)
        model.standing = .needsKeys
        self.model = model
    }

    /// Whether the keychain may hold the household's item where no store folder is: asked once a launch,
    /// and only when `probe` (households switched on). Fernlet deleted and put back keeps it.
    func keychainMayHoldKeys(probe: Bool) -> Bool {
        guard probe, !hasProbedKeychain else { return false }
        hasProbedKeychain = true
        return HouseholdKeptKeys.holdsAnItem()
    }

    /// The names the model shows now, for lines first seen in the next one.
    private var shownNames: [HouseholdMemberID: String] {
        Dictionary(model.people.compactMap { person in person.name.map { (person.member, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Lines

    /// Closes a line (×), or the sync note (``HouseholdLineMarks/syncOffID``): it does not show again here.
    func closeLine(_ id: String) {
        marks.close([id], now: Date())
        writeMarks()
        model.lines.removeAll { $0.id == id }
        if id == HouseholdLineMarks.syncOffID { model.notices.removeAll { $0 == .syncOff } }
    }

    /// Marks lines seen before they ever show: those already in the hand-over when this device joins, and
    /// the "added a new device" line on the two devices that did the adding.
    func markLinesSeen(_ ids: [String]) {
        marks.close(ids, now: Date())
        writeMarks()
        model.lines.removeAll { ids.contains($0.id) }
    }

    /// Reads the marks of the household at `place` once.
    private func readMarks(at place: HouseholdPlace?) {
        guard !marksAreRead || marksPlace?.folder != place?.folder else { return }
        marksPlace = place
        marks = place?.loadMarks() ?? HouseholdLineMarks()
        marksAreRead = true
    }

    /// Writes the marks down where the household lives.
    private func writeMarks() {
        marksPlace?.saveMarks(marks)
    }

    // MARK: - Test scenes and forgetting

    /// Shows a DEBUG test scene's fixture, which nothing real replaces until ``forget()``.
    func stage(_ fixture: HouseholdScreenModel) {
        buildTask?.cancel()
        isStaged = true
        model = fixture
    }

    /// Forgets everything: a decoy opened, or the household was wiped. The model goes back to no household,
    /// the marks are dropped from memory (the file stays with the household), and a rebuild under way stops.
    func forget() {
        buildTask?.cancel()
        buildTask = nil
        isStaged = false
        carrierSaysAnotherAccount = false
        appliedGate = nil
        marks = HouseholdLineMarks()
        marksPlace = nil
        marksAreRead = false
        model = .notInOne(device: model.thisDevice, canMeetPeople: model.canMeetPeople)
    }
}
