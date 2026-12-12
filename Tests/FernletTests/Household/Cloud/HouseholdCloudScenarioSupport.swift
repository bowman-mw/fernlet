// HouseholdCloudScenarioSupport.swift
// What the whole-household scenarios over the real carrier share (HouseholdCloudScenarioTests,
// HouseholdCloudTwoDeviceTests, HouseholdCloudGoingScenarioTests, HouseholdCloudContainmentTests): the
// ways iCloud may turn out, an opened Fernlet, a life lived by a household, and what has to hold at the
// end of any of them.

@testable import CloudKitSync
import FernletDomainModel
@testable import FernletHousehold
import Foundation
import Synchronization
import Testing

// MARK: - The ways iCloud may turn out

/// One of the things nobody has proved or disproved about iCloud, as the fake is set to answer it
/// (plan section 13).
struct HouseholdCloudTrouble: Sendable, CustomTestStringConvertible {
    let testDescription: String
    /// What the fake is told at the start.
    let set: @Sendable (inout HouseholdFakeSettings) -> Void
    /// Whether nobody can be let in by record id under this.
    var refusesLookups = false
    /// Whether a zone shared whole goes when a second person comes in under this.
    var losesWholeZones = false

    init(_ name: String, refusesLookups: Bool = false, losesWholeZones: Bool = false,
         _ set: @escaping @Sendable (inout HouseholdFakeSettings) -> Void = { _ in }) {
        testDescription = name
        self.set = set
        self.refusesLookups = refusesLookups
        self.losesWholeZones = losesWholeZones
    }

    /// Everything that changes how iCloud answers without keeping anybody from reading.
    static let readable: [HouseholdCloudTrouble] = [
        HouseholdCloudTrouble("as expected"),
        HouseholdCloudTrouble("a zone made again reads on from an old position") { $0.remadeZoneExpiresPositions = false },
        HouseholdCloudTrouble("a zone come back is told as lost and changed") { $0.remadeZoneNews = .lostAndChanged },
        HouseholdCloudTrouble("a zone come back is told as lost only") { $0.remadeZoneNews = .lostOnly },
        HouseholdCloudTrouble("a zone come back is not told at all") { $0.remadeZoneNews = .nothing },
        HouseholdCloudTrouble("leaving is unseen") { $0.leavingIsUnseen = true },
        HouseholdCloudTrouble("every record comes twice") { $0.deliversTwice = true },
        HouseholdCloudTrouble("old versions come late") { $0.deliversOldVersionsLate = true },
        HouseholdCloudTrouble("pages of three") { $0.pageSize = 3 },
        HouseholdCloudTrouble("pages of two, twice, old versions late") {
            $0.pageSize = 2
            $0.deliversTwice = true
            $0.deliversOldVersionsLate = true
        },
        HouseholdCloudTrouble("subscriptions outlive their zone") { $0.subscriptionsEndWithTheirZone = false },
        HouseholdCloudTrouble("first changes tell old losses") { $0.firstChangesTellOldLosses = true },
        HouseholdCloudTrouble("a reading says only missing") { $0.readingSaysOnlyMissing = true },
        HouseholdCloudTrouble("conflicts come without photos") { $0.conflictsLackPhotos = true },
        HouseholdCloudTrouble("an uninvited person is told not found") { $0.uninvitedJoin = .notFound },
    ]
}

/// The four ways a shelf may be shared and people let in, for `@Test(arguments:)`.
enum HouseholdCloudWays {
    static let all: [HouseholdCloudSettings] = HouseholdShelfShape.allCases.flatMap { shape in
        HouseholdWayInKind.allCases.map { HouseholdCloudSettings(shape: shape, wayIn: $0) }
    }
    static let byRecordID = all.filter { $0.wayIn == .byRecordID }
    static let byLink = all.filter { $0.wayIn == .byLink }
}

extension HouseholdFakeCall {
    /// Whether the call changes something for anybody. Joining a shelf is left out: it is tried at every
    /// refresh for a shelf that cannot be read, and changes nothing once it succeeded.
    var changesSomething: Bool {
        switch self {
        case .save, .makeShare, .changeShare, .makeOwnZone, .deleteOwnZone, .leave: return true
        case .account, .ownZoneNames, .page, .marks, .share, .join, .sharedZoneChanges, .sharedZones,
             .saveSubscriptions, .removeSubscriptions: return false
        }
    }
}

