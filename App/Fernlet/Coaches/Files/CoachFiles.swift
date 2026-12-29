import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation

/// A copy a coach gave this person of what they did together, as it is kept.
nonisolated struct CoachKeptCopy: Identifiable, Equatable, Sendable {
    let coachID: UUID
    let document: CopyDocument
    /// The clips that are here, by their id. The others come at another meeting.
    let clips: [UUID: CoachKeptFile]

    var id: UUID { document.id }
    /// When the coach made it.
    var made: Date { Date(timeIntervalSince1970: Double(document.made)) }
}

/// What the coaches handed over as files, for the pages: the list of ``CoachFileVault`` as last read, and the few things a person does with it.
///
/// Every question names the coach by their own id. While ``CoachMeetingFeature`` is off there is nothing; a decoy must not ask
/// (``FernletStore/mayShowCoaches``).
@MainActor
@Observable
final class CoachFiles {
    /// The app's one.
    static let shared = CoachFiles()

    /// The disk. A meeting writes to it away from the main actor, and calls ``refresh()`` when a file is done.
    @ObservationIgnored let vault: CoachFileVault
    private var shown: [CoachKeptFile] = []
    /// The documents that were read, by their stored file, so that a page doesn't open them for every frame.
    @ObservationIgnored private var documents: [UUID: CopyDocument] = [:]

    init(vault: CoachFileVault = CoachFileVault()) { self.vault = vault }

    /// Reads the list again. Reads nothing while the feature is off. A list that can't be read leaves the pages as they are.
    func refresh() {
        guard CoachMeetingFeature.isOn else { return }
        do {
            let files = try vault.files()
            if files != shown { shown = files }
        } catch {
            FernletAuditLog.log("coachFiles.unreadable")
        }
    }

    // MARK: Videos

    /// The videos of the coach `coachID` that are all here, the newest last. ``CoachKeptFile/date`` says when each arrived.
    func videos(from coachID: UUID) -> [CoachKeptFile] { saved(.video, from: coachID) }

    /// The coach's video `id`, once all of it is here.
    func video(_ id: UUID, from coachID: UUID) -> CoachKeptFile? { videos(from: coachID).first { $0.id == id } }

    // MARK: Copies

    /// The copies of the coach `coachID`, the newest first. One that can't be opened is left out.
    func copies(from coachID: UUID) -> [CoachKeptCopy] {
        let clips = Dictionary(saved(.clip, from: coachID).map { ($0.id, $0) }, uniquingKeysWith: { _, newer in newer })
        return saved(.copy, from: coachID).compactMap { entry in
            document(of: entry).map { copy in
                let named = Set(copy.clips.map(\.id))
                return CoachKeptCopy(coachID: coachID, document: copy, clips: clips.filter { named.contains($0.key) })
            }
        }.sorted { $0.made > $1.made }
    }

    /// Whether a copy of this coach names the clip `id`.
    func isClipNamed(_ id: UUID, from coachID: UUID) -> Bool {
        copies(from: coachID).contains { $0.document.clips.contains { $0.id == id } }
    }

    /// Keeps the copy in `item`. Its clips come after it. True when it was here already just as it is.
    func keepCopy(_ item: HandOverItem, from coachID: UUID) throws -> Bool {
        let files = try vault.files()
        let earlier = files.first { $0.coachID == coachID && $0.kind == .copy && $0.id == item.id }
        if let earlier, try vault.whole(earlier, most: HandOverItem.mostBytes) == item.document { return true }
        try vault.keep(item.document, as: .copy, id: item.id, from: coachID)
        refresh()
        return false
    }

    /// Deletes one copy with its clips, except clips that another copy has too.
    func deleteCopy(_ id: UUID, from coachID: UUID) throws {
        let all = copies(from: coachID), others = Set(all.filter { $0.id != id }.flatMap { $0.document.clips.map(\.id) })
        let gone = Set(all.first { $0.id == id }?.document.clips.map(\.id) ?? []).subtracting(others)
        try delete { $0.coachID == coachID && ($0.kind == .copy && $0.id == id || $0.kind == .clip && gone.contains($0.id)) }
    }

    /// Deletes every copy of the coach `coachID` and every clip.
    func deleteCopies(from coachID: UUID) throws { try delete { $0.coachID == coachID && $0.kind != .video } }

    // MARK: The coach

    /// Deletes everything the coach `coachID` handed over as a file, also what is half here.
    func deleteAll(from coachID: UUID) throws { try delete { $0.coachID == coachID } }

    /// For the delete-everything funnel.
    func reset() throws {
        (shown, documents) = ([], [:])
        try vault.reset()
    }

    private func delete(_ isMeant: (CoachKeptFile) -> Bool) throws {
        try vault.delete(where: isMeant)
        refresh()
        documents = documents.filter { kept in shown.contains { $0.blob == kept.key } }
    }

    private func saved(_ kind: CoachKeptFile.Kind, from coachID: UUID) -> [CoachKeptFile] {
        guard CoachMeetingFeature.isOn else { return [] }
        return shown.filter { $0.isSaved && $0.kind == kind && $0.coachID == coachID }
    }

    private func document(of entry: CoachKeptFile) -> CopyDocument? {
        if let known = documents[entry.blob] { return known }
        do {
            guard let item = HandOverItem(id: entry.id, kind: .copy, document: try vault.whole(entry, most: HandOverItem.mostBytes)) else { return nil }
            let copy = try CopyDocument(item)
            documents[entry.blob] = copy
            return copy
        } catch {
            FernletAuditLog.log("coachFiles.copy.unreadable")
            return nil
        }
    }
}

extension CoachFiles: CoachUnprinted {}
extension CoachKeptCopy: CoachUnprinted {}
