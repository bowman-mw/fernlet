import Foundation

/// The files that come to one device, one at a time. The rules alone: the app writes them.
///
/// Every byte has its place. A piece that isn't the very next one, or not as long as it has to be, ends the hand-over, so nothing that is
/// repeated, left out or moved ever reaches the disk.
struct FileReceiver {
    /// What is still to be done about it.
    private enum Step {
        /// The app hasn't said yet how much of it is here.
        case looking
        case coming
        /// All of it is here, and the app works out its hash.
        case checking
        /// It is the right file, and the app saves it.
        case saving
    }

    /// The file that comes.
    private struct UnderWay {
        let file: HandOverFile
        var step = Step.looking
        /// What was here at first, what came, and what the app has saved of it.
        var start = 0, came = 0, saved = 0
        /// Runs while the other device has something to send and nothing of it waits here.
        var clock: Countdown?
    }

    private var underWay: UnderWay?
    /// What was said over this connection about each file that came, and how often one was offered.
    private var said: [UUID: HandOverFileReply?] = [:]
    private var offers = 0
    /// The one that was refused while its pieces were on their way, and how many of them may still come.
    private var strays: (id: UUID, left: Int)?

    var isIdle: Bool { underWay == nil }
    var progress: HandOverFileProgress? { underWay.map { HandOverFileProgress(file: $0.file, bytes: $0.saved) } }

    /// The connection went. What is on disk stays there, and the app is asked about it when the file is offered again.
    mutating func drop() { (underWay, said, offers, strays) = (nil, [:], 0, nil) }

    mutating func isInTime(at now: ContinuousClock.Instant) -> Bool { underWay?.clock?.isGood(at: now) ?? true }

    // MARK: What the other device says

    mutating func hear(_ word: FileWord, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [FileStep] {
        switch word {
        case .offers(let file): try hearsOffer(file)
        case .piece(let bytes, let id, let offset): try hearsPiece(bytes, of: id, at: offset)
        case .takesBack(let id): try hearsTakenBack(id)
        case .wants, .got, .replies: throw .outOfTurn
        }
    }

    /// One at a time, and each once, except one whose answer allows for another try.
    private mutating func hearsOffer(_ file: HandOverFile) throws(HandOverEnding) -> [FileStep] {
        guard underWay == nil, offers < FileLane.mostOffers, said[file.id].map({ $0?.canBeTriedAgain ?? false }) ?? true else { throw .outOfTurn }
        offers += 1
        said[file.id] = .some(nil)
        strays = nil
        underWay = UnderWay(file: file)
        return [.app(.look(file))]
    }

    private mutating func hearsPiece(_ bytes: Data, of id: UUID, at offset: Int) throws(HandOverEnding) -> [FileStep] {
        if let strays, strays.id == id, underWay == nil {
            guard strays.left > 0 else { throw .outOfTurn }
            self.strays?.left -= 1
            return []
        }
        guard var coming = underWay, coming.file.id == id, coming.step == .coming, offset == coming.came else { throw .outOfTurn }
        guard bytes.count == coming.file.pieceLength(at: offset), offset - coming.saved < FileLane.mostAtOnce * HandOverFile.pieceBytes else { throw .outOfTurn }
        coming.came += bytes.count
        coming.clock = nil
        underWay = coming
        return [.app(.write(bytes, to: coming.file, at: offset))]
    }

    /// It may cross with the answer to the file.
    private mutating func hearsTakenBack(_ id: UUID) throws(HandOverEnding) -> [FileStep] {
        guard let coming = underWay, coming.file.id == id else {
            guard said[id] != nil else { throw .outOfTurn }
            return []
        }
        said[id] = .takenBack
        underWay = nil
        return [.app(.takenBack(coming.file))]
    }

    // MARK: What the app says

    mutating func has(_ id: UUID, _ bytes: Int, _ now: ContinuousClock.Instant) -> [FileStep] {
        guard var coming = underWay, coming.file.id == id, coming.step == .looking else { return [] }
        // More than there can be is something else, and worth nothing.
        let start = (0...coming.file.bytes).contains(bytes) ? bytes : 0
        (coming.step, coming.start, coming.came, coming.saved) = (.coming, start, start, start)
        underWay = coming
        return [.say(.wants(id, from: start))] + goOn(now)
    }

    mutating func wrote(_ id: UUID, _ offset: Int, _ now: ContinuousClock.Instant) -> [FileStep] {
        guard var coming = underWay, coming.file.id == id, coming.step == .coming, offset > coming.saved, offset <= coming.came,
              offset == coming.file.bytes || (offset - coming.start).isMultiple(of: HandOverFile.pieceBytes) else { return [] }
        coming.saved = offset
        underWay = coming
        return [.say(.got(id, upTo: offset))] + goOn(now)
    }

    /// Whatever the other device said of the file, only its hash decides whether this is it.
    mutating func hashed(_ id: UUID, _ hash: Data) -> [FileStep] {
        guard var coming = underWay, coming.file.id == id, coming.step == .checking else { return [] }
        guard hash == coming.file.hash else { return [.app(.discard(coming.file))] + end(id, .damaged) }
        coming.step = .saving
        underWay = coming
        return [.app(.take(coming.file))]
    }

    mutating func replies(_ id: UUID, _ reply: HandOverFileReply) -> [FileStep] {
        guard underWay?.file.id == id, reply != .takenBack else { return [] }
        return end(id, reply)
    }

    /// Checks the file once all of it is saved. Until then the other device's time runs, unless something of it still waits here.
    private mutating func goOn(_ now: ContinuousClock.Instant) -> [FileStep] {
        guard var coming = underWay else { return [] }
        let isWhole = coming.saved == coming.file.bytes
        if isWhole { coming.step = .checking }
        coming.clock = isWhole || coming.saved < coming.came ? nil : Countdown(HandOverWait.reply, from: now)
        underWay = coming
        return isWhole ? [.app(.check(coming.file))] : []
    }

    private mutating func end(_ id: UUID, _ reply: HandOverFileReply) -> [FileStep] {
        if let coming = underWay, coming.step == .coming { strays = (id, FileLane.mostAtOnce) }
        underWay = nil
        said[id] = reply
        return [.say(.replies(id, reply))]
    }
}
