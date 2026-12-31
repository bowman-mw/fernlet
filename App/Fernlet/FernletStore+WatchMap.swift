import FernletFoundation
import Foundation
import WorldMapStore

/// The piece of the map the Apple Watch asked for, cut on this iPhone (watch plan step 10b, picks A and C, 2026-12-21).
///
/// - **What goes**: the forest within 2 km of the place the watch named, which of it is water, the worn footpaths there,
///   and Sprout's look. A home's or a kept place's clearing goes as clear hexes like any others. Never a route, a home, a
///   pin, a place, a name or a date.
/// - **The switches are the map's own**: "Show worn paths" and "Save new routes" for the paths
///   (`FernletStore.wornWaysRequest`), and what is uncovered is what Home shows.
/// - **Nothing in a decoy**, nor while everything is being deleted.
/// - **Not known is not wild.** With the lifted cells still sealed (the iPhone wasn't unlocked since it started) nothing is
///   answered; the ask waits in memory and is answered once they can be read.
///
/// The place asked about stays in memory until it is answered, and is never logged.
@MainActor
final class WatchMapAnswerer {
    /// The place asked about and not answered yet: the newest alone.
    private(set) var waiting: WatchMapAsk?
    private var task: Task<Void, Never>?
    /// The worn paths, worked out here because Home's own go with its page, and there is none when the watch wakes this
    /// iPhone.
    private var worn = WornWaysModel()
    private var veils = WorldAirportVeilMemo()
    /// How long the ground under the map may take to open before the piece goes without its water, in tenths of a second.
    private static let openingTenths = 100

    /// An answer still being cut ends with this (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// Notes `ask` in place of any before it, and answers it when it can.
    func take(_ ask: WatchMapAsk, for store: FernletStore) {
        waiting = ask
        answer(for: store)
    }

    /// Answers the ask that waits, unless one is being answered.
    func answer(for store: FernletStore) {
        guard task == nil, waiting != nil else { return }
        task = Task { [weak self, weak store] in
            // Bounded: an ask that comes while one is cut is answered after it, a few in a row at most.
            for _ in 0..<4 {
                guard let self, let store, await self.answerOne(for: store) else { break }
            }
            guard !Task.isCancelled else { return }
            self?.task = nil
        }
    }

    /// Waits for the answer being cut (tests).
    func settled() async { await task?.value }

    /// Forgets the ask and the paths worked out: a decoy opened, or everything is being deleted.
    func forget() {
        task?.cancel()
        task = nil
        waiting = nil
        worn = WornWaysModel()
        veils = WorldAirportVeilMemo()
    }

    /// Cuts and sends one piece. Whether it did; the ask stays when the map can't be read yet.
    private func answerOne(for store: FernletStore) async -> Bool {
        guard let ask = waiting else { return false }
        guard store.mayAnswerWatchMap, let point = ask.point else {
            waiting = nil
            return false
        }
        let fog = store.worldFog
        if !fog.store.isLoaded { fog.load() }
        guard fog.store.isLoaded else { return false }
        await openGround(fog.atlas)
        let paths = await worn.settledDrawing(for: store.wornWaysRequest(trails: [], trailStamp: 0), store: store).footpaths
        // A decoy may have opened, or a wipe begun, while the paths were worked out.
        guard !Task.isCancelled, store.mayAnswerWatchMap, let ground = store.watchMapGround(veils: veils) else { return false }
        let look = WatchSproutLook(store.widgetCompanionLook)
        let piece = await Task.detached(priority: .userInitiated) {
            WatchMapCutter.piece(around: point, ground: ground, paths: paths, look: look)
        }.value
        guard !Task.isCancelled, store.mayAnswerWatchMap else { return false }
        if waiting == ask { waiting = nil }
        guard let piece else { return false }
        store.sendWatchMap(piece)
        return waiting != nil
    }

    /// Opens the atlas and the shore mask off the main actor when nothing did yet, and waits for them a while.
    private func openGround(_ atlas: WorldAtlasKeeper) async {
        atlas.beginOpening()
        for _ in 0..<Self.openingTenths where atlas.isOpeningAtlas {
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                return
            }
        }
    }
}

