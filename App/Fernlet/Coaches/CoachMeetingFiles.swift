import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation
import Synchronization

/// A video or a clip that comes over in this meeting, or that was offered and is here already.
struct CoachMeetingFile: Identifiable, Equatable, CoachUnprinted {
    let file: HandOverFile
    /// What a video shows. Empty for a clip.
    let exercises: [CoachVideoExercise]
    /// How much of it is safely on this phone.
    fileprivate(set) var here = 0
    /// What became of it. Nil while it comes, and when it was cut off.
    fileprivate(set) var reply: HandOverFileReply?

    var id: UUID { file.id }
    var isVideo: Bool { file.kind == .coachVideo }
    var isSaved: Bool { reply == .saved || reply == .alreadyHad }
}

/// The check-in this phone gives the coach in this meeting. What is in it isn't here.
struct CoachMeetingCheckIn: Identifiable, Equatable, CoachUnprinted {
    /// The check-in's own id.
    let id: UUID
    let bytes: Int
    /// How much of it the coach's device has safely.
    fileprivate(set) var sent = 0
    /// What the coach's device said. Nil until then.
    fileprivate(set) var reply: HandOverFileReply?
}

/// The files of one meeting, in both directions.
///
/// What the hand-over's rules ask for on the disk is done here strictly one after the other, away from the main actor, and the answer goes back
/// to the rules. Before each step it looks whether there may still be a meeting. After ``stop()`` nothing is begun any more. What is on the disk
/// stays there when the connection goes, so that a file goes on where it stopped.
///
/// A check-in goes the other way. Its bytes are only in memory, until the coach's device has answered or the connection is over for good.
@MainActor
@Observable
final class CoachMeetingFiles {
    /// Where an answer to the rules goes.
    typealias Answer = @MainActor (HandOverFileEvent) -> Void

    /// Something to do on the disk.
    private enum Job {
        case tidy
        case file(HandOverFileAction, coach: UUID?, Answer)
    }

    /// What the disk says about a file that is offered.
    nonisolated private enum Found: Sendable { case all, noRoom(here: Int), part(Int) }

    /// Whether the disk may still be written to. It is asked away from the main actor too.
    nonisolated private final class Gate: Sendable {
        private let open = Mutex(true)
        var isOpen: Bool { open.withLock { $0 } }
        func close() { open.withLock { $0 = false } }
    }

    /// Far more than the rules ever let wait, and than a meeting has.
    private static let mostWaiting = 256, mostJobs = 1_000_000

    /// The files that came or are coming, in the order they were offered first. One that nobody here wants isn't among them.
    private(set) var files: [CoachMeetingFile] = []
    /// The check-in that goes, or went last. Nil again when the meeting ended before there was an answer.
    private(set) var checkIn: CoachMeetingCheckIn?

    @ObservationIgnored private var checkInBytes: Data?
    /// Check-ins with an answer that is the last word. The rules take each once.
    @ObservationIgnored private var settledCheckIns: Set<UUID> = []
    @ObservationIgnored private var jobs: [Job] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    /// Changes when everything that is under way counts for nothing any more.
    @ObservationIgnored private var round = 0
    /// What the plans on this phone name, for as long as one connection lasts.
    @ObservationIgnored private var planned: (coach: UUID, videos: CoachVideoExercises)?
    @ObservationIgnored private let gate = Gate()
    @ObservationIgnored private let store: FernletStore
    @ObservationIgnored private let arrivals: CoachMeetingArrivals

    init(store: FernletStore, arrivals: CoachMeetingArrivals) { (self.store, self.arrivals) = (store, arrivals) }

    isolated deinit { worker?.cancel() }

    /// The coach's videos, without the clips.
    var videos: [CoachMeetingFile] { files.filter(\.isVideo) }

    // MARK: The meeting

    /// Lets go of what is left from long ago, once, before anything comes.
    func begin() { queue(.tidy) }

    /// A connection is there: what the plans name is looked up again.
    func connected() { planned = nil }

    /// Something for the disk that the rules ask for.
    ///
    /// - Parameters:
    ///   - coach: The coach's own id. Nil when it isn't saved here, and then nothing is taken.
    ///   - answer: Is called on the main actor, unless the meeting or the attempt is over by then.
    func perform(_ action: HandOverFileAction, from coach: UUID?, answer: @escaping Answer) { queue(.file(action, coach: coach, answer)) }

    /// The attempt is over: what still waits isn't done.
    func endAttempt() {
        round += 1
        (jobs, planned, settledCheckIns) = ([], nil, [])
        letGoOfCheckIn()
    }

    /// The connection is over for good.
    func letGoOfCheckIn() {
        checkInBytes = nil
        if checkIn?.reply == nil { checkIn = nil }
    }

    /// Forgets the rows. What is on the disk stays there.
    func forget() { (files, checkIn) = ([], nil) }

    /// Ends it for good. What is being written at this moment is the last.
    func stop() {
        gate.close()
        endAttempt()
        forget()
    }

    /// Waits until nothing is left to do, for tests and test scenes.
    func settle() async {
        for _ in 0..<Self.mostWaiting {
            guard let worker else { return }
            await worker.value
        }
    }

