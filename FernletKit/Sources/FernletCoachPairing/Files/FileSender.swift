import Foundation

/// The files one device sends, one at a time. The rules alone: it neither reads a file nor knows of a connection.
struct FileSender {
    /// The file that is going.
    private struct UnderWay {
        let file: HandOverFile
        /// The other device has said how much it has. Until then nothing goes.
        var isWanted = false
        /// What the other device had at first, what it has saved, what was sent, and up to where the app was asked to read.
        var start = 0, saved = 0, sent = 0, asked = 0
        /// Runs while the other device has something to say.
        var clock: Countdown?
    }

    private let kinds: Set<HandOverFile.Kind>
    private(set) var files: [HandOverFile] = []
    /// What became of each, over every connection.
    private(set) var replies: [UUID: HandOverFileReply] = [:]
    private var underWay: UnderWay?
    /// Offered over this connection, and taken back over it: a word about one of those may have crossed.
    private var offered: Set<UUID> = [], tookBack: Set<UUID> = []
    /// How often one was offered over this connection.
    private var offers = 0
    /// Came out damaged once, and is offered once more.
    private var secondTries: Set<UUID> = []

    init(kinds: Set<HandOverFile.Kind>) { self.kinds = kinds }

    /// Nothing is going, and nothing waits to go over this connection.
    var isIdle: Bool { underWay == nil && next == nil }
    var isGoing: Bool { underWay != nil }
    var unanswered: [HandOverFile] { files.filter { replies[$0.id] == nil } }
    var progress: HandOverFileProgress? { underWay.map { HandOverFileProgress(file: $0.file, bytes: $0.saved) } }

    private var next: HandOverFile? { unanswered.first { !offered.contains($0.id) } }

    /// One that this device doesn't send, or that is one too many, comes back at once.
    mutating func give(_ file: HandOverFile) -> [FileStep] {
        guard kinds.contains(file.kind) else { return [.app(.answered(file, .takenBack))] }
        if replies[file.id]?.canBeTriedAgain ?? false {
            files.removeAll { $0.id == file.id }
            replies[file.id] = nil
            offered.remove(file.id)
            secondTries.remove(file.id)
        }
        guard !files.contains(where: { $0.id == file.id }) else { return [] }
        guard files.count < FileLane.mostFiles else { return [.app(.answered(file, .takenBack))] }
        files.append(file)
        return []
    }

    /// Offers the next file, if none is going. After more offers than the other device listens to, what is left comes back to the app.
    mutating func goOn(_ now: ContinuousClock.Instant) -> [FileStep] {
        guard underWay == nil, let next else { return [] }
        guard offers < FileLane.mostOffers else {
            let left = unanswered.filter { !offered.contains($0.id) }
            for file in left { replies[file.id] = .takenBack }
            return left.map { .app(.answered($0, .takenBack)) }
        }
        offers += 1
        offered.insert(next.id)
        underWay = UnderWay(file: next, clock: Countdown(HandOverWait.reply, from: now))
        return [.say(.offers(next))]
    }

    /// The connection went. Everything without an answer is offered again over the next one.
    mutating func drop() { (underWay, offered, tookBack, offers) = (nil, [], [], 0) }

    /// Looks at the clock. False once the other device has been silent for too long.
    mutating func isInTime(at now: ContinuousClock.Instant) -> Bool { underWay?.clock?.isGood(at: now) ?? true }

    /// Starts the waiting again, after a time in which the other device had a reason to be silent.
    mutating func waitAgain(from now: ContinuousClock.Instant) {
        if underWay?.clock != nil { underWay?.clock = Countdown(HandOverWait.reply, from: now) }
    }

    // MARK: What the app says

    /// What was read goes out if it is what was asked for, in the right length. Anything else means that the file isn't what it was.
    mutating func read(_ bytes: Data, of id: UUID, from offset: Int, _ now: ContinuousClock.Instant) -> [FileStep] {
        guard var going = underWay, going.file.id == id, going.asked > going.sent, offset == going.sent else { return [] }
        guard bytes.count == going.asked - going.sent else { return takeBack(id) }
        going.sent = going.asked
        if going.clock == nil { going.clock = Countdown(HandOverWait.reply, from: now) }
        underWay = going
        return [.say(.piece(Data(bytes), of: id, at: offset))] + ask()
    }

    mutating func takeBack(_ id: UUID) -> [FileStep] {
        guard let file = files.first(where: { $0.id == id }), replies[id] == nil else { return [] }
        replies[id] = .takenBack
        guard underWay?.file.id == id else { return [.app(.answered(file, .takenBack))] }
        underWay = nil
        tookBack.insert(id)
        return [.say(.takesBack(id)), .app(.answered(file, .takenBack))]
    }

    /// Asks for the next piece, one at a time, while there is room on the way.
    private mutating func ask() -> [FileStep] {
        guard var going = underWay, going.isWanted, going.asked == going.sent, going.sent < going.file.bytes else { return [] }
        guard going.sent - going.saved < FileLane.mostAtOnce * HandOverFile.pieceBytes else { return [] }
        let count = going.file.pieceLength(at: going.sent)
        going.asked = going.sent + count
        underWay = going
        return [.app(.read(going.file, from: going.sent, count: count))]
    }

    // MARK: What the other device says

    mutating func hear(_ word: FileWord, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [FileStep] {
        switch word {
        case .wants(let id, let offset): try hearsWanted(id, offset, now)
        case .got(let id, let offset): try hearsSaved(id, offset, now)
        case .replies(let id, let reply): try hearsReply(id, reply)
        case .offers, .piece, .takesBack: throw .outOfTurn
        }
    }

    private mutating func hearsWanted(_ id: UUID, _ offset: Int, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [FileStep] {
        guard !tookBack.contains(id) else { return [] }
        guard var going = underWay, going.file.id == id, !going.isWanted, offset <= going.file.bytes else { throw .outOfTurn }
        (going.isWanted, going.start, going.saved, going.sent, going.asked) = (true, offset, offset, offset, offset)
        // While this app reads the first piece it is not the other device's turn. With nothing left to send it is.
        going.clock = offset == going.file.bytes ? Countdown(HandOverWait.reply, from: now) : nil
        underWay = going
        return ask()
    }

    /// The other device can only have saved whole pieces that were sent, and says each once.
    private mutating func hearsSaved(_ id: UUID, _ offset: Int, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [FileStep] {
        guard !tookBack.contains(id) else { return [] }
        guard var going = underWay, going.file.id == id, going.isWanted, offset > going.saved, offset <= going.sent,
              offset == going.file.bytes || (offset - going.start).isMultiple(of: HandOverFile.pieceBytes) else { throw .outOfTurn }
        going.saved = offset
        let isWaiting = going.saved < going.sent || going.saved == going.file.bytes
        going.clock = isWaiting ? Countdown(HandOverWait.reply, from: now) : nil
        underWay = going
        return ask()
    }

    private mutating func hearsReply(_ id: UUID, _ reply: HandOverFileReply) throws(HandOverEnding) -> [FileStep] {
        guard !tookBack.contains(id) else { return [] }
        guard let file = underWay?.file, file.id == id, reply != .takenBack else { throw .outOfTurn }
        underWay = nil
        if reply == .damaged, secondTries.insert(id).inserted {
            offered.remove(id)
            return []
        }
        replies[id] = reply
        return [.app(.answered(file, reply))]
    }
}
