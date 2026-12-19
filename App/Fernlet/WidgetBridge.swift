// WidgetBridge.swift
// Fernlet
//
// App side of the FernletWidgets bridge (two JSON files in the group.MBO.Fernlet container):
//
//   OUT  FernletWidgets/WidgetSnapshot.json        — benign snapshot the widget renders, written by
//        `WidgetSnapshotMirror` from the SnapshotSaveCoordinator after-save hook + at store-ready,
//        followed by WidgetCenter.reloadTimelines.
//   IN   FernletWidgets/PendingWidgetActions.json  — action rows the widget's "+1 water" App Intent
//        appends; drained by `FernletStore.processPendingWidgetActions()` at the same two
//        ContentView points as the shared-recipe import queue.
//
// The map widget's picture (`FernletWidgets/WidgetMap.plist`, round 6b) is a third file with its own
// writer and rules — complete protection, never in a backup, deleted with the map history and in a
// decoy — in World/Widget/WorldWidgetMapFile.swift. This snapshot itself still never carries a place.
//
// The widget-extension twins of these types live in FernletWidgets/WidgetSharedModels.swift as a
// DELIBERATE standalone duplication (S3 wall: the widget must not link the FernletKit umbrella,
// which carries the sealed Private* stores). Keep both sides byte-identical: iso8601 dates,
// sorted keys, same field names.
//
// PRIVACY: the snapshot carries the wellness score, water count, macro grams, the companion's
// state and emotion tokens, when a friend's gold hearts fade, and the stamp book's tokens and days
// ONLY — never journal text, cycle data, stress readings, intimacy data or a place (those are sealed
// or device-held by design). The emotion timeline can reflect the day's journal mood TAG, the meal
// and water logging gaps, and the bedtime window; the body signals, a pet and a friend's heart never
// enter it (`CompanionEmotionInputs.widgetSafe`, `CompanionEmotion.isWidgetPublishable`).

import Foundation
import WidgetKit
import FernletFoundation

/// The benign outbound snapshot mirrored to the app-group container for the widget.
///
/// Carries only the wellness score, companion state and emotion timeline, water count, macro grams,
/// when a friend's gold hearts fade and the stamp book's tokens and days — never journal text, cycle,
/// stress or intimacy data (sealed by design), and never a place. Must stay
/// byte-identical to the widget-side twin in `FernletWidgets/WidgetSharedModels.swift` (deliberate
/// duplication; the widget cannot link the FernletKit umbrella).
struct WidgetSnapshot: Codable, Equatable {
    /// The day's protein/carbs/fat gram totals, in the widget's own minimal shape.
    ///
    /// Nested so the snapshot stays one self-contained JSON document; like the parent type it must
    /// stay byte-identical to the widget-side twin.
    struct MacroSummary: Codable, Equatable {
        var protein: Double
        var carbs: Double
        var fat: Double
    }

    /// One step of the companion's emotion timeline: from `at` on (that local day only), the widget
    /// draws the emotion whose FROZEN `CompanionEmotion` token is `emotionRaw` — nil for the plain
    /// state face. Byte-identical to the widget-side twin.
    struct EmotionMoment: Codable, Equatable {
        var at: Date
        var emotionRaw: String?
    }

    /// The person's companion as the widget draws it (owner decision 2026-10-21): body shape and
    /// topper as their FROZEN `CompanionBodyStyle` / `CompanionAccessory` tokens, and each colour as
    /// a resolved `#RRGGBB`, or nil where the slot follows the state. Built by
    /// `init(appearance:)`; byte-identical to the widget's `WidgetCompanionLook` (same JSON keys).
    struct CompanionLook: Codable, Equatable {
        var bodyStyleRaw: String
        var bodyColorHex: String?
        var accessoryRaw: String
        var accessoryColorHex: String?
        /// The scarf's colour when the companion wears one, else nil — the pixel companion draws it as
        /// the map's does. ADDITIVE (2026-10-24) and optional.
        var scarfColorHex: String? = nil
        /// The sleep cap's colour when the companion wears it, else nil (phone test W-02). ADDITIVE
        /// (2026-10-25) and optional, like every key below.
        var capColorHex: String? = nil
        /// The side item's FROZEN `CompanionSideItem` token; nil holds nothing.
        var sideItemRaw: String? = nil
        /// The side item's resolved colour, or nil for the design's bark.
        var sideItemColorHex: String? = nil
        /// The Creation Studio pieces worn, already in their place and size on the 24 × 24 item frame
        /// (W-07): never in a decoy session.
        var items: [ItemArt]? = nil
        /// G8 (2026-11-15), ADDITIVE and optional like the keys above, nil for today's look: the hair's
        /// FROZEN `CompanionHairStyle` token and `#RRGGBB`, the eyes' `CompanionEyes` token and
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

