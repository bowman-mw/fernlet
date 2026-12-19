// HouseholdScreenModel+Building.swift
// Fernlet
//
// The one pure function that makes a `HouseholdScreenModel` from what the household knows: the replica (the
// roster, rows, switches and standing), the carrier's health (household step 2b), and what this device keeps
// for itself (its kind, the age pause, the sync switch, the line marks). Same inputs, same model; nothing
// here reads a clock, a file or the network.
//
// The core answers how this device stands (`deviceStanding`), what each of the person's devices is and
// whether it opened the shelf (`devices(of:)`), and the date line (`heldAhead`). This device answers the rest
// (`HouseholdLocalFacts`): what it is, whether it can meet people, and when it last met each person.

import CloudKitSync
import FernletDomainModel
import FernletHousehold
import Foundation

/// What this device knows that the replica does not.
nonisolated struct HouseholdLocalFacts: Equatable, Sendable {
    /// What this device is.
    var deviceKind: HouseholdDeviceKind = .unknown
    /// Whether this device can meet someone new.
    var canMeetPeople = true
    /// The age pause, if any.
    var agePause: HouseholdAgePause?
    /// Whether the app's own iCloud sync is on.
    var iCloudSyncIsOn = true
    /// Whether this device reported the household's name (`HouseholdState.nameIsReported`).
    var nameIsReported = false
    /// When this device last met each person in person (`HouseholdCaughtUp`); nobody yet when it never has.
    var lastCaughtUp: [HouseholdMemberID: Date] = [:]
    /// This person's own companion look, as friends see it: always drawn as it is on this device.
    var myLook: CompanionAppearance?
    /// The companion looks this device knows, by person: what each shared with the household, else their friend's card here.
    var looks: [HouseholdMemberID: CompanionAppearance] = [:]
    /// Whether "Catch up in person" is on for this device; `nil` where there is no such switch.
    var catchUpIsOn: Bool?
}

/// Everything ``HouseholdScreenModel/build(_:)`` reads.
nonisolated struct HouseholdSnapshotInputs: Sendable {
    /// The replica as the session holds it now.
    var replica: HouseholdReplica
    /// How the carrier is doing.
    var health = HouseholdCloudHealth()
    /// What this device knows.
    var local = HouseholdLocalFacts()
    /// The line marks this device keeps.
    var marks = HouseholdLineMarks()
    /// The names the last model showed, for lines seen for the first time now.
    var previousNames: [HouseholdMemberID: String] = [:]
    /// The time of the model.
    var now: Date
}

