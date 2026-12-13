import FernletDomainModel
import Foundation

/// Limits for the deliberately small, privacy-filtered catalog the containing app publishes for
/// the Messages extension. These values are independent from file and message-envelope limits.
public nonisolated enum FernletMessagesCatalogLimits {
    public static let maxRecipes = 100
    public static let maxWorkouts = 100
    public static let maxWorkoutDays = 90
    /// Finished workouts at most, so the planned ones keep their room in ``maxWorkouts``.
    public static let maxFinishedWorkouts = 30
    /// Days of finished workouts, today included (owner, 2026-12-12: the last two weeks).
    public static let finishedWorkoutDays = 14
    public static let maxCatalogBytes = 1_024 * 1_024
}

/// Selection and search rules shared by the catalog reader and the Messages composer. The helper
/// operates only on the bounded catalog, so browsing can never expand access to a repository.
public nonisolated enum FernletMessagesRecipePicker {
    public static let compactRecipeLimit = 4
    public static let maxSearchCharacters = ExchangeLimits.maxCardTitleCharacters

    public static func compactEntries(
        in catalog: FernletMessagesCatalog,
        lastSelectedRecipeID: UUID?
    ) -> [FernletMessagesRecipeCatalogEntry] {
        var entries: [FernletMessagesRecipeCatalogEntry] = []
        if let lastSelectedRecipeID,
           let selected = catalog.recipes.first(where: { $0.packet.originContentID == lastSelectedRecipeID }) {
            entries.append(selected)
        }
        for entry in catalog.recipes.prefix(FernletMessagesCatalogLimits.maxRecipes) {
            guard entries.count < compactRecipeLimit,
                  entry.packet.originContentID != lastSelectedRecipeID else { continue }
            entries.append(entry)
        }
        return entries
    }

    public static func entries(
        matching query: String,
        in catalog: FernletMessagesCatalog
    ) -> [FernletMessagesRecipeCatalogEntry] {
        let normalized = String(query.prefix(maxSearchCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return catalog.recipes }
        return catalog.recipes.filter {
            $0.card.title.localizedCaseInsensitiveContains(normalized)
        }
    }
}

/// Workout selection follows the same bounded compact/search rules as recipes, without granting
/// the extension access to Fernlet's canonical planned-workout repository.
public nonisolated enum FernletMessagesWorkoutPicker {
    public static let compactWorkoutLimit = 4

    /// The compact panel's workouts, ``compactWorkoutLimit`` in all: finished ones first, then planned
    /// ones, some of each when there are both. `selected` stays on screen, in place of the last of its
    /// own kind when it would not have been shown.
    public static func compactEntries(
        in catalog: FernletMessagesCatalog,
        selected: FernletMessagesWorkoutCatalogEntry.Selection? = nil
    ) -> [FernletMessagesWorkoutCatalogEntry] {
        let finished = catalog.workouts.filter(\.isFinished)
        let planned = catalog.workouts.filter { !$0.isFinished }
        let finishedCount = min(finished.count, max(compactWorkoutLimit / 2, compactWorkoutLimit - planned.count))
        return shown(finished, count: finishedCount, selected: selected)
            + shown(planned, count: min(planned.count, compactWorkoutLimit - finishedCount), selected: selected)
    }

    /// The first `count` of `entries`, the last of them giving way to the selected one if it is further on.
    private static func shown(
        _ entries: [FernletMessagesWorkoutCatalogEntry], count: Int,
        selected: FernletMessagesWorkoutCatalogEntry.Selection?
    ) -> [FernletMessagesWorkoutCatalogEntry] {
        let first = Array(entries.prefix(count))
        guard let selected, !first.contains(where: { $0.selection == selected }),
              let picked = entries.first(where: { $0.selection == selected }) else { return first }
        return Array(first.dropLast()) + [picked]
    }

    public static func entries(
        matching query: String,
        in catalog: FernletMessagesCatalog
    ) -> [FernletMessagesWorkoutCatalogEntry] {
        let normalized = String(query.prefix(ExchangeLimits.maxCardTitleCharacters))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return catalog.workouts }
        return catalog.workouts.filter { $0.card.title.localizedCaseInsensitiveContains(normalized) }
    }
}

