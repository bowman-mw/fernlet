import CryptoKit
import Foundation

/// A check-in as one file, the same whether it is handed over in person or sent as an attachment.
///
/// Anyone can read what kind of file it is, its version, a checksum, and its size, which is rounded up so that it says little. Nothing else: not whose it
/// is, which coach it is for, or how much was sent.
///
///     [0x46 0x43 0x4B 0x49 "FCKI"] [version: 2 bytes] [SHA-256 of everything after it: 32] [the lock's own key: 1,120] [the locked part]
///
/// The locked part, which only one of the coach's receiving keys opens:
///
///     [the phone's public key: 32] [its signature: 64] [the check-in's id: 16] [document length: 4] [the document] [photos: 1] [zeros]
///
/// The signature is over the id, the hash of the receiving key it was made for, the document and the photos. So a coach who got a check-in can't pass it
/// on to another as if it were sent to them, and nothing in it can be changed.
public enum CheckInFile {
    /// Of the file and of the document in it.
    public static let version = 1
    /// A file has a multiple of this.
    public static let step = 256 * 1_024
    /// The largest file. A check-in without photos has at most 768 KiB. The rest is room for the three photos that a later version of the apps will send.
    public static let mostBytes = 32 * 1_024 * 1_024

    static let start: [UInt8] = [0x46, 0x43, 0x4B, 0x49]
    private static let lock = HPKE.Ciphersuite.XWingMLKEM768X25519_SHA256_AES_GCM_256
    private static let lockKeyLength = 1_120, tagLength = 16
    /// The start and the version, which stay as they are in every version, and then the checksum.
    private static let fixedLength = start.count + 2, headLength = fixedLength + WireLength.hash

    /// Why none could be made.
    public enum NotMade: Error, Equatable, Sendable {
        /// A part that isn't switched on, or something beyond ``CheckInLimits``.
        case notValid
        /// Each part is within its limit, and all of it together is more than ``CheckInLimits/documentBytes``. Fewer days make it fit.
        case tooLarge
        case couldNotSign
        case couldNotLock
    }

    /// Why a file didn't open. It holds nothing of what the file says.
    public enum Unopened: Error, Hashable, CaseIterable, Sendable {
        /// It isn't a check-in at all.
        case notACheckIn
        /// A newer Fernlet made it, or it says that it has photos. Nobody has proved whose it is.
        case needsUpdate
        /// It isn't whole, or was changed on the way. It has to be sent again.
        case damaged
        /// It is whole, and this device has no receiving key yet. It may open later.
        case noKeyHere
        /// It is whole, there are keys here, and it was made for another: an earlier one that is gone, or another coach's.
        case otherKey
        /// It opened, and isn't laid out as one, isn't signed by the key it names, or was made for another key than the one that opened it.
        case notGenuine
        /// It is signed by the key it names, and what is in it can't be read.
        case unreadable
    }

    /// A check-in that opened.
    public struct Opened: Equatable, Sendable {
        /// New for every check-in. The same id from the same ``sender`` again is the same check-in: it is kept once.
        public let id: UUID
        /// The public key of the phone that signed it, ``PairedPhone/key``. **Any phone can sign one.** The app looks this up among the phones it paired, and only
        /// that says whose check-in it is. One that came in person has to be from the very phone that handed it over.
        public let sender: Data
        public let checkIn: CheckIn
        /// Which of the keys opened it.
        public let receivingKey: ReceivingKey
    }

    // MARK: Making one

    /// - Parameters:
    ///   - id: New for this check-in, and the same when the same one is sent again.
    ///   - key: The key this phone has for that coach.
    ///   - receivingKey: From ``AcceptedKey/current(for:_:)``.
    public static func make(_ checkIn: CheckIn, id: UUID, signedBy key: PhoneLastingKey, for receivingKey: ReceivingKey) throws(NotMade) -> Data {
        guard let document = checkIn.document() else { throw checkIn.isGood ? .tooLarge : .notValid }
        return try make(document, id: id, photos: Data([0]), signedBy: key, for: receivingKey, step: step)
    }

