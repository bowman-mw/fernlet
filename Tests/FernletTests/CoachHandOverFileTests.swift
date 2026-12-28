import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// Files in pieces, between two devices that hold each other's keys.
struct CoachHandOverFileTests {
    private static let piece = HandOverFile.pieceBytes

    private static func meeting(_ keys: HandOverMeeting.Keys = .init(), saved: CoachStanding? = nil) throws -> HandOverMeeting {
        HandOverMeeting(keys, standing: try HandOverSamples.standing(), device: try HandOverSamples.device(0xD1), saved: saved)
    }

    // MARK: Both ways

    @Test(arguments: [1, HandOverFile.pieceBytes - 1, HandOverFile.pieceBytes, HandOverFile.pieceBytes + 1, 6 * HandOverFile.pieceBytes + 5])
    func aFileArrivesWhole(size: Int) throws {
        let meeting = try Self.meeting(), content = HandOverSamples.content(size), file = try meeting.coachFiles.file(1, .coachVideo, content)
        meeting.coach(.file(.give(file)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.phoneFiles.taken == [file.id: content] && meeting.fileReplies == [file.id: .saved])
        #expect(meeting.coachStage == .connected(phone: meeting.keys.phoneKey, allHandedOver: true) && meeting.phoneStage == .connected(everythingIsHere: true))
        #expect(meeting.coachUnansweredFiles.isEmpty && meeting.coachSending == nil && meeting.phoneReceiving == nil)
        #expect(meeting.coachSaid.allSatisfy { $0.count <= HandOverWire.longestMessage })
    }

    /// A check-in goes the other way at the same time as items and a video come.
    @Test func bothWaysAtOnce() throws {
        let meeting = try Self.meeting(), video = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(5 * Self.piece)), clip = try meeting.coachFiles.file(2, .clip, HandOverSamples.content(700))
        let checkIn = try meeting.phoneFiles.file(3, .checkIn, HandOverSamples.content(3 * Self.piece, seed: 9)), items = [try HandOverSamples.item(4), try HandOverSamples.item(5, .copy)]
        meeting.coach(.file(.give(video)))
        meeting.coach(.file(.give(clip)))
        meeting.phone(.file(.give(checkIn)))
        items.forEach { meeting.coach(.give($0)) }
        meeting.connect()
        meeting.deliver()
        #expect(meeting.taken == items && meeting.phoneFiles.taken.count == 2)
        #expect(meeting.coachFiles.taken == [checkIn.id: meeting.phoneFiles.sources[checkIn.id]])
        #expect(meeting.phoneFiles.replies.map(\.1) == [.saved] && meeting.phoneUnansweredFiles.isEmpty)
        // Every item came before the first file, so a copy is there before its clips.
        let firstOffer = try #require(meeting.coachSaid.firstIndex { $0[5] == 0x90 }), lastItem = try #require(meeting.coachSaid.lastIndex { $0[5] == 0x84 })
        #expect(lastItem < firstOffer)
        #expect(meeting.phoneStage == .connected(everythingIsHere: true))
    }

    /// The other device's memory is bounded, whatever the size.
    @Test func onlyAFewPiecesAreOnTheWay() throws {
        let meeting = try Self.meeting(), file = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(9 * Self.piece))
        meeting.coach(.file(.give(file)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.phoneFiles.taken.count == 1)
        let slow = try Self.meeting()
        slow.phoneFiles.answersByItself = false
        slow.coachFiles.sources = meeting.coachFiles.sources
        slow.coach(.file(.give(file)))
        slow.connect()
        slow.deliver()
        slow.phone(.file(.has(file.id, bytes: 0)))
        slow.deliver()
        #expect(slow.coachSaid.filter { $0[5] == 0x91 }.count == 4)
        #expect(slow.phoneReceiving == HandOverFileProgress(file: file, bytes: 0))
        slow.phone(.file(.wrote(file.id, upTo: Self.piece)))
        slow.deliver()
        #expect(slow.coachSaid.filter { $0[5] == 0x91 }.count == 5 && slow.coachSending == HandOverFileProgress(file: file, bytes: Self.piece))
    }