/// The versioned App Group document used only for Messages composition. It contains prebuilt
/// exchange packets and their derived picker metadata; it never gives the extension a repository.
public nonisolated struct FernletMessagesCatalog: Codable, Equatable, Sendable {
    public static let format = "fernlet.messages.catalog"
    public static let formatVersion = 1

    public var format: String
    public var formatVersion: Int
    public var generatedAt: Date
    public var recipes: [FernletMessagesRecipeCatalogEntry]
    public var workouts: [FernletMessagesWorkoutCatalogEntry]

    public init(
        generatedAt: Date = Date(),
        recipes: [FernletMessagesRecipeCatalogEntry],
        workouts: [FernletMessagesWorkoutCatalogEntry]
    ) throws {
        format = Self.format
        formatVersion = Self.formatVersion
        // JSON's ISO-8601 strategy has second precision. Normalize at construction so a decoded
        // catalog is equal to the document that was written and its timestamp stays portable.
        self.generatedAt = Date(timeIntervalSince1970: generatedAt.timeIntervalSince1970.rounded(.down))
        self.recipes = recipes
        self.workouts = workouts
        try validate()
    }

    public func encodedData() throws -> Data {
        try validate()
        let data = try FernletMessagesCatalogCoder.encode(self)
        guard data.count <= FernletMessagesCatalogLimits.maxCatalogBytes else {
            throw ExchangePacketError.tooLarge
        }
        return data
    }

    public static func decode(_ data: Data) throws -> FernletMessagesCatalog {
        guard data.count <= FernletMessagesCatalogLimits.maxCatalogBytes else {
            throw ExchangePacketError.tooLarge
        }
        let catalog = try FernletMessagesCatalogCoder.decode(FernletMessagesCatalog.self, from: data)
        try catalog.validate()
        return catalog
    }

    private func validate() throws {
        guard format == Self.format, formatVersion == Self.formatVersion,
              recipes.count <= FernletMessagesCatalogLimits.maxRecipes,
              workouts.count <= FernletMessagesCatalogLimits.maxWorkouts,
              workouts.filter(\.isFinished).count <= FernletMessagesCatalogLimits.maxFinishedWorkouts else {
            throw ExchangePacketError.unsupportedFormat
        }
        try recipes.forEach { try $0.validate() }
        try workouts.forEach { try $0.validate() }
    }
}

/// A recipe the Messages extension may display and insert. Its signed packet carries recipe notes
/// when present, so the catalog and recipient review preserve the sender's chosen instructions.
public nonisolated struct FernletMessagesRecipeCatalogEntry: Codable, Equatable, Sendable {
    public var packet: RecipeExchangePacket
    public var card: ExchangeCardMetadata

    public init(packet: RecipeExchangePacket) throws {
        self.packet = packet
        card = try ExchangeCardMetadata.recipe(from: packet)
        try validate()
    }

    fileprivate func validate() throws {
        let decoded = try RecipeExchangePacket.decode(packet.encodedData())
        let expectedCard = try ExchangeCardMetadata.recipe(from: decoded)
        guard decoded == packet, card == expectedCard else {
            throw ExchangePacketError.invalidPayload
        }
    }
}

/// A workout the Messages extension may display and insert: a planned one for its day, or one the
/// person finished in the last two weeks.
///
/// **No entry carries weights** (owner, 2026-12-12). A finished one also has no notes and no date on
/// anything that is sent: ``dayKey`` is when it was done, for the list on this phone only, and neither
/// the packet nor the card has it. An entry that breaks this is refused, on write and on read.
public nonisolated struct FernletMessagesWorkoutCatalogEntry: Codable, Equatable, Sendable {
    /// The day it is planned for, or the local day it was finished. A finished one's never leaves the phone.
    public var dayKey: String
    /// The packet the card is made from.
    public var packet: WorkoutPlanExchangePacket
    /// The card's checked title, sender and counts.
    public var card: ExchangeCardMetadata
    /// True for a finished workout; no key for a planned one, so an older catalog reads as it did.
    private var finished: Bool?
    /// True when some of a finished workout's lines aren't in the packet; no key otherwise. It says only
    /// that, never which, and stays in this list on the phone.
    private var linesLeftOut: Bool?

    /// Which entry is picked: the workout, with its kind and day, so two entries that somehow shared an
    /// id would still be two.
    public struct Selection: Hashable, Sendable {
        let originContentID: UUID
        let isFinished: Bool
        let dayKey: String
    }

    /// Whether it is a finished workout rather than a planned one.
    public var isFinished: Bool { finished == true }
    /// Whether the finished workout has lines this entry doesn't send, so the list can say so.
    public var leavesLinesOut: Bool { linesLeftOut == true }
    /// The day the card suggests: a planned workout's own, none for a finished one.
    public var scheduledStartDayKey: String? { isFinished ? nil : dayKey }
    /// What the composer remembers when it is picked.
    public var selection: Selection {
        Selection(originContentID: packet.originContentID, isFinished: isFinished, dayKey: dayKey)
    }

    /// The entry for `packet`, planned for `dayKey` or finished on it.
    ///
    /// `leavesLinesOut` says that a finished workout has lines the packet leaves out.
    ///
    /// - Throws: ``ExchangePacketError/invalidPayload`` for a packet with weights, or a finished one with
    ///   notes or a day; the packet's or card's own validation error otherwise.
    public init(
        dayKey: String, packet: WorkoutPlanExchangePacket, isFinished: Bool = false, leavesLinesOut: Bool = false
    ) throws {
        self.dayKey = dayKey
        self.packet = packet
        finished = isFinished ? true : nil
        linesLeftOut = isFinished && leavesLinesOut ? true : nil
        card = try ExchangeCardMetadata.workoutPlan(from: packet, scheduledStartDayKey: isFinished ? nil : dayKey)
        try validate()
    }

    fileprivate func validate() throws {
        let decoded = try WorkoutPlanExchangePacket.decode(packet.encodedData())
        let expectedCard = try ExchangeCardMetadata.workoutPlan(from: decoded, scheduledStartDayKey: scheduledStartDayKey)
        let legacyCard = try ExchangeCardMetadata.workoutPlan(from: decoded)
        guard dayKey.count == 10, dayKey.allSatisfy({ $0.isNumber || $0 == "-" }), !decoded.includesWeights,
              card == expectedCard || card == legacyCard, !isFinished || Self.isDatelessAndNoteless(decoded) else {
            throw ExchangePacketError.invalidPayload
        }
    }

    /// Whether `packet` is one shared workout with no notes and no day of its own.
    private static func isDatelessAndNoteless(_ packet: WorkoutPlanExchangePacket) -> Bool {
        packet.sharedWorkout != nil && !packet.includesNotes && packet.plan.startPolicy == .onAccept
    }
}