// MARK: - An opened Fernlet

extension CloudHouse {
    /// Opens Fernlet on each device in turn, `rounds` times: the refresh, and what is done for the account
    /// with it, as the app's refresher does.
    @discardableResult
    func open(_ labels: [String], rounds: Int = 1, sending: HouseholdSending = .everything) async -> [String: HouseholdRefreshReport] {
        var last: [String: HouseholdRefreshReport] = [:]
        for _ in 0 ..< rounds {
            for label in labels {
                let report = await refresh([label], sending: sending)[label]
                last[label] = report
                await account(label)
            }
        }
        return last
    }

    /// What an opened Fernlet does for the whole account: listens while the person is in, and does what a
    /// going asks for once they are out on every device.
    func account(_ label: String) async {
        let phone = phone(label)
        guard phone.gate.isOn else { return }
        let replica = await phone.session.replica
        let session = phone.session
        if let going = replica.going, replica.hasFinishedGoing(now: phone.clock.now) {
            await phone.keeper.personWentOut(going, now: phone.clock.now)
        } else if let listening = replica.listening {
            await phone.keeper.listen(listening) { await session.replica.listening?.joining == listening.joining }
        }
        await phone.keeper.finishWhatIsPending(now: phone.clock.now)
    }

    /// Deletes everything on one device, as the app does: written down first, the device's own things
    /// next, then iCloud if it can be reached. The device is not opened again.
    @discardableResult
    func deleteEverything(_ label: String) async -> HouseholdWipeOutcome {
        let phone = phone(label)
        let wasNoted = await phone.keeper.noteWipe(now: phone.clock.now, knownAccount: phone.files.load()?.account)
        #expect(wasNoted)
        phone.gate.set(false)
        _ = phone.files.wipe()
        return await phone.keeper.runWipe(now: phone.clock.now)
    }

    /// The person chooses to share again.
    func shareAgain(_ label: String) async throws {
        try await phone(label).session.edit { $0.shareAgain() }
    }

    /// Adds somebody again on the phone they had before, which still holds what its carrier and keeper
    /// remember.
    func comeBack(_ label: String, host: String) async throws {
        let old = phone(label)
        let state = old.files.load(), going = old.files.loadGoing()
        let again = try await join(label, host: host, as: old.member, account: old.account, identity: old.identity)
        if let state { #expect(again.files.save(state)) }
        #expect(again.files.saveGoing(going))
        // What was handed over is written down, and the carrier begins from its old file.
        _ = try await again.session.edit { $0.status }
        try await restart(label)
    }

    /// How many changes to anything the servers were asked for while `work` ran.
    func changesMade(_ work: () async -> Void) async -> [HouseholdFakeLogEntry] {
        await cloud.clearLog()
        await work()
        return await cloud.log().filter(\.call.changesSomething)
    }

    /// Opens the named devices until a whole round changes nothing anywhere, and again an hour later.
    /// Returns what the last round still changed.
    func stillChanging(_ labels: [String], limit: Int = 12) async -> [HouseholdFakeLogEntry] {
        var left: [HouseholdFakeLogEntry] = []
        for _ in 0 ..< limit {
            left = await changesMade { await refresh(labels) }
            if left.isEmpty { break }
        }
        guard left.isEmpty else { return left }
        await advance(3600)
        return await changesMade { await refresh(labels) }
    }

    /// The text of one authored row, as a device shows it.
    func text(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, by member: HouseholdMemberID) async -> String? {
        let replica = await phone(label).session.replica
        let name = replica.namer.name(kind: HouseholdRowKind(kind), author: member, item: item)
        return replica.visibleRows(of: kind).first { $0.name == name }.map { String(decoding: $0.row.body, as: UTF8.self) }
    }

    /// The text of one joint row, as a device shows it.
    func text(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID) async -> String? {
        let replica = await phone(label).session.replica
        let name = replica.namer.name(kind: HouseholdRowKind(kind), author: nil, item: item)
        return replica.visibleRows(of: kind).first { $0.name == name }.map { String(decoding: $0.row.body, as: UTF8.self) }
    }

    /// The photos a device should have and has not: the names of visible rows whose photo it cannot show.
    func missingPhotos(_ label: String) async -> [String] {
        let phone = phone(label)
        var missing: [String] = []
        for visible in await phone.session.replica.visibleRows(of: .recipe) {
            guard let digest = visible.row.header.photoDigest else { continue }
            if await phone.session.photo(digest: digest) == nil { missing.append(visible.name) }
        }
        return missing
    }

    /// Puts a roster and everything else one device holds in another's hands, as a meeting does.
    func meet(_ one: String, _ other: String) async throws {
        try await handOverRoster(from: one, to: other)
        try await handOverRoster(from: other, to: one)
    }

    /// Where a device's carrier says its person's shelf is now.
    func currentShelf(_ label: String) async -> HouseholdCloudZone? {
        let phone = phone(label)
        guard let name = phone.files.load()?.ownZone else { return nil }
        return HouseholdCloudZone(name: name, owner: phone.account)
    }
}

// MARK: - What has to hold

/// Expects the named devices to show the same rows and to believe the same people are in, with every
/// photo.
func expectCloudSame(_ house: CloudHouse, _ labels: [String], _ note: String = "",
                     sourceLocation: SourceLocation = #_sourceLocation) async {
    guard let first = labels.first else { return }
    let want = await house.shown(first)
    let people = await house.members(first)
    for label in labels {
        let got = await house.shown(label)
        // Compared outside the macro so that a failure prints one line, not two dictionaries.
        let isSame = got == want
        let onlyThere = Set(got.keys).subtracting(want.keys).count
        let onlyHere = Set(want.keys).subtracting(got.keys).count
        #expect(isSame, "\(label) shows \(got.count) rows (\(onlyThere) of its own), \(first) shows \(want.count) (\(onlyHere) of its own) \(note)",
                sourceLocation: sourceLocation)
        let samePeople = await house.members(label) == people
        #expect(samePeople, "\(label) and \(first) disagree on who is in \(note)", sourceLocation: sourceLocation)
        let photos = await house.missingPhotos(label).count
        #expect(photos == 0, "\(label) is without \(photos) photos \(note)", sourceLocation: sourceLocation)
    }
}