    // MARK: The queue

    private func queue(_ job: Job) {
        guard gate.isOpen, jobs.count < Self.mostWaiting else { return }
        jobs.append(job)
        guard worker == nil else { return }
        worker = Task { [weak self] in await self?.work() }
    }

    private func work() async {
        for _ in 0..<Self.mostJobs {
            guard !jobs.isEmpty, mayGoOn else { break }
            switch jobs.removeFirst() {
            case .tidy:
                _ = await onDisk { vault, _ in try vault.tidy() }
                if mayGoOn { store.coachFiles.refresh() }
            case .file(let action, let coach, let answer):
                let now = round
                if let event = await event(for: action, from: coach), now == round { answer(event) }
            }
        }
        if !mayGoOn { jobs = [] }
        worker = nil
    }

    private var mayGoOn: Bool { gate.isOpen && CoachMeeting.isAllowed(store) }

    /// What `work` gives, or why it couldn't. Nil once nothing may go on, or when what it was for is over.
    private func onDisk<T: Sendable>(_ work: @escaping @Sendable (CoachFileVault, Gate) throws -> T) async -> Result<T, CoachFileProblem>? {
        guard mayGoOn else { return nil }
        let now = round, result = await Self.away(store.coachFiles.vault, gate, work)
        return now == round && mayGoOn ? result : nil
    }

    @concurrent nonisolated private static func away<T: Sendable>(_ vault: CoachFileVault, _ gate: Gate, _ work: @Sendable (CoachFileVault, Gate) throws -> T) async
        -> Result<T, CoachFileProblem> {
        guard gate.isOpen else { return .failure(.gone) }
        do { return .success(try work(vault, gate)) } catch { return .failure(error as? CoachFileProblem ?? .unavailable) }
    }

    // MARK: A file that comes

    private func event(for action: HandOverFileAction, from coach: UUID?) async -> HandOverFileEvent? {
        if case .look(let file) = action { return await look(at: file, from: coach) }
        guard let coach else { return nil }
        switch action {
        case .write(let bytes, let file, let offset): return await write(bytes, to: file, at: offset, from: coach)
        case .check(let file): return await check(file, from: coach)
        case .take(let file): return await take(file, from: coach)
        case .discard(let file):
            await delete(file, from: coach)
            change(file) { ($0.here, $0.reply) = (0, .damaged) }
        case .takenBack(let file):
            await delete(file, from: coach)
            files.removeAll { $0.id == file.id }
        case .look, .read, .answered: break
        }
        return nil
    }

    private func look(at file: HandOverFile, from coach: UUID?) async -> HandOverFileEvent? {
        guard let coach, let isReceiving = isReceiving(from: coach) else { return end(file, .couldNotSave) }
        guard isReceiving else { return end(file, .receivingOff) }
        guard let exercises = exercises(for: file, from: coach) else {
            files.removeAll { $0.id == file.id }
            return .replies(file.id, .notWanted)
        }
        let found = await onDisk { vault, gate -> Found in
            guard let here = try vault.look(for: file, from: coach) else { return .all }
            guard here == file.bytes || vault.hasRoom(for: file.bytes - here) else { return .noRoom(here: here) }
            try vault.begin(file, from: coach) { gate.isOpen }
            return .part(here)
        }
        guard let found else { return nil }
        // Saved in this very meeting, the coach hears so.
        let wasSavedHere = files.contains { $0.file == file && $0.reply == .saved }
        show(CoachMeetingFile(file: file, exercises: exercises))
        switch found {
        case .success(.all):
            store.coachFiles.refresh()
            change(file) { $0.here = file.bytes }
            return end(file, wasSavedHere ? .saved : .alreadyHad)
        case .success(.noRoom(let here)):
            change(file) { $0.here = here }
            return end(file, .noRoom)
        case .success(.part(let here)):
            change(file) { $0.here = here }
            return .has(file.id, bytes: here)
        case .failure(let problem): return end(file, Self.reply(to: problem))
        }
    }

    /// After a piece that couldn't be written, those behind it have no place.
    private func write(_ bytes: Data, to file: HandOverFile, at offset: Int, from coach: UUID) async -> HandOverFileEvent? {
        guard isComing(file) else { return nil }
        switch await onDisk({ vault, _ in try vault.write(bytes, to: file, from: coach, at: offset) }) {
        case .success:
            let end = offset + bytes.count
            change(file) { $0.here = end }
            return .wrote(file.id, upTo: end)
        case .failure(let problem): return end(file, Self.reply(to: problem))
        case nil: return nil
        }
    }

    /// One that can't be opened isn't what was offered. The rules have it come again then.
    private func check(_ file: HandOverFile, from coach: UUID) async -> HandOverFileEvent? {
        guard isComing(file) else { return nil }
        switch await onDisk({ vault, _ in try vault.hash(of: file, from: coach) }) {
        case .success(let hash): return .hashed(file.id, hash)
        case .failure(.damaged): return .hashed(file.id, Data())
        case .failure(let problem): return end(file, Self.reply(to: problem))
        case nil: return nil
        }
    }

