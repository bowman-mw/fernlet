import CryptoKit
import Foundation
import Synchronization
@testable import FernletHousehold

/// What one catch-up between two simulated phones did.
struct HouseholdTodaySwapLog: Sendable {
    /// How it ended on each side: the one that dialled, then the other. A side that never came to an end was
    /// cut off.
    var endings: [HouseholdTodayEnding] = [.stopped, .stopped]
    /// The kind bytes each side sent, in order.
    var kinds: [String: [UInt8]] = [:]
    /// Messages delivered.
    var messages = 0
    /// Bytes of them.
    var bytes = 0
    /// Today rows sent, either way.
    var rowsSent = 0
    /// Key wraps and roster statements sent, either way.
    var wrapsSent = 0
    var statementsSent = 0
    /// Whether either side learned something.
    var learned = false
}

/// Where a simulated phone keeps its board: memory, which a test can make fail.
final class HouseholdTodayMemoryStore: HouseholdTodayStoring {
    private let state = Mutex<(block: Data?, isBroken: Bool, saves: Int)>((nil, false, 0))

    /// How often a block was written.
    var saves: Int { state.withLock { $0.saves } }

    func breakIt(_ isBroken: Bool) { state.withLock { $0.isBroken = isBroken } }

    func loadToday() throws -> Data? { state.withLock { $0.block } }

    func saveToday(_ block: Data) throws {
        let isBroken = state.withLock { state in
            if !state.isBroken {
                state.block = block
                state.saves += 1
            }
            return state.isBroken
        }
        if isBroken { throw HouseholdLocalStoreError.storeUnavailable }
    }
}

