/// Gives each event and each word about files to the one it is for: the files this device sends, or those that come.
enum FileDesk {
    static func take(_ event: HandOverFileEvent, _ sender: inout FileSender, _ receiver: inout FileReceiver, _ now: ContinuousClock.Instant) -> [FileStep] {
        switch event {
        case .give(let file): return sender.give(file)
        case .read(let bytes, let id, let offset): return sender.read(bytes, of: id, from: offset, now)
        case .takeBack(let id): return sender.takeBack(id)
        case .has(let id, let bytes): return receiver.has(id, bytes, now)
        case .wrote(let id, let offset): return receiver.wrote(id, offset, now)
        case .hashed(let id, let hash): return receiver.hashed(id, hash)
        case .replies(let id, let reply): return receiver.replies(id, reply)
        }
    }

    static func hear(_ word: FileWord, _ sender: inout FileSender, _ receiver: inout FileReceiver, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [FileStep] {
        switch word {
        case .offers, .piece, .takesBack: try receiver.hear(word, now)
        case .wants, .got, .replies: try sender.hear(word, now)
        }
    }
}