        /// One worn piece, as the painter draws it: its top-left cell in the companion's body
        /// coordinates, its size, its palette (`#RRGGBB`) and its row-major palette indices (−1 clear).
        /// A drawing the person made for their companion, nothing more. Byte-identical to the widget's
        /// `WidgetCompanionLook.ItemArt`.
        struct ItemArt: Codable, Equatable {
            var x: Int
            var y: Int
            var width: Int
            var height: Int
            var palette: [String]
            var pixels: [Int]
            /// Whether it sits on the head (a hat), so the sprout and the flower step aside.
            var coversHead: Bool

            /// The most colours a published piece keeps (the Studio's palette has sixteen); the widget
            /// reads no more than this either.
            static let maxPalette = 64
        }
    }

    /// One stamp from the device-local stamp book, as the stamp widget shows it (World build,
    /// `b4-new-stamp`): the stat's FROZEN `SillyStatKind` token, the day it was earned and when it was
    /// recorded. No name, no number, no Health figure — the widget resolves the name from the token in
    /// its own catalog. Byte-identical to the widget-side twin.
    struct StampMoment: Codable, Equatable {
        var kindRaw: String
        var dayKey: String
        var earnedAt: Date
    }

    /// The band and score the widget draws with a given number of a friend's gold hearts still showing:
    /// the band's FROZEN `CompanionState` token and the care score, 0...1. Byte-identical to the widget-side
    /// twin.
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
    /// The companion's emotions across the day, one moment per change, from local midnight through
    /// the next wake time (`CompanionEmotionEngine.timeline`). The widget adds a timeline entry at
    /// each moment, so a sleepy face appears at bedtime with the app closed.
    ///
    /// ADDITIVE (2026-09-24) and optional, so a file written by an older build decodes with no
    /// emotion and an older widget ignores the key. One time-stable field rather than a separate
    /// "emotion now": a now-value would change on the clock alone, and ``contentEquals(_:)`` would
    /// then either reload the widget on every background refresh or have to ignore it.
    var companionEmotionTimeline: [EmotionMoment]? = nil
    /// The companion's name, as the person gave it at onboarding; nil when it has none. The small
    /// card writes it under the state, the thought card beside it.
    ///
    /// ADDITIVE (2026-10-21) and optional, like the timeline: an older file decodes without it.
    var companionName: String? = nil
    /// The person's companion look (``CompanionLook``); nil draws the plain companion. ADDITIVE
    /// (2026-10-21) and optional.
    var companionLook: CompanionLook? = nil
    /// When each of a friend's gold hearts showing now fades, earliest first: at most two, each 12
    /// hours after it was given in person (`GoldHeartRules`). The widget draws a gold heart while its
    /// end is still ahead, and adds a timeline entry at each end so it fades on time with the app
    /// closed. ADDITIVE (2026-10-24) and optional; empty while a decoy is open.
    var goldHeartEnds: [Date]? = nil
    /// The stamp book, oldest first (``StampMoment``), for the stamp widget. ADDITIVE (2026-10-24) and
    /// optional; empty while a decoy is open. The book itself stays device-local (`SillyStampStore`):
    /// the app-group file is on this device too, and "Delete everything" deletes it.
    var stamps: [StampMoment]? = nil
    /// The day's protein, carbs and fat targets in grams, for the map widget's bars (`b4-new-map`, round
    /// 6b), as Home's status plate draws `macroSummary` against them. ADDITIVE (2026-10-25) and optional:
    /// without them the bars read empty, never full.
    var macroTargets: MacroSummary? = nil
    /// The band and score with each number of gold hearts still showing (``Band``): index 0 the day's own,
    /// index `n` lifted by `n` gold hearts, as many as ``goldHeartEnds`` holds (state map
    /// `companion-state-band#0`). The widget draws the index for the ends still ahead of each entry, so the
    /// lift fades on time with the app closed; ``companionStateRaw`` and ``score`` stay the lifted pair of
    /// the publish moment for an older widget. ADDITIVE (2026-12-01) and optional: without it the widget
    /// draws ``companionStateRaw`` and ``score``.
    var bandsByGoldHearts: [Band]? = nil
}

