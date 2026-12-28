import FernletCoachPairing
import FernletLook
import Foundation

/// What came in a meeting, for its pages.
struct CoachMeetThings: CoachUnprinted {
    var items: [CoachMeetingItem] = []
    var files: [CoachMeetingFile] = []
    /// The clips that are here, also from an earlier meeting.
    var clipsHere: Set<UUID> = []

    var videos: [CoachMeetingFile] { files.filter(\.isVideo) }
    /// The videos the phone has no room for.
    var withoutRoom: [CoachMeetingFile] { videos.filter { $0.reply == .noRoom } }

    /// Whether everything came, and nothing was lost on the way in.
    var isAllHere: Bool {
        items.allSatisfy { [.saved, .alreadyHad, .waiting, .leftOut].contains($0.reply) } && files.allSatisfy(\.isSaved)
    }

    /// The copy that came last and is here.
    var copyToSee: UUID? { items.last { $0.copy != nil }?.id }

    /// The exercise whose video was cut off, when it is the only one and Fernlet has a version of its own.
    var exerciseWithoutVideo: String? {
        let cutOff = videos.filter { $0.reply == nil }
        guard cutOff.count == 1, let exercise = cutOff.first?.exercises.first, exercise.hasOwnVersion else { return nil }
        return exercise.nameInSentence
    }
}

/// When a page's rows are looked at.
enum CoachMeetMoment { case comingOver, over, cutOff }

/// How far something has come.
struct CoachMeetAmount: Equatable {
    let here: Int, all: Int

    init(_ files: [CoachMeetingFile]) {
        here = files.reduce(0) { $0 + $1.here }
        all = files.reduce(0) { $0 + $1.file.bytes }
    }

    var part: Double { all > 0 ? min(1, Double(here) / Double(all)) : 0 }
    @MainActor var words: String { CoachMeetCopy.amount(here, of: all) }

    /// For a row of something that was cut off.
    @MainActor var cutOffWords: String { (0.4...0.6).contains(part) ? CoachMeetCopy.halfHere : CoachMeetCopy.partHere(words) }
}

/// A row about one or more of a coach's videos.
struct CoachMeetVideoRow: Identifiable {
    let id: String
    let words: CoachMeetItemWords

    /// While they come they are one row. Cut off, each has its own.
    @MainActor static func rows(_ videos: [CoachMeetingFile], coach: String, moment: CoachMeetMoment) -> [CoachMeetVideoRow] {
        var rows: [CoachMeetVideoRow] = [], saved = videos.filter(\.isSaved)
        let coming = videos.filter { $0.reply == nil }
        if moment == .comingOver {
            let new = videos.filter { $0.reply == nil || $0.reply == .saved }
            if !new.isEmpty {
                let amount = CoachMeetAmount(new)
                rows.append(CoachMeetVideoRow(id: "coming", words: .init(title: CoachMeetCopy.videos(new.count), detail: amount.words,
                                                                       isDone: false, amount: amount)))
                saved = []
            }
        }
        if moment == .cutOff {
            rows += saved.filter { $0.reply == .saved }.map { single($0, CoachMeetCopy.saved, isDone: true) }
            saved.removeAll { $0.reply == .saved }
        }
        if !saved.isEmpty { rows.insert(CoachMeetVideoRow(id: "saved", words: .init(title: CoachMeetCopy.videos(saved.count), detail: names(saved), isDone: true)), at: 0) }
        if moment != .comingOver { rows += coming.map { single($0, CoachMeetAmount([$0]).cutOffWords, isDone: false) } }
        return rows + failed(videos, coach: coach)
    }

    @MainActor private static func single(_ video: CoachMeetingFile, _ detail: String, isDone: Bool) -> CoachMeetVideoRow {
        let title = video.exercises.first.map { CoachMeetCopy.video(of: $0.name) } ?? CoachMeetCopy.videos(1)
        return CoachMeetVideoRow(id: video.id.uuidString, words: .init(title: title, detail: detail, isDone: isDone))
    }

