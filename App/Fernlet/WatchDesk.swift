import Foundation

/// The iPhone's side of the watch's grants (the watch plan, step 8): what it offered, which grants it issued and
/// took back, and whether a run that comes from the watch counts.
///
/// Only the iPhone issues a grant, each one higher than any before it. Pure values and transitions; the store
/// keeps it in a file on this iPhone (`FernletStore+Watch.swift`).
struct WatchDesk: Codable, Hashable, AppGroupRunStatePersistable {
    static let runStateFileName = "WatchDesk.json"
    /// Finished runs remembered as saved, so one sent again is answered and not logged twice; and sessions
    /// remembered as taken back.
    static let maxSaved = 32

    /// This pairing. A new one, after Fernlet is erased here, makes the watch erase what it holds.
    private(set) var linkID = UUID()
    /// The highest grant issued so far.
    private(set) var lastEpoch = 0
    /// The sessions taken back from the watch, latest last.
    private(set) var fences: [WatchContext.Fence] = []
    /// The plan the watch may start, under its grant.
    private(set) var offered: GuidedWorkoutRunState?
    /// The watch said it has exactly that plan and grant.
    private(set) var isReady = false
    /// Sessions of finished runs that are in the Fernlet log.
    private(set) var saved: [UUID] = []
    /// Sessions whose line from the watch was handled: kept, or thrown away with "Save new routes" off (watch plan step
    /// 10, pick E). Ids only, never the line. Optional in the file, so a desk kept by an earlier build still opens.
    private var linesHandled: [UUID]?
    /// Which map this iPhone has, for the piece the watch holds (watch plan step 10b): new each time the map history is
    /// deleted. Nil until then, and in a desk kept by an earlier build.
    private(set) var mapID: UUID?
    /// The ids of the bottles, feelings and breathing sessions taken from the watch (watch plan step 11), the latest last,
    /// and how many of them came with its last message. Ids the watch made up, never what they were. Optional in the file,
    /// so a desk kept by an earlier build still opens.
    private var taken: [UUID]?
    private var takenLast: Int?
    /// When a check-in was last changed in place, which its date does not say (``WatchFeelingRule``): the latest few.
    private var checkInChanges: [CheckInChange]?
    var updatedAt = Date(timeIntervalSince1970: 0)

    var context: WatchContext {
        var context = WatchContext(linkID: linkID, fences: fences, offer: offered.flatMap { WatchContext.Offer($0) })
        context.mapID = mapID
        return context
    }

    /// The map history was deleted here: whatever piece of it the watch holds is of another map now.
    mutating func startNewMap() { mapID = UUID() }

    // MARK: What was logged on the watch

    /// When the check-in `id` was last changed in place.
    private struct CheckInChange: Codable, Hashable {
        var id: UUID
        var at: Date
    }

    /// The most ids remembered: more than twice what a watch can hold at once.
    static let maxTaken = 800
    /// The fewest ids the watch is told of, when there are that many.
    static let minGot = 32
    static let maxCheckInChanges = 14

    /// Whether the bottle, feeling or breathing session `id` was taken already.
    func has(_ id: UUID) -> Bool { taken?.contains(id) == true }

    /// Notes that `ids`, all of one message, were taken. One known already counts as the latest again, so the watch is told
    /// of it once more.
    mutating func noteTaken(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        let come = Set(ids), before = taken ?? []
        taken = Array((before.filter { !come.contains($0) } + ids).suffix(Self.maxTaken))
        takenLast = max(ids.count, Self.minGot)
    }

    /// Notes one more of the last message's, settled after the rest of it.
    mutating func noteTaken(later id: UUID) {
        let count = min((takenLast ?? Self.minGot) + 1, Self.maxTaken)
        noteTaken([id])
        takenLast = count
    }

    /// Takes `ids` back: they could not be kept, and the watch sends them again. Whether any was there.
    mutating func forgetTaken(_ ids: [UUID]) -> Bool {
        guard ids.contains(where: has) else { return false }
        taken?.removeAll { ids.contains($0) }
        return true
    }

    /// The ids the watch is told of: at least all of its last message's.
    var got: [UUID] { Array((taken ?? []).suffix(takenLast ?? Self.minGot)) }

    /// When the check-in `id` was last changed in place; nil when it was not, or long ago.
    func checkInChange(of id: UUID) -> Date? { checkInChanges?.last { $0.id == id }?.at }

    mutating func noteCheckIn(_ id: UUID, at date: Date) {
        let others = (checkInChanges ?? []).filter { $0.id != id }
        checkInChanges = Array((others + [CheckInChange(id: id, at: date)]).suffix(Self.maxCheckInChanges))
    }

    // MARK: Offering

    /// Offers `run` to the watch, or withdraws the offer when there is nothing to start. Returns whether
    /// anything changed. The same plan again keeps its grant; a changed one gets a new version and a new grant.
    ///
    /// The grant before is not fenced: the watch may have started on it out of reach of this iPhone, and that
    /// workout counts.
    mutating func offer(_ run: GuidedWorkoutRunState?) -> Bool {
        guard var run else {
            guard offered != nil else { return false }
            offered = nil
            isReady = false
            return true
        }
        if let offered, Self.isSamePlan(offered, run) { return false }
        let revision = offered?.sessionID == run.sessionID ? (offered?.authority?.planRevision ?? 0) + 1 : 1
        lastEpoch += 1
        run.authority = GuidedWorkoutRunState.Authority(
            carrierRaw: GuidedWorkoutRunState.CarrierToken.watch, epoch: lastEpoch, planRevision: revision)
        offered = run
        isReady = false
        return true
    }