// MARK: - Content vs. metadata

/// What ``WidgetSnapshotMirror/publishIfContentChanged(_:)`` did.
///
/// Three answers, because the caller has three different things to say to whoever asked: the widget
/// was re-rendered, the widget was already right, or the app-group file could not be written at
/// all. P10 item 4's background refresh maps these straight onto what the system is told at
/// `setTaskCompleted(success:)`.
///
/// ## Concurrency
///
/// `nonisolated`; a plain enum.
nonisolated enum WidgetSnapshotPublication: Equatable, Sendable {

    /// The content differed, the file was written, and the widget timelines were reloaded.
    case reloaded

    /// The content was identical. The file was still written (for the fresh `computedAt`), and the
    /// timelines were deliberately NOT reloaded.
    case unchanged

    /// The app-group write failed, so nothing was reloaded — the widget keeps its last good
    /// snapshot, which is the correct degradation and never a data loss.
    case writeFailed
}

extension WidgetSnapshot {

    /// Whether two snapshots would make the widget render the same thing.
    ///
    /// **Why this is not `==`.** The synthesised `Equatable` includes `computedAt`, which
    /// `FernletStore.currentWidgetSnapshot()` stamps `Date()` at every construction — so two
    /// snapshots built a millisecond apart from an unchanged day are never `==`, and a publish path
    /// that used `==` to decide whether to reload the timelines would reload on every single
    /// publish. That is what the app does today on the foreground path (correct there: every caller
    /// is a persisted save), and exactly what plan §17.2 forbids the background refresh from doing —
    /// a `BGAppRefreshTask` that reloads the widget every fifteen minutes for no visible change
    /// spends the app's refresh budget on nothing.
    ///
    /// **The classification.** Every stored property of ``WidgetSnapshot`` is one or the other:
    ///
    /// | Field | Class | Why |
    /// | --- | --- | --- |
    /// | `companionStateRaw` | content | the companion the widget draws; `WidgetDayGate` blanks it on a stale day |
    /// | `score` | content | the score treatment reads it |
    /// | `bottleCount` | content | the water count the widget renders and its App Intent bumps |
    /// | `hydrationTarget` | content | the denominator of that count |
    /// | `macroSummary` | content | compared WHOLE; no family renders it today, but it is data the snapshot promises and a change in it is a real change |
    /// | `dateKey` | content | what `WidgetDayGate.snapshotReflectsDay` checks — the most important change there is |
    /// | `companionEmotionTimeline` | content | the faces the widget draws through the day; time-stable (built from local midnight on whole seconds), so an unchanged day compares equal |
    /// | `companionName` | content | written on the small and thought cards |
    /// | `companionLook` | content | the body, colour and topper every family draws |
    /// | `goldHeartEnds` | content | the gold hearts after the six; a new heart is a real change |
    /// | `stamps` | content | the stamp widget's book; a new stamp is a real change |
    /// | `macroTargets` | content | the map widget's protein, carbs and fat bars are drawn against them |
    /// | `bandsByGoldHearts` | content | the band and hearts the widget draws as each gold heart fades |
    /// | `computedAt` | **metadata** | stamped at construction, rendered by nothing |
    ///
    /// `WidgetSnapshotContentEqualityTests` pins that table — the field COUNT through `Mirror`, the
    /// per-field flips, and the one cell that proves `contentEquals` and `==` are different
    /// notions. A field added to the struct without a classification reds the count pin.
    ///
    /// **Floating point.** `score` is compared with `==` deliberately: both sides come from the
    /// same pure computation over the same day, so an unchanged day yields a bit-identical
    /// `Double`. The one value that would compare unequal to itself is `NaN`, which would make
    /// every refresh reload; `FernletScoring.compute` has no path to one, and a `NaN` reaching here
    /// is a scoring defect to fix there rather than to paper over here.
    ///
    /// - Parameter other: The snapshot to compare against — by convention the PREVIOUS one.
    /// - Returns: Whether the two would render identically.
    func contentEquals(_ other: WidgetSnapshot) -> Bool {
        companionStateRaw == other.companionStateRaw
            && score == other.score
            && bottleCount == other.bottleCount
            && hydrationTarget == other.hydrationTarget
            && macroSummary == other.macroSummary
            && dateKey == other.dateKey
            && companionEmotionTimeline == other.companionEmotionTimeline
            && companionName == other.companionName
            && companionLook == other.companionLook
            && goldHeartEnds == other.goldHeartEnds
            && stamps == other.stamps
            && macroTargets == other.macroTargets
            && bandsByGoldHearts == other.bandsByGoldHearts
    }
}