    private func take(_ file: HandOverFile, from coach: UUID) async -> HandOverFileEvent? {
        guard isComing(file) else { return nil }
        let result = await onDisk { vault, _ -> Bool in
            guard let entry = try vault.files().first(where: { $0.isOf(file, from: coach) && !$0.isSaved }) else { throw CoachFileProblem.gone }
            guard Self.isMovie(try vault.piece(of: entry, at: 0)) else {
                try vault.delete { $0.blob == entry.blob }
                return false
            }
            try vault.finish(file, from: coach)
            return true
        }
        guard let result else { return nil }
        store.coachFiles.refresh()
        switch result {
        case .success(let isMovie): return end(file, isMovie ? .saved : .cannotOpen)
        case .failure(let problem): return end(file, Self.reply(to: problem))
        }
    }

    private func delete(_ file: HandOverFile, from coach: UUID) async {
        if case .failure = await onDisk({ vault, _ in try vault.delete { $0.isOf(file, from: coach) && !$0.isSaved } }) {
            FernletAuditLog.log("coachMeeting.file.notDeleted")
        }
    }

    /// Every movie file says so in its fifth to eighth byte.
    nonisolated private static func isMovie(_ start: Data) -> Bool { start.dropFirst(4).prefix(4) == Data("ftyp".utf8) }

    nonisolated private static func reply(to problem: CoachFileProblem) -> HandOverFileReply { problem == .noRoom ? .noRoom : .couldNotSave }

    // MARK: Who wants it

    /// Whether the person gets things from this coach. Nil when that can't be read.
    private func isReceiving(from coach: UUID) -> Bool? {
        do {
            return try CoachLinkReceivingChoices(inbox: store.coachLinkInbox).isReceiving(from: coach)
        } catch {
            FernletAuditLog.log("coachMeeting.receiving.unreadable")
            return nil
        }
    }

    /// What a video shows, or nothing for a clip of a kept copy. Nil when no plan and no copy of this coach names it.
    private func exercises(for file: HandOverFile, from coach: UUID) -> [CoachVideoExercise]? {
        switch file.kind {
        case .checkIn: return nil
        case .clip: return store.coachFiles.isClipNamed(file.id, from: coach) ? [] : nil
        case .coachVideo:
            if let came = arrivals.exercises(for: file.id) { return came }
            if planned?.coach != coach { planned = (coach, CoachVideosInPlans.kept(from: coach, in: store)) }
            return planned?.videos[file.id]
        }
    }

    // MARK: The rows

    private func isComing(_ file: HandOverFile) -> Bool { files.contains { $0.file == file && $0.reply == nil } }

    private func show(_ row: CoachMeetingFile) {
        if let place = files.firstIndex(where: { $0.id == row.id }) { files[place] = row } else { files.append(row) }
    }

    private func change(_ file: HandOverFile, _ body: (inout CoachMeetingFile) -> Void) {
        if let place = files.firstIndex(where: { $0.file == file }) { body(&files[place]) }
    }

    private func end(_ file: HandOverFile, _ reply: HandOverFileReply) -> HandOverFileEvent {
        if !files.contains(where: { $0.file == file }) { show(CoachMeetingFile(file: file, exercises: [])) }
        change(file) { $0.reply = reply }
        return .replies(file.id, reply)
    }

    // MARK: A check-in that goes

    /// Whether another check-in can go: none is on its way.
    var isFreeForCheckIn: Bool { checkIn.map { $0.reply != nil } ?? true }

    /// Holds a check-in's bytes, and gives back what the rules need. Nil when it is empty or too large, another one is on its way, or this one
    /// has had its last word.
    func hold(_ bytes: Data, id: UUID) -> HandOverFile? {
        guard isFreeForCheckIn, !settledCheckIns.contains(id) else { return nil }
        var sum = HandOverFileHash()
        sum.add(bytes)
        guard let file = HandOverFile(id: id, kind: .checkIn, bytes: bytes.count, hash: sum.value) else { return nil }
        (checkIn, checkInBytes) = (CoachMeetingCheckIn(id: id, bytes: bytes.count), bytes)
        return file
    }

    /// The part of the check-in that the rules ask for.
    func read(_ file: HandOverFile, from offset: Int, count: Int) -> HandOverFileEvent {
        guard mayGoOn, checkIn?.id == file.id, let checkInBytes else { return .takeBack(file.id) }
        return .read(Data(checkInBytes.dropFirst(offset).prefix(count)), of: file.id, from: offset)
    }

    func noteSending(_ progress: HandOverFileProgress?) {
        guard let progress, progress.file.id == checkIn?.id, progress.bytes != checkIn?.sent else { return }
        checkIn?.sent = progress.bytes
    }

    func answered(_ file: HandOverFile, _ reply: HandOverFileReply) {
        if !reply.canBeTriedAgain { settledCheckIns.insert(file.id) }
        guard checkIn?.id == file.id else { return }
        checkIn?.reply = reply
        if reply == .saved || reply == .alreadyHad { checkIn?.sent = file.bytes }
        checkInBytes = nil
    }
}

extension CoachMeetingFiles: CoachUnprinted {}
