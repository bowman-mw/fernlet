import Foundation
import Network
import Observation

/// Whether the watch has a way to Apple's street map: Wi-Fi, cellular or its iPhone (watch plan step 10b, pick H). The watch
/// app's one file that uses Network, and only to look: it opens no connection (`WatchBoundaryTests`).
@Observable
final class WatchConnection {
    /// True until watchOS says otherwise, so the page never says "no street map" before it knows.
    private(set) var isConnected = true
    /// How many times it was lost, so a page says so once for each (``WatchMapRules/saysNoStreets(isConnected:isWorkout:losses:said:)``).
    private(set) var losses = 0
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let isConnected = path.status == .satisfied
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.changed(to: isConnected) } }
        }
        monitor.start(queue: DispatchQueue(label: "MBO.Fernlet.watch-connection"))
    }

    isolated deinit { monitor.cancel() }

    private func changed(to isConnected: Bool) {
        guard self.isConnected != isConnected else { return }
        if !isConnected { losses += 1 }
        self.isConnected = isConnected
    }
}