/// One inbound action row appended by the widget's App Intent (or the Siri water intent).
///
/// `dateKey` pins the action to the day it was tapped so a drain after midnight applies it to the
/// correct row; `id` is the idempotency key the queue dedupes on. Byte-format twin of the
/// widget-side writer.
struct PendingWidgetAction: Codable, Identifiable, Equatable {
    static let waterPlusOne = "waterPlusOne"

    var id: UUID
    var dateKey: String
    var action: String
    var createdAt: Date
}

/// Shared file locations + codecs for both bridge files.
///
/// One authoritative definition of the app-group container path and the iso8601/sorted-keys JSON
/// coding both sides of the bridge must agree on; used by ``WidgetSnapshotFileStore`` and
/// ``PendingWidgetActionQueue``.
enum WidgetBridgeFiles {
    /// Documented duplicate of SharedRecipeImportQueue.appGroupIdentifier (and the share-extension
    /// writer's copy) — keep all literals identical.
    static let appGroupIdentifier = "group.MBO.Fernlet"

    static func containerDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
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

/// Coordinated read/write of the mirrored snapshot file (`WidgetSnapshot.json`). Directory is
/// injectable for tests.
///
/// Every access goes through `NSFileCoordinator` because the app and the widget extension are
/// separate processes sharing the file. Writes use
/// `.completeFileProtectionUntilFirstUserAuthentication` so the Lock Screen widget can read after
/// first unlock, and are best-effort — a failed write only means a stale widget, never data loss.
/// `delete()` backs "delete everything" (leaving the file behind would keep the user's score
/// glowing on the Lock Screen after a wipe).
struct WidgetSnapshotFileStore {
    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.fileURL = (directory ?? WidgetBridgeFiles.containerDirectory(fileManager: fileManager))
            .appendingPathComponent("WidgetSnapshot.json")
    }

    /// Coordinated decode of the current snapshot; nil when missing or undecodable.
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
        return result
    }

    /// Coordinated atomic replace of the snapshot file.
    /// - Returns: whether the write (and the coordination) succeeded. R7: a success/failure value,
    ///   so it carries no `@discardableResult` — every caller branches on it.
    func write(_ snapshot: WidgetSnapshot) -> Bool {
        var success = false
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinatorError) { url in
            do {
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try WidgetBridgeFiles.makeEncoder().encode(snapshot)
                // Same protection class as SharedRecipeImportQueue: readable by the Lock-Screen
                // widget after first unlock despite the app's NSFileProtectionComplete default.
                try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                success = true
            } catch {
                // Best-effort mirror — a failed write only means a stale widget, never data loss.
            }
        }
        return success && coordinatorError == nil
    }

    /// Optimistic +1-water bump so a Siri/Shortcuts "log water" reflects instantly, exactly like the
    /// widget's own "+1" button (`WidgetSnapshotStore.applyOptimisticWaterPlusOne`). The app remains the
    /// source of truth and republishes the real snapshot on its next save/foreground. Kept byte-identical
    /// to the widget-side twin (same clamp, day-rollover branch, and write options).
    /// - Returns: whether the bumped snapshot was written. `false` means the widget still shows the
    ///   old count, so the caller must not claim the bump landed (the app's authoritative republish
    ///   corrects the file on the next foreground — which is why the failure is benign).
    func applyOptimisticWaterPlusOne(dayKey: String) -> Bool {
        var success = false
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
                // Yesterday's bands too, or the re-stamped day would draw them (`WidgetSnapshot.band(at:)`).
                snapshot.bandsByGoldHearts = nil
                snapshot.macroSummary = WidgetSnapshot.MacroSummary(protein: 0, carbs: 0, fat: 0)
            }
            snapshot.computedAt = Date()
            guard let encoded = try? WidgetBridgeFiles.makeEncoder().encode(snapshot) else { return }
            do {
                try encoded.write(to: writeURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                success = true
            } catch {
                FernletAuditLog.log("widget.optimisticWater.writeFailed",
                                    context: ["errorType": "\(type(of: error))"])
            }
        }
        return success && coordinatorError == nil
    }

    /// Removes the mirrored snapshot file. Called by "delete everything": the widget renders straight
    /// off these bytes, so without this the user's score, water count and macros keep glowing on the
    /// Home and Lock Screen after they were told the data was deleted.
    ///
    /// Deleting is not the same as republishing an empty snapshot. The republish only happens ~1s later
    /// via the debounced save, and the wipe CANCELS that save — but even without the cancel, a user who
    /// swipes the app away right after confirming (the expected behavior) would never reach it. These
    /// bytes also sit at `.completeFileProtectionUntilFirstUserAuthentication`, a weaker class than the
    /// app's own data, which is what makes leaving them behind worse than it looks.
    /// - Returns: whether the file is gone afterwards (R7: the wipe funnel reports a `false`).
    func delete() -> Bool {
        var success = false
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: fileURL, options: .forDeleting, error: &coordinatorError) { url in
            do {
                if fileManager.fileExists(atPath: url.path) {
                    try fileManager.removeItem(at: url)
                }
                success = true
            } catch {
                // Reported, not swallowed: a surviving snapshot file is the visible leak this exists to close.
            }
        }
        return success && coordinatorError == nil
    }
}

