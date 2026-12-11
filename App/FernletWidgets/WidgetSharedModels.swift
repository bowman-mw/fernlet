// WidgetSharedModels.swift
// FernletWidgets
//
// DELIBERATE DUPLICATION (S3 wall): the widget extension is STANDALONE — it must NOT link the
// FernletKit umbrella product, because that single product also carries the sealed Private* stores,
// AIProviders, and CloudKitSync (an S3-wall regression vector and a WidgetKit memory hazard). The
// FernletShareExtension set this precedent (today in SharedRecipeInboxWriter.swift). The handful of
// types below therefore mirror their app-side twins byte-for-byte:
//
//   - `fernletAppGroupIdentifier`  mirrors SharedRecipeImportQueue.appGroupIdentifier /
//                                  SharedRecipeInboxWriter.appGroupIdentifier (documented dup #3)
//   - `WidgetCompanionState`       mirrors CompanionState raw values (FernletDomainModel/CompanionModels.swift)
//   - `WidgetCompanionEmotion`     mirrors the WIDGET-PUBLISHABLE CompanionEmotion raw values
//                                  (FernletDomainModel/CompanionEmotion.swift, `isWidgetPublishable`)
//   - `WidgetEmotionTimeline`      mirrors the day-scoped lookup `CompanionEmotionEngine.emotion(in:at:)`
//   - `WidgetSnapshot`             mirrors Fernlet/WidgetBridge.swift `WidgetSnapshot`
//   - `WidgetCompanionLook`        mirrors Fernlet/WidgetBridge.swift `WidgetSnapshot.CompanionLook`
//   - `PendingWidgetAction`        mirrors Fernlet/WidgetBridge.swift `PendingWidgetAction`
//   - `WidgetMapPicture`           mirrors Fernlet/World/Widget/WorldWidgetMapFile.swift `WorldWidgetMapPicture`
//                                  (declared in WidgetMapPicture.swift, with its reader)
//   - `WidgetDayKey`               mirrors FernletFoundation.FernletDate.dayKey ("yyyy-MM-dd", en_US_POSIX)
//   - JSON codecs                  mirror the app-group queue convention (iso8601 dates, sorted keys)
//
// Keep the values literally identical when touching either side — the shared JSON files in the
// `group.MBO.Fernlet` container are the only contract between the two processes.

import Foundation
import os

/// Subsystem log for the app-group bridge files: a failed optimistic bump or a dropped pending
/// action is named here rather than swallowed (R7). A `let` at file scope, shared by both stores.
private let widgetBridgeLog = Logger(subsystem: "com.fernlet", category: "widget-bridge")

/// The shared app-group id — documented duplicate of the app/share-extension constants (see the file
/// header). Every cross-process file in this target lives under this container.
let fernletAppGroupIdentifier = "group.MBO.Fernlet"

/// Raw-value mirror of the app's `CompanionState`.
///
/// Raw values are the persisted contract ("Thriving"/"Okay"/"Tired"/"Resting"/"Sick" — note the
/// capitalization); an unknown raw value decodes to nil and renders as the neutral companion.
enum WidgetCompanionState: String {
    case thriving = "Thriving"
    case okay = "Okay"
    case tired = "Tired"
    case resting = "Resting"
    case sick = "Sick"

    /// The localized state name — the ONLY form a person is ever shown or read.
    ///
    /// Display fork of the frozen token, mirroring `CompanionState.displayName` on the app side. The
    /// `rawValue` above is what the app writes into `WidgetSnapshot.companionStateRaw` and what this
    /// process re-parses out of it, so translating it would make every widget fail that parse and
    /// render the neutral fallback forever, with nothing in either process to show why. Reading
    /// `displayName` instead keeps the spoken and drawn word translatable while the wire byte stays
    /// English.
    ///
    /// No `bundle:` argument on purpose: this target is an app extension, not an SPM module, so
    /// `Bundle.main` already resolves to `App/FernletWidgets/Localizable.xcstrings`. Passing
    /// `.module` here would look for a resource bundle that does not exist.
    var displayName: String {
        switch self {
        case .thriving: String(localized: "companionState.thriving", defaultValue: "Thriving",
                               comment: "Companion wellbeing state: best of five")
        case .okay: String(localized: "companionState.okay", defaultValue: "Okay",
                           comment: "Companion wellbeing state: steady")
        case .tired: String(localized: "companionState.tired", defaultValue: "Tired",
                            comment: "Companion wellbeing state: running low")
        case .resting: String(localized: "companionState.resting", defaultValue: "Resting",
                              comment: "Companion wellbeing state: deliberately taking it easy")
        case .sick: String(localized: "companionState.sick", defaultValue: "Sick",
                           comment: "Companion wellbeing state: worst of five")
        }
    }
}