nonisolated extension HouseholdScreenModel {
    /// The model for `inputs`.
    static func build(_ inputs: HouseholdSnapshotInputs) -> HouseholdScreenModel {
        let replica = inputs.replica
        let names = HouseholdRowReading.memberNames(in: replica)
        var model = HouseholdScreenModel.notInOne(device: inputs.local.deviceKind,
                                                  canMeetPeople: inputs.local.canMeetPeople)
        model.standing = standing(inputs)
        model.leavingIsUnsent = replica.status == .leaving
        let name = HouseholdRowReading.householdName(in: replica)
        model.title = inputs.local.nameIsReported ? .household : name.map(HouseholdTitle.named) ?? .household
        model.sharing = HouseholdRowReading.sharing(in: replica)?.setting ?? .mostMeals
        model.people = people(inputs, names: names)
        model.joinedOrder = joinedOrder(replica.roster.view)
        model.myDevices = devices(inputs)
        model.mayRemoveThisDevice = replica.anotherDeviceHasOpened && model.myDevices.contains(where: \.isThisDevice)
        model.parts = HouseholdPart.allCases.map { HouseholdPartSwitch(part: $0, isOn: !replica.disabledParts.contains($0)) }
        model.catchUpIsOn = inputs.local.catchUpIsOn
        model.counts = counts(replica, now: inputs.now)
        guard model.standing.isIn else { return model }
        model.lines = lines(inputs, names: names)
        model.showsDateLine = replica.heldAhead.showsDateLine
        model.recipeWait = recipeWait(inputs, standing: model.standing)
        model.notices = notices(inputs, changesWaiting: model.counts.changesWaiting)
        return model
    }

    /// The same, off the main actor: for a replica at the bounds it walks tens of thousands of rows.
    @concurrent
    nonisolated static func building(_ inputs: HouseholdSnapshotInputs) async -> HouseholdScreenModel {
        build(inputs)
    }

    // MARK: - Standing

    /// Where this device stands: out first (the roster says how, `deviceStanding`), then the age pause, another
    /// account, and the core's own standings.
    static func standing(_ inputs: HouseholdSnapshotInputs) -> HouseholdStanding {
        let replica = inputs.replica
        if case .out(let ending) = replica.deviceStanding { return .out(HouseholdEnding(ending)) }
        // Leaving that is still to be written, or a device whose ending has not arrived: done here.
        guard replica.status.isIn else { return .out(replica.personIsOut ? .leftHere : .removedHere) }
        if let pause = inputs.local.agePause { return .pausedByAge(pause) }
        if inputs.health.waiting == .anotherAccount {
            return .anotherAccount(hasAnotherOwnDevice: replica.roster.openMemberships(of: replica.me).count > 1)
        }
        switch replica.status {
        case .ownShelfGone: return .ownThingsGone
        case .suspended: return .nobodyFound(askingToLeave: false)
        case .askingToLeave: return .nobodyFound(askingToLeave: true)
        case .active, .leaving, .left, .takenOut: return .active
        }
    }

    // MARK: - People and devices

    /// This person first, then the others by name, then by id.
    static func people(_ inputs: HouseholdSnapshotInputs, names: [HouseholdMemberID: String]) -> [HouseholdPerson] {
        let replica = inputs.replica
        let current = replica.roster.view.currentMembers
        let everyone = current.map { member in
            HouseholdPerson(member: member, name: names[member], look: inputs.local.looks[member],
                            isMe: member == replica.me,
                            lastCaughtUp: member == replica.me ? nil : inputs.local.lastCaughtUp[member],
                            isBlocked: replica.blocked.contains(member))
        }
        let others = everyone.filter { !$0.isMe }.sorted { lhs, rhs in
            switch (lhs.name, rhs.name) {
            case let (left?, right?) where left != right: left.localizedStandardCompare(right) == .orderedAscending
            case (.some, .none): true
            case (.none, .some): false
            default: lhs.member < rhs.member
            }
        }
        return everyone.filter(\.isMe) + others
    }

    /// Everyone who is in, in the order they joined (their first open membership's stamp, then their id): where each stands in
    /// the house (step 4a), the same on every device.
    static func joinedOrder(_ roster: HouseholdRosterView) -> [HouseholdMemberID] {
        var first: [HouseholdMemberID: HouseholdStamp] = [:]
        // R2: bounded by the roster's memberships.
        for membership in roster.memberships where membership.endedAt == nil {
            if let known = first[membership.member], known <= membership.addedAt { continue }
            first[membership.member] = membership.addedAt
        }
        return first.sorted { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }.map(\.key)
    }

    /// This person's devices that are in, from the core's device rows: this one first, then by when each was
    /// added. This device's kind is its own hardware's, which its row says too once it has opened the shelf.
    static func devices(_ inputs: HouseholdSnapshotInputs) -> [HouseholdDevice] {
        let replica = inputs.replica
        let devices = replica.devices(of: replica.me).map { entry in
            HouseholdDevice(signingKey: entry.keys.signing,
                            kind: entry.isThisDevice ? inputs.local.deviceKind : HouseholdDeviceKind(coreKind: entry.kind),
                            isThisDevice: entry.isThisDevice, hasOpened: entry.isThisDevice || entry.hasOpened,
                            addedAt: entry.addedAt.date)
        }
        return devices.sorted { lhs, rhs in
            lhs.isThisDevice != rhs.isThisDevice ? lhs.isThisDevice : lhs.addedAt < rhs.addedAt
        }
    }

    // MARK: - Lines and notices

    /// The ids of every new-device line the replica holds now, shown or not: what a device that has just
    /// joined marks seen (``HouseholdState/markLinesSeen(_:at:)``), since statements already in the hand-over
    /// count as seen.
    static func newDeviceLineIDs(in replica: HouseholdReplica) -> [String] {
        newDeviceStatements(in: replica).map { newDeviceLineID($0.statement) }
    }

    /// Every `added` that counts for a device other than the one its person first joined with (also when that
    /// device has gone again since), with whose device it put in.
    private static func newDeviceStatements(in replica: HouseholdReplica)
        -> [(statement: HouseholdStatement, member: HouseholdMemberID, device: Data)] {
        let valid = replica.roster.view.validStatements
        // R2: bounded by the roster's statements (HouseholdBounds.maxRosterStatements).
        return replica.roster.statements.values.compactMap { statement in
            guard valid.contains(statement.id), case .added(let member, let keys, _, _) = statement.content,
                  member != HouseholdMemberID(firstPhone: keys.signing) else { return nil }
            return (statement, member, keys.signing)
        }
    }

    /// A new-device line's mark id.
    private static func newDeviceLineID(_ statement: HouseholdStatement) -> String {
        "added:" + statement.id.hex
    }

    /// The page's lines, oldest first: the new-device lines, and the sharing setting turned to the basics.
    /// Left out: closed ones, and on the two devices that did the adding (the one that signed it and the one
    /// it put in) the new-device line, which counts as seen there. Names come from the mark, else from the
    /// last model, else from now.
    static func lines(_ inputs: HouseholdSnapshotInputs, names: [HouseholdMemberID: String]) -> [HouseholdLine] {
        let replica = inputs.replica
        let marks = inputs.marks
        var dated: [(seen: Date, line: HouseholdLine)] = []
        // R2: bounded by the roster's statements (HouseholdBounds.maxRosterStatements).
        for (statement, member, device) in newDeviceStatements(in: replica) {
            guard statement.signer != replica.device.signing, device != replica.device.signing else { continue }
            let id = newDeviceLineID(statement)
            guard !marks.isClosed(id) else { continue }
            let mark = marks.marks[id]
            let adder = mark?.adder ?? inputs.previousNames[statement.signerMember] ?? names[statement.signerMember]
            let owner = mark?.owner ?? inputs.previousNames[member] ?? names[member]
            dated.append((mark?.firstSeen ?? inputs.now, .newDevice(id: id, adder: adder, owner: owner)))
        }
        if let sharing = HouseholdRowReading.sharing(in: replica), sharing.setting == .basics {
            let stamp = sharing.row.row.header.stamp
            let id = "basics:\(stamp.milliseconds)-\(stamp.counter)"
            if !marks.isClosed(id) { dated.append((marks.marks[id]?.firstSeen ?? inputs.now, .sharesBasics(id: id))) }
        }
        return dated.sorted { $0.seen != $1.seen ? $0.seen < $1.seen : $0.line.id < $1.line.id }.map(\.line)
    }

    /// Why this person's things wait now: what stops the household here first, then what iCloud says.
    static func recipeWait(_ inputs: HouseholdSnapshotInputs, standing: HouseholdStanding) -> HouseholdRecipeWait? {
        switch standing {
        case .pausedByAge, .anotherAccount, .nobodyFound: return .paused
        case .ownThingsGone: return .ownThingsGone
        case .active, .noHousehold, .out, .needsKeys: break
        }
        switch inputs.health.waiting {
        case .noAccount?, .restricted?: return .noICloud
        case .storageFull?: return .iCloudFull
        case .noRoomToShare?: return .noRoomToShare
        case .unreachable?, .paused?: return .offline
        case .anotherAccount?: return .paused
        case .shelfGone?: return .ownThingsGone
        case nil: return inputs.replica.storageIsFull ? .iCloudFull : nil
        }
    }

    /// The notices that are true, most pressing first. Offline is said only while something of one's own
    /// waits; the sync note shows until it is closed.
    static func notices(_ inputs: HouseholdSnapshotInputs, changesWaiting: Int) -> [HouseholdNotice] {
        let replica = inputs.replica
        var notices: [HouseholdNotice] = []
        switch inputs.health.waiting {
        case .noAccount?, .restricted?: notices.append(.noICloud)
        case .storageFull?: notices.append(.iCloudFull)
        case .noRoomToShare?: notices.append(.noRoomToShare)
        case .anotherAccount?, .unreachable?, .paused?, .shelfGone?, nil: break
        }
        if replica.storageIsFull, !notices.contains(.iCloudFull) { notices.append(.iCloudFull) }
        if replica.shelves[replica.me] == nil { notices.append(.gettingReady) }
        if inputs.health.waiting == .unreachable, changesWaiting > 0 { notices.append(.changesWaiting(changesWaiting)) }
        if replica.unreadableRowCount > 0 { notices.append(.updateFernlet) }
        if !inputs.local.iCloudSyncIsOn, !inputs.marks.isClosed(HouseholdLineMarks.syncOffID) { notices.append(.syncOff) }
        return notices
    }

    // MARK: - Counts

    /// The numbers: this person's recipes, products and foods, every recipe, and this person's changes still
    /// to go up. Counted whatever this device's part switches say: they are the household's.
    static func counts(_ replica: HouseholdReplica, now: Date) -> HouseholdCounts {
        var counts = HouseholdCounts()
        let recipe = HouseholdRowKind(.recipe)
        let ownGoods: Set<HouseholdRowKind> = [HouseholdRowKind(.product), HouseholdRowKind(.food)]
        // R2: bounded by the rows the replica holds (HouseholdBounds.maxRowsPerPhone).
        for row in replica.rows.values where row.header.state == .live {
            let isMine = row.author == replica.me
            if row.header.kind == recipe {
                counts.recipesHere += 1
                guard isMine else { continue }
                // A version of somebody's recipe counts with the products, as the Leave sheet says them.
                let isAVersion = (try? HouseholdRecipeBody(decoding: row.body))?.original != nil
                if isAVersion {
                    counts.versionsPutIn += 1
                    counts.productsPutIn += 1
                } else {
                    counts.recipesPutIn += 1
                }
            } else if isMine, ownGoods.contains(row.header.kind) {
                counts.productsPutIn += 1
            }
        }
        guard replica.status == .active else { return counts }
        var copy = replica
        counts.changesWaiting = copy.outbox(now: now, sending: .editsOnly).items.count
        return counts
    }
}

nonisolated extension HouseholdEnding {
    /// How the screens tell the core's ending. Who removed this device elsewhere is never said: by another
    /// device of the person's or by somebody else, it is "removed elsewhere" (`o_dev`).
    init(_ ending: HouseholdDeviceEnding) {
        switch ending {
        case .leftHere: self = .leftHere
        case .leftOnAnotherDevice: self = .leftOnAnotherDevice
        case .takenOut: self = .takenOut
        case .removedHere: self = .removedHere
        case .removedOnAnotherDevice, .removedBySomeoneElse: self = .removedElsewhere
        }
    }
}
