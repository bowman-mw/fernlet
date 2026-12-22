import Foundation

/// The watch's own App Group: the folder the watch app and its widgets share (watch plan step 11). The only file of the
/// watch that names it (`WatchBoundaryTests`); it is not the iPhone's group, which no watch can reach.
nonisolated enum WatchGroup {
    static let id = "group.MBO.Fernlet.watchkitapp"

    /// Its folder; nil when the app was built without the group (an unsigned build).
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) }
}

/// One bottle more or fewer, from a card, the control or the watch app: the one function an App Intent calls.
@MainActor
final class WatchWater {
    private static let process = WatchWater()
    /// Set in the watch app: the tap goes through it, and is sent. Never in the widgets' process.
    private var inApp: ((Int) async -> Bool)?

    private init() {}

    /// Has every tap in this process go through `count`: the watch app's, at launch.
    static func count(through count: @escaping (Int) async -> Bool) { process.inApp = count }

    /// Counts a tap on + (1) or − (-1) today. Right in either process: in the watch app it is kept and handed to the
    /// iPhone before this returns, when there is one; in the widgets' process it is kept in the App Group, and the watch
    /// app sends it when it next runs. False when it changed nothing, or could not be kept.
    static func tap(_ change: Int, at now: Date = Date()) async -> Bool {
        if let inApp = process.inApp { return await inApp(change) }
        guard let folder = WatchGroup.folder else { return false }
        return WatchSharedFile(directory: folder).tap(change, at: now)
    }

    /// What the faces and cards show; nil when the file cannot be opened yet.
    nonisolated static func shared() -> WatchShared? {
        WatchGroup.folder.map(WatchSharedFile.init(directory:))?.read()
    }
}