/// Raw-value mirror of the app's WIDGET-PUBLISHABLE `CompanionEmotion` cases (owner decision
/// 2026-09-24): the companion's momentary feeling, drawn over its state.
///
/// The raw values are the persisted contract, exactly as the app writes them into each
/// `EmotionMoment.emotionRaw`; an unknown raw value decodes to nil and the widget draws the plain
/// state face. Only seven of the app's twelve emotions ever reach this process — the body-signal
/// (`calm`, `frazzled`), friend-heart (`loved`, `comforted`) and petting (`playful`) ones stay in
/// the app, so they have no case here. `LocalizationBoundaryTests` pins this list against the app's
/// `isWidgetPublishable` set.
enum WidgetCompanionEmotion: String {
    case happy
    case sad
    case tired
    case sleepy
    /// Fast asleep after the bedtime wind-down (owner decision 2026-10-21) — see ``hidesTheDay``.
    case asleep
    case hungry
    case thirsty

    /// Whether this emotion hides how the day went — the twin of the app's
    /// `CompanionEmotion.hidesTheDay`. True only for ``asleep``: every family then draws the neutral
    /// night colour, writes and speaks "Asleep" with no state, drops the care reading, and the Lock
    /// Screen may draw it (it says nothing about the day).
    var hidesTheDay: Bool {
        self == .asleep
    }

    /// The emotion's localized standalone name ("Sleepy") — the display fork of the frozen token.
    ///
    /// No `bundle:` argument on purpose, as on ``WidgetCompanionState/displayName``: this target is an
    /// app extension, so `Bundle.main` is its own catalog.
    var displayName: String {
        switch self {
        case .happy: String(localized: "companionEmotion.happy", defaultValue: "Happy",
                            comment: "Companion feeling: cheerful. Shown beside the companion's state")
        case .sad: String(localized: "companionEmotion.sad", defaultValue: "Sad",
                          comment: "Companion feeling on a day the person tagged hard — sad WITH them, never disappointed")
        case .tired: String(localized: "companionEmotion.tired", defaultValue: "Tired",
                            comment: "Companion feeling: low on energy")
        case .sleepy: String(localized: "companionEmotion.sleepy", defaultValue: "Sleepy",
                             comment: "Companion feeling during the person's bedtime hours")
        case .asleep: String(localized: "companionEmotion.asleep", defaultValue: "Asleep",
                             comment: "Companion feeling once it has fallen asleep for the night. Says nothing about how the day went")
        case .hungry: String(localized: "companionEmotion.hungry", defaultValue: "Hungry",
                             comment: "Companion feeling when no meal has been logged in a while")
        case .thirsty: String(localized: "companionEmotion.thirsty", defaultValue: "Thirsty",
                              comment: "Companion feeling when water is behind the day's pace")
        }
    }

    /// The emotion as the second half of the spoken status ("feeling sleepy").
    var feelingPhrase: String {
        switch self {
        case .happy: String(localized: "companionEmotion.feeling.happy", defaultValue: "feeling happy",
                            comment: "Follows the companion's state: 'Okay, feeling happy'")
        case .sad: String(localized: "companionEmotion.feeling.sad", defaultValue: "feeling sad",
                          comment: "Follows the companion's state: 'Okay, feeling sad'. Sad with the person, never disappointed")
        case .tired: String(localized: "companionEmotion.feeling.tired", defaultValue: "feeling tired",
                            comment: "Follows the companion's state: 'Tired, feeling tired'")
        case .sleepy: String(localized: "companionEmotion.feeling.sleepy", defaultValue: "feeling sleepy",
                             comment: "Follows the companion's state: 'Okay, feeling sleepy'")
        case .asleep: String(localized: "companionEmotion.feeling.asleep", defaultValue: "fast asleep",
                             comment: "The companion's feeling once asleep. Never spoken after a state: an asleep companion is read as 'Asleep' alone")
        case .hungry: String(localized: "companionEmotion.feeling.hungry", defaultValue: "feeling hungry",
                             comment: "Follows the companion's state: 'Okay, feeling hungry'")
        case .thirsty: String(localized: "companionEmotion.feeling.thirsty", defaultValue: "feeling thirsty",
                              comment: "Follows the companion's state: 'Okay, feeling thirsty'")
        }
    }
}

