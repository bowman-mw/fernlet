import FernletDomainModel
import Foundation

/// A Fernlet item too large for a Messages card, as the file that travels in its place
/// (2026-11-30, the owner's "Messages FILE attachment", approved 2026-11-13).
///
/// A card carries one packet inside its `MSMessage.url`, which Apple caps at 5,000 characters
/// (``ExchangeLimits``). A recipe or plan past that — the composer's
/// ``ExchangePacketError/tooLarge`` — used to stop at "too large … export a file instead". Now the
/// same packet goes into the conversation as a file attachment: the iMessage app inserts it with
/// `MSConversation.insertAttachment`, and the app's recipe Share screen adds it to its Messages draft.
///
/// **The file is the existing exchange file, byte for byte.** A recipe is a `.fernletrecipe`
/// (`com.mbo.fernlet.recipe`) and a plan a `.fernletplan` (`com.mbo.fernlet.workout-plan`) holding
/// the packet's own ``RecipeExchangePacket/encodedData()`` / ``WorkoutPlanExchangePacket/encodedData()``
/// — exactly what the "Export recipe" / "Export workout plan" Shortcuts write. So a build that
/// predates this type still imports it through Shortcuts (or Files › Shortcuts), and the bounds are
/// the file bounds (``ExchangeLimits/maxRecipePacketBytes``, ``ExchangeLimits/maxWorkoutPlanPacketBytes``),
/// not the card's. No new format, version or type identifier exists for Messages.
///
/// A plan file carries the sender's day inside the plan itself (a one-day plan's
/// `startPolicy` is `.fixedDate`), so the recipient's review opens on it, as it does for a card's
/// `scheduledStartDayKey`; the recipient can still change it.
///
/// The type identifiers, extensions and file names are tokens and stay English (localization wall);
/// the name is the sender's own recipe or plan title.
public nonisolated struct ExchangeMessageFile: Equatable, Sendable {
    /// The recipe file's extension, declared with ``recipeTypeIdentifier`` in the app's Info.plist.
    public static let recipeFilenameExtension = "fernletrecipe"
    /// The plan file's extension, declared with ``workoutPlanTypeIdentifier`` in the app's Info.plist.
    public static let workoutPlanFilenameExtension = "fernletplan"
    /// The exported uniform type of a recipe file (`UTType.fernletRecipe` in the app).
    public static let recipeTypeIdentifier = "com.mbo.fernlet.recipe"
    /// The exported uniform type of a plan file (`UTType.fernletWorkoutPlan` in the app).
    public static let workoutPlanTypeIdentifier = "com.mbo.fernlet.workout-plan"
    /// The longest base name a file gets, before its extension.
    static let maxBaseNameCharacters = 60

    /// Which packet the file holds.
    public let kind: ExchangePacketKind
    /// The packet's own encoded bytes.
    public let data: Data
    /// The item's name, made safe for a file name, plus the kind's extension.
    public let filename: String

    /// The file's uniform type identifier, for `MFMessageComposeViewController.addAttachmentData`.
    public var typeIdentifier: String {
        switch kind {
        case .recipe: Self.recipeTypeIdentifier
        case .workoutPlan: Self.workoutPlanTypeIdentifier
        }
    }

    /// The `.fernletrecipe` for `packet`.
    ///
    /// - Throws: ``ExchangePacketError/tooLarge`` past the recipe file bound, or the packet's own
    ///   validation error.
    public init(recipe packet: RecipeExchangePacket) throws {
        kind = .recipe
        data = try packet.encodedData()
        filename = Self.filename(for: packet.recipe.name, pathExtension: Self.recipeFilenameExtension)
    }

    /// The `.fernletplan` for `packet`, named after the plan's title.
    ///
    /// - Throws: ``ExchangePacketError/tooLarge`` past the plan file bound, or the packet's own
    ///   validation error.
    public init(workoutPlan packet: WorkoutPlanExchangePacket) throws {
        kind = .workoutPlan
        data = try packet.encodedData()
        filename = Self.filename(for: packet.plan.title, pathExtension: Self.workoutPlanFilenameExtension)
    }

    /// `name` as a file name with `pathExtension`: trimmed, cut to `maxBaseNameCharacters` (60), with path
    /// separators, control characters and leading dots replaced, and "Fernlet" when nothing is left.
    /// One rule for the Shortcuts export and the Messages attachment, so both name a file alike.
    public static func filename(for name: String, pathExtension: String) -> String {
        let unsafe = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
        let joined = name.components(separatedBy: unsafe).joined(separator: "-")
        var base = String(joined.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxBaseNameCharacters))
        while base.hasPrefix(".") { base.removeFirst() }
        base = base.trimmingCharacters(in: .whitespaces)
        return (base.isEmpty ? "Fernlet" : base) + "." + pathExtension
    }
}