/// What a piece is cut from: the map's own clearing, and the land and water under it.
nonisolated struct WatchMapGround: Sendable {
    let clearing: NatureFogClearing
    /// Nil when the atlas can't be read: no hex is water then, as on Home.
    let terrain: NatureFogTerrain?

    /// What `cell` is, as Home draws it.
    func hex(_ cell: HexCell) -> (forest: WatchForest, isWater: Bool) {
        let isWater = terrain?.isWater(at: MercatorHexGrid.centreGeo(of: cell)) == true
        guard clearing.isClear(cell) else { return (.wild, isWater) }
        if clearing.isVeiled(cell) { return (.veiled, isWater) }
        return (clearing.isDriven(cell) ? .driven : .clear, isWater)
    }
}

/// Cuts a piece of the map for the watch. Pure, so it runs off the main actor and is tested without a store.
nonisolated enum WatchMapCutter {
    /// How far a drawn path may stray from the walked one, in metres: under a hex's fifth, so the watch shows no difference.
    static let pathTolerance = 3.0

    /// The piece round `point`; nil when it is no place on the map.
    static func piece(around point: GeoPoint, ground: WatchMapGround, paths: [WornPiece], look: WatchSproutLook?) -> WatchMapPiece? {
        guard point.isValid, let disc = WatchHexDisc(around: point, metres: WatchMapPiece.metres) else { return nil }
        return WatchMapPiece(disc: disc, worn: stretches(of: paths, in: disc, latitude: point.latitude), look: look, ground: ground.hex)
    }

    /// The stretches of `paths` inside `disc`, simplified, most worn first, within the message's caps.
    static func stretches(of paths: [WornPiece], in disc: WatchHexDisc, latitude: Double) -> [WatchWornPath] {
        let tolerance = pathTolerance * WebMercator.unitsPerMetre(at: latitude)
        let middle = MercatorHexGrid.centre(of: disc.middle)
        let reach = MercatorHexGrid.radius * Double(3 * disc.reach).squareRoot()
        let near = paths.filter {
            $0.line.maxX >= middle.x - reach && $0.line.minX <= middle.x + reach
                && $0.line.maxY >= middle.y - reach && $0.line.minY <= middle.y + reach
        }
        var kept: [WatchWornPath] = [], points = 0
        for path in near.sorted(by: { $0.level > $1.level }) {
            for run in runs(of: path.line, in: disc) where kept.count < WatchMapPiece.maxPaths {
                let simple = WornWaysSmoothing.douglasPeucker(run, tolerance: tolerance)
                guard points + simple.count <= WatchMapPiece.maxPathPoints,
                      let stretch = WatchWornPath(level: path.level.rawValue, points: simple, from: disc.middle) else { continue }
                kept.append(stretch)
                points += simple.count
            }
        }
        return kept
    }

    /// `line` cut to its points inside `disc`: a path that leaves and comes back is two stretches.
    private static func runs(of line: WorldRoadPiece, in disc: WatchHexDisc) -> [[(x: Double, y: Double)]] {
        var runs: [[(x: Double, y: Double)]] = [], open: [(x: Double, y: Double)] = []
        for (x, y) in zip(line.xs, line.ys) {
            if disc.holds(x: x, y: y) {
                open.append((x, y))
            } else if !open.isEmpty {
                runs.append(open)
                open = []
            }
        }
        if !open.isEmpty { runs.append(open) }
        return runs.filter { $0.count >= 2 }
    }

    /// The message with `piece`, small enough to go live: the least worn paths are left out first, then what Sprout wears.
    /// Nil when even the forest alone is too large, which its size rules out (``WatchHexDisc/maxReach``).
    /// On the main actor, as ``WatchLink`` is: the store writes it as it sends it.
    @MainActor static func message(_ head: WatchMessageHead, _ piece: WatchMapPiece) throws -> Data? {
        var piece = piece
        for _ in 0..<12 {
            let data = try WatchLink.write(head, piece)
            if data.count <= WatchLink.maxLiveBytes { return data }
            if let worn = piece.worn {
                piece.worn = worn.count > 1 ? Array(worn.prefix(worn.count / 2)) : nil
            } else if piece.look?.items != nil {
                piece.look?.items = nil
            } else {
                return nil
            }
        }
        return nil
    }
}