/// The widget's twin of the app's day-scoped emotion lookup (`CompanionEmotionEngine.emotion(in:at:)`).
///
/// The rule is the cross-process contract, so it is copied, not reinvented: a moment applies from
/// its `at` onward, ONLY on its own local day. A snapshot from yesterday can therefore never draw
/// yesterday's feeling today — only the moments the app computed for today's date (the sleepy
/// night carried past midnight) can apply after the rollover.
enum WidgetEmotionTimeline {
    /// The emotion at `date`: the latest moment at or before it on the same local day, or nil.
    static func emotion(in moments: [WidgetSnapshot.EmotionMoment], at date: Date,
                        calendar: Calendar = .current) -> WidgetCompanionEmotion? {
        guard !moments.isEmpty else { return nil }
        let day = calendar.startOfDay(for: date)
        let current = moments.last { $0.at <= date && calendar.startOfDay(for: $0.at) == day }
        return current?.emotionRaw.flatMap(WidgetCompanionEmotion.init(rawValue:))
    }

    /// The upcoming instants at which the drawn emotion may change, after `date`, at most `limit`
    /// of them — one WidgetKit timeline entry each.
    static func transitionDates(in moments: [WidgetSnapshot.EmotionMoment], after date: Date,
                                limit: Int = 12) -> [Date] {
        guard limit > 0 else { return [] }
        return Array(moments.map(\.at).filter { $0 > date }.sorted().prefix(limit))
    }
}

/// The person's companion look, as the widget draws it: the app's `CompanionAppearance` as tokens and
/// resolved colours, and the Creation Studio pieces worn, already in their place.
///
/// Byte-identical twin of the app-side `WidgetSnapshot.CompanionLook` (App/Fernlet/WidgetBridge.swift):
/// the JSON keys are the contract. The two raw strings are the app's FROZEN `CompanionBodyStyle` and
/// `CompanionAccessory` tokens — never translated, never shown; an unknown token (a newer app's
/// cosmetic) falls back to the round body and no topper rather than failing the decode. A colour
/// is a resolved `#RRGGBB`, or nil when the slot follows the companion's state.
struct WidgetCompanionLook: Codable, Equatable {
    /// The app's `CompanionBodyStyle` token: "circle", "softBlob", "pear" or "puddle".
    var bodyStyleRaw: String
    /// The body's fixed colour, or nil to wear the state's colour (the app's default).
    var bodyColorHex: String?
    /// The app's `CompanionAccessory` token: "none", "sprout", "flower" or "glasses".
    var accessoryRaw: String
    /// The topper's fixed colour, or nil to wear the state's colour.
    var accessoryColorHex: String?
    /// The scarf's colour when the companion wears one, else nil. ADDITIVE (2026-10-24): the pixel
    /// companion draws the scarf as the map's does, so a file an older app wrote simply has none.
    var scarfColorHex: String? = nil
    /// The sleep cap's colour when the companion wears it, else nil. ADDITIVE (2026-10-25), like every
    /// key below: the built-in wardrobe in pixels (phone test W-02).
    var capColorHex: String? = nil
    /// The app's FROZEN `CompanionSideItem` token; nil holds nothing.
    var sideItemRaw: String? = nil
    /// The side item's colour, or nil for the design's bark.
    var sideItemColorHex: String? = nil
    /// The Creation Studio pieces worn, in their place and size on the 24 × 24 item frame (W-07).
    var items: [ItemArt]? = nil
    /// G8 (2026-11-15), ADDITIVE and optional, nil for today's look: the app's FROZEN
    /// `CompanionHairStyle` token and the hair's `#RRGGBB`, the `CompanionEyes` token and the eyes'
    /// colour, the `CompanionPattern` token and the `CompanionBackground` token.
    var hairRaw: String? = nil
    var hairColorHex: String? = nil
    var eyesRaw: String? = nil
    var eyeColorHex: String? = nil
    var patternRaw: String? = nil
    var backgroundRaw: String? = nil
    /// The FROZEN `CompanionFaceAccessory` token worn on the face beside the topper, ADDITIVE and
    /// optional; nil is none.
    var faceRaw: String? = nil
    /// The face piece's resolved `#RRGGBB`, or nil for the design's ink; ADDITIVE and optional.
    var faceColorHex: String? = nil

