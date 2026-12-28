import CryptoKit
@testable import Fernlet
@testable import FernletCoachPairing
import FernletCoachLink
import FernletDomainModel
import Foundation
import Testing

/// A coach's videos and clips on their way to this phone, with the real rules on both ends and a vault on the disk.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachMeetingFilesTests {
    private typealias Rig = CoachMeetingRig
    private static let piece = HandOverFile.pieceBytes

    private let squat = UUID(), bridge = UUID()
    private let content = Rig.movie(6 * piece + 700)

    /// A saved coach who has a plan with two videos to hand over, and the first of them.
    private func rig() throws -> Rig {
        let rig = try Rig()
        try rig.save()
        rig.coach.give(try rig.plan(videos: ["Goblet squat": squat, "Glute bridge": bridge]))
        rig.coach.give(content, as: .coachVideo, id: squat)
        return rig
    }

    private func connect(_ rig: Rig) throws {
        rig.coach.waitForKnownPhone()
        try rig.choose()
    }

    private func kept(_ rig: Rig) throws -> Data? {
        rig.store.coachFiles.refresh()
        guard let entry = rig.store.coachFiles.video(squat, from: rig.coach.standing.coach) else { return nil }
        return try rig.store.coachFiles.vault.whole(entry, most: content.count)
    }

    /// Until `pieces` of the first video are on the disk.
    private func bring(_ rig: Rig, pieces: Int) async throws {
        let meeting = try rig.meeting
        try await rig.bring { (meeting.things.videos.first?.here ?? 0) >= pieces * Self.piece }
        #expect(meeting.things.videos.first?.reply == nil && meeting.page == .working)
    }

    // MARK: Coming

    @Test("Videos come after the plan that names them, and the page tells of both")
    func comes() async throws {
        let rig = try rig(), other = Rig.movie(3_000, 5)
        rig.coach.give(other, as: .coachVideo, id: bridge)
        try connect(rig)
        try await rig.bring()
        let meeting = try rig.meeting
        #expect(meeting.page == .arrived && meeting.things.isAllHere && meeting.isEverythingHere)
        #expect(meeting.things.videos.map(\.reply) == [.saved, .saved] && meeting.things.videos.map { $0.exercises.map(\.name) } == [["Goblet squat"], ["Glute bridge"]])
        #expect(rig.coach.fileReplies == [squat: .saved, bridge: .saved])
        #expect(try kept(rig) == content && rig.store.coachFiles.videos(from: rig.coach.standing.coach).count == 2)
    }

    @Test("After a drop in the middle only what is missing comes")
    func drop() async throws {
        let rig = try rig()
        try connect(rig)
        try await bring(rig, pieces: 3)
        rig.radio.drop()
        await (try rig.meeting).files.settle()
        let here = try #require(try rig.meeting.things.videos.first?.here), sent = rig.coach.bytesSent[squat] ?? 0
        #expect(try rig.page == .cutOff(mayComeBack: true) && here >= 3 * Self.piece && here < content.count)
        rig.radio.comeBack()
        try await rig.bring()
        #expect(try rig.page == .arrived && kept(rig) == content)
        #expect(rig.coach.bytesSent[squat] == sent + content.count - here)
    }

    @Test("Fernlet closed and opened again in the middle: only what is missing comes")
    func relaunch() async throws {
        let rig = try rig()
        try connect(rig)
        try await bring(rig, pieces: 2)
        rig.radio.drop()
        rig.radio.neverComesBack()
        await (try rig.meeting).files.settle()
        let here = try #require(try rig.meeting.things.videos.first?.here), sent = rig.coach.bytesSent[squat] ?? 0
        let later = try rig.relaunch()
        #expect(later.store.coachFiles.videos(from: rig.coach.standing.coach).isEmpty)
        try later.choose()
        try await later.bring()
        #expect(try later.page == .arrived && kept(later) == content && later.meeting.things.videos.map(\.reply) == [.saved])
        #expect(rig.coach.bytesSent[squat] == sent + content.count - here)
    }

    @Test("What is here already doesn't come again; the same id with other content does, and takes its place")
    func again() async throws {
        let rig = try rig()
        try connect(rig)
        try await rig.bring()
        let sent = rig.coach.bytesSent[squat]
        func next() async throws -> Rig {
            rig.coach.finish()
            rig.radio.deliver()
            let next = try rig.relaunch()
            try next.choose()
            try await next.bring()
            return next
        }
        let second = try await next()
        #expect(second.coach.fileReplies[squat] == .alreadyHad && rig.coach.bytesSent[squat] == sent)
        #expect(try second.meeting.things.videos.map(\.reply) == [.alreadyHad] && second.page == .arrived)
        try second.meeting.stop()
        second.radio.deliver()
        let new = Rig.movie(2 * Self.piece, 9)
        rig.coach.give(new, as: .coachVideo, id: squat)
        let third = try rig.relaunch()
        try third.choose()
        try await third.bring()
        #expect(third.coach.fileReplies[squat] == .saved)
        #expect(try kept(third) == new && third.store.coachFiles.vault.files().count == 1)
    }

    @Test("Damaged on the way, it comes once more by itself")
    func damaged() async throws {
        let rig = try rig()
        rig.coach.damagesOnce = [squat]
        try connect(rig)
        try await rig.bring()
        #expect(rig.coach.fileReplies[squat] == .saved && rig.coach.bytesSent[squat] == 2 * content.count)
        #expect(try kept(rig) == content && rig.page == .arrived)
    }

    // MARK: Not taken

    @Test("A video that no plan names, a clip that no copy names, and something that is no movie aren't kept")
    func notWanted() async throws {
        let rig = try rig(), stray = UUID(), clip = UUID()
        rig.coach.give(Rig.movie(900), as: .coachVideo, id: stray)
        rig.coach.give(Rig.movie(901), as: .clip, id: clip)
        rig.coach.give(CoachFileBench.bytes(902), as: .coachVideo, id: bridge)
        try connect(rig)
        try await rig.bring()
        #expect(rig.coach.fileReplies == [squat: .saved, stray: .notWanted, clip: .notWanted, bridge: .cannotOpen])
        #expect(rig.coach.bytesSent[stray] == nil && rig.coach.bytesSent[clip] == nil)
        #expect(try rig.store.coachFiles.vault.files().map(\.id) == [squat] && rig.meeting.things.files.map(\.id) == [squat, bridge])
    }

    @Test("A plan the person already has, or that still waits for them, names its videos too")
    func namedEarlier() async throws {
        for isWaiting in [false, true] {
            let rig = try Rig()
            try rig.save()
            if isWaiting { rig.links.planSwim(on: 0) }
            rig.coach.give(try rig.plan(videos: ["Goblet squat": squat]))
            try connect(rig)
            try await rig.bring()
            #expect(try rig.meeting.items.map(\.reply) == [isWaiting ? .waiting : .saved])
            let found = CoachVideosInPlans.kept(from: rig.coach.standing.coach, in: rig.store)
            #expect(found[squat]?.map(\.name) == ["Goblet squat"] && CoachVideosInPlans.kept(from: UUID(), in: rig.store).isEmpty)
        }
    }

    @Test("Switched off for this coach, neither a video nor a copy is taken")
    func receivingOff() async throws {
        let rig = try rig(), copy = try copy([])
        rig.coach.give(copy)
        try CoachLinkReceivingChoices(inbox: rig.store.coachLinkInbox).setReceiving(false, from: rig.coach.standing.coach)
        try connect(rig)
        try await rig.bring()
        #expect(rig.coach.fileReplies == [squat: .receivingOff] && rig.coach.replies[copy.id] == .receivingOff)
        #expect(try rig.store.coachFiles.vault.files().isEmpty)
    }

    @Test("Without room nothing comes, and with room it does")
    func room() async throws {
        let rig = try rig()
        rig.store.coachFiles = CoachFiles(vault: rig.files.vault(free: Int64(CoachFileVault.spareBytes + content.count - 1)))
        try connect(rig)
        try await rig.bring()
        #expect(rig.coach.fileReplies == [squat: .noRoom] && rig.coach.bytesSent[squat] == nil)
        #expect(try rig.page == .noRoom && rig.meeting.things.withoutRoom.map(\.id) == [squat] && rig.meeting.items.map(\.reply) == [.saved])
        rig.store.coachFiles = CoachFiles(vault: rig.files.vault(free: Int64(CoachFileVault.spareBytes + content.count)))
        try rig.meeting.tryAgain()
        rig.radio.deliver()
        #expect(try rig.page == .nobody || rig.page == .list(knowsSomeone: true))
        try connect(rig)
        try await rig.bring()
        #expect(try rig.page == .arrived && kept(rig) == content)
    }

    @Test("Room is asked for what is missing, and what is here stays when the disk refuses the rest")
    func refuses() async throws {
        let rig = try rig()
        try connect(rig)
        try await bring(rig, pieces: 3)
        let blob = try #require(try rig.store.coachFiles.vault.files().first?.blob.uuidString)
        let path = rig.files.folder.appendingPathComponent(blob).path
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
        try await rig.bring()
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)
        let here = try #require(try rig.meeting.things.videos.first?.here)
        #expect(rig.coach.fileReplies == [squat: .couldNotSave] && here >= 3 * Self.piece)
        #expect(try rig.meeting.things.isAllHere == false && rig.page == .arrived)
        let sent = rig.coach.bytesSent[squat] ?? 0
        rig.store.coachFiles = CoachFiles(vault: rig.files.vault(free: Int64(CoachFileVault.spareBytes + content.count - here)))
        rig.coach.give(content, as: .coachVideo, id: squat)
        try await rig.bring()
        #expect(rig.coach.fileReplies == [squat: .saved] && rig.coach.bytesSent[squat] == sent + content.count - here)
        #expect(try kept(rig) == content)
    }

    // MARK: Stopped

    @Test("A decoy, a deletion and stop() in the middle: nothing more is written", arguments: ["decoy", "wipe", "stop"])
    func stops(_ end: String) async throws {
        let rig = try rig(), meeting = try rig.meeting
        try connect(rig)
        try await bring(rig, pieces: 2)
        // Pieces are waiting in the queue now.
        rig.radio.deliver()
        switch end {
        case "decoy": rig.store.duressSessionActive = true
        case "wipe": _ = await rig.store.deleteAllData(includingHealthKitSamples: false)
        default: meeting.stop()
        }
        await meeting.files.settle()
        let size = try stored(rig), sent = rig.radio.saidByPhone.count
        for _ in 0..<20 {
            rig.radio.deliver()
            await meeting.files.settle()
        }
        #expect(meeting.isStopped && meeting.things.files.isEmpty && rig.radio.saidByPhone.count == sent)
        #expect(try stored(rig) == size)
        if end == "wipe" { #expect(!FileManager.default.fileExists(atPath: rig.files.folder.path)) }
        meeting.files.perform(.look(try CoachFileBench.file(content, id: bridge)), from: rig.coach.standing.coach) { _ in Issue.record("an answer") }
        await meeting.files.settle()
        #expect(try stored(rig) == size)
    }

    private func stored(_ rig: Rig) throws -> Int {
        guard FileManager.default.fileExists(atPath: rig.files.folder.path) else { return 0 }
        return try rig.files.stored().reduce(0) { try $0 + Data(contentsOf: $1).count }
    }

    @Test("A file isn't begun once the door is closed, also when the deletion was first")
    func door() throws {
        let bench = CoachFileBench(), vault = bench.vault(), file = try CoachFileBench.file(content)
        try vault.reset()
        #expect(throws: CoachFileProblem.gone) { try vault.begin(file, from: bench.coach) { false } }
        #expect(!FileManager.default.fileExists(atPath: bench.folder.path))
    }

    // MARK: A copy

    private func copy(_ clips: [UUID], id: UUID = UUID()) throws -> HandOverItem {
        let day = try #require(CalendarDay(year: 2026, month: 12, day: 11))
        let shown = clips.map { CopyDocument.Clip(id: $0, day: day, angle: .side, milliseconds: 900) }
        return try CopyDocument(id: id, made: 1_796_990_400, exercises: [.init(name: "Goblet squat", workOn: "Knees out", clips: shown)]).item()
    }

    @Test("A copy comes with its clips, and once more changes nothing")
    func copies() async throws {
        let rig = try Rig(), clips = [UUID(), UUID()], item = try copy(clips)
        try rig.save()
        rig.coach.give(item)
        for (place, clip) in clips.enumerated() { rig.coach.give(Rig.movie(Self.piece + place), as: .clip, id: clip) }
        try connect(rig)
        try await rig.bring()
        let coach = rig.coach.standing.coach, meeting = try rig.meeting
        #expect(rig.coach.replies[item.id] == .saved && rig.coach.fileReplies == [clips[0]: .saved, clips[1]: .saved])
        #expect(meeting.page == .arrived && meeting.things.copyToSee == item.id && meeting.things.clipsHere == Set(clips) && meeting.coachID == coach)
        #expect(rig.store.coachFiles.copies(from: coach).map { Set($0.clips.keys) } == [Set(clips)])
        rig.coach.finish()
        rig.radio.deliver()
        let later = try rig.relaunch()
        try later.choose()
        try await later.bring()
        #expect(rig.coach.replies[item.id] == .alreadyHad && Set(rig.coach.fileReplies.values) == [.alreadyHad])
        #expect(later.store.coachFiles.copies(from: coach).count == 1)
    }

    @Test("Clips without room: the copy is here and says what waits")
    func clipsWithoutRoom() async throws {
        let rig = try Rig(), clip = UUID(), item = try copy([clip])
        try rig.save()
        rig.store.coachFiles = CoachFiles(vault: rig.files.vault(free: Int64(CoachFileVault.spareBytes + 5_000)))
        rig.coach.give(item)
        rig.coach.give(Rig.movie(6_000), as: .clip, id: clip)
        try connect(rig)
        try await rig.bring()
        let things = try rig.meeting.things, document = try #require(things.items.first?.copy)
        let words = CoachMeetItemWords(copy: document, in: things, coach: "Sam", moment: .over)
        #expect(try rig.page == .arrived && !things.isAllHere && words.detail == "Waiting for room" && !words.isDone)
    }

    @Test("A copy for a newer Fernlet, and one that can't be read")
    func unreadable() async throws {
        let rig = try Rig(), good = try copy([]), text = String(decoding: good.document, as: UTF8.self)
        let newer = try #require(HandOverItem(id: good.id, kind: .copy, document: Data(text.replacingOccurrences(of: "\"version\":1", with: "\"version\":9").utf8)))
        let broken = try #require(HandOverItem(id: UUID(), kind: .copy, document: good.document))
        try rig.save()
        rig.coach.give(newer)
        rig.coach.give(broken)
        try connect(rig)
        try await rig.bring()
        #expect(rig.coach.replies == [newer.id: .needsUpdate, broken.id: .cannotRead])
        #expect(try rig.page == .oldSelf && rig.store.coachFiles.vault.files().isEmpty)
    }

    // MARK: What the coach calls this person

    @Test("The id the coach calls this person by is saved, said back, and known the next time")
    func address() throws {
        let rig = try Rig(), record = try rig.save()
        try rig.meet()
        #expect(try rig.book.known(record.id).address == rig.coach.trainee && rig.coach.phoneHasAddress == rig.coach.trainee)
        rig.bench.relaunch()
        #expect(try rig.bench.book.known(record.id).address == rig.coach.trainee)
    }

    @Test("A key from a notice is kept beside the standing. An older file reads, and a key that can't be one doesn't")
    func acceptedKey() throws {
        let bench = CoachBookBench(), record = try bench.pair("Sam"), coach = HandOverSamples.id(0xC0)
        try bench.book.keep(HandOverSamples.standing(edition: 2), for: record.id)
        let plain = try JSONEncoder().encode(try bench.book.records())
        #expect(!String(decoding: plain, as: UTF8.self).contains("acceptedKey") && !String(decoding: plain, as: UTF8.self).contains("address"))
        #expect(try JSONDecoder().decode([CoachRecord].self, from: plain) == bench.book.records() && bench.book.acceptedKey(for: record.id) == nil)
        let bytes = WireSamples.bytes(7, ReceivingKey.length)
        func key(_ edition: UInt32, by signer: Data, of coach: UUID) throws -> AcceptedKey {
            AcceptedKey(signedBy: signer, coach: coach, edition: edition, key: try #require(ReceivingKey(bytes)))
        }
        let accepted = try key(3, by: record.coachKey, of: coach)
        try bench.book.keep(accepted, for: record.id)
        bench.relaunch()
        #expect(try bench.book.acceptedKey(for: record.id) == accepted)
        #expect(throws: CoachBookProblem.notThisCoach) { try bench.book.keep(key(4, by: WireSamples.bytes(1), of: coach), for: record.id) }
        #expect(throws: CoachBookProblem.notThisCoach) { try bench.book.keep(key(4, by: record.coachKey, of: UUID()), for: record.id) }
        #expect(throws: CoachBookProblem.olderStanding) { try bench.book.keep(key(2, by: record.coachKey, of: coach), for: record.id) }
        let text = String(decoding: try JSONEncoder().encode(CoachStoredKey(accepted)), as: UTF8.self)
        let short = text.replacingOccurrences(of: bytes.base64EncodedString().replacingOccurrences(of: "/", with: "\\/"), with: "AAAA")
        #expect(short != text)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(CoachStoredKey.self, from: Data(short.utf8)) }
    }
}