/// What Fernlet shows for a `.fernletrecipe` or `.fernletplan` someone opened in it — from a
/// Messages attachment (``ExchangeMessageFile``), Files, Mail or AirDrop — decided from the file's
/// bytes and extension alone.
///
/// The file-borne twin of ``FernletMessagesReceivedItem``, and like it **total and never
/// throwing**: an unknown extension, bytes past the kind's file bound, a packet of a version this
/// build does not know, a truncated or edited file and a hash that fails all come back ``invalid``.
/// The result is already the review record the app's Messages review sheets take, built with
/// ``FernletMessagesInboxRecord/init(openedFile:receivedAt:)`` — the FILE bound, not the review
/// inbox's card-sized one — and it is never enqueued: the app holds it in memory for one review.
public nonisolated enum FernletExchangeFileItem: Equatable, Sendable {
    /// A recipe whose packet passed every check.
    case recipe(FernletMessagesInboxRecord)
    /// A workout plan whose packet passed every check, suggesting the plan's own fixed start day.
    case workoutPlan(FernletMessagesWorkoutInboxRecord)
    /// Not a Fernlet exchange file, or bytes that failed a check.
    case invalid

    /// The most bytes a file with `pathExtension` may hold (case-insensitive), or `nil` when it is not
    /// a Fernlet exchange file. The opener checks this against the file's size before reading it.
    public static func maximumBytes(pathExtension: String) -> Int? {
        switch pathExtension.lowercased() {
        case ExchangeMessageFile.recipeFilenameExtension: ExchangeLimits.maxRecipePacketBytes
        case ExchangeMessageFile.workoutPlanFilenameExtension: ExchangeLimits.maxWorkoutPlanPacketBytes
        default: nil
        }
    }

    /// The review `data`, read from a file with `pathExtension`, gets.
    public static func resolve(data: Data, pathExtension: String) -> FernletExchangeFileItem {
        guard let maximum = maximumBytes(pathExtension: pathExtension), data.count <= maximum else { return .invalid }
        do {
            switch pathExtension.lowercased() {
            case ExchangeMessageFile.recipeFilenameExtension:
                return .recipe(try FernletMessagesInboxRecord(openedFile: RecipeExchangePacket.decode(data)))
            default:
                let packet = try WorkoutPlanExchangePacket.decode(data)
                return .workoutPlan(try FernletMessagesWorkoutInboxRecord(openedFile: packet))
            }
        } catch {
            return .invalid
        }
    }
}

/// Where the iMessage app puts an ``ExchangeMessageFile`` before handing it to
/// `MSConversation.insertAttachment`: `FernletMessages/Outgoing/<uuid>/<name>.fernletrecipe` in the
/// `group.MBO.Fernlet` container, written with `.completeFileProtection`.
///
/// It is the App Group rather than the extension's own temporary directory so the containing app's
/// "Delete everything" can reach it (``clear()``, a leg of the Messages inbox wipe): the extension
/// keeps nothing the app cannot delete. **It holds one attachment at a time.** Each ``write(_:)``
/// first removes the whole `Outgoing` folder — the previous attachment, which Messages copied into
/// its draft when it was inserted — so the folder never grows and no loop walks it. Production never
/// falls back: no App Group, no file.
public nonisolated struct FernletMessagesOutgoingFileStore {
    private let fileManager: FileManager
    private let directory: URL

    /// A store over `directory` (production: ``productionDirectory(fileManager:)``; tests: a temporary one).
    public init(fileManager: FileManager = .default, directory: URL) {
        self.fileManager = fileManager
        self.directory = directory
    }

    /// `FernletMessages/Outgoing` in the App Group container, or `nil` when the group is unavailable.
    public static func productionDirectory(fileManager: FileManager = .default) -> URL? {
        FernletMessagesCatalogFileStore.productionDirectory(fileManager: fileManager)?
            .appendingPathComponent("Outgoing", isDirectory: true)
    }

    /// Replaces the folder's contents with `file` and returns its URL, in a folder of its own so two
    /// items with the same name never collide.
    public func write(_ file: ExchangeMessageFile) throws -> URL {
        guard clear() else { throw CocoaError(.fileWriteUnknown) }
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(file.filename, isDirectory: false)
        try file.data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    /// Removes every outgoing attachment. True when nothing is left (including when nothing was there).
    public func clear() -> Bool {
        guard fileManager.fileExists(atPath: directory.path) else { return true }
        do {
            try fileManager.removeItem(at: directory)
            return true
        } catch {
            return false
        }
    }
}
