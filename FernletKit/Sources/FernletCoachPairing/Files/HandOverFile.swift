import CryptoKit
import Foundation

/// A file on its way in a hand-over, by what it is and not by what it is called. It goes in pieces, and goes on where it stopped: after a lost
/// connection, after the app was closed, or at the next meeting.
///
/// Two offers are of the same file only if all of this is the same. The same id with another hash is another file, and what is there of the
/// first is of no use for it.
public struct HandOverFile: Hashable, Sendable {
    /// What it is. **A number here is never changed or used again.**
    public enum Kind: UInt8, CaseIterable, Sendable {
        /// The coach's own video of an exercise. Coach to phone.
        case coachVideo = 0x56
        /// A clip of the trainee, for the copy that is theirs. Coach to phone, after the ``HandOverItem/Kind/copy`` that names it.
        case clip = 0x43
        /// A ``CheckInFile``. Phone to coach.
        case checkIn = 0x49

        /// The largest file of this kind.
        ///
        /// A coach's video is at most 60 seconds at 4 Mbit/s and 128 kbit/s of sound, 31 MB, and a clip at most 30 seconds at 12 Mbit/s, 46 MB.
        /// Each has about twice that, because an encoder only aims at its rate.
        public var mostBytes: Int {
            switch self {
            case .coachVideo: 64 * 1_024 * 1_024
            case .clip: 96 * 1_024 * 1_024
            case .checkIn: CheckInFile.mostBytes
            }
        }
    }

    /// What one piece has, unless it is the last of its file.
    public static let pieceBytes = 192 * 1_024

    /// The id of what is inside: of the video, the clip or the check-in.
    public let id: UUID
    public let kind: Kind
    public let bytes: Int
    /// The SHA-256 of the whole file, 32 bytes.
    public let hash: Data

    /// Nil when the file is empty, too large for its kind, or the hash isn't one.
    public init?(id: UUID, kind: Kind, bytes: Int, hash: Data) {
        guard (1...kind.mostBytes).contains(bytes), hash.count == WireLength.hash else { return nil }
        (self.id, self.kind, self.bytes, self.hash) = (id, kind, bytes, Data(hash))
    }

    /// How long the piece is that starts at `offset`. Zero at the end.
    func pieceLength(at offset: Int) -> Int { max(0, min(Self.pieceBytes, bytes - offset)) }
}

/// Works out ``HandOverFile/hash`` a part at a time, so that no file has to be in memory whole.
public struct HandOverFileHash: Sendable {
    private var sum = SHA256()

    public init() {}

    public mutating func add(_ part: Data) { sum.update(data: part) }

    /// The hash of everything added.
    public var value: Data { Data(sum.finalize()) }
}

/// What became of a file on the device it was for.
public enum HandOverFileReply: Hashable, CaseIterable, Sendable {
    case saved
    case alreadyHad
    /// Nobody asked for it here, or the person said no to it.
    case notWanted
    /// The trainee switched off getting things from this coach.
    case receivingOff
    case noRoom
    case couldNotSave
    /// All of it came, and it isn't the file that was offered. The rules offer it once more by themselves, from the start.
    case damaged
    /// None of the keys there opens it.
    case cannotOpen
    /// It was made for a newer app.
    case needsUpdate
    /// It says that it is from somebody else than the phone it came from.
    case notGenuine
    /// The coach's device doesn't have the key that opens check-ins yet: iCloud Keychain hasn't brought it. Said at once, before any of it comes.
    case noKeyYet
    /// The device that has it took it back or couldn't read it, doesn't send this kind, or was given too many files, or one after "Finish". Never said by the other device.
    case takenBack

    /// Whether the same file may go once more in the same meeting, when it is given again: what was in the way can be gone.
    public var canBeTriedAgain: Bool { [.damaged, .noRoom, .couldNotSave, .noKeyYet].contains(self) }
}

/// How far a file has come.
public struct HandOverFileProgress: Equatable, Sendable {
    public let file: HandOverFile
    /// What the receiving device has safely.
    public let bytes: Int
}

/// What happens with files on one device. A sending app uses the first three and a receiving app the rest.
///
/// The app answers the actions for one file in the order they came. An answer that no longer matters does nothing.
public enum HandOverFileEvent: Sendable {
    /// One more file to send. An id that was given before is given once, unless its answer ``HandOverFileReply/canBeTriedAgain``.
    case give(HandOverFile)
    /// The answer to ``HandOverFileAction/read(_:from:count:)``: exactly as many bytes as it asked for.
    case read(Data, of: UUID, from: Int)
    /// This file goes no further: it can't be read, or it isn't to be sent after all.
    case takeBack(UUID)

    /// The answer to ``HandOverFileAction/look(_:)``: so many bytes of this very file are here, counted from its start. Zero for a new one.
    case has(UUID, bytes: Int)
    /// The answer to ``HandOverFileAction/write(_:to:at:)``: all of that piece is safely on disk, up to here.
    case wrote(UUID, upTo: Int)
    /// The answer to ``HandOverFileAction/check(_:)``.
    case hashed(UUID, Data)
    /// What became of the file. It ends it here, whenever it is said.
    case replies(UUID, HandOverFileReply)
}

/// What an app has to do for files, in this order.
public enum HandOverFileAction: Equatable, Sendable {
    /// Read this part. The app answers with ``HandOverFileEvent/read(_:of:from:)`` or ``HandOverFileEvent/takeBack(_:)``.
    case read(HandOverFile, from: Int, count: Int)
    /// What the other device says became of it.
    case answered(HandOverFile, HandOverFileReply)

    /// The other device has this file. The app answers with ``HandOverFileEvent/has(_:bytes:)``, or with a ``HandOverFileEvent/replies(_:_:)`` if it
    /// has it already or doesn't want it. Asked again after a lost connection.
    case look(HandOverFile)
    /// Put this at `offset`, which is where the last part ended, and cut off what is behind it. The app answers with
    /// ``HandOverFileEvent/wrote(_:upTo:)`` or a ``HandOverFileEvent/replies(_:_:)``.
    case write(Data, to: HandOverFile, at: Int)
    /// All of it is here. Read it back from the disk and work out its hash with ``HandOverFileHash``. The app answers with
    /// ``HandOverFileEvent/hashed(_:_:)``.
    case check(HandOverFile)
    /// It is the file that was offered. Only now may the app open it, and it answers with a ``HandOverFileEvent/replies(_:_:)``.
    case take(HandOverFile)
    /// It isn't the file that was offered. Delete what is here of it.
    case discard(HandOverFile)
    /// The other device took it back. What is here of it is of no use.
    case takenBack(HandOverFile)
}
