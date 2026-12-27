@testable import Fernlet
import FernletCoachPairing
import Foundation
import Testing

/// What is told of a radio, and in which order, from looks that skip. No radio runs here.
@MainActor struct CoachRadioTrailTests {
    /// A radio that is whatever the test says it is.
    @MainActor private final class Rig {
        var look = CoachRadioLook()
        var heard: [CoachRadioEvent] = []
        /// What whoever listens does about an event.
        var reacts: ((CoachRadioEvent) -> Void)?
        private(set) lazy var trail = CoachRadioTrail { [weak self] in self?.look ?? CoachRadioLook() }

        init() {
            trail.onEvent = { [weak self] event in
                self?.heard.append(event)
                self?.reacts?(event)
            }
        }

        /// The events since the last call.
        func news() -> [CoachRadioEvent] {
            defer { heard = [] }
            return heard
        }
    }

    private static func mark(_ value: UInt8) throws -> ConnectionMark { try #require(ConnectionMark(Data(repeating: value, count: 32))) }

    private static func link(_ mark: ConnectionMark, _ number: Double, isReturn: Bool = false) -> CoachRadioLook.Link {
        CoachRadioLook.Link(mark: mark, interfaces: ["en0(wifi)"], secondsToJoin: number, isReturn: isReturn)
    }

    /// Dialled and connected, with nothing left to tell.
    private static func connected(_ mark: ConnectionMark) -> Rig {
        let rig = Rig()
        rig.trail.dialled()
        rig.look.link = link(mark, 1)
        rig.trail.catchUp()
        #expect(rig.news() == [.connected(mark)])
        return rig
    }

    @Test("A connection, a drop, the same device again, and the end")
    func inOrder() throws {
        let mark = try Self.mark(1), rig = Self.connected(mark)
        rig.trail.catchUp()
        #expect(rig.news().isEmpty, "nothing happened")
        rig.look.link = nil
        rig.trail.catchUp()
        #expect(rig.news() == [.dropped(mark)])
        rig.look.link = Self.link(mark, 2, isReturn: true)
        rig.trail.catchUp()
        #expect(rig.news() == [.connected(mark)])
        (rig.look.link, rig.look.end) = (nil, .coachEnded)
        rig.trail.catchUp()
        #expect(rig.news() == [.dropped(mark), .ended(.coachEnded)])
        #expect(!rig.trail.isUnderWay)
    }

    @Test("A drop that nobody saw is told before the connection after it, also between two returns")
    func unseenDrop() throws {
        let mark = try Self.mark(1), rig = Self.connected(mark)
        rig.look.link = Self.link(mark, 2, isReturn: true)
        rig.trail.catchUp()
        #expect(rig.news() == [.dropped(mark), .connected(mark)])
        rig.look.link = Self.link(mark, 3, isReturn: true)
        rig.trail.catchUp()
        #expect(rig.news() == [.dropped(mark), .connected(mark)])
    }

    @Test("A message that comes before anyone has looked: its connection is told first")
    func earlyMessage() throws {
        let mark = try Self.mark(1), rig = Rig(), message = Data("hello".utf8)
        rig.trail.dialled()
        rig.look.link = Self.link(mark, 1)
        rig.trail.received(message)
        #expect(rig.news() == [.connected(mark), .received(message, over: mark)])
        rig.look.link = Self.link(mark, 2, isReturn: true)
        rig.trail.received(message)
        #expect(rig.news() == [.dropped(mark), .connected(mark), .received(message, over: mark)])
    }

    @Test("Nothing goes over a connection that hasn't been told of")
    func sending() throws {
        let mark = try Self.mark(1), rig = Self.connected(mark)
        #expect(rig.trail.isUpToDate)
        rig.look.link = Self.link(mark, 2, isReturn: true)
        #expect(!rig.trail.isUpToDate)
        rig.trail.catchUp()
        #expect(rig.trail.isUpToDate)
        rig.look.link = nil
        #expect(!rig.trail.isUpToDate)
    }

    @Test("A message without a connection, and one whose listener left on the way, are told to nobody")
    func lateMessage() throws {
        let mark = try Self.mark(1), rig = Self.connected(mark)
        rig.look.link = nil
        rig.trail.received(Data([1]))
        #expect(rig.news() == [.dropped(mark)])
        rig.look.link = Self.link(mark, 2, isReturn: true)
        rig.reacts = { event in if case .connected = event { (rig.look.link, rig.look.end) = (nil, .left) } }
        rig.trail.received(Data([1]))
        #expect(rig.news() == [.connected(mark), .dropped(mark), .ended(.left)])
    }

    @Test("Whoever leaves inside an event hears the rest after it, not inside it")
    func leavingInside() throws {
        let mark = try Self.mark(1), rig = Self.connected(mark)
        var depth = 0, deepest = 0
        rig.reacts = { event in
            depth += 1
            deepest = max(deepest, depth)
            if case .received = event {
                (rig.look.link, rig.look.end) = (nil, .left)
                rig.trail.catchUp()
            }
            depth -= 1
        }
        rig.trail.received(Data([1]))
        #expect(rig.news() == [.received(Data([1]), over: mark), .dropped(mark), .ended(.left)])
        #expect(deepest == 1)
    }

    @Test("An end is told once, and an old one doesn't end the next dial")
    func ends() {
        let rig = Rig()
        rig.look.end = .notReached
        rig.trail.catchUp()
        #expect(rig.news().isEmpty, "nobody dialled")
        rig.look.end = nil
        rig.trail.dialled()
        rig.look.end = .notReached
        rig.trail.catchUp()
        rig.trail.catchUp()
        #expect(rig.news() == [.ended(.notReached)])
        rig.look.end = nil
        rig.trail.dialled()
        rig.trail.catchUp()
        #expect(rig.news().isEmpty)
        rig.look.end = .notReached
        rig.trail.catchUp()
        #expect(rig.news() == [.ended(.notReached)], "the same reason twice is two ends")
    }

    @Test("The list is told when it changes, and is what was told")
    func listings() {
        let rig = Rig(), sam = CoachListing(id: "1", name: "Sam", number: "4821")
        rig.look.listings = [sam]
        #expect(rig.trail.listings.isEmpty)
        rig.trail.catchUp()
        rig.trail.catchUp()
        #expect(rig.news() == [.listings])
        #expect(rig.trail.listings == [sam])
        rig.look.listings = []
        rig.trail.catchUp()
        #expect(rig.news() == [.listings])
    }
}
