import FernletFoundation
import Foundation
import WorldMapStore

/// The ground of the topographic map the Apple Watch gets beside its piece of the forest (watch plan step 10c, build step 7).
///
/// - **When**: whenever the watch asks for the map (at an outdoor Start, when Fernlet opens there, a kilometre on), unless it
///   holds a cut that still does there (``WatchMapAsk/topoLacks``).
/// - **Only** where ``WatchTopoFeature`` is on, once the person chose "Download maps", while a paired watch has Fernlet, and
///   never in a decoy or while everything is being deleted. All are looked at again after every wait.
/// - **A square not here** is asked for then (``MapStoreTopoKeeper/want(_:now:)``), and the cut waits for it a while. What is
///   here goes after that, and the rest follows once it came.
///
/// The place asked about stays in memory until it is answered, and is never logged. Apart from ``WatchMapAnswerer``, so a
/// download never holds the forest back.
@MainActor
final class WatchTopoAnswerer {
    /// The ask being answered.
    private(set) var waiting: WatchMapAsk?
    private var task: Task<Void, Never>?
    /// How long a download is waited for, in quarters of a second: the first time before what is here goes without it, the
    /// second before it is let be. The watch asks again anyway.
    private let waits: [Int]
    /// Twenty seconds, then five minutes.
    nonisolated static let usualWaits = [80, 1_200]

    init(waits: [Int] = usualWaits) {
        self.waits = waits
    }

    /// An answer still being cut ends with this (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// Answers `ask`, in place of any before it.
    func take(_ ask: WatchMapAsk, for store: FernletStore) {
        forget()
        // It holds one with nothing missing.
        guard ask.topoLacks?.isEmpty != true, let point = ask.point, store.mayAnswerWatchTopo else { return }
        waiting = ask
        task = Task { [weak self, weak store] in
            if let self, let store { await self.answer(ask, at: point, for: store) }
            guard !Task.isCancelled else { return }
            self?.task = nil
            self?.waiting = nil
        }
    }

    /// Waits for the answer being cut (tests).
    func settled() async { await task?.value }

    /// Forgets the ask: a decoy opened, the map history was deleted, or everything is being.
    func forget() {
        task?.cancel()
        task = nil
        waiting = nil
    }

    /// Sends what is here once it is all there is to come, else after the first wait, and once more when more came.
    private func answer(_ ask: WatchMapAsk, at point: GeoPoint, for store: FernletStore) async {
        let topo = store.worldMaps.topo, stops = topo.stops, squares = WatchTopoCutter.squares(around: point)
        // What the watch has no ground for yet: all of it, or what its cut lacks.
        var news = ask.topoLacks.map(Set.init) ?? Set(squares.map(WatchTopoCorner.init))
        // Bounded: the first look, then one for each wait.
        for wait in [0] + waits {
            if wait > 0 { await Self.fetch(point, from: topo, for: wait) }
            let here = await Self.open(squares, from: topo)
            guard !Task.isCancelled, store.mayAnswerWatchTopo, topo.stops == stops else { return }
            let missing = squares.subtracting(here.keys), coming = missing.filter(topo.mayStillCome)
            // Before the first wait nothing was asked for, so what is missing isn't known to be coming.
            if wait == 0, !missing.isEmpty { continue }
            if here.keys.contains(where: { news.contains(WatchTopoCorner($0)) }) {
                let cut = await Task.detached(priority: .userInitiated) { WatchTopoCutter.cut(around: point, from: here, coming: coming) }.value
                guard !Task.isCancelled, store.mayAnswerWatchTopo, topo.stops == stops else { return }
                if let cut { store.sendWatchTopo(cut) }
                news = Set(coming.map(WatchTopoCorner.init))
            }
            if coming.isEmpty { return }
        }
    }

    /// The squares that are here, opened. Bounded: `squares`, at most four, or eight close to a pole.
    private static func open(_ squares: Set<MapStoreSquare>, from topo: MapStoreTopoKeeper) async -> [MapStoreSquare: WorldTopoSquare] {
        var here: [MapStoreSquare: WorldTopoSquare] = [:]
        for square in squares { here[square] = await topo.square(square) }
        return here
    }

    /// Asks for the squares round `point`, and waits for the download for `wait` quarters of a second at most.
    private static func fetch(_ point: GeoPoint, from topo: MapStoreTopoKeeper, for wait: Int) async {
        topo.want([point])
        for _ in 0..<wait where topo.task != nil {
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
        }
    }
}

extension FernletStore {
    /// Whether the watch may have the topographic ground now. A build with ``WatchTopoFeature`` off makes no keeper for it.
    var mayAnswerWatchTopo: Bool { WatchTopoFeature.isOn && mayAnswerWatchMap && worldMaps.topo.mayAsk }

    /// The watch asked for the map near it: the ground goes beside the forest.
    func answerWatchTopo(_ ask: WatchMapAsk) {
        guard mayAnswerWatchTopo else { return }
        watchTopo.take(ask, for: self)
    }

    /// Sends the watch `cut`: nothing while it is out of reach, and it asks again. One still on its way gives way to it.
    func sendWatchTopo(_ cut: WatchTopoCut) {
        guard mayAnswerWatchTopo, watchLink.transport?.isReachable == true, let desk = watchLink.desk else { return }
        let head = WatchMessageHead(kind: WatchLink.Kind.topo, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                    linkID: desk.linkID, sentAt: Date())
        if !watchLink.send(head, WatchTopoBody(cut: cut.data, mapID: desk.mapID), as: .topo) { FernletAuditLog.log("watch.topo.notSent") }
    }

    /// Stops cutting ground for the watch, and takes back a cut still on its way: a decoy opened, the map history was
    /// deleted, or everything is being.
    func forgetWatchTopo() {
        guard watchTopoStarted else { return }
        watchTopo.forget()
        watchLink.transport?.dropTopo()
    }
}
