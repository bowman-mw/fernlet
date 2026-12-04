// HouseholdRuntime.swift
// Fernlet
//
// One device's household at work, as 2b's hand-over says to make it ("For 2c"): one `HouseholdRunGate`, the
// session over the household's own local store with `mayRun: { gate.mayRun }`, the CloudKit carrier asked
// the same gate before every request, and `HouseholdRefresher(session:gate:account:)` with the process's one
// account keeper. It exists only while a household store is open on this device
// (`FernletStore+Household.swift` opens it); nothing here makes a household.
//
// The gate starts closed. The store opens it (`refresher.resume()`) once nothing stops the household, and
// closes it first, before anything is cancelled, whenever something does (`refresher.stop(_:)`).

import CloudKitSync
import FernletDomainModel
import FernletHousehold
import Foundation

/// What the screens and Delete Everything need of the carrier, without naming CloudKit: its health, and
/// forgetting what it remembers on this device.
nonisolated struct HouseholdCarrierHandle: Sendable {
    /// How the carrier is doing now.
    var health: @Sendable () async -> HouseholdCloudHealth
    /// Forgets what the carrier remembers on this device. Returns whether it is gone.
    var wipe: @Sendable () async -> Bool

    /// A carrier with nothing to say and nothing to forget (tests).
    static let quiet = HouseholdCarrierHandle(health: { HouseholdCloudHealth() }, wipe: { true })

    /// The CloudKit carrier.
    static func cloud(_ transport: HouseholdCloudTransport) -> HouseholdCarrierHandle {
        HouseholdCarrierHandle(health: { await transport.health }, wipe: { await transport.wipe() })
    }
}

/// Why an existing household store could not be opened here.
nonisolated enum HouseholdOpeningError: Error, Equatable, Sendable {
    /// The store holds a household for another identity than this device's.
    case anotherIdentity
    /// The carrier has no place for its files on this device.
    case noCarrier
}

/// One device's household at work: the gate, the session, the refresher and the store they write to.
@MainActor
final class HouseholdRuntime {
    /// The one gate: asked by the session and the carrier before every step.
    let gate: HouseholdRunGate
    /// The session over the replica.
    let session: HouseholdSession
    /// When the session refreshes and sends.
    let refresher: HouseholdRefresher
    /// Where the household lives on this device, for the line marks; `nil` for a store in memory.
    let place: HouseholdPlace?
    /// The open store, emptied by Delete Everything before the folder goes.
    private let store: HouseholdLocalStore?
    /// The carrier's health and wipe.
    private let carrier: HouseholdCarrierHandle
    /// Sends what may still go when Fernlet leaves the front (a refresher wait: its handle is kept).
    private var leaveTask: Task<Void, Never>?

    /// Puts the parts together. The gate stays closed until ``refresher`` is resumed.
    ///
    /// - Parameters:
    ///   - replica: The replica the store held.
    ///   - identity: This device's identity.
    ///   - transport: The carrier, asked `gate.mayRun` before every request.
    ///   - carrier: The same carrier's health and wipe.
    ///   - store: The open store, or `nil` for one in memory.
    ///   - place: Where the household's folder is, or `nil` for none.
    ///   - account: The account's keeper, or `nil` (tests).
    ///   - gate: The gate the carrier was made with.
    init(replica: HouseholdReplica, identity: any HouseholdDeviceIdentity, transport: any HouseholdTransporting,
         carrier: HouseholdCarrierHandle, store: HouseholdLocalStore?, place: HouseholdPlace?,
         account: (any HouseholdAccountKeeping)?, gate: HouseholdRunGate) {
        self.gate = gate
        self.store = store
        self.place = place
        self.carrier = carrier
        let session = HouseholdSession(replica: replica, identity: identity, transport: transport, store: store,
                                       mayRun: { gate.mayRun })
        self.session = session
        refresher = HouseholdRefresher(session: session, gate: gate, account: account)
    }

    isolated deinit {
        leaveTask?.cancel()
    }

    /// Opens the household store in its ordinary place, for this device's identity, with the CloudKit carrier
    /// and the account's keeper. `nil` when the store holds nothing (the keys without a store begin again
    /// from the own shelf, a core addition not made yet).
    ///
    /// - Throws: The store's own errors (locked, damaged), ``HouseholdOpeningError``, or the replica's
    ///   decoding error.
    static func opening(identity: any HouseholdDeviceIdentity, place: HouseholdPlace) throws -> HouseholdRuntime? {
        let store = try HouseholdLocalStore()
        guard let state = try store.load() else { return nil }
        let replica = try HouseholdReplica(restoring: state)
        guard replica.device == identity.keys else { throw HouseholdOpeningError.anotherIdentity }
        let gate = HouseholdRunGate()
        guard let transport = HouseholdCloud.transport(mayContinue: { gate.mayRun }) else {
            throw HouseholdOpeningError.noCarrier
        }
        return HouseholdRuntime(replica: replica, identity: identity, transport: transport, carrier: .cloud(transport),
                                store: store, place: place, account: HouseholdCloud.accountKeeper, gate: gate)
    }

    /// How the carrier is doing.
    func health() async -> HouseholdCloudHealth {
        await carrier.health()
    }

    /// Fernlet left the front: the edits that may still go are sent, then everything stops.
    func leftFront() {
        leaveTask?.cancel()
        leaveTask = Task { [refresher] in await refresher.leftFront() }
    }

    /// Delete Everything's first household step, before `HouseholdWipe.run`: the refresher stops for good (the
    /// gate closes first, then every task is cancelled), the account's switch goes off, and the open store,
    /// the carrier's memory and the line marks are emptied, so nothing of this household can write behind
    /// the wipe. Returns whether all of it is gone.
    func stopForWipe(accountSwitch: HouseholdCloudSwitch) async -> Bool {
        leaveTask?.cancel()
        refresher.stop(.wipe)
        accountSwitch.set(false)
        var storeIsEmpty = true
        do {
            try store?.wipe()
        } catch {
            storeIsEmpty = false
        }
        let carrierForgot = await carrier.wipe()
        let marksGone = place?.removeMarks() ?? true
        return storeIsEmpty && carrierForgot && marksGone
    }
}