    /// One row for each reason why some aren't here.
    @MainActor private static func failed(_ videos: [CoachMeetingFile], coach: String) -> [CoachMeetVideoRow] {
        HandOverFileReply.allCases.compactMap { reply in
            let count = videos.filter { $0.reply == reply && !$0.isSaved }.count
            guard count > 0 else { return nil }
            let title = reply == .noRoom ? CoachMeetCopy.videosFrom(count, coach) : CoachMeetCopy.videos(count)
            return CoachMeetVideoRow(id: "\(reply)", words: .init(title: title, detail: CoachMeetItemWords.reason(reply, coach: coach), isDone: false))
        }
    }

    /// "Goblet squat and glute bridge".
    @MainActor private static func names(_ videos: [CoachMeetingFile]) -> String? {
        var seen: [CoachVideoExercise] = []
        for exercise in videos.compactMap(\.exercises.first) where !seen.contains(exercise) { seen.append(exercise) }
        guard let first = seen.first else { return nil }
        return ([first.name] + seen.dropFirst().map(\.nameInSentence)).formatted(.list(type: .and))
    }
}

/// The words of a copy's row, which tells of its clips too.
extension CoachMeetItemWords {
    /// - Parameter things: Everything that came: the clips are among its files.
    @MainActor init(copy: CopyDocument, in things: CoachMeetThings, coach: String, moment: CoachMeetMoment) {
        let title = CoachMeetCopy.copy(of: Date(timeIntervalSince1970: Double(copy.made)))
        let named = Set(copy.clips.map(\.id)), clips = things.files.filter { !$0.isVideo && named.contains($0.id) }
        let isMissing = !named.isSubset(of: things.clipsHere), amount = CoachMeetAmount(clips.filter { $0.reply == nil || $0.isSaved })
        if let reply = clips.lazy.compactMap(\.reply).first(where: { ![.saved, .alreadyHad].contains($0) }) {
            self.init(title: title, detail: Self.reason(reply, coach: coach), isDone: false)
        } else if isMissing, moment == .comingOver, !clips.isEmpty {
            self.init(title: title, detail: amount.words, isDone: false, amount: amount)
        } else if isMissing, moment != .comingOver, clips.contains(where: { $0.reply == nil }) {
            self.init(title: title, detail: amount.cutOffWords, isDone: false)
        } else if isMissing, moment == .cutOff {
            self.init(title: title, detail: CoachMeetCopy.carriesOn, isDone: false)
        } else {
            self.init(title: title, detail: Self.content(of: copy, clips: named.intersection(things.clipsHere).count), isDone: true)
        }
    }

    /// "3 clips, what to work on, 5 measurements". Only clips that are here count.
    @MainActor private static func content(of copy: CopyDocument, clips: Int) -> String? {
        var parts: [String] = []
        if clips > 0 { parts.append(CoachMeetCopy.clips(clips)) }
        if copy.exercises.contains(where: { $0.workOn?.isEmpty == false }) { parts.append(CoachMeetCopy.whatToWorkOn) }
        if !copy.measurements.isEmpty { parts.append(CoachMeetCopy.measurements(copy.measurements.count)) }
        guard let first = parts.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }

    /// Why a video or a clip isn't here.
    @MainActor static func reason(_ reply: HandOverFileReply, coach: String) -> String {
        switch reply {
        case .noRoom: CoachMeetCopy.waitingForRoom
        case .receivingOff: CoachLinkCopy.offTitle(coach)
        case .needsUpdate: CoachMeetCopy.needsUpdate
        case .couldNotSave: CoachLinkCopy.savingFailed
        case .saved, .alreadyHad: CoachMeetCopy.saved
        case .notWanted, .damaged, .cannotOpen, .notGenuine, .noKeyYet, .takenBack: CoachLinkCopy.nothingChanged
        }
    }
}