extension WatchSproutLook {
    /// The widget's look without its background: the watch's map is the background.
    init(_ look: WidgetSnapshot.CompanionLook) {
        self.init(bodyStyleRaw: look.bodyStyleRaw, bodyColorHex: look.bodyColorHex, accessoryRaw: look.accessoryRaw,
                  accessoryColorHex: look.accessoryColorHex, scarfColorHex: look.scarfColorHex, capColorHex: look.capColorHex,
                  sideItemRaw: look.sideItemRaw, sideItemColorHex: look.sideItemColorHex,
                  items: look.items?.map {
                      Item(x: $0.x, y: $0.y, width: $0.width, height: $0.height, palette: $0.palette, pixels: $0.pixels,
                           coversHead: $0.coversHead)
                  },
                  hairRaw: look.hairRaw, hairColorHex: look.hairColorHex, eyesRaw: look.eyesRaw, eyeColorHex: look.eyeColorHex,
                  patternRaw: look.patternRaw, faceRaw: look.faceRaw, faceColorHex: look.faceColorHex)
    }
}

extension FernletStore {
    /// Whether the watch may have a piece of the map now: never in a decoy, nor while everything is being deleted.
    var mayAnswerWatchMap: Bool { !duressSessionActive && !deleteAllInProgress && !worldFog.isDecoy }

    /// The watch asked for the map near it.
    func answerWatchMap(_ ask: WatchMapAsk) {
        guard mayAnswerWatchMap else { return }
        watchMap.take(ask, for: self)
        answerWatchTopo(ask)
    }

    /// The map's history can be read again: an ask that waited for it is answered.
    func answerWaitingWatchMap() {
        guard watchMapStarted else { return }
        watchMap.answer(for: self)
    }

    /// What Home would draw now: the lifted cells, the clearings round homes and kept places, found airports' veils, and
    /// the driven cells, over the open atlas. Nil when nothing may be read.
    func watchMapGround(veils: WorldAirportVeilMemo) -> WatchMapGround? {
        guard mayAnswerWatchMap, worldFog.store.isLoaded else { return nil }
        let markers = worldPlaceMarkers(near: nil).markers
        let clearing = NatureFogClearing(lifted: worldFog.visibleCells, uncovered: worldUncoveredCells(markers: markers),
                                         veils: veils.veils(for: self), driven: worldFog.drivenCells)
        return WatchMapGround(clearing: clearing, terrain: .home(worldFog.atlas.openedAtlas, shore: worldFog.atlas.drawnShore,
                                                                      rivers: worldFog.atlas.drawnRivers))
    }

    /// The map history, or the saved lines its worn paths come from, was deleted here: the piece on the watch goes too, as
    /// soon as it hears the next context, which is the kept kind, so also one out of reach now. A piece being cut from what
    /// was there is thrown away. False when that could not be kept in this iPhone's file, so the watch would not hear.
    ///
    /// Delete Everything needs none of this: it starts a new pairing, at which the watch erases all it has.
    func forgetMapOnWatch() -> Bool {
        if watchMapStarted { watchMap.forget() }
        forgetWatchTopo()
        // No line to a watch was ever opened: a store in a test or a preview.
        guard watchLink.transport != nil else { return true }
        guard watchLink.change({ $0.startNewMap(); return true }) else { return false }
        watchLink.sendContext()
        return true
    }

    /// Sends the watch `piece`, live alone: out of reach it is dropped, and the watch asks again.
    func sendWatchMap(_ piece: WatchMapPiece) {
        guard mayAnswerWatchMap, let desk = watchLink.desk else { return }
        let head = WatchMessageHead(kind: WatchLink.Kind.map, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                    linkID: desk.linkID, sentAt: Date())
        var piece = piece
        piece.mapID = desk.mapID
        do {
            guard let data = try WatchMapCutter.message(head, piece), watchLink.sendLive(data) else {
                FernletAuditLog.log("watch.map.notSent")
                return
            }
        } catch {
            FernletAuditLog.log("watch.message.encode.failed", context: ["kind": head.kind])
        }
    }
}