    /// - Parameter step: Another one only in tests, whose saved samples would be large otherwise.
    static func make(_ document: Data, id: UUID, photos: Data, signedBy key: PhoneLastingKey, for receivingKey: ReceivingKey, step: Int) throws(NotMade) -> Data {
        let signature: Data
        do throws(PairingEnding) { signature = try key.own.sign(text(id, for: receivingKey, document, photos)) } catch { throw .couldNotSign }
        var inside = key.own.publicHalf.bytes + signature + id.wireBytes + WireBytes.number(document.count, in: 4) + document + photos
        let around = headLength + lockKeyLength + tagLength
        let whole = (around + inside.count + step - 1) / step * step
        guard whole <= mostBytes else { throw .notValid }
        inside.append(Data(count: whole - around - inside.count))
        let fixed = Data(start) + WireBytes.number(version, in: 2)
        do {
            let theirs = try XWingMLKEM768X25519.PublicKey(rawRepresentation: receivingKey.bytes)
            var lock = try HPKE.Sender(recipientKey: theirs, ciphersuite: lock, info: PairingText(.checkInLock, version: version).bytes)
            let locked = try lock.encapsulatedKey + lock.seal(inside, authenticating: fixed)
            return fixed + Data(SHA256.hash(data: locked)) + locked
        } catch { throw .couldNotLock }
    }

    private static func text(_ id: UUID, for receivingKey: ReceivingKey, _ document: Data, _ photos: Data) -> PairingText {
        PairingText(.checkIn, version: version).adding(id.wireBytes, receivingKey.hash, document, photos)
    }

    // MARK: Opening one

    /// Opens a file with any of the coach's receiving keys, the earlier ones among them.
    ///
    /// The checks go in one order, so that each file gets the most useful answer. Look at the file's size before it is in memory: one of more than ``mostBytes``
    /// isn't a check-in.
    public static func open(_ file: Data, with keys: [ReceivingPrivateKey]) throws(Unopened) -> Opened { try open(file, with: keys, step: step) }

    static func open(_ file: Data, with keys: [ReceivingPrivateKey], step: Int) throws(Unopened) -> Opened {
        let locked = try wholePart(of: file, step: step)
        guard !keys.isEmpty else { throw .noKeyHere }
        let fixed = Data(file.prefix(fixedLength)), info = PairingText(.checkInLock, version: version).bytes
        for key in keys {
            guard var lock = try? HPKE.Recipient(privateKey: key.own, ciphersuite: lock, info: info, encapsulatedKey: Data(locked.prefix(lockKeyLength))),
                  let inside = try? lock.open(Data(locked.dropFirst(lockKeyLength)), authenticating: fixed) else { continue }
            return try read(inside, openedBy: key.publicHalf)
        }
        throw .otherKey
    }

    /// Everything after the checksum, if the file is a check-in of this version and whole.
    private static func wholePart(of file: Data, step: Int) throws(Unopened) -> Data {
        guard file.count >= fixedLength, file.count <= mostBytes, file.prefix(start.count) == Data(start) else { throw .notACheckIn }
        let theirs = file.dropFirst(start.count).prefix(2).reduce(0) { $0 << 8 | Int($1) }
        guard theirs > 0 else { throw .notACheckIn }
        guard theirs == version else { throw .needsUpdate }
        let locked = Data(file.dropFirst(headLength))
        guard file.count.isMultiple(of: step), locked.count > lockKeyLength + tagLength,
              Data(SHA256.hash(data: locked)) == file.dropFirst(fixedLength).prefix(WireLength.hash) else { throw .damaged }
        return locked
    }

    private static func read(_ inside: Data, openedBy key: ReceivingKey) throws(Unopened) -> Opened {
        var reader = WireReader(inside)
        let sender: Data, signature: Data, id: UUID, document: Data, photos: Int, zeros: Data
        do throws(WireFailure) {
            (sender, signature, id) = (try reader.take(WireLength.key), try reader.take(WireLength.signature), try reader.id())
            document = try reader.take(try reader.number(in: 4))
            photos = try reader.number(in: 1)
            zeros = try reader.take(reader.left)
        } catch { throw .notGenuine }
        // How the photos are written isn't settled, so nothing after their number is looked at, the signature among it.
        guard photos == 0 else { throw .needsUpdate }
        guard let signer = PublicHalf(sender), signer.bytes == sender, signer.signed(text(id, for: key, document, Data([0])), by: signature) else { throw .notGenuine }
        guard zeros.allSatisfy({ $0 == 0 }), let checkIn = CheckIn(document: document) else { throw .unreadable }
        return Opened(id: id, sender: sender, checkIn: checkIn, receivingKey: key)
    }
}