/// Coordinated reader/claimer of the widget's pending-action queue
/// (`PendingWidgetActions.json`). `append` exists for tests and the Siri water intent and
/// documents the byte format the widget-side writer produces.
///
/// The load-bearing operation is `claimAll()`: an atomic take-and-clear so a row is applied at
/// most once across overlapping drains (a crash between claim and apply loses at most one bottle
/// tap — preferred over double-logging). `clear()` backs "delete everything" so a pre-wipe tap
/// can't rebuild a day record on the next foreground. Directory is injectable for tests.
struct PendingWidgetActionQueue {
    /// R3: hard cap on the app-group queue. Rows arrive from OTHER processes (the widget's "+1"
    /// button, the Siri intent), so without a bound a stuck intent or an automation could grow the
    /// file without limit between two foregrounds. A full queue refuses the append (the Siri dialog
    /// then says it couldn't log) rather than silently dropping an older, already-promised tap.
    static let maxQueuedActions = 512

    private let fileManager: FileManager
    private let fileURL: URL

    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.fileURL = (directory ?? WidgetBridgeFiles.containerDirectory(fileManager: fileManager))
            .appendingPathComponent("PendingWidgetActions.json")
    }

    /// Non-destructive coordinated read of every queued row (use `claimAll()` to drain).
    func records() -> [PendingWidgetAction] {
        var result: [PendingWidgetAction] = []
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges, error: &coordinatorError) { url in
            guard fileManager.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let decoded = try? WidgetBridgeFiles.makeDecoder().decode([PendingWidgetAction].self, from: data) else { return }
            // R3: a file grown past the cap (tampering, or rows written before the cap existed) is
            // read back capped, so nothing downstream ever handles an unbounded array.
            result = Array(decoded.prefix(Self.maxQueuedActions))
        }
        return result
    }

    /// Idempotent by row id (a duplicate id is dropped) — mirrors the widget-side writer.
    /// - Returns: whether the row is durably queued (an already-present id counts as success). R7:
    ///   a success/failure value, so every caller branches on it — the Siri intent only claims the
    ///   log landed when this is `true`.
    func append(_ action: PendingWidgetAction) -> Bool {
        var success = false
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
                success = true  // already durably queued
                return
            }
            // R3: enforce the cap where the input enters (this file is written by other processes).
            guard records.count < Self.maxQueuedActions else {
                FernletAuditLog.log("widget.pendingActions.queueFull",
                                    context: ["cap": "\(Self.maxQueuedActions)"])
                return
            }
            records.append(action)
            success = write(records, to: writeURL)
        }
        return success && coordinatorError == nil
    }

    /// Atomically takes every queued row and clears the file in ONE coordinated read+write, so a
    /// row can never be applied twice across overlapping drains (idempotency by removal). A crash
    /// between claim and apply loses at most a bottle tap — preferred over double-logging.
    func claimAll() -> [PendingWidgetAction] {
        var claimed: [PendingWidgetAction] = []
        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges,
                               writingItemAt: fileURL, options: .forReplacing,
                               error: &coordinatorError) { readURL, writeURL in
            guard fileManager.fileExists(atPath: readURL.path) else { return }
            guard let data = try? Data(contentsOf: readURL),
                  let decoded = try? WidgetBridgeFiles.makeDecoder().decode([PendingWidgetAction].self, from: data) else {
                // Corrupt file: clear it so it can't wedge the queue forever (nothing recoverable).
                if !write([], to: writeURL) {
                    FernletAuditLog.log("widget.pendingActions.clearFailed", context: ["cause": "corruptFile"])
                }
                return
            }
            // R3: never hand back more than the cap, whatever the file holds.
            let capped = Array(decoded.prefix(Self.maxQueuedActions))
            // The clearing write is what makes the claim atomic: if it fails, the rows are still on
            // disk and WILL be re-claimed on the next drain, so returning them now would apply them
            // twice. A lost tap beats a doubled one (this type's stated preference).
            guard write([], to: writeURL) else {
                FernletAuditLog.log("widget.pendingActions.clearFailed", context: ["cause": "writeFailed"])
                return
            }
            claimed = capped
        }
        return claimed
    }

    /// Discards every queued row without applying it. Called by "delete everything": a widget "+1 cup"
    /// tapped before the wipe would otherwise drain on the next foreground and re-create a day record —
    /// silently rebuilding data the user just deleted, from a tap they made before deleting it.
    ///
    /// Returns false if the empty-array write or the coordination failed, so the wipe funnel can report
    /// the queue as incompletely cleared instead of promising a complete deletion that a surviving row
    /// silently undoes. Mirrors `SharedRecipeImportQueue.clear()`, which returns Bool and is checked.
    func clear() -> Bool {
        var coordinatorError: NSError?
        var success = false
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinatorError) { url in
            success = write([], to: url)
        }
        return success && coordinatorError == nil
    }

    /// - Returns: whether the file now holds exactly `records` (R7: every caller branches on it).
    private func write(_ records: [PendingWidgetAction], to url: URL) -> Bool {
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try WidgetBridgeFiles.makeEncoder().encode(records)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            // Best-effort: an unwritable queue file degrades to "widget taps apply on next drain".
            return false
        }
    }
}

