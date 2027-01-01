//
//  WatchTopoKeeper.swift
//  Fernlet
//
//  What the Apple Watch holds of the topographic map (watch plan step 10c, build step 7), by the forest's own rule (step 10b,
//  picks A and C):
//
//  - Outside a workout the ground is in memory alone, while Fernlet is open on the watch.
//  - During a workout outdoors it is also kept in a file of its own with that workout, so a relaunch still has it. The file
//    goes when the workout ends, is fenced or is taken back.
//
//  Compiled into the watch app, whose `WatchRunKeeper` holds one, and the iPhone app, whose tests run it.
//

import Foundation
import Observation
#if os(iOS)
import WorldMapStore
#endif

/// The topographic ground on the watch. ``cut`` is what a map draws from; nil draws no topographic map.
///
/// Bytes that came or were kept are opened off the main actor, and only a cut that passes every check is held or kept.
@MainActor
@Observable
final class WatchTopoKeeper {
    /// The ground held, opened.
    private(set) var cut: WatchTopoCut?
    /// Whether the map revealed itself in the workout under way, and whether its mountain button is off (build step 9). In
    /// memory alone: after a relaunch in a workout the map reveals itself again.
    private(set) var choice = WatchTopoChoice()
    /// The map ``cut`` is of (``WatchTopoBody/mapID``).
    @ObservationIgnored private var mapID: UUID?
    /// Which map the iPhone last said it has; nil until a context came.
    @ObservationIgnored private var known: Known?
    /// The place last asked about, in memory alone. Nil takes nothing in.
    @ObservationIgnored private var asked: GeoPoint?
    /// The workout under way outdoors, and the one the file holds ``cut`` for.
    @ObservationIgnored private var session: UUID?
    @ObservationIgnored private var kept: UUID?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Goes up whenever bytes being opened must not be taken in.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private let file: WatchTopoFile

    /// The iPhone's map, by its id. Nil in it is the first one.
    private struct Known {
        let mapID: UUID?
    }

    init(directory: URL) {
        file = WatchTopoFile(directory: directory)
    }

    /// Bytes still being opened end with the keeper (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// What to tell the iPhone in an ask at `point` (``WatchMapAsk/topoLacks``), noted as asked: nil to have ground sent, else
    /// the squares missing from the cut held, which still does there.
    func lacks(askingAt point: GeoPoint?) -> [WatchTopoCorner]? {
        asked = point
        guard let point, let cut, cut.does(at: point) else { return nil }
        return cut.contents.lacks
    }

    /// Takes in what the iPhone sent, when it opens, is not of a map deleted since, and does at the place last asked about. A
    /// damaged one changes nothing.
    func take(_ body: WatchTopoBody) {
        guard asked != nil, fits(body.mapID) else { return }
        open(body.cut) { keeper, opened in
            guard let opened, let asked = keeper.asked, opened.does(at: asked), keeper.fits(body.mapID) else { return }
            keeper.hold(opened, of: body.mapID)
            keeper.keep()
        }
    }

    /// Follows the workout: `session` is the one under way outdoors (`WatchMapHolder.session(of:)`), whose ground is kept in
    /// the file, and read back after a relaunch. With none the file goes, and unless `staysOpen` what is in memory too.
    func follow(_ session: UUID?, staysOpen: Bool) {
        // Another workout, or none: the map reveals itself anew, switched on.
        if self.session != session, choice != WatchTopoChoice() { choice = WatchTopoChoice() }
        self.session = session
        guard let session else {
            kept = nil
            file.remove()
            if !staysOpen { forget() }
            return
        }
        if cut == nil, task == nil { restore(for: session) }
        keep()
    }

    /// The map revealed itself in this workout (pick O).
    func reveal() {
        if !choice.isRevealed { choice.reveal() }
    }

    /// A tap on the mountain button (pick Q).
    func flip() { choice.flip() }