/// A room of simulated phones (household step 3a): the phones of `SimHouse`, none of which ever reads a
/// shelf, each with a desk and a schedule of its own, on a fake air. Who hears whom, what is delayed and
/// what is cut off is the test's, and every order is drawn from one seed.
///
/// What is not here: the radio. Codes on the air, refusing a stranger who dials, and sealing are its own.
actor HouseholdTodayRoom {
    /// One connection, and what is on its way in each direction.
    private struct Link {
        let labels: [String]
        var queues: [[Data]] = [[], []]
        var isOver = [false, false]
        var log = HouseholdTodaySwapLog()

        var isDone: Bool { queues.allSatisfy(\.isEmpty) || isOver.allSatisfy { $0 } }
    }

    let house = SimHouse()
    private(set) var labels: [String] = []
    private var desks: [String: HouseholdTodayDesk] = [:]
    private var blockKeepers: [String: any HouseholdOwnBlocksKeeping] = [:]
    private var stores: [String: HouseholdTodayMemoryStore] = [:]
    private var schedules: [String: HouseholdTodaySchedule] = [:]
    private var partners: [String: Set<Data>] = [:]
    private var labelsByKey: [Data: String] = [:]
    private var keys: [String: Data] = [:]
    private var links: [Link] = []
    private var random: HouseholdUnitSeededGenerator
    private var uptime: TimeInterval = 0
    /// Whether two phones are near each other. Everybody is, at first.
    private var isNear: @Sendable (String, String) -> Bool = { _, _ in true }
    /// Every catch-up that came to its end, in order, with the two who had it.
    private(set) var logs: [(labels: [String], log: HouseholdTodaySwapLog)] = []

    init(seed: UInt64) { random = HouseholdUnitSeededGenerator(seed: seed) }

    // MARK: - Who is there

    var now: Date { get async { await house.now } }

    func advance(_ seconds: TimeInterval) async {
        await house.advance(seconds)
        uptime += seconds
    }

    /// Founds a household on the first label and adds the rest in person. "sam/ipad" is a further device of
    /// "sam". Unless told otherwise, everybody has heard of everybody at the end of it.
    func found(_ labels: [String], everybodyKnows: Bool = true) async throws {
        guard let first = labels.first else { return }
        try await house.found(first)
        await set(first)
        for label in labels.dropFirst() { try await add(label, host: first) }
        if everybodyKnows { await tellEverybody() }
    }

    /// Adds somebody, or a further device of somebody, hosted by `host` or by the person's own phone.
    func add(_ label: String, host: String) async throws {
        if let slash = label.firstIndex(of: "/") {
            let owner = String(label[..<slash])
            try await house.join(label, host: owner, as: await house.phone(owner).member)
        } else {
            try await house.join(label, host: host)
        }
        await set(label)
    }

    /// Hands every phone every statement.
    func tellEverybody() async {
        var all: [Data] = []
        for label in labels { all += await phone(label).session.replica.roster.statements.values.map(\.row.bytes) }
        for label in labels { _ = await phone(label).session.takeInPerson(all, now: await house.now(for: label)) }
        await lookForPartners()
    }

    private func set(_ label: String) async {
        let phone = await house.phone(label)
        labels.append(label)
        labelsByKey[phone.identity.keys.signing] = label
        keys[label] = phone.identity.keys.signing
        stores[label] = HouseholdTodayMemoryStore()
        schedules[label] = HouseholdTodaySchedule(me: phone.identity.keys.signing)
        await restart(label)
    }

    /// Begins the phone again from what it wrote down.
    func restart(_ label: String) async {
        let phone = await house.phone(label)
        let household = await phone.session.replica.household
        guard let store = stores[label],
              let board = try? HouseholdTodayBoard.stored(in: store, household: household, me: phone.member,
                                                          device: phone.identity.keys.signing) else { return }
        desks[label] = HouseholdTodayDesk(board: board, session: phone.session, store: store, blocks: blockKeepers[label],
                                          mayRun: { true })
    }

    /// Gives a phone a blocks zone, which its own other devices are handed in person (spec section 20). Its desk begins again.
    func giveBlocks(_ keeper: any HouseholdOwnBlocksKeeping, to label: String) async {
        blockKeepers[label] = keeper
        await restart(label)
    }

    func phone(_ label: String) async -> SimPhone { await house.phone(label) }

    func desk(_ label: String) -> HouseholdTodayDesk {
        guard let desk = desks[label] else { preconditionFailure("no phone \(label)") }
        return desk
    }

    func key(_ label: String) -> Data { keys[label] ?? Data() }

    func side(_ label: String) async -> HouseholdTodaySide {
        HouseholdTodaySide(replica: await house.phone(label).session.replica, board: await desk(label).board, now: await house.now(for: label))
    }

    /// How often a phone wrote its board down.
    func saves(_ label: String) -> Int { stores[label]?.saves ?? 0 }

    /// `label`'s changed app puts people in whom it made up, with a phone each, dated long ago.
    func letIn(madeUp count: Int, by label: String) async throws {
        let host = await phone(label), household = await host.session.replica.household
        var statements: [Data] = []
        for index in 0 ..< count {
            let newcomer = HouseholdUnitPerson()
            let stamp = HouseholdStamp(milliseconds: UInt64(index + 1), counter: 0, tieBreak: 9)
            let request = HouseholdAddRequest(household: household, host: host.identity.keys.signing, member: newcomer.member, keys: newcomer.keys,
                                              access: nil, stamp: stamp, after: [])
            let body = HouseholdStatementBody.added(request, consent: try newcomer.signature(over: request.consentTranscript))
            let draft = try HouseholdStatement.draft(body: body, household: household, author: host.member, device: host.identity.keys.signing, stamp: stamp)
            statements.append(try draft.signed(with: try host.identity.signingKey.signature(for: draft.transcript)).bytes)
        }
        _ = await host.session.takeInPerson(statements, now: await house.now(for: label))
        await changed(label)
    }

    func breakStore(_ label: String, _ isBroken: Bool) { stores[label]?.breakIt(isBroken) }

    func setNear(_ rule: @escaping @Sendable (String, String) -> Bool) { isNear = rule }

    func takeOut(_ label: String, by signer: String) async throws {
        try await phone(signer).session.takeOut(await phone(label).member, now: await house.now(for: signer))
        await changed(signer)
    }

    func block(_ label: String, by blocker: String) async throws {
        let member = await phone(label).member
        try await phone(blocker).session.edit { $0.setBlocked(member, true) }
        _ = try await desk(blocker).applyBlocks(now: await house.now(for: blocker))
        await changed(blocker)
    }

    // MARK: - What people do

    /// `label` cooks something. Returns which dish it is.
    @discardableResult
    func cook(_ label: String, _ what: String, bytes: Int = 0, keepDays: Double = 4) async throws -> HouseholdItemID {
        let item = HouseholdItemID.random()
        let at = await house.now(for: label)
        _ = try await desk(label).put(.dish, item: item, body: Data(what.utf8) + Data(count: bytes), rank: HouseholdTodayRank.loggedMeal,
                                      keepUntil: at + keepDays * 86_400, now: at)
        await changed(label)
        return item
    }

    /// `label` says what became of a dish of `cook`'s.
    @discardableResult
    func say(_ label: String, _ state: HouseholdTodayDishState, _ cook: String, _ item: HouseholdItemID) async throws -> Bool {
        let done = try await desk(label).say(state, owner: await phone(cook).member, item: item, now: await house.now(for: label))
        await changed(label)
        return done
    }

    /// Something changed on a phone: its schedule hears of it.
    func changed(_ label: String) async {
        schedules[label]?.changedHere(now: uptime)
        await lookForPartners(of: label)
    }

    /// The dishes a phone holds.
    func items(_ label: String) async -> Set<HouseholdItemID> {
        Set(await desk(label).board.held.values.filter { $0.row.header.kind.today == .dish }.map(\.row.header.item))
    }

    /// What a phone's screen says became of a dish of `cook`'s, with nobody left out.
    func state(_ label: String, _ cook: String, _ item: HouseholdItemID) async -> HouseholdTodayDishState? {
        let owner = await phone(cook).member
        return await desk(label).board.shown(.dishState, blocked: [], now: await house.now(for: label)).first {
            $0.header.item == item && $0.header.owner == owner
        }?.header.dishState
    }

    /// Every row a phone holds, as bytes.
    func held(_ label: String) async -> Set<Data> { await desk(label).board.heldBytes }

    /// The named phones that hold something else than the first of them, or believe somebody else is in.
    func disagreeing(_ some: [String]) async -> [String] {
        guard let first = some.first else { return [] }
        let rows = await held(first)
        let people = await house.members(first)
        var out: [String] = []
        for label in some.dropFirst() {
            let isSame = await held(label) == rows
            let knowsTheSame = await house.members(label) == people
            if !isSame || !knowsTheSame { out.append(label) }
        }
        return out
    }

    // MARK: - One catch-up by itself

    /// Two phones meet. Messages are delivered one by one, each time from either side by the seed.
    /// `cutAfter` breaks the connection after so many; `inTheMiddle` lets something happen after so many.
    func swap(_ one: String, _ other: String, cutAfter: Int? = nil, inTheMiddle: Int? = nil,
              _ happens: (@Sendable (HouseholdTodayRoom) async -> Void)? = nil) async -> HouseholdTodaySwapLog {
        var link = await open(one, other)
        // R2: bounded by two sides' messages: five kinds, of which rows come in at most 32 parts.
        for _ in 0 ..< 2 * (HouseholdTodayBounds.maxParts + 6) {
            if link.log.messages == inTheMiddle, let happens { await happens(self) }
            if let cutAfter, link.log.messages >= cutAfter { break }
            guard !link.isDone else { break }
            await deliverOne(&link)
        }
        for (index, label) in link.labels.enumerated() where !link.isOver[index] {
            await desk(label).cut(key(link.labels[1 - index]))
        }
        logs.append((link.labels, link.log))
        return link.log
    }

    private func open(_ one: String, _ other: String) async -> Link {
        var link = Link(labels: [one, other])
        for index in 0 ... 1 {
            let reply = await desk(link.labels[index]).begin(with: key(link.labels[1 - index]), now: await house.now(for: link.labels[index]))
            take(reply, from: index, &link)
        }
        return link
    }

    private func deliverOne(_ link: inout Link) async {
        let ready = [0, 1].filter { !link.queues[$0].isEmpty }
        guard let to = ready.randomElement(using: &random) else { return }
        let message = link.queues[to].removeFirst()
        link.log.messages += 1
        link.log.bytes += message.count
        guard !link.isOver[to] else { return }
        let label = link.labels[to]
        let reply = await desk(label).receive(message, from: key(link.labels[1 - to]), now: await house.now(for: label))
        take(reply, from: to, &link)
        if reply.learnedSomething {
            link.log.learned = true
            schedules[label]?.changed(by: key(link.labels[1 - to]), now: uptime, using: &random)
            await lookForPartners(of: label)
        }
    }

    /// Puts what a phone answered on its way to the other.
    private func take(_ reply: HouseholdTodayReply, from index: Int, _ link: inout Link) {
        for message in reply.messages {
            link.log.kinds[link.labels[index], default: []].append(message.first ?? 0)
            switch try? HouseholdTodayMessage.decode(message) {
            case .statements(let rows, _): link.log.statementsSent += rows.count
            case .rows(let wraps, let rows, _):
                link.log.rowsSent += rows.count
                link.log.wrapsSent += wraps.count
            default: break
            }
            link.queues[1 - index].append(message)
        }
        if let ending = reply.ending {
            link.log.endings[index] = ending
            link.isOver[index] = true
        }
    }

    // MARK: - The air

    private var epoch: UInt64 { UInt64(uptime / 900) }

    /// Works out again whom a phone looks for: what a radio does when the roster or the list of who is
    /// blocked has changed.
    private func lookForPartners(of label: String? = nil) async {
        for one in label.map({ [$0] }) ?? labels { partners[one] = Set(await side(one).partners.map(\.signing)) }
    }

    /// Lets time pass, a second at a time, with every phone's schedule dialling whom it hears.
    func run(_ seconds: Int) async {
        for _ in 0 ..< seconds {
            await advance(1)
            hear()
            await dial()
            for _ in 0 ..< 3 { await deliverOnEveryLink() }
        }
    }

    private func hear() {
        for label in labels {
            for other in labels where other != label {
                let key = key(other)
                // A code is heard only where each looks for the other.
                let mine = self.key(label)
                let knowsEachOther = partners[label]?.contains(key) == true && partners[other]?.contains(mine) == true
                if isNear(label, other), knowsEachOther {
                    schedules[label]?.sighted(key, epoch: epoch, now: uptime)
                } else {
                    schedules[label]?.lost(key)
                }
            }
        }
    }

    private func dial() async {
        for label in labels.shuffled(using: &random) {
            for key in schedules[label]?.takeDue(now: uptime) ?? [] {
                guard let other = labelsByKey[key] else { continue }
                let isFull = links.filter { $0.labels.contains(other) }.count >= 4
                let mine = self.key(label)
                guard !isFull, schedules[other]?.answered(mine, now: uptime) == true else {
                    schedules[label]?.failed(key, now: uptime)
                    continue
                }
                links.append(await open(label, other))
            }
        }
    }

    private func deliverOnEveryLink() async {
        for index in links.indices.shuffled(using: &random) {
            var link = links[index]
            let isInRange = isNear(link.labels[0], link.labels[1])
            if isInRange { await deliverOne(&link) }
            links[index] = link
        }
        for link in links where link.isDone || !isNear(link.labels[0], link.labels[1]) { await close(link) }
        links.removeAll { $0.isDone || !isNear($0.labels[0], $0.labels[1]) }
    }

    private func close(_ link: Link) async {
        for (index, label) in link.labels.enumerated() {
            let other = key(link.labels[1 - index])
            if !link.isOver[index] { await desk(label).cut(other) }
            let ending = link.log.endings[index]
            if ending.isMet {
                schedules[label]?.finished(other, epoch: epoch, again: ending.isCutShort, now: uptime)
            } else {
                schedules[label]?.failed(other, now: uptime)
            }
        }
        logs.append((link.labels, link.log))
    }

    /// Forgets the catch-ups so far.
    func forgetLogs() { logs = [] }

    /// What the catch-ups since the last ``forgetLogs()`` did together.
    var total: (swaps: Int, rows: Int, wraps: Int, statements: Int, bytes: Int) {
        logs.reduce((0, 0, 0, 0, 0)) {
            ($0.0 + 1, $0.1 + $1.log.rowsSent, $0.2 + $1.log.wrapsSent, $0.3 + $1.log.statementsSent, $0.4 + $1.log.bytes)
        }
    }

    /// Which two phones met, whatever it brought.
    var met: Set<Set<String>> { Set(logs.filter { $0.log.endings.allSatisfy(\.isMet) }.map { Set($0.labels) }) }
}
