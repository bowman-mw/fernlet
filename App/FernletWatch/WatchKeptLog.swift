import Foundation

/// The feelings and breathing sessions waiting for the iPhone, and the breathing last chosen here (watch plan step 11, picks
/// H and I). In the watch app's own file, never in what its widgets read (``WatchShared``), and each is deleted once the
/// iPhone says it has it. In a decoy the iPhone says nothing about them, so they wait here until it ends; no page says so.
///
/// Compiled into the iPhone app too, whose tests run it. Pure values: no clock.
struct WatchKeptLog: Codable, Hashable, AppGroupRunStatePersistable {
    static let runStateFileName = "WatchKeptLog.json"

    /// The pairing they belong to; nil until the iPhone has spoken.
    var linkID: UUID?
    private(set) var feelings: [WatchFeeling] = []
    private(set) var breaths: [WatchBreath] = []
    /// The breathing pattern last used on this watch, by its token, and for how long. Nil before the first.
    private var lastPattern: String?
    private var lastMinutes: Int?
    var updatedAt = Date(timeIntervalSince1970: 0)

    /// The pattern the breathing page opens on: the last one used here, Box the first time.
    var pattern: WatchBreath.Pattern { lastPattern.flatMap(WatchBreath.Pattern.init(rawValue:)) ?? .box }
    /// The minutes it opens on: the last used here, 1 the first time.
    var minutes: Int { lastMinutes.flatMap { WatchBreath.lengths.contains($0) ? $0 : nil } ?? 1 }

    /// Keeps a feeling for the iPhone. A second one the same day takes the first one's place, as on the iPhone.
    mutating func add(_ feeling: WatchFeeling) {
        feelings.removeAll { $0.dayKey == feeling.dayKey }
        feelings = Array((feelings + [feeling]).suffix(WatchLoggedBody.mostFeelings))
    }

    /// Keeps a finished breathing session for the iPhone. False for one that makes no sense.
    mutating func add(_ breath: WatchBreath) -> Bool {
        guard breath.interval != nil else { return false }
        breaths = Array((breaths + [breath]).suffix(WatchLoggedBody.mostBreaths))
        return true
    }

    /// Remembers what the breathing page began with.
    mutating func chose(_ pattern: WatchBreath.Pattern, minutes: Int) {
        lastPattern = pattern.rawValue
        lastMinutes = WatchBreath.lengths.contains(minutes) ? minutes : nil
    }

    /// Deletes what the iPhone has.
    mutating func drop(_ got: [UUID]) {
        let got = Set(got)
        feelings.removeAll { got.contains($0.id) }
        breaths.removeAll { got.contains($0.id) }
    }
}