    /// One worn piece: its top-left cell in the companion's body coordinates, its size, its palette
    /// (`#RRGGBB`) and its row-major palette indices (−1 clear). Byte-identical twin of the app's
    /// `WidgetSnapshot.CompanionLook.ItemArt`; ``WidgetPixelLook/item(_:)`` drops a malformed one.
    struct ItemArt: Codable, Equatable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int
        var palette: [String]
        var pixels: [Int]
        /// Whether it sits on the head (a hat), so the sprout and the flower step aside.
        var coversHead: Bool
    }

    /// The plain companion: a round body in the state's colour with a fern sprout — the app's
    /// `CompanionAppearance.standard`, used before the app has published a look.
    static let standard = WidgetCompanionLook(bodyStyleRaw: "circle", bodyColorHex: nil,
                                              accessoryRaw: "sprout", accessoryColorHex: "#72A364")
}

/// The benign outbound snapshot the app mirrors into the app-group container.
///
/// PRIVACY: wellness score + water + macro grams + the companion's state and emotion tokens, name and
/// look, when a friend's gold hearts fade, and the stamp book's tokens and days ONLY —
/// never journal text, cycle, stress, or intimacy data, and never a place. The emotion timeline can reflect the day's
/// journal mood TAG, the meal and water logging gaps and the bedtime window; the body-signal emotions
/// never enter it. Written by the app's `WidgetSnapshotMirror` on every snapshot save and read back by
/// ``WidgetSnapshotStore`` on each timeline build; `dateKey` is what ``WidgetDayGate`` checks so a
/// stale snapshot never leaks yesterday's state into a new day.
struct WidgetSnapshot: Codable, Equatable {
    /// Today's macro totals in grams.
    ///
    /// Carried in the snapshot for future surfaces; no current widget family renders it (the
    /// rollover path zeroes it purely for coherence).
    struct MacroSummary: Codable, Equatable {
        var protein: Double
        var carbs: Double
        var fat: Double
    }

    /// One step of the companion's emotion timeline: from `at` on (that local day only), draw the
    /// emotion whose frozen token is `emotionRaw` — nil for the plain state face. Byte-identical to
    /// the app-side twin.
    struct EmotionMoment: Codable, Equatable {
        var at: Date
        var emotionRaw: String?
    }

    /// One stamp from the person's stamp book, as the stamp widget shows it. Byte-identical to the
    /// app-side twin. `kindRaw` is the app's FROZEN `SillyStatKind` token — never shown, never
    /// translated; an unknown token (a stat a newer app added) is skipped, never drawn.
    struct StampMoment: Codable, Equatable {
        /// The stat's frozen token ("bathtubIndex").
        var kindRaw: String
        /// The day the stamp was earned (`yyyy-MM-dd`).
        var dayKey: String
        /// When the app recorded it — the "Earned 9:12" of a stamp earned today.
        var earnedAt: Date
    }

    /// The band and score drawn with a given number of a friend's gold hearts still showing: the band's
    /// FROZEN `CompanionState` token and the care score. Byte-identical to the app-side twin.
    struct Band: Codable, Equatable {
        var stateRaw: String
        var score: Double
    }