/// Expects that a round of refreshes ends up changing nothing, and changes nothing an hour later either.
func expectCloudSettles(_ house: CloudHouse, _ labels: [String], limit: Int = 12, _ note: String = "",
                        sourceLocation: SourceLocation = #_sourceLocation) async {
    let left = await house.stillChanging(labels, limit: limit)
    let what = left.prefix(6).map { "\($0.device) \($0.call.rawValue) \($0.names.count)+\($0.removed.count)" }
    #expect(left.isEmpty, "still changing \(note): \(what)", sourceLocation: sourceLocation)
}

/// Expects the rows somebody put in, by their text, to be on each device.
func expectCloudShows(_ house: CloudHouse, _ labels: [String], _ kind: HouseholdKnownKind, _ texts: [String], _ note: String = "",
                      sourceLocation: SourceLocation = #_sourceLocation) async {
    for label in labels {
        let got = await house.texts(label, kind)
        #expect(got == texts.sorted(), "\(label) \(note)", sourceLocation: sourceLocation)
    }
}

/// A photo no other row has.
func scenarioPhoto(_ seed: Int, bytes: Int = 4_000) -> Data {
    Data((0 ..< bytes).map { UInt8(truncatingIfNeeded: ($0 &* (seed &+ 3)) ^ ($0 >> 5) ^ seed) })
}

// MARK: - A request counter

/// Counts the requests a device makes, and does something just before one of them, until it is finished.
final class HouseholdRequestCounter: Sendable {
    private struct State {
        var seen = 0
        var isDone = false
    }

    private let state = Mutex(State())
    private let at: Int
    private let action: @Sendable () async -> Void

    init(at: Int, _ action: @escaping @Sendable () async -> Void) {
        self.at = at
        self.action = action
    }

    /// How many requests there were before it was finished.
    var count: Int { state.withLock { $0.seen } }

    /// Stops counting and acting. Returns how many requests there were.
    @discardableResult
    func finish() -> Int {
        state.withLock { state in
            state.isDone = true
            return state.seen
        }
    }

    /// Has the fake call this before every request of `device`'s.
    func watch(_ device: String, _ cloud: HouseholdFakeICloud) async {
        for call in HouseholdFakeCall.allCases { await arm(call, device, cloud) }
    }

