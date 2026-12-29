//
//  WatchMapHolder.swift
//  Fernlet
//
//  What the Apple Watch holds of the map and when it asks for it (watch plan step 10b, picks A, C and M, 2026-12-21).
//
//  - Outside a workout the piece is in memory alone, while Fernlet is open on the watch.
//  - During a workout outdoors it is also kept in a file of its own with that workout, so a relaunch still has it. The
//    file goes when the workout ends, is fenced or is taken back.
//  - The watch asks at opening, at an outdoor Start and again more than a kilometre from the piece's middle. Out of reach
//    it stays wanted, and is asked for once the iPhone is back.
//
//  Compiled into the watch app, whose keeper holds one, and the iPhone app, whose tests run it. Pure: the time is the
//  caller's, and so is the file's folder.
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The piece of the map on the watch, where the watch is, and the ask still out.
struct WatchMapHolder: Hashable {
    /// The piece held, opened for drawing; nil while there is none.
    private(set) var area: WatchMapArea?
    /// The latest good position, in memory alone; nil before one.
    private(set) var here: GeoPoint?
    /// A workout began outdoors, so a fresh piece is wanted whatever is held.
    private var wantsFresh = false
    /// The ask the iPhone has not answered.
    private var asked: Asked?
    /// Which map the iPhone last said it has (``WatchContext/mapID``); nil until a context came.
    private var edition: Edition?

    /// The iPhone's map, by its id. Nil in it is the first one, from before any was deleted.
    private struct Edition: Hashable {
        let mapID: UUID?
    }

    /// An ask on its way.
    private struct Asked: Hashable {
        let ask: WatchMapAsk
        let at: Date
        /// How many asks went unanswered in a row, this one counted.
        let tries: Int
    }

    /// Farther than this from the piece's middle the watch asks again, in metres.
    static let askAgainMetres = 1_000.0
    /// The least accurate reading that says where the watch is, in metres.
    static let maxAccuracy = 100.0
    /// The first wait for an answer, in seconds. It doubles with each ask not answered, to ``longestWait``: the iPhone says
    /// nothing in some states (locked since it started, a decoy), and each ask wakes it.
    static let firstWait: TimeInterval = 60
    static let longestWait: TimeInterval = 900
    /// How far a piece's middle may be from the place asked about, in metres: a hex, with room.
    static let answerMetres = 100.0

    /// Fernlet came on screen: the wait for an answer starts over.
    mutating func opened() { asked = nil }

    /// A workout began outdoors: a fresh piece is wanted. The one held stays until it comes.
    mutating func startedOutdoors() {
        wantsFresh = true
        asked = nil
    }

    /// Takes in which map the iPhone has. Whether it is another than the one known, or than the held piece's: Delete map
    /// history made it new there, so the piece goes, and so must the one in the file. A new one is then asked for.
    mutating func hear(mapID: UUID?) -> Bool {
        let isOther = edition.map { $0.mapID != mapID } ?? false
        edition = Edition(mapID: mapID)
        let isHeldOld = area.map { !fits($0.piece) } ?? false
        guard isOther || isHeldOld else { return false }
        if isHeldOld { area = nil }
        asked = nil
        return true
    }

    /// Whether `piece` is of the map the iPhone has, as far as the watch knows.
    private func fits(_ piece: WatchMapPiece) -> Bool { edition.map { $0.mapID == piece.mapID } ?? true }

    /// Notes where the watch is. Whether the reading was good enough.
    mutating func located(_ reading: RouteReading) -> Bool {
        guard reading.isPrecise, reading.point.isValid, reading.accuracy <= Self.maxAccuracy else { return false }
        here = reading.point
        return true
    }

    /// Whether a piece is wanted at `point`.
    private func wants(at point: GeoPoint) -> Bool {
        guard !wantsFresh, let area else { return true }
        return area.middle.distance(to: point) > Self.askAgainMetres
    }

    /// The ask to send now, noted as sent; nil when none is due, or the iPhone is out of reach.
    mutating func ask(now: Date, isInReach: Bool) -> WatchMapAsk? {
        guard isInReach, let here, wants(at: here) else { return nil }
        if let asked {
            let wait = min(Self.longestWait, Self.firstWait * pow(2, Double(min(asked.tries, 10) - 1)))
            guard abs(now.timeIntervalSince(asked.at)) >= wait else { return nil }
        }
        let ask = WatchMapAsk(near: here)
        asked = Asked(ask: ask, at: now, tries: (asked?.tries ?? 0) + 1)
        return ask
    }

    /// The ask could not be handed over: it counts as not sent.
    mutating func notSent() { asked = nil }

    /// Takes `piece` in when it answers the ask still out, and is not of a map deleted since. Whether it did.
    mutating func take(_ piece: WatchMapPiece) -> Bool {
        guard fits(piece), let place = asked?.ask.point, let opened = WatchMapArea(piece),
              opened.middle.distance(to: place) <= Self.answerMetres else { return false }
        area = opened
        asked = nil
        wantsFresh = false
        return true
    }