    /// Notes the watch's word that it holds the plan `head` names. False when that is not the one offered.
    mutating func noteReady(_ head: WatchMessageHead) -> Bool {
        guard let offered, head.names(offered) else { return false }
        isReady = true
        return true
    }

    /// The person started `sessionID` on this iPhone: the watch can no longer start it, and a copy it started
    /// meanwhile does not count. Any other workout waiting on the watch still does. Returns whether anything changed.
    mutating func startedHere(_ sessionID: UUID) -> Bool {
        guard offered?.sessionID == sessionID else { return false }
        fences = Array((fences + [.init(sessionID: sessionID, through: lastEpoch)]).suffix(Self.maxSaved))
        offered = nil
        isReady = false
        return true
    }

    /// "Continue on iPhone" (watch plan step 9, F): takes `run`, this iPhone's last copy of a workout the watch carries,
    /// back. Issues the next grant, carried by the iPhone, and fences the session through every grant before it, so
    /// whatever the watch records after this, a finished copy included, is never taken. Returns the run as this iPhone
    /// carries on with it, or nil when it is not the watch's run under way.
    mutating func takeBack(_ run: GuidedWorkoutRunState) -> GuidedWorkoutRunState? {
        guard let grant = run.authority, run.isCarriedByWatch, !run.isDone, grant.epoch <= lastEpoch else { return nil }
        let fenced = lastEpoch
        lastEpoch += 1
        var taken = run
        var phone = grant.takenBackByPhone()
        // The desk's next number, not the run's: a later plan may have had grants of its own since.
        phone.epoch = lastEpoch
        phone.fencedThrough = fenced
        taken.authority = phone
        fences = Array((fences + [.init(sessionID: run.sessionID, through: fenced)]).suffix(Self.maxSaved))
        if offered?.sessionID == run.sessionID {
            offered = nil
            isReady = false
        }
        return taken
    }

    /// Whether `run` is the plan already offered: everything but the stamps of making it again.
    private static func isSamePlan(_ offered: GuidedWorkoutRunState, _ run: GuidedWorkoutRunState) -> Bool {
        func plain(_ run: GuidedWorkoutRunState) -> GuidedWorkoutRunState {
            var plain = run
            plain.authority = nil
            plain.updatedAt = Date(timeIntervalSince1970: 0)
            for index in plain.exercises.indices { plain.exercises[index].id = plain.sessionID }
            return plain
        }
        return plain(offered) == plain(run)
    }

    // MARK: What comes back

    /// What to do with a run the watch sent.
    enum Verdict: Equatable {
        /// Not the watch's to move, or a grant that does not count, or older than what is shown.
        case ignore
        /// Show it as the run under way; one that ended without logging leaves the screen.
        case show
        /// Finished: show it and log it.
        case save
        /// Finished while this iPhone has another run under way: log it and leave that one alone.
        case saveQuietly
        /// Finished, and in the log already: only say so again.
        case alreadySaved
    }

    /// Judges the watch's `copy` against `current`, the run this iPhone shows.
    func verdict(on copy: GuidedWorkoutRunState, over current: GuidedWorkoutRunState?) -> Verdict {
        guard let grant = copy.authority, grant.carrierRaw == GuidedWorkoutRunState.CarrierToken.watch,
              grant.epoch <= lastEpoch, !fences.contains(where: { $0.covers(copy) }) else { return .ignore }
        if saved.contains(copy.sessionID) { return copy.isFinishedNaturally ? .alreadySaved : .ignore }
        guard let current, !current.isDone, current.sessionID != copy.sessionID else {
            if let shown = current?.authority, current?.sessionID == copy.sessionID, !grant.supersedes(shown) { return .ignore }
            // A run ended without logging only has something to take off the screen when it is on it.
            if copy.isDone, !copy.completedNaturally { return current?.sessionID == copy.sessionID ? .show : .ignore }
            return copy.isDone ? .save : .show
        }
        return copy.isFinishedNaturally ? .saveQuietly : .ignore
    }

    /// Whether a line the watch sent under `head` may be used: its grant was issued here, and the session was not taken
    /// back from it (step 10, G: the watch's part of a run continued on the iPhone is not used).
    func takesLine(_ head: WatchMessageHead) -> Bool {
        guard let sessionID = head.sessionID, let epoch = head.authorityEpoch, epoch <= lastEpoch else { return false }
        return !fences.contains { $0.sessionID == sessionID && epoch <= $0.through }
    }

    /// Whether the line of `sessionID` was handled.
    func hasLine(_ sessionID: UUID) -> Bool { linesHandled?.contains(sessionID) == true }

    /// Notes that the line of `sessionID` was handled, keeping the latest ``maxSaved``.
    mutating func noteLineHandled(_ sessionID: UUID) {
        guard !hasLine(sessionID) else { return }
        linesHandled = Array(((linesHandled ?? []) + [sessionID]).suffix(Self.maxSaved))
    }

    /// Notes that the finished run `sessionID` is in the log.
    mutating func noteSaved(_ sessionID: UUID) {
        guard !saved.contains(sessionID) else { return }
        saved = Array((saved + [sessionID]).suffix(Self.maxSaved))
        if offered?.sessionID == sessionID {
            offered = nil
            isReady = false
        }
    }
}