    @Test(arguments: [HandOverFileReply.alreadyHad, .notWanted, .receivingOff, .noRoom, .couldNotSave, .needsUpdate])
    func theOtherDeviceMaySayNo(reply: HandOverFileReply) throws {
        let meeting = try Self.meeting(), one = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(10)), two = try meeting.coachFiles.file(2, .coachVideo, HandOverSamples.content(20))
        meeting.phoneFiles.refusal = reply
        meeting.coach(.file(.give(one)))
        meeting.coach(.file(.give(two)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.fileReplies == [one.id: reply, two.id: reply] && !meeting.coachSaid.contains { $0[5] == 0x91 })
        #expect(meeting.phoneStage == .connected(everythingIsHere: true))
    }

    @Test(arguments: [HandOverFileReply.saved, .cannotOpen, .notGenuine, .couldNotSave]) func theCoachAnswersACheckIn(reply: HandOverFileReply) throws {
        let meeting = try Self.meeting(), file = try meeting.phoneFiles.file(1, .checkIn, HandOverSamples.content(300_000))
        meeting.coachFiles.answer = reply
        meeting.phone(.file(.give(file)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.phoneFiles.replies.map(\.1) == [reply])
    }

    /// The coach's device has no key for check-ins yet, so nothing goes over. "Try again" gives the same file once more, or one made anew under the same id.
    @Test func aCheckInWaitsForTheCoachsKey() throws {
        let meeting = try Self.meeting(), file = try meeting.phoneFiles.file(1, .checkIn, HandOverSamples.content(300_000))
        meeting.coachFiles.refusal = .noKeyYet
        meeting.phone(.file(.give(file)))
        meeting.connect()
        meeting.deliver()
        meeting.phone(.file(.give(file)))
        meeting.deliver()
        #expect(meeting.phoneFiles.replies.map(\.1) == [.noKeyYet, .noKeyYet] && !meeting.phoneSaid.contains { $0[5] == 0x11 })
        meeting.coachFiles.refusal = nil
        let content = HandOverSamples.content(400_000), anew = try meeting.phoneFiles.file(1, .checkIn, content)
        meeting.phone(.file(.give(anew)))
        meeting.deliver()
        #expect(meeting.phoneFiles.replies.map(\.1) == [.noKeyYet, .noKeyYet, .saved] && meeting.coachFiles.taken == [anew.id: content])
        // What is saved is the last word.
        meeting.phone(.file(.give(anew)))
        meeting.deliver()
        #expect(meeting.phoneFiles.replies.count == 3 && meeting.phoneStage == .connected(everythingIsHere: true))
    }

    /// Given again and again, as by an app that tries by itself, it comes back in the end. The hand-over goes on.
    @Test func givingAgainHasAnEndAndEndsNothing() throws {
        let meeting = try Self.meeting(), file = try meeting.phoneFiles.file(1, .checkIn, HandOverSamples.content(10))
        meeting.coachFiles.refusal = .noKeyYet
        meeting.connect()
        meeting.deliver()
        for _ in 0...1_000 {
            meeting.phone(.file(.give(file)))
            meeting.deliver()
        }
        #expect(meeting.phoneFiles.replies.count == 1_001 && meeting.phoneFiles.replies.last?.1 == .takenBack && meeting.phoneFiles.replies.dropLast().allSatisfy { $0.1 == .noKeyYet })
        #expect(meeting.phoneStage == .connected(everythingIsHere: true))
        // So does one after "Finish".
        let late = try meeting.coachFiles.file(2, .clip, HandOverSamples.content(10))
        meeting.coach(.finish)
        meeting.coach(.file(.give(late)))
        #expect(meeting.coachFiles.replies.last?.0 == late)
    }

    /// One too many, or of a kind this device doesn't send, comes back at once and isn't just gone.
    @Test func aFileThatCantGoComesBack() throws {
        let meeting = try Self.meeting(), content = HandOverSamples.content(10)
        for _ in 0..<100 { meeting.coach(.file(.give(try #require(HandOverFile(id: UUID(), kind: .clip, bytes: 10, hash: Data(SHA256.hash(data: content))))))) }
        let last = try meeting.coachFiles.file(1, .clip, content), wrong = try meeting.coachFiles.file(2, .checkIn, content)
        meeting.coach(.file(.give(last)))
        meeting.coach(.file(.give(wrong)))
        #expect(meeting.coachFiles.replies.map(\.0) == [last, wrong] && meeting.coachFiles.replies.allSatisfy { $0.1 == .takenBack } && meeting.coachUnansweredFiles.count == 100)
    }

    // MARK: Carrying on

    /// After every single message the connection may go. The file is whole in the end, and nothing that was saved is sent again.
    @Test func aFileCarriesOnAfterADropAnywhere() throws {
        let content = HandOverSamples.content(5 * Self.piece + 77)
        for most in 1...24 {
            let meeting = try Self.meeting(), file = try meeting.coachFiles.file(1, .coachVideo, content)
            meeting.coach(.file(.give(file)))
            meeting.connect()
            meeting.deliver(most: most)
            let kept = meeting.phoneFiles.parts[file]?.count ?? (meeting.phoneFiles.taken.isEmpty ? 0 : content.count)
            meeting.drop()
            let before = meeting.coachSaid.count
            meeting.connect()
            meeting.deliver()
            #expect(meeting.phoneFiles.taken == [file.id: content], "after \(most) messages")
            #expect([.saved, .alreadyHad].contains(meeting.fileReplies[file.id]))
            let again = meeting.coachSaid.dropFirst(before).filter { $0[5] == 0x91 }.reduce(0) { $0 + $1.count - WireFrame.headLength - FileWord.pieceHead }
            #expect(again == content.count - kept, "after \(most) messages")
        }
    }

    /// Another meeting, and both apps were closed in between: what is on the disk is all there is.
    @Test func aFileCarriesOnAtTheNextMeeting() throws {
        let keys = HandOverMeeting.Keys(), first = try Self.meeting(keys), content = HandOverSamples.content(9 * Self.piece), file = try first.coachFiles.file(1, .clip, content)
        first.coach(.file(.give(file)))
        first.connect()
        first.deliver(most: 12)
        let kept = try #require(first.phoneFiles.parts[file])
        #expect(!kept.isEmpty && kept.count < content.count)
        first.coach(.finish)
        first.deliver()
        #expect(first.coachStage == .finished && first.coachUnansweredFiles == [file])
        let next = try Self.meeting(keys, saved: HandOverSamples.standing())
        next.coachFiles.sources = [file.id: content]
        next.phoneFiles.parts = [file: kept]
        next.coach(.file(.give(file)))
        next.connect()
        next.deliver()
        #expect(next.phoneFiles.taken == [file.id: content] && next.coachSaid.filter { $0[5] == 0x91 }.count < 9)
    }

    /// The same id with other content is another file, and what is there of the first is no use.
    @Test func anotherVersionOfAFileStartsOver() throws {
        let meeting = try Self.meeting(), old = try HandOverSamples.file(1, .coachVideo, HandOverSamples.content(500)), new = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(500, seed: 2))
        meeting.phoneFiles.parts = [old: HandOverSamples.content(200)]
        meeting.coach(.file(.give(new)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.phoneFiles.taken == [new.id: HandOverSamples.content(500, seed: 2)])
    }

    /// What was on the disk had gone bad. It is found out, thrown away, and the file comes once more from the start.
    @Test func aBadPartIsFoundOut() throws {
        let meeting = try Self.meeting(), content = HandOverSamples.content(2 * Self.piece), file = try meeting.coachFiles.file(1, .coachVideo, content)
        meeting.phoneFiles.parts = [file: Data(count: 1_000)]
        meeting.coach(.file(.give(file)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.phoneFiles.discarded == [file] && meeting.phoneFiles.taken == [file.id: content] && meeting.fileReplies == [file.id: .saved])
    }

    // MARK: Lies

    /// The content isn't what the offer said. It is never given to the app, and it isn't tried for ever.
    @Test func aFileThatIsntWhatItSaidIsNeverTaken() throws {
        let meeting = try Self.meeting(), file = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(Self.piece + 9)), next = try meeting.coachFiles.file(2, .coachVideo, HandOverSamples.content(9))
        meeting.coachFiles.sources[file.id] = Data(count: Self.piece + 9)
        meeting.coach(.file(.give(file)))
        meeting.coach(.file(.give(next)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.fileReplies == [file.id: .damaged, next.id: .saved] && meeting.phoneFiles.taken.keys.map(\.self) == [next.id])
        #expect(meeting.phoneFiles.discarded == [file, file] && meeting.phoneFiles.parts.isEmpty)
    }

    /// Out of order, repeated, left out, too short, too long, of another file, or before it was wanted: the hand-over ends, and nothing of it is written.
    @Test func everyPieceHasItsPlace() throws {
        let content = HandOverSamples.content(3 * Self.piece), file = try HandOverSamples.file(1, .coachVideo, content), one = Data(content.prefix(Self.piece))
        let wrong: [FileWord] = [.piece(one, of: file.id, at: 0), .piece(one, of: file.id, at: 2 * Self.piece), .piece(one.dropLast(), of: file.id, at: Self.piece), .piece(Data([1]), of: file.id, at: Self.piece),
                                 .piece(one, of: HandOverSamples.id(2), at: Self.piece), .piece(one, of: file.id, at: Self.piece - 1), .offers(file), .wants(file.id, from: 0), .got(file.id, upTo: 1),
                                 .replies(file.id, .saved), .takesBack(HandOverSamples.id(2)), .offers(try HandOverSamples.file(2, .clip, one))]
        for word in wrong {
            let meeting = try Self.meeting()
            meeting.connect()
            meeting.deliver()
            for good in [FileWord.offers(file), .piece(one, of: file.id, at: 0)] { meeting.phone(.received(CoachHandOverMessage.file(good).bytes, over: meeting.line)) }
            #expect(meeting.phoneFiles.parts[file] == one)
            meeting.phone(.received(CoachHandOverMessage.file(word).bytes, over: meeting.line))
            #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice) && meeting.phoneFiles.parts[file] == one)
        }
        // Before it was offered, and before this phone said that it wants it.
        let early = try Self.meeting()
        early.phoneFiles.answersByItself = false
        early.connect()
        early.deliver()
        early.phone(.received(CoachHandOverMessage.file(.offers(file)).bytes, over: early.line))
        early.phone(.received(CoachHandOverMessage.file(.piece(one, of: file.id, at: 0)).bytes, over: early.line))
        #expect(early.phoneStage == .ended(.outOfTurn, by: .thisDevice))
    }

    /// More than the few that may be on their way would fill the phone's memory.
    @Test func piecesDontPileUp() throws {
        let meeting = try Self.meeting(), content = HandOverSamples.content(6 * Self.piece), file = try HandOverSamples.file(1, .coachVideo, content)
        meeting.phoneFiles.answersByItself = false
        meeting.connect()
        meeting.deliver()
        meeting.phone(.received(CoachHandOverMessage.file(.offers(file)).bytes, over: meeting.line))
        meeting.phone(.file(.has(file.id, bytes: 0)))
        for number in 0..<5 {
            #expect(meeting.phoneStage == .connected(everythingIsHere: false))
            let part = Data(content.dropFirst(number * Self.piece).prefix(Self.piece))
            meeting.phone(.received(CoachHandOverMessage.file(.piece(part, of: file.id, at: number * Self.piece)).bytes, over: meeting.line))
        }
        #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice))
    }

    /// What a phone can say about a file it is offered: only what can be true.
    @Test func theSenderBelievesNothingImpossible() throws {
        let content = HandOverSamples.content(2 * Self.piece)
        for word: FileWord in [.wants(HandOverSamples.id(1), from: 2 * Self.piece + 1), .got(HandOverSamples.id(1), upTo: 1), .wants(HandOverSamples.id(2), from: 0), .replies(HandOverSamples.id(2), .saved),
                               .piece(Data([1]), of: HandOverSamples.id(1), at: 0)] {
            let meeting = try Self.meeting(), file = try meeting.coachFiles.file(1, .coachVideo, content)
            meeting.phoneFiles.answersByItself = false
            meeting.coach(.file(.give(file)))
            meeting.connect()
            meeting.deliver()
            meeting.coach(.received(PhoneHandOverMessage.file(word).bytes, over: meeting.line))
            #expect(meeting.coachStage == .ended(.outOfTurn, by: .thisDevice))
        }
    }

    /// Saved goes by whole pieces. One more byte each minute would keep a hand-over going for ever.
    @Test func savedGoesByWholePieces() throws {
        for (upTo, isGood) in [(1, false), (Self.piece - 1, false), (Self.piece, true), (Self.piece + 1, false), (2 * Self.piece, true)] {
            let meeting = try Self.meeting(), file = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(9 * Self.piece))
            meeting.phoneFiles.answersByItself = false
            meeting.coach(.file(.give(file)))
            meeting.connect()
            meeting.deliver()
            meeting.phone(.file(.has(file.id, bytes: 0)))
            meeting.deliver()
            meeting.coach(.received(PhoneHandOverMessage.file(.got(file.id, upTo: upTo)).bytes, over: meeting.line))
            #expect((meeting.coachStage == .ended(.outOfTurn, by: .thisDevice)) == !isGood, "\(upTo)")
        }
    }

    /// Before its proof a phone gets no more room than before, and none of its words about files is read.
    @Test func nothingBeforeTheProof() throws {
        let file = try HandOverSamples.file(1, .checkIn, Data([1]))
        for word: FileWord in [.offers(file), .piece(Data(count: Self.piece), of: file.id, at: 0)] {
            let meeting = try Self.meeting()
            meeting.coach(.connected(meeting.line))
            meeting.coach(.received(PhoneHandOverMessage.file(word).bytes, over: meeting.line))
            #expect(meeting.coachStage == .waiting && meeting.lastSentAway == .outOfTurn && meeting.coachFiles.asked.isEmpty)
        }
    }

    // MARK: Taking back, and time

    @Test func aFileCanBeTakenBack() throws {
        let meeting = try Self.meeting(), file = try meeting.phoneFiles.file(1, .checkIn, HandOverSamples.content(8 * Self.piece)), next = try meeting.phoneFiles.file(2, .checkIn, HandOverSamples.content(5))
        meeting.phone(.file(.give(file)))
        meeting.phone(.file(.give(next)))
        meeting.connect()
        meeting.deliver(most: 14)
        #expect(meeting.coachFiles.parts[file] != nil)
        meeting.phone(.file(.takeBack(file.id)))
        meeting.deliver()
        #expect(meeting.coachFiles.takenBack == [file] && meeting.coachFiles.parts.isEmpty && Array(meeting.coachFiles.taken.keys) == [next.id])
        #expect(meeting.phoneFiles.replies.map(\.1) == [.takenBack, .saved])
    }

    /// The file on the disk went away, or changed its length.
    @Test func aFileThatCantBeReadIsTakenBack() throws {
        for content in [nil, HandOverSamples.content(100)] {
            let meeting = try Self.meeting(), file = try HandOverSamples.file(1, .coachVideo, HandOverSamples.content(500))
            meeting.coachFiles.sources = content.map { [file.id: $0] } ?? [:]
            meeting.coach(.file(.give(file)))
            meeting.connect()
            meeting.deliver()
            #expect(meeting.fileReplies == [file.id: .takenBack] && meeting.phoneFiles.takenBack == [file] && meeting.phoneStage == .connected(everythingIsHere: true))
        }
    }

    /// The phone runs out of room in the middle. What was on its way is let go, and the next file goes.
    @Test func aRefusalInTheMiddle() throws {
        let meeting = try Self.meeting(), file = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(9 * Self.piece)), next = try meeting.coachFiles.file(2, .coachVideo, HandOverSamples.content(5))
        meeting.coach(.file(.give(file)))
        meeting.coach(.file(.give(next)))
        meeting.connect()
        meeting.deliver(most: 16)
        meeting.phone(.file(.replies(file.id, .noRoom)))
        meeting.deliver()
        #expect(meeting.fileReplies == [file.id: .noRoom, next.id: .saved])
        // A word about it that comes late does nothing.
        #expect(meeting.phone(.file(.wrote(file.id, upTo: 9 * Self.piece))).isEmpty && meeting.phone(.file(.hashed(file.id, file.hash))).isEmpty)
    }

    /// Only the other device's silence counts, and never this app's own work.
    @Test func silenceEndsIt() throws {
        let content = HandOverSamples.content(2 * Self.piece)
        let quiet = try Self.meeting(), file = try quiet.coachFiles.file(1, .coachVideo, content)
        quiet.phoneFiles.answersByItself = false
        quiet.coach(.file(.give(file)))
        quiet.connect()
        quiet.deliver()
        quiet.now += .seconds(59)
        quiet.phone(.timePassed)
        quiet.coach(.timePassed)
        #expect(quiet.coachStage == .connected(phone: quiet.keys.phoneKey, allHandedOver: false))
        quiet.now += .seconds(1)
        // The phone's app is the slow one, so the phone doesn't give up on the coach.
        quiet.phone(.timePassed)
        #expect(quiet.phoneStage == .connected(everythingIsHere: false))
        quiet.coach(.timePassed)
        #expect(quiet.coachStage == .ended(.noAnswer, by: .thisDevice))

        let stuck = try Self.meeting()
        stuck.coachFiles.answersByItself = false
        stuck.coach(.file(.give(file)))
        stuck.connect()
        stuck.deliver()
        stuck.now += .seconds(60)
        stuck.coach(.timePassed)
        #expect(stuck.coachStage == .connected(phone: stuck.keys.phoneKey, allHandedOver: false))
        stuck.phone(.timePassed)
        #expect(stuck.phoneStage == .ended(.noAnswer, by: .thisDevice))
    }

    @Test func aFileOfAnotherKindOrTooManyArentTaken() throws {
        let meeting = try Self.meeting()
        meeting.coach(.file(.give(try HandOverSamples.file(1, .checkIn, Data([1])))))
        meeting.phone(.file(.give(try HandOverSamples.file(1, .clip, Data([1])))))
        #expect(meeting.coachUnansweredFiles.isEmpty && meeting.phoneUnansweredFiles.isEmpty)
        for number: UInt8 in 0..<101 { meeting.coach(.file(.give(try HandOverSamples.file(number, .clip, Data([number]))))) }
        #expect(meeting.coachUnansweredFiles.count == 100)
        meeting.coach(.cancel)
        meeting.coach(.file(.give(try HandOverSamples.file(200, .clip, Data([1])))))
        #expect(meeting.coachUnansweredFiles.count == 100)
    }

    // MARK: The trainee's id, and who the coach is

    @Test func theTraineesIDIsToldUntilItIsSaved() throws {
        let keys = HandOverMeeting.Keys(), first = try Self.meeting(keys)
        first.saves = nil
        first.connect()
        first.deliver()
        // The standing first: without it there is no coach to save an id with.
        #expect(first.addresses.isEmpty)
        first.phone(.kept(try HandOverSamples.standing()))
        first.deliver()
        #expect(first.addresses == [HandOverMeeting.address] && first.knownAddresses.isEmpty)
        // It wasn't saved. A phone paired by an earlier version is where this one is now.
        let next = try Self.meeting(keys, saved: HandOverSamples.standing())
        next.connect()
        next.deliver()
        #expect(next.addresses == [HandOverMeeting.address] && next.knownAddresses == [HandOverMeeting.address])
        let last = HandOverMeeting(keys, standing: try HandOverSamples.standing(), device: try HandOverSamples.device(0xD1), saved: try HandOverSamples.standing(), address: HandOverMeeting.address)
        last.connect()
        last.deliver()
        #expect(last.addresses.isEmpty && last.knownAddresses == [HandOverMeeting.address])
    }

    @Test func aSecondIDOrAWrongAnswerEndsIt() throws {
        let meeting = try Self.meeting()
        meeting.connect()
        meeting.deliver()
        meeting.phone(.received(CoachHandOverMessage.address(HandOverMeeting.address).bytes, over: meeting.line))
        #expect(meeting.phoneStage == .ended(.outOfTurn, by: .thisDevice))
        for id in [HandOverMeeting.address, HandOverSamples.id(7)] {
            let other = try Self.meeting()
            other.connect()
            other.deliver()
            other.coach(.received(PhoneHandOverMessage.hasAddress(id).bytes, over: other.line))
            #expect(other.coachStage == .ended(.outOfTurn, by: .thisDevice))
        }
    }

    /// While the trainee says whether this is the coach they know, no file moves and no id is saved. After yes everything goes on by itself.
    @Test func nothingMovesUntilItIsSureWhoTheCoachIs() throws {
        let sam = HandOverSamples.id(0xC0), meeting = HandOverMeeting(standing: try HandOverSamples.standing(), device: try HandOverSamples.device(0xD1), otherCoaches: [sam])
        let video = try meeting.coachFiles.file(1, .coachVideo, HandOverSamples.content(400)), checkIn = try meeting.phoneFiles.file(2, .checkIn, HandOverSamples.content(300))
        meeting.coach(.file(.give(video)))
        meeting.phone(.file(.give(checkIn)))
        meeting.connect()
        meeting.deliver()
        #expect(meeting.asked == [sam] && meeting.phoneFiles.asked.isEmpty && meeting.addresses.isEmpty && meeting.coachFiles.asked.isEmpty)
        // They take their time.
        meeting.now += .seconds(600)
        meeting.coach(.timePassed)
        meeting.phone(.timePassed)
        #expect(meeting.coachStage == .phoneAsks(phone: meeting.keys.phoneKey))
        meeting.phone(.isSameCoach(sam))
        meeting.deliver()
        #expect(meeting.phoneFiles.taken.count == 1 && meeting.coachFiles.taken.count == 1 && meeting.knownAddresses == [HandOverMeeting.address])
        #expect(meeting.phoneStage == .connected(everythingIsHere: true))
    }
}