/// Publishes the mirrored snapshot + pokes WidgetKit. Wired onto `FernletStore` from ContentView at
/// store-ready (nil in unit tests unless a test injects one, keeping the suite hermetic).
///
/// The store calls `publish` from the snapshot-save after-hook (and at activation), so the widget
/// tracks every persisted change; `clear()` is the delete-all leg — it reloads the timelines even
/// when the file delete failed, because a placeholder widget beats one still showing deleted data.
/// @MainActor: driven exclusively from the store's main-actor save path.
@MainActor
final class WidgetSnapshotMirror {
    /// The companion widget's kind — twin of the extension's `FernletWidgetKind.companion`.
    static let widgetKind = "FernletCompanion"
    /// The water widget's kind — twin of `FernletWidgetKind.water`.
    static let waterWidgetKind = "FernletWater"
    /// The water control's kind — twin of `FernletWidgetKind.waterControl`.
    static let waterControlKind = "FernletWaterControl"
    /// The stamp widget's kind — twin of `FernletWidgetKind.stamp`.
    static let stampWidgetKind = "FernletStamp"
    /// The map widget's kind — twin of `FernletWidgetKind.map` (`WorldWidgetMap.kind`).
    static let mapWidgetKind = WorldWidgetMap.kind

    private let fileStore: WidgetSnapshotFileStore
    private let reloadTimelines: () -> Void
    private let reloadDriveWidget: () -> Void