    /// Goes on with the piece kept with the workout under way, after a relaunch. False for one of a map deleted since.
    mutating func restore(_ piece: WatchMapPiece) -> Bool {
        guard fits(piece) else { return false }
        if area == nil { area = WatchMapArea(piece) }
        return true
    }

    /// The piece and the position go: Fernlet left the screen outside a workout outdoors. Which map the iPhone has stays
    /// known, so a piece of an older one still on its way is not taken.
    mutating func forget() {
        let known = edition
        self = WatchMapHolder()
        edition = known
    }

    /// The workout a piece is kept with: the run under way outdoors. Nil keeps none.
    static func session(of run: GuidedWorkoutRunState?) -> UUID? {
        guard let run, !run.isDone, run.outdoor != nil else { return nil }
        return run.sessionID
    }

    /// Which way the pointer looks, in degrees from north: the compass, else the way the person moves, else nil.
    nonisolated static func heading(compass: Double?, compassAccuracy: Double, course: Double?, speed: Double?) -> Double? {
        if let compass, compass.isFinite, (0...360).contains(compass), compassAccuracy >= 0 { return compass }
        guard let course, course.isFinite, (0...360).contains(course), let speed, speed >= slowestCourse else { return nil }
        return course
    }

    /// Slower than this a direction of movement says nothing, in metres a second.
    nonisolated static let slowestCourse = 0.5
}

/// The piece kept with the workout under way outdoors, in its own file on the watch, encrypted while the watch is locked.
struct WatchMapFile {
    /// What the file holds.
    struct Kept: Codable, Hashable {
        /// The workout it belongs to.
        let sessionID: UUID
        let piece: WatchMapPiece
    }

    static let fileName = "WatchMapPiece.json"
    private let url: URL

    /// The file in `directory`.
    init(directory: URL) {
        url = directory.appendingPathComponent(Self.fileName)
    }

    /// The piece kept with `sessionID`; nil without one, or while the watch can't open it.
    func read(for sessionID: UUID) -> WatchMapPiece? {
        guard let data = try? Data(contentsOf: url), let kept = try? JSONDecoder().decode(Kept.self, from: data),
              kept.sessionID == sessionID else { return nil }
        return kept.piece
    }

    /// Keeps `piece` with `sessionID`. Whether it reached the file.
    func write(_ piece: WatchMapPiece, for sessionID: UUID) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Kept(sessionID: sessionID, piece: piece))
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            WatchBackup.leaveOut(url)
            return true
        } catch {
            return false
        }
    }

    /// Deletes the file. Whether none is left.
    @discardableResult
    func remove() -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }
}

/// The arrival plate on the watch (pick P): "At the gym" or "At home" over the workout on offer. In memory alone, with
/// where the watch was when it heard; the position never leaves this value.
struct WatchArrivalHolder: Hashable {
    /// The place to say, or nil for none.
    private(set) var place: WatchContext.Arrival.Place?
    /// The offer it came with, and whether that workout is there only for the arrival.
    private var offer: WatchContext.Offer?
    private var isSuggestion = false
    /// Where the watch was then; the first position after it when it wasn't known.
    private var anchor: GeoPoint?
    /// The offer the person walked away from: heard again, it says nothing.
    private var left: WatchContext.Offer?
    /// How many readings in a row stood too far away.
    private var readingsAway = 0

    /// Farther than this from the anchor the person has left, in metres, past the reading's own error and twice in a row.
    /// The iPhone's rule is 120 m (`HomeBook.atRadius`) from the gym and from where they stopped, and it still withdraws the
    /// offer at that. The watch knows neither point, and a drive's end finds a gym up to 150 m away: the walk in from the
    /// car park is no leaving.
    static let leftMetres = 270.0
    static let readingsToLeave = 2

    /// Takes in what `context` says, sent at `sentAt`, with the watch at `here`.
    mutating func hear(_ context: WatchContext, sentAt: Date, now: Date, here: GeoPoint?) {
        guard let arrival = context.arrival, let said = arrival.place, let offer = context.offer else {
            self = WatchArrivalHolder()
            return
        }
        guard !arrival.isOld(sentAt: sentAt, now: now), offer != left else {
            place = nil
            return
        }
        if place != said || self.offer != offer {
            anchor = here
            readingsAway = 0
        }
        place = said
        self.offer = offer
        isSuggestion = arrival.isSuggestion == true
        left = nil
    }

    /// Notes where the watch is. The offer to let go when the person has left and the workout was there only for the
    /// arrival; nil otherwise.
    mutating func located(_ reading: RouteReading) -> WatchContext.Offer? {
        guard place != nil else { return nil }
        guard let anchor else {
            self.anchor = reading.point
            return nil
        }
        readingsAway = anchor.distance(to: reading.point) > Self.leftMetres + max(0, reading.accuracy) ? readingsAway + 1 : 0
        guard readingsAway >= Self.readingsToLeave else { return nil }
        readingsAway = 0
        place = nil
        left = offer
        self.anchor = nil
        return isSuggestion ? offer : nil
    }
}