    /// Fernlet left the screen outside a workout outdoors: the ground and the place asked about go from memory. One still on
    /// its way isn't taken in.
    func forget() {
        stop()
        asked = nil
        hold(nil, of: nil)
    }

    /// Takes in which map the iPhone has. Ground of another one goes, from the file too: Delete map history made it new there.
    func hear(mapID: UUID?) {
        let isOther = known.map { $0.mapID != mapID } ?? false
        known = Known(mapID: mapID)
        if isOther || (cut != nil && self.mapID != mapID) { drop() }
    }

    /// The iPhone was erased: everything goes, and which map it had.
    func erase() {
        forget()
        drop()
        known = nil
    }

    /// Waits until what came is opened (tests).
    func settled() async { await task?.value }

    // MARK: Holding

    private func fits(_ mapID: UUID?) -> Bool { known.map { $0.mapID == mapID } ?? true }

    private func hold(_ cut: WatchTopoCut?, of mapID: UUID?) {
        if self.cut != cut { self.cut = cut }
        self.mapID = mapID
        kept = nil
    }

    private func drop() {
        stop()
        hold(nil, of: nil)
        file.remove()
    }

    private func stop() {
        turn += 1
        task?.cancel()
        task = nil
    }

    /// Writes the ground held to the file once for each workout; again at the next change when it couldn't.
    private func keep() {
        guard let session, let cut, kept != session else { return }
        if file.write(WatchTopoFile.Kept(sessionID: session, body: WatchTopoBody(cut: cut.data, mapID: mapID))) { kept = session }
    }

    /// Goes on with the ground kept for `session`. A file of another workout, of an older map, or damaged is deleted; one the
    /// watch can't open yet is left for later.
    private func restore(for session: UUID) {
        switch file.read() {
        case .none, .later: return
        case .damaged: file.remove()
        case .found(let found):
            guard found.sessionID == session, fits(found.body.mapID) else {
                file.remove()
                return
            }
            open(found.body.cut) { keeper, opened in
                guard keeper.session == session else { return }
                guard let opened else {
                    keeper.file.remove()
                    return
                }
                keeper.hold(opened, of: found.body.mapID)
                keeper.kept = session
            }
        }
    }

    /// Opens `data` off the main actor, in place of any being opened, and hands it over unless it was stopped meanwhile.
    private func open(_ data: Data, then take: @escaping @MainActor (WatchTopoKeeper, WatchTopoCut?) -> Void) {
        stop()
        let mine = turn
        task = Task { [weak self] in
            let opened = await Self.opened(data)
            guard let self, turn == mine else { return }
            task = nil
            take(self, opened)
        }
    }

    @concurrent private nonisolated static func opened(_ data: Data) async -> WatchTopoCut? { WatchTopoCut(data: data) }
}

/// The ground kept with the workout under way outdoors, in its own file on the watch, encrypted while the watch is locked.
struct WatchTopoFile {
    /// What the file holds.
    struct Kept: Codable, Hashable {
        /// The workout it belongs to.
        let sessionID: UUID
        let body: WatchTopoBody
    }

    /// What reading the file found.
    enum Reading: Equatable {
        case found(Kept)
        case none
        /// There is a file, but the watch can't open it yet.
        case later
        case damaged
    }

    static let fileName = "WatchTopoCut.plist"
    private let url: URL

    /// The file in `directory`.
    init(directory: URL) {
        url = directory.appendingPathComponent(Self.fileName)
    }

    func read() -> Reading {
        guard FileManager.default.fileExists(atPath: url.path) else { return .none }
        guard let data = try? Data(contentsOf: url) else { return .later }
        guard let kept = try? PropertyListDecoder().decode(Kept.self, from: data) else { return .damaged }
        return .found(kept)
    }

    /// Writes `kept`. Whether it reached the file.
    func write(_ kept: Kept) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try encoder.encode(kept).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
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