    private func arm(_ call: HouseholdFakeCall, _ device: String, _ cloud: HouseholdFakeICloud) async {
        await cloud.before(call, on: device) { [self] in
            let number = state.withLock { state -> Int in
                guard !state.isDone else { return 0 }
                state.seen += 1
                return state.seen
            }
            guard number > 0 else { return }
            if number == at { await action() }
            await arm(call, device, cloud)
        }
    }
}

/// Makes every so-manyeth request of a device fail, or be carried out with its answer lost, until it is
/// mended. Which it is takes turns.
final class HouseholdBadNetwork: Sendable {
    private struct State {
        var seen: [String: Int] = [:]
        var isBad = true
    }

    private let every: Int
    private let state = Mutex(State())

    init(every: Int) { self.every = every }

    /// Lets the network be good again, or bad.
    func set(isBad: Bool) { state.withLock { $0.isBad = isBad } }

    /// Has every request of a device's pass through here.
    func watch(_ device: String, _ cloud: HouseholdFakeICloud) async {
        for call in HouseholdFakeCall.allCases { await arm(call, device, cloud) }
    }

    private func arm(_ call: HouseholdFakeCall, _ device: String, _ cloud: HouseholdFakeICloud) async {
        await cloud.before(call, on: device) { [self] in
            let number = state.withLock { state in
                state.seen[device, default: 0] += 1
                return state.isBad ? state.seen[device] ?? 0 : 0
            }
            if number > 0, number.isMultiple(of: every), call != .account {
                if (number / every).isMultiple(of: 2) {
                    await cloud.loseAnswers(next: 1, to: call, from: device)
                } else {
                    await cloud.answer(.unreachable, next: 1, to: call, from: device)
                }
            }
            await arm(call, device, cloud)
        }
    }
}

// MARK: - What the carrier saw

/// Everything a scenario stored, looked at as Apple or anybody with the account could.
struct HouseholdCloudAudit {
    /// The sizes a sealed payload may have: 1, 2, 4 … 256 KB.
    static let sizes = Set((0 ... 8).map { 1024 << $0 })

    /// Looks through everything ever stored for things that must not be there, and expects none.
    ///
    /// - Parameter needles: Plain text of any kind: bodies, names, accounts, photo bytes.
    static func expectNothingShows(_ house: CloudHouse, needles: [Data], minimum: Int = 20,
                                   sourceLocation: SourceLocation = #_sourceLocation) async {
        let everything = await house.cloud.everythingEverStored()
        #expect(everything.count >= minimum, "only \(everything.count) records were ever stored", sourceLocation: sourceLocation)
        var badNames: Set<String> = []
        var badSizes: Set<Int> = []
        var leaks = 0
        let accounts = await house.phones.values.map(\.account)
        for stored in everything {
            let name = stored.record.name
            let isCarriers = HouseholdCloudLimits.isCarriersOwn(name)
            if isCarriers {
                if !stored.record.payload.isEmpty || stored.record.photo != nil { badSizes.insert(stored.record.payload.count) }
            } else {
                if !HouseholdCloudTransport.isRecordName(name) { badNames.insert(name) }
                for blob in [stored.record.payload, stored.record.photo].compactMap({ $0 }) where !sizes.contains(blob.count) {
                    badSizes.insert(blob.count)
                }
            }
            if !HouseholdCloudLimits.isHouseholdZone(stored.zone.name) { badNames.insert(stored.zone.name) }
            let others = accounts.filter { $0 != stored.zone.owner }
            let texts = needles + others.map { Data($0.utf8) }
            for blob in [stored.record.payload, stored.record.photo, Data(name.utf8), Data(stored.zone.name.utf8)].compactMap({ $0 })
            where texts.contains(where: { blob.range(of: $0) != nil }) {
                leaks += 1
            }
        }
        #expect(badNames.isEmpty, "names that are not opaque: \(badNames.sorted().prefix(4))", sourceLocation: sourceLocation)
        #expect(badSizes.isEmpty, "sizes: \(badSizes.sorted())", sourceLocation: sourceLocation)
        #expect(leaks == 0, "\(leaks) stored records show something", sourceLocation: sourceLocation)
    }
}
