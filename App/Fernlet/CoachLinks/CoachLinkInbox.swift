import FernletFoundation
import Foundation

/// The device-only record of coach links: plans waiting for a decision, receipts of what was saved, and the
/// coaches whose links are switched off.
///
/// One JSON file with complete data protection, removed by the delete-everything funnel. Bounded: past
/// ``maxWaiting`` the oldest waiting plan goes (its link still works, or its coach can hand it over again),
/// past ``maxReceipts`` the oldest receipt. A file that can't be read throws and is left alone, so a link is
/// refused rather than saved twice.
@MainActor
@Observable
final class CoachLinkInbox {
    /// The app's inbox.
    static let shared = CoachLinkInbox()
    /// The most plans that wait.
    nonisolated static let maxWaiting = 20
    /// The most receipts kept.
    nonisolated static let maxReceipts = 200
    /// The most coaches that can be switched off.
    nonisolated static let maxReceivingOff = 200

    /// The waiting plans as last read or written. Read through ``waitingPlans(isDecoy:)``.
    private var waiting: [CoachLinkWaiting] = []
    @ObservationIgnored private let fileManager: FileManager
    @ObservationIgnored private let fileURL: URL?

    /// An inbox over `fileURL`, or over the app's own file.
    init(fileManager: FileManager = .default, fileURL: URL? = nil) {
        self.fileManager = fileManager
        self.fileURL = fileURL ?? Self.defaultURL(fileManager: fileManager)
    }

    /// The plans waiting for a decision, for a card to draw. None in a decoy, no link's while links are off, and
    /// none handed over while meeting a coach is. Observed; call ``refresh()`` when the screen appears.
    func waitingPlans(isDecoy: Bool) -> [CoachLinkWaiting] {
        guard !isDecoy else { return [] }
        return waiting.filter { $0.document == nil ? CoachLinksFeature.isOn : CoachMeetingFeature.isOn }
    }

    /// Reads the file again for ``waitingPlans(isDecoy:)``. Reads nothing while links and meetings are off.
    func refresh() {
        guard CoachLinksFeature.isOn || CoachMeetingFeature.isOn else { return }
        do {
            _ = try contents()
        } catch {
            FernletAuditLog.log("coachLink.inbox.unreadable")
        }
    }

    /// Everything kept.
    func contents() throws -> CoachLinkInboxContents {
        guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
        var found = CoachLinkInboxContents()
        if fileManager.fileExists(atPath: fileURL.path) {
            found = try JSONDecoder().decode(CoachLinkInboxContents.self, from: Data(contentsOf: fileURL))
        }
        show(found.waiting)
        return found
    }

    /// Changes what is kept, in one write: all of `change` is on disk afterwards, or none of it.
    func update(_ change: (inout CoachLinkInboxContents) -> Void) throws {
        guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
        var kept = try contents()
        change(&kept)
        kept.waiting = Array(kept.waiting.prefix(Self.maxWaiting))
        kept.receipts = Array(kept.receipts.prefix(Self.maxReceipts))
        kept.receivingOff = Array(kept.receivingOff.prefix(Self.maxReceivingOff))
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(kept).write(to: fileURL, options: [.atomic, .completeFileProtection])
        show(kept.waiting)
    }

    /// Removes the file, for the delete-everything funnel.
    func reset() throws {
        show([])
        guard let fileURL else { throw CocoaError(.fileNoSuchFile) }
        guard fileManager.fileExists(atPath: fileURL.path) else { return }
        try fileManager.removeItem(at: fileURL)
    }

    private func show(_ found: [CoachLinkWaiting]) {
        if waiting != found { waiting = found }
    }

    private static func defaultURL(fileManager: FileManager) -> URL? {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Fernlet", isDirectory: true)
            .appendingPathComponent("CoachLinkInbox.json", isDirectory: false)
    }
}

/// "Receive plans and recipes", coach by coach. On unless the person switched it off.
///
/// Keyed by the coach's id, never a name: a coach can rename themselves and stays switched off. Kept in
/// ``CoachLinkInbox``'s file.
@MainActor
struct CoachLinkReceivingChoices {
    /// Where the choices are kept.
    let inbox: CoachLinkInbox

    /// Whether links from the coach `coachID` are taken.
    func isReceiving(from coachID: UUID) throws -> Bool {
        try !inbox.contents().receivingOff.contains(coachID)
    }

    /// Switches links from the coach `coachID` on or off.
    func setReceiving(_ isOn: Bool, from coachID: UUID) throws {
        try inbox.update { kept in
            kept.receivingOff.removeAll { $0 == coachID }
            if !isOn { kept.receivingOff.insert(coachID, at: 0) }
        }
    }
}