    var companionStateRaw: String
    var score: Double
    var bottleCount: Int
    var hydrationTarget: Int
    var macroSummary: MacroSummary
    var dateKey: String
    var computedAt: Date
    /// The companion's emotions across the day (app side: `CompanionEmotionEngine.timeline`).
    /// ADDITIVE (2026-09-24) and optional: a file an older app wrote simply has no emotions.
    var companionEmotionTimeline: [EmotionMoment]? = nil
    /// The companion's name; nil when it has none. ADDITIVE (2026-10-21) and optional. Carried here
    /// even by a family that does not draw it, so the optimistic water bump's re-encode keeps it.
    var companionName: String? = nil
    /// The person's companion look; nil draws ``WidgetCompanionLook/standard``. ADDITIVE (2026-10-21).
    var companionLook: WidgetCompanionLook? = nil
    /// When each of a friend's gold hearts showing at publish time fades, earliest first — at most
    /// two (the app's `GoldHeartRules`: given in person, 12 hours each). ADDITIVE (2026-10-24) and
    /// optional; the widget draws a gold heart only while its end is still ahead of the entry's date.
    var goldHeartEnds: [Date]? = nil
    /// The stamp book, oldest first, for the stamp widget. ADDITIVE (2026-10-24) and optional; nil or
    /// empty before the first stamp, and empty while a decoy is open.
    var stamps: [StampMoment]? = nil
    /// The day's protein, carbs and fat targets in grams, for the map widget's bars. ADDITIVE (2026-10-25)
    /// and optional: without them the bars read empty, never full.
    var macroTargets: MacroSummary? = nil
    /// The band and score with each number of gold hearts still showing: index 0 the day's own, index `n`
    /// lifted by `n` gold hearts (state map `companion-state-band#0`). An entry draws the index for the
    /// ``goldHeartEnds`` still ahead of its date, so the lift fades with the hearts. ADDITIVE (2026-12-01)
    /// and optional: without it the entry draws ``companionStateRaw`` and ``score``.
    var bandsByGoldHearts: [Band]? = nil

    var companionState: WidgetCompanionState? { WidgetCompanionState(rawValue: companionStateRaw) }

    /// The band drawn at `date`: the published band for the gold hearts whose ends are still ahead of it,
    /// else (an older app's file) the lifted pair of the publish moment.
    func band(at date: Date) -> Band {
        guard let bands = bandsByGoldHearts, !bands.isEmpty else {
            return Band(stateRaw: companionStateRaw, score: score)
        }
        let showing = WidgetHearts.gold(ends: goldHeartEnds ?? [], at: date)
        return bands[min(max(showing, 0), bands.count - 1)]
    }

    /// Gallery/placeholder preview content (never rendered from real data).
    static let placeholder = WidgetSnapshot(
        companionStateRaw: WidgetCompanionState.okay.rawValue,
        score: 0.6,
        bottleCount: 2,
        hydrationTarget: 4,
        macroSummary: MacroSummary(protein: 42, carbs: 118, fat: 31),
        dateKey: WidgetDayKey.current(),
        computedAt: Date()
    )
}

/// One inbound action row the widget appends for the app to drain.
///
/// Mirrors SharedRecipeImportQueue's file-based handoff; the app applies it idempotently by row id
/// against the row's OWN `dateKey` (day-rollover safety). `action` is a string discriminator —
/// ``waterPlusOne`` is the only value today.
struct PendingWidgetAction: Codable, Identifiable, Equatable {
    static let waterPlusOne = "waterPlusOne"

    var id: UUID
    var dateKey: String
    var action: String
    var createdAt: Date
}

/// Canonical "yyyy-MM-dd" day key — duplicate of FernletFoundation.FernletDate.dayKey.
///
/// Pinned to en_US_POSIX + Gregorian so both processes always agree on what "today" is; the key is
/// the join field for every app-group contract in this target (snapshot day gate, pending-action
/// rows, run-state day anchors).
enum WidgetDayKey {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func current(_ date: Date = Date()) -> String {
        formatter.string(from: date)
    }
}

/// Pure day-gate shared by the companion entry's water + mood accessors.
///
/// A mirrored snapshot only "counts" for a given timeline entry when its `dateKey` names the same
/// local day as the entry's date; a stale (previous-day) snapshot therefore reads as a fresh, empty
/// day — zero water and the neutral companion — until the app republishes. Kept as a free static
/// function (no WidgetKit / TimelineEntry types) so the gate is checkable in isolation and reused
/// verbatim by every family.
enum WidgetDayGate {
    static func snapshotReflectsDay(_ dateKey: String, at entryDate: Date) -> Bool {
        dateKey == WidgetDayKey.current(entryDate)
    }
}

