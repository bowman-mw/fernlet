import FernletExchange
import FernletFoundation
import Foundation

/// A `.fernletrecipe` or `.fernletplan` someone opened in Fernlet — the attachment a Messages card too
/// long for its URL travels as (``ExchangeMessageFile``, 2026-11-30), or the same file from Files, Mail
/// or AirDrop — held until the launch shell can present its review.
///
/// The app declares both types in `CFBundleDocumentTypes` with `LSSupportsOpeningDocumentsInPlace`
/// off, so iOS hands `onOpenURL` a copy in `Documents/Inbox`. ``request(from:fileManager:)`` moves
/// that copy, bounded by the kind's file limit, into a one-slot folder in the temporary directory
/// under an OPAQUE name (`<uuid>.fernletrecipe`, written with `.completeFileProtection`), removes
/// the Inbox copy, and records only that opaque name in the defaults — never the recipe's name, as
/// the Messages request records only an inbox identifier. ``consume(fileManager:)`` reads the slot
/// once, resolves it through ``FernletExchangeFileItem`` and empties the slot, so a review needs
/// nothing on disk after it opens: the record stays in memory and is never written to the App
/// Group inbox. A file past its bound, unreadable, or failing a check resolves to
/// ``FernletExchangeFileItem/invalid`` and an alert, never an empty review.
///
/// The request posts ``FernletMessagesRecipeImportRequest/requestNotification``, so the one consume
/// path that presents a Messages card's review presents this one too, with the same sheets.
nonisolated enum ExchangeFileOpenRequest {
    private static let pendingDefaultsKey = "fernlet.exchangeFile.pendingSlotName"
    /// Recorded when a file was handed over but could not be kept, so the consume still answers with
    /// an alert rather than silence.
    private static let unreadableMarker = "unreadable"

    /// The one-slot folder an opened file waits in.
    static func slotDirectory(fileManager: FileManager = .default) -> URL {
        fileManager.temporaryDirectory.appendingPathComponent("FernletOpenedExchangeFile", isDirectory: true)
    }

    /// Whether `url` is a Fernlet exchange file. When it is, its bytes move into the slot (see the
    /// type's discussion) and the review is requested; true even when the file could not be kept, so
    /// no other router claims it.
    static func request(from url: URL, fileManager: FileManager = .default) -> Bool {
        guard url.isFileURL,
              let maximum = FernletExchangeFileItem.maximumBytes(pathExtension: url.pathExtension) else { return false }
        let slotName: String
        do {
            slotName = try keep(url, maximumBytes: maximum, fileManager: fileManager)
        } catch {
            FernletAuditLog.log("exchangeFile.open.unreadable", context: ["error": String(describing: error)])
            slotName = unreadableMarker
        }
        removeInboxCopy(url, fileManager: fileManager)
        UserDefaults.standard.set(slotName, forKey: pendingDefaultsKey)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: FernletMessagesRecipeImportRequest.requestNotification, object: nil)
        }
        return true
    }

    /// The review the waiting file gets, or `nil` when none is waiting. Empties the slot either way.
    static func consume(fileManager: FileManager = .default) -> FernletExchangeFileItem? {
        let defaults = UserDefaults.standard
        guard let slotName = defaults.string(forKey: pendingDefaultsKey) else { return nil }
        defaults.removeObject(forKey: pendingDefaultsKey)
        defer { _ = clearSlot(fileManager: fileManager) }
        let url = slotDirectory(fileManager: fileManager).appendingPathComponent(slotName, isDirectory: false)
        guard slotName != unreadableMarker,
              FernletExchangeFileItem.maximumBytes(pathExtension: url.pathExtension) != nil else { return .invalid }
        do {
            return FernletExchangeFileItem.resolve(data: try Data(contentsOf: url), pathExtension: url.pathExtension)
        } catch {
            FernletAuditLog.log("exchangeFile.consume.unreadable", context: ["error": String(describing: error)])
            return .invalid
        }
    }

    /// Drops a waiting file and its pointer, for the delete-everything funnel. True when nothing is left.
    static func clearPendingRequest(fileManager: FileManager = .default) -> Bool {
        UserDefaults.standard.removeObject(forKey: pendingDefaultsKey)
        return clearSlot(fileManager: fileManager)
    }

    /// Copies `url` into a fresh slot under an opaque name, after checking its size against `maximumBytes`.
    private static func keep(_ url: URL, maximumBytes: Int, fileManager: FileManager) throws -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
        guard size >= 0, size <= maximumBytes else { throw ExchangePacketError.tooLarge }
        let data = try Data(contentsOf: url)
        guard data.count <= maximumBytes else { throw ExchangePacketError.tooLarge }
        guard clearSlot(fileManager: fileManager) else { throw CocoaError(.fileWriteUnknown) }
        let slot = slotDirectory(fileManager: fileManager)
        try fileManager.createDirectory(at: slot, withIntermediateDirectories: true)
        let name = UUID().uuidString + "." + url.pathExtension.lowercased()
        try data.write(to: slot.appendingPathComponent(name, isDirectory: false), options: [.atomic, .completeFileProtection])
        return name
    }

    /// Removes the system's copy when it sits in this app's `Documents/Inbox` — never a file opened
    /// from anywhere else.
    private static func removeInboxCopy(_ url: URL, fileManager: FileManager) {
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true).resolvingSymlinksInPath().path + "/"
        guard url.resolvingSymlinksInPath().path.hasPrefix(inbox) else { return }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            FernletAuditLog.log("exchangeFile.inboxCopy.removeFailed", context: ["error": String(describing: error)])
        }
    }

    private static func clearSlot(fileManager: FileManager) -> Bool {
        let slot = slotDirectory(fileManager: fileManager)
        guard fileManager.fileExists(atPath: slot.path) else { return true }
        do {
            try fileManager.removeItem(at: slot)
            return true
        } catch {
            return false
        }
    }
}