    /// - Parameters:
    ///   - directory: Where the snapshot file lives; nil uses the App Group container the widgets read
    ///     (`WidgetBridgeFiles.containerDirectory`).
    ///   - reloadTimelines: Reloads the widget surfaces after a publish or a clear (tests count the calls);
    ///     nil reloads every one (``reloadEverySurface()``).
    ///   - reloadDriveWidget: Reloads "Your drive" (tests count the calls). It reloads only when Sprout's
    ///     look changes (``publish(_:)``), not on every save: the drive widget's own count reloads it
    ///     as a drive goes, and a reload per save would spend its budget for nothing it draws.
    init(directory: URL? = nil, reloadTimelines: (() -> Void)? = nil, reloadDriveWidget: (() -> Void)? = nil) {
        self.fileStore = WidgetSnapshotFileStore(directory: directory)
        self.reloadTimelines = reloadTimelines ?? { Self.reloadEverySurface() }
        self.reloadDriveWidget = reloadDriveWidget ?? { WidgetCenter.shared.reloadTimelines(ofKind: WorldDriveWidget.kind) }
    }

    /// Reloads every surface that renders the snapshot: the four widgets and the Control Center control.
    /// One function so a new surface is added in one place, and the Siri water intent reloads the same
    /// set the mirror does. The map widget reloads only while the phone is unlocked (`WorldWidgetMap.reload`):
    /// its picture is locked away with the phone, so a reload then would draw it without its map.
    static func reloadEverySurface() {
        WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: waterWidgetKind)
        WidgetCenter.shared.reloadTimelines(ofKind: stampWidgetKind)
        WorldWidgetMap.reload()
        ControlCenter.shared.reloadControls(ofKind: waterControlKind)
    }

    /// Writes the snapshot and reloads the widget timelines; a failed write skips the reload
    /// (the widget keeps its last good snapshot). When Sprout's look changed — a new background, outfit
    /// or colour in Customize — "Your drive" reloads too, so it draws Sprout on the new scene.
    func publish(_ snapshot: WidgetSnapshot) {
        let previousLook = fileStore.read()?.companionLook
        guard fileStore.write(snapshot) else { return }
        reloadTimelines()
        if previousLook != snapshot.companionLook { reloadDriveWidget() }
    }

    /// Writes the snapshot, but reloads the widget timelines ONLY when the content changed.
    ///
    /// Plan §17.2's "reload timelines only on change", as one call. An ALTERNATIVE to
    /// ``publish(_:)`` rather than a replacement for it: the foreground path publishes on a
    /// persisted save, which is already a change by construction, and narrowing it would be a
    /// behaviour change to every widget update in the app. This is for the background refresh,
    /// which runs on the system's schedule rather than on a person's edit and therefore finds
    /// nothing to do most of the time.
    ///
    /// **It writes even when nothing changed**, deliberately. Two reasons, and the second is the
    /// load-bearing one:
    /// - the stamp: the file gains a fresh `computedAt`, so anything later reading it can tell a
    ///   current snapshot from one the app stopped publishing hours ago;
    /// - the widget's own optimistic water bump writes a provisional `bottleCount` INTO this file
    ///   before the app has drained the action it queued. The refresh handler refuses to publish at
    ///   all while such an action is undrained (see `CompanionRefreshWiring`), so by the time this
    ///   runs the app's own count is the authoritative one and writing it is correct.
    ///
    /// The write is invisible without a reload — nothing renders `computedAt` — which is precisely
    /// what "no change" should look like.
    ///
    /// - Parameter snapshot: The snapshot to publish.
    /// - Returns: What happened, for the caller to report.
    func publishIfContentChanged(_ snapshot: WidgetSnapshot) -> WidgetSnapshotPublication {
        let previous = fileStore.read()
        guard fileStore.write(snapshot) else { return .writeFailed }
        guard let previous, previous.contentEquals(snapshot) else {
            // No previous snapshot is a CHANGE: the widget has nothing, or had it deleted, and a
            // first publish that did not reload would leave the placeholder up until something else
            // poked WidgetKit.
            reloadTimelines()
            if previous?.companionLook != snapshot.companionLook { reloadDriveWidget() }
            return .reloaded
        }
        return .unchanged
    }

    /// Removes the mirrored snapshot and reloads the timelines so the widget re-renders from nothing.
    /// The reload runs even if the delete failed — a widget showing its placeholder is a better outcome
    /// than one still showing deleted data, and the caller reports the failure either way.
    /// - Returns: whether the mirrored file is gone (R7: the wipe funnel reports a `false`).
    func clear() -> Bool {
        let deleted = fileStore.delete()
        reloadTimelines()
        return deleted
    }

    /// Test/inspection hook.
    func currentSnapshot() -> WidgetSnapshot? { fileStore.read() }
}