/// Widget-side file plumbing for the app-group bridge: the shared container directory plus the JSON
/// codecs every bridge file uses.
///
/// Mirror of the app target's `WidgetBridgeFiles` (Fernlet/WidgetBridge.swift) — the encoder
/// settings (pretty-printed, sorted keys, ISO-8601 dates) are part of the cross-process file
/// contract, so keep both sides literally identical. When the app-group container is unavailable
/// (e.g. tests) it degrades to the temporary directory rather than crashing.
enum WidgetBridgeFiles {
    /// The `FernletWidgets/` directory inside the shared `group.MBO.Fernlet` container.
    static func containerDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: fernletAppGroupIdentifier)
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("FernletWidgets", isDirectory: true)
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Widget-side reader (+ optimistic writer) for the mirrored snapshot. Reads are nil-tolerant: a
/// missing/corrupt/still-protected file simply yields the "open Fernlet" placeholder state.
///
/// The read half of the outbound bridge: the app's `WidgetSnapshotMirror` publishes
/// `WidgetSnapshot.json` into the app-group container, and ``FernletCompanionProvider`` reads it
/// here on every timeline build. The only widget-side WRITE is the optimistic +1-water bump — the
/// app remains the source of truth and overwrites the file on its next save. All access is
/// `NSFileCoordinator`-guarded and failure-silent (`try?`), so a lost write costs at most one stale
/// render.
struct WidgetSnapshotStore {
    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.fileURL = (directory ?? WidgetBridgeFiles.containerDirectory(fileManager: fileManager))
            .appendingPathComponent("WidgetSnapshot.json")
    }

    /// The mirrored snapshot, or nil when there is none (missing/corrupt/protected file).
    func read() -> WidgetSnapshot? {
        var result: WidgetSnapshot?
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges, error: &coordinatorError) { url in
            guard fileManager.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let decoded = try? WidgetBridgeFiles.makeDecoder().decode(WidgetSnapshot.self, from: data) else { return }
            result = decoded
        }
        // Coordination failure means the block never ran; the caller falls through to the placeholder,
        // but "we could not coordinate" must not read as "there is no snapshot".
        if let coordinatorError {
            widgetBridgeLog.error("snapshot read coordination failed: \(coordinatorError.localizedDescription, privacy: .public)")
        }
        return result
    }

    /// Optimistic +1-water bump so the widget updates instantly after the intent fires; the app is
    /// the source of truth and republishes the real snapshot on its next save/foreground.
    func applyOptimisticWaterPlusOne(dayKey: String) {
        // The day key is the join field for every app-group contract here; an empty one would stamp a
        // snapshot no day gate can ever match (R5: validate at entry).
        guard dayKey.isEmpty == false else { return }
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges,
                               writingItemAt: fileURL, options: .forReplacing,
                               error: &coordinatorError) { readURL, writeURL in
            guard fileManager.fileExists(atPath: readURL.path),
                  let data = try? Data(contentsOf: readURL),
                  var snapshot = try? WidgetBridgeFiles.makeDecoder().decode(WidgetSnapshot.self, from: data) else { return }
            if snapshot.dateKey == dayKey {
                snapshot.bottleCount = min(snapshot.bottleCount + 1, 30)
            } else {
                // Day rolled over since the app last published: show the fresh day's first bottle AND
                // drop yesterday's mood/score/macros. Re-stamping dateKey makes the mood day-gate pass
                // (WidgetDayGate.snapshotReflectsDay), so leaving companionStateRaw untouched would render
                // yesterday's companion all day until the app republishes. Empty raw → nil companionState
                // → the neutral "Fernlet" treatment; the app corrects with the real fresh-day snapshot on
                // next open. (Score/macros aren't rendered by the widget, but are zeroed to stay coherent.)
                // The emotion timeline stays: its lookup is scoped to each moment's own day, so none of
                // yesterday's moments can draw today, and today's (sleepy until wake) are clock-only.
                snapshot.dateKey = dayKey
                snapshot.bottleCount = 1
                snapshot.companionStateRaw = ""
                snapshot.score = 0
                snapshot.bandsByGoldHearts = nil
                snapshot.macroSummary = WidgetSnapshot.MacroSummary(protein: 0, carbs: 0, fat: 0)
            }
            snapshot.computedAt = Date()
            do {
                let encoded = try WidgetBridgeFiles.makeEncoder().encode(snapshot)
                try encoded.write(to: writeURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                // Recovery: leave the previous snapshot in place — the app republishes the true one on
                // its next save/foreground, so the cost is one stale render, not a lost log.
                widgetBridgeLog.error("optimistic water bump write failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        if let coordinatorError {
            widgetBridgeLog.error("optimistic water bump coordination failed: \(coordinatorError.localizedDescription, privacy: .public)")
        }
    }
}

/// Widget-side appender for the pending-action queue (the coordinated read-modify-write the share
/// extension's queue writer used until 2026-11-30; idempotent by row id).
///
/// The write half of the inbound bridge: ``WaterPlusOneIntent`` appends here, and the app drains the
/// same `PendingWidgetActions.json` via `FernletStore.processPendingWidgetActions()`. The
/// read-modify-write runs as one `NSFileCoordinator` transaction, and a duplicate row id is dropped
/// rather than appended twice.
struct PendingWidgetActionWriter {
    /// R3: hard cap on the app-group queue, and the byte-format twin of
    /// `PendingWidgetActionQueue.maxQueuedActions` in `App/Fernlet/WidgetBridge.swift` — the two
    /// processes write and read ONE file, so they must agree on both the number and what happens at
    /// it. Repeated taps are input-driven growth and the app, which drains the file, may stay closed
    /// for weeks; each append also rewrites the whole array inside the widget's tight memory budget.
    ///
    /// A full queue REFUSES the append (this returns `false`, and ``WaterPlusOneIntent`` then leaves
    /// the ring truthful) rather than evicting the oldest row: an already-queued tap was promised to
    /// the user when it was written, and dropping it silently is the one failure neither process can
    /// see. That is the app side's stated policy, and this is the same policy on the writing side.
    /// `WidgetBridgeTests.widgetWriterAndAppQueueAgreeOnTheQueueCap` pins the constant on both sides.
    static let maxQueuedActions = 512

    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.fileURL = (directory ?? WidgetBridgeFiles.containerDirectory(fileManager: fileManager))
            .appendingPathComponent("PendingWidgetActions.json")
    }

    /// Append one action row unless a row with the same id already exists (idempotent under retries).
    ///
    /// - Returns: `true` when the row is durably queued (or was already present), `false` when the
    ///   queue could not be written or is at ``maxQueuedActions`` — the caller must not pretend the
    ///   tap landed. Not `@discardableResult`: this is a success/failure signal (R7).
    func append(_ action: PendingWidgetAction) -> Bool {
        // The app drains rows by `dateKey` and dispatches on `action`; a row missing either is a row
        // the other process can only drop, so refuse it here rather than write it (R5).
        guard action.dateKey.isEmpty == false, action.action.isEmpty == false else { return false }
        var appended = false
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges,
                               writingItemAt: fileURL, options: .forReplacing,
                               error: &coordinatorError) { readURL, writeURL in
            var records: [PendingWidgetAction] = []
            if fileManager.fileExists(atPath: readURL.path),
               let data = try? Data(contentsOf: readURL),
               let decoded = try? WidgetBridgeFiles.makeDecoder().decode([PendingWidgetAction].self, from: data) {
                records = decoded
            }
            guard !records.contains(where: { $0.id == action.id }) else {
                appended = true          // already queued — the idempotent contract's success case
                return
            }
            // R3: enforce the cap where the input enters, exactly as the app-side twin does — refuse
            // the new tap rather than silently dropping an older one the user was already told landed.
            guard records.count < Self.maxQueuedActions else {
                widgetBridgeLog.error("pending-action queue full (cap \(Self.maxQueuedActions, privacy: .public)) — tap not queued")
                return
            }
            records.append(action)
            do {
                let encoded = try WidgetBridgeFiles.makeEncoder().encode(records)
                try fileManager.createDirectory(at: writeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try encoded.write(to: writeURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                appended = true
            } catch {
                // Recovery: report failure so the caller leaves the widget showing the truth; the row
                // is idempotent by id, so the user simply tapping again is a safe retry.
                widgetBridgeLog.error("pending-action append failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        if let coordinatorError {
            widgetBridgeLog.error("pending-action coordination failed: \(coordinatorError.localizedDescription, privacy: .public)")
            return false
        }
        return appended
    }
}