/// How the composer says a workout's day: "Yesterday", "Today", "Tomorrow", or "Dec 8".
public nonisolated enum FernletMessagesWorkoutDay {
    /// `dayKey` in words, in `locale`, as seen at `now`. A key that isn't a date is returned as it is.
    public static func label(
        for dayKey: String, now: Date = Date(), timeZone: TimeZone = .current, locale: Locale = .current
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                                   to: calendar.startOfDay(for: date)).day else { return dayKey }
        guard abs(offset) <= 1 else {
            return date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
                .month(.abbreviated).day())
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .beginningOfSentence
        return formatter.localizedString(from: DateComponents(day: offset))
    }
}

/// Coordinated App Group access for the Messages catalog. Production never falls back to less
/// protected storage: an unavailable group is a failure, not a reason to use Application Support.
public nonisolated struct FernletMessagesCatalogFileStore {
    public static let appGroupIdentifier = "group.MBO.Fernlet"
    private static let filename = "MessagesCatalog.json"

    private let fileManager: FileManager
    private let fileURL: URL

    public init(fileManager: FileManager = .default, directory: URL) {
        self.fileManager = fileManager
        fileURL = directory.appendingPathComponent(Self.filename)
    }

    public static func productionDirectory(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)?
            .appendingPathComponent("FernletMessages", isDirectory: true)
    }

    public func read() throws -> FernletMessagesCatalog? {
        let data = try coordinatedRead()
        guard let data else { return nil }
        return try FernletMessagesCatalog.decode(data)
    }

    public func write(_ catalog: FernletMessagesCatalog) throws {
        try coordinatedWrite(catalog.encodedData())
    }

    public func clear() -> Bool {
        var succeeded = false
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: fileURL, options: .forDeleting, error: &coordinationError) { url in
            do {
                if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
                succeeded = true
            } catch {
                succeeded = false
            }
        }
        return succeeded && coordinationError == nil
    }

    private func coordinatedRead() throws -> Data? {
        var result: Data?
        var accessError: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: fileURL, options: .withoutChanges, error: &coordinationError) { url in
            guard fileManager.fileExists(atPath: url.path) else { return }
            do {
                let attributes = try fileManager.attributesOfItem(atPath: url.path)
                guard let size = attributes[.size] as? NSNumber,
                      size.intValue <= FernletMessagesCatalogLimits.maxCatalogBytes else {
                    accessError = ExchangePacketError.tooLarge
                    return
                }
                result = try Data(contentsOf: url)
            } catch {
                accessError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let accessError { throw accessError }
        return result
    }

    private func coordinatedWrite(_ data: Data) throws {
        var writeError: Error?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinationError) { url in
            do {
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: [.atomic, .completeFileProtection])
            } catch {
                writeError = error
            }
        }
        if let coordinationError { throw coordinationError }
        if let writeError { throw writeError }
    }
}

/// The JSON encode/decode seam for the App Group catalog document.
///
/// Pins the encoding the containing app writes and the Messages extension reads — two separate
/// processes, so the format is a contract rather than an implementation detail: `.sortedKeys` and
/// `.withoutEscapingSlashes` keep a re-encode of unchanged data byte-stable (no spurious rewrites),
/// and `.iso8601` is set on *both* sides so `generatedAt` round-trips independently of either
/// process's locale or of `JSONEncoder`'s default reference-date doubles. That strategy has only
/// second precision, which is why ``FernletMessagesCatalog`` floors its timestamp at construction —
/// otherwise a decoded catalog would not compare equal to the document that was written. Distinct
/// from the exchange-packet coder because the catalog carries a date and the packets do not.
private nonisolated enum FernletMessagesCatalogCoder {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }
}
