// HouseholdTodaySchedule.swift
// FernletHousehold
//
// Which device to dial, and when (household step 3a). A value with no timer and no clock of its own: the
// radio tells it what happened and asks what is due. Times are seconds on a clock that never goes back (a
// continuous clock's reading since the radio started), never the date.
//
//   - A device seen for the first time, or not met since the codes on the air last changed: the one with the
//     lower signing key dials; the other waits 10 seconds and then dials too.
//   - Something changed here: after 3 seconds if the person did it, after 5 to 30 seconds (a random wait) if
//     it came from another phone, so that a room of eight does not answer all at once. Never the phone it
//     came from.
//   - 30 seconds between two catch-ups with one device, doubling after each failure, to five minutes.
//   - Two connections at a time, so that a person is never shut out by one that is stuck.
//
// A device is remembered by its signing key: its name on the air changes every quarter of an hour.

import Foundation

/// When to catch up with which device.
public nonisolated struct HouseholdTodaySchedule: Sendable {
    /// How long the device with the higher key waits before it dials too.
    public static let secondDialerWait: TimeInterval = 10
    /// How soon after something the person did here.
    public static let ownChangeWait: TimeInterval = 3
    /// How soon after something another phone brought.
    public static let broughtChangeWait: ClosedRange<TimeInterval> = 5 ... 30
    /// The shortest time between two catch-ups with one device.
    public static let gap: TimeInterval = 30
    /// The longest, after failures.
    public static let longestGap: TimeInterval = 5 * 60
    /// How soon the next one follows when not everything fit.
    public static let againWait: TimeInterval = 5
    /// How often in a row: a board and a roster fit in fewer, so more is a phone that only says so.
    static let maxInARow = 6
    /// Connections at a time.
    public static let maxConnections = 2
    /// Devices remembered: every partner there can be, and as many that went or come and go.
    static let maxDevices = 64

    /// What is remembered of one device.
    private struct Neighbour: Sendable {
        /// Whether it is on the air now.
        var isNear = true
        /// The codes' epoch in which it was last met.
        var metInEpoch: UInt64?
        /// When it should be dialled, if it should.
        var due: TimeInterval?
        /// Before this it is not dialled, whatever happens.
        var notBefore: TimeInterval = 0
        var failures = 0
        /// Catch-ups in a row after which more was left.
        var cutShort = 0
        var isConnected = false
        /// Whether something changed here while it was connected.
        var changedMeanwhile = false
        var lastTouched: TimeInterval = 0
    }

    private let me: Data
    private var neighbours: [Data: Neighbour] = [:]

    /// The schedule of the device that signs with `me`.
    public init(me: Data) {
        self.me = Data(me)
    }

    /// The devices on the air now.
    public var near: Set<Data> { Set(neighbours.filter(\.value.isNear).keys) }

    /// A device's code was recognised on the air, in this epoch of the codes. May be told again and again.
    public mutating func sighted(_ device: Data, epoch: UInt64, now: TimeInterval) {
        guard device != me, makeRoom(for: device) else { return }
        var neighbour = neighbours[device] ?? Neighbour()
        neighbour.isNear = true
        neighbour.lastTouched = now
        if neighbour.metInEpoch != epoch, neighbour.due == nil, !neighbour.isConnected {
            let dialsFirst = me.lexicographicallyPrecedes(device)
            neighbour.due = max(neighbour.notBefore, now + (dialsFirst ? 0 : Self.secondDialerWait))
        }
        neighbours[device] = neighbour
    }

    /// A device's code is no longer on the air.
    public mutating func lost(_ device: Data) {
        neighbours[device]?.isNear = false
        neighbours[device]?.due = nil
    }

    /// The person changed something here.
    public mutating func changedHere(now: TimeInterval) {
        tellEveryone(but: nil, after: Self.ownChangeWait, now: now)
    }

    /// The catch-up with `device` brought something new.
    public mutating func changed<G: RandomNumberGenerator>(by device: Data, now: TimeInterval, using generator: inout G) {
        tellEveryone(but: device, after: TimeInterval.random(in: Self.broughtChangeWait, using: &generator), now: now)
    }

    private mutating func tellEveryone(but source: Data?, after wait: TimeInterval, now: TimeInterval) {
        for device in neighbours.keys where device != source {
            guard var neighbour = neighbours[device], neighbour.isNear else { continue }
            if neighbour.isConnected {
                neighbour.changedMeanwhile = true
            } else {
                // Sooner if it was to be dialled later, and never put off.
                neighbour.due = max(neighbour.notBefore, min(neighbour.due ?? .infinity, now + wait))
            }
            neighbours[device] = neighbour
        }
    }

    /// The devices to dial now, the ones waiting longest first. Each is taken to be connected from here on:
    /// say how it went with ``finished(_:epoch:again:now:)``, ``failed(_:now:)`` or ``putOff(_:until:)``.
    public mutating func takeDue(now: TimeInterval) -> [Data] {
        let connected = neighbours.values.filter(\.isConnected).count
        let due = neighbours.filter { $0.value.isNear && !$0.value.isConnected && ($0.value.due ?? .infinity) <= now }
            .sorted { ($0.value.due ?? 0, HouseholdHex.string($0.key)) < ($1.value.due ?? 0, HouseholdHex.string($1.key)) }
            .prefix(max(0, Self.maxConnections - connected)).map(\.key)
        for device in due { connect(device, now: now) }
        return Array(due)
    }

    /// When to ask ``takeDue(now:)`` again, if at all. While as many connections are open as may be, there is
    /// nothing to wait for but their end.
    public var nextDue: TimeInterval? {
        guard neighbours.values.filter(\.isConnected).count < Self.maxConnections else { return nil }
        return neighbours.values.filter { $0.isNear && !$0.isConnected }.compactMap(\.due).min()
    }

    /// Another device dialled this one, and is who it says. Returns `false` where a connection with it is
    /// already open: the engine settles which of the two stays.
    @discardableResult
    public mutating func answered(_ device: Data, now: TimeInterval) -> Bool {
        guard device != me, neighbours[device]?.isConnected != true, makeRoom(for: device) else { return false }
        connect(device, now: now)
        return true
    }

    private mutating func connect(_ device: Data, now: TimeInterval) {
        var neighbour = neighbours[device] ?? Neighbour()
        neighbour.isConnected = true
        neighbour.changedMeanwhile = false
        neighbour.due = nil
        neighbour.lastTouched = now
        neighbours[device] = neighbour
    }

    /// The catch-up ended as it should. `again`: more is left for another one.
    public mutating func finished(_ device: Data, epoch: UInt64, again: Bool, now: TimeInterval) {
        guard var neighbour = neighbours[device], neighbour.isConnected else { return }
        neighbour.isConnected = false
        neighbour.failures = 0
        neighbour.metInEpoch = epoch
        neighbour.cutShort = again ? min(neighbour.cutShort + 1, Self.maxInARow) : 0
        neighbour.notBefore = now + (again && neighbour.cutShort < Self.maxInARow ? Self.againWait : Self.gap)
        neighbour.due = again || neighbour.changedMeanwhile ? neighbour.notBefore : nil
        neighbour.lastTouched = now
        neighbours[device] = neighbour
    }

    /// The connection could not be made, was cut, or ended in any way that is not a finished catch-up.
    public mutating func failed(_ device: Data, now: TimeInterval) {
        guard var neighbour = neighbours[device], neighbour.isConnected else { return }
        neighbour.isConnected = false
        // R2: 30 s doubled four times is past the longest gap, so the count needs no more.
        neighbour.failures = min(neighbour.failures + 1, 5)
        neighbour.notBefore = now + min(Self.longestGap, Self.gap * pow(2, Double(neighbour.failures - 1)))
        neighbour.due = neighbour.isNear ? neighbour.notBefore : nil
        neighbour.lastTouched = now
        neighbours[device] = neighbour
    }

    /// The device taken with ``takeDue(now:)`` could not be dialled for a reason that is not its own: it is due again at
    /// `until`, and nothing is counted against it.
    public mutating func putOff(_ device: Data, until: TimeInterval) {
        guard var neighbour = neighbours[device], neighbour.isConnected else { return }
        neighbour.isConnected = false
        neighbour.due = neighbour.isNear ? max(neighbour.notBefore, until) : nil
        neighbours[device] = neighbour
    }

    /// Room for one more device: the one out of reach longest is forgotten.
    private mutating func makeRoom(for device: Data) -> Bool {
        guard neighbours[device] == nil, neighbours.count >= Self.maxDevices else { return true }
        let idle = neighbours.filter { !$0.value.isNear && !$0.value.isConnected }
        guard let oldest = idle.min(by: { $0.value.lastTouched < $1.value.lastTouched }) else { return false }
        neighbours[oldest.key] = nil
        return true
    }
}
