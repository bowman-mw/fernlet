import Foundation
import Testing
// @testable for the internal `save`, which seeds the queue file directly.
@testable import AppServices

/// Guards the on-disk format and retry bookkeeping of the app-side recipe-URL import queue
/// (`FernletKit/Sources/AppServices/SharedRecipeImportQueue.swift`).
///
/// History, and why the suite keeps the name "Mirror": until 2026-11-30 `FernletShareExtension` held a
/// hand-copied twin of the queue (its own queue writer) and rewrote the whole queue file
/// on every share, so this suite read both source files and held the two shapes together (a missing
/// field in the twin had stripped `budgetDeferredDayKey` from every queued record). The extension no
/// longer writes this queue: a share now leaves one record file in the App-Group inbox, whose own twin
/// is held by `SharedRecipeInboxMirrorTests`. The source-comparing tests went with the deleted twin.
///
/// What stays is everything that exercises the app-side queue alone: the file's coder configuration and
/// whole-file rewrite keep every annotation, the cap keeps the NEWEST records, the container fallback
/// order is App Group, then Application Support, then tmp, and the retry budget is spent and refunded
/// as the drain expects.
struct SharedRecipeImportQueueMirrorTests {
    private static let appSourcePath = "FernletKit/Sources/AppServices/SharedRecipeImportQueue.swift"

    /// A fully-annotated record survives the queue file's coder configuration (pretty-printed, sorted
    /// keys, ISO-8601 dates) in both directions: every field the drain stamps comes back as written.
    @Test func annotatedRecordRoundTripsThroughTheQueueCoderConfiguration() throws {
        // Whole-second dates on purpose: the shared `.iso8601` strategy carries no fractional seconds,
        // so `Date()`'s sub-second component is truncated on BOTH sides. That is consistent, not a bug —
        // but it would make an equality assertion here fail for reasons that have nothing to do with the
        // mirror.
        let original = SharedRecipeImportRecord(
            url: URL(string: "https://example.com/stew")!,
            queuedAt: Date(timeIntervalSince1970: 1_699_000_000),
            attemptCount: 2,
            lastAttemptAt: Date(timeIntervalSince1970: 1_700_000_000),
            lastErrorDescription: "the quiet helper is resting",
            budgetDeferredDayKey: "2026-08-09"
        )

        // The queue file's conventions, as `SharedRecipeImportQueue` configures its own coders.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let reread = try decoder.decode([SharedRecipeImportRecord].self, from: try encoder.encode([original]))
        #expect(reread == [original])
        #expect(reread.first?.budgetDeferredDayKey == "2026-08-09")
    }

    /// A whole-file rewrite keeps the budget-deferral stamp, driven over a real queue file: the app
    /// stamps a record as budget-deferred, an unrelated URL is then appended by decoding the entire file
    /// and writing it back, and the stamp must still be there. A rewrite that dropped it would make the
    /// drain re-fetch the deferred page the same day (the bug the old extension twin once caused).
    @Test func wholeFileRewritePreservesBudgetDeferralStamps() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("shared-recipe-queue-\(UUID().uuidString)")
            .appendingPathComponent("SharedRecipeImports", isDirectory: true)
            .appendingPathComponent("PendingRecipeURLs.json")
        let queue = SharedRecipeImportQueue(fileURL: fileURL)

        let deferred = SharedRecipeImportRecord(url: URL(string: "https://example.com/deferred")!)
        #expect(queue.save([deferred]))
        #expect(queue.markBudgetDeferred(deferred, dayKey: "2026-08-09"))
        #expect(queue.records().first?.budgetDeferredDayKey == "2026-08-09", "precondition: the stamp did not land")

        // Decode the whole file, drop any prior record for the same URL, append a fresh one, and write
        // the whole array back.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let sharedURL = URL(string: "https://example.com/new-share")!
        var records = try decoder.decode([SharedRecipeImportRecord].self, from: try Data(contentsOf: fileURL))
        records.removeAll { $0.urlString == sharedURL.absoluteString }
        records.append(SharedRecipeImportRecord(url: sharedURL))
        try encoder.encode(records).write(to: fileURL, options: [.atomic])

        let afterRewrite = queue.records()
        #expect(afterRewrite.count == 2)
        #expect(
            afterRewrite.first(where: { $0.id == deferred.id })?.budgetDeferredDayKey == "2026-08-09",
            "the rewrite stripped the budget-deferral stamp — the drain will re-fetch the page today"
        )
        #expect(afterRewrite.contains { $0.urlString == sharedURL.absoluteString })

        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent().deletingLastPathComponent())
    }

    /// The cap keeps the NEWEST records: every trim takes the `suffix`, never the `prefix`, so a full
    /// queue drops its oldest import and never the one just added.
    @Test func theCapKeepsTheNewestRecords() throws {
        let appSource = try RepoRoot.source(Self.appSourcePath)
        #expect(
            appSource.contains("suffix(Self.maxQueuedImports)"),
            "the queue must keep the NEWEST records (suffix) when it trims to its cap"
        )
        #expect(!appSource.contains("prefix(Self.maxQueuedImports)"))
    }

    /// The queue falls back to Application Support BEFORE tmp when the App-Group container is
    /// unavailable: tmp is the purgeable last resort.
    @Test func theContainerFallbackChainEndsAtTmp() throws {
        let text = try RepoRoot.source(Self.appSourcePath)
        #expect(text.contains("group.MBO.Fernlet"), "the queue lost the App-Group identifier")
        #expect(text.contains("SharedRecipeImports"), "the queue lost its directory name")
        #expect(text.contains("PendingRecipeURLs.json"), "the queue lost its file name")
        let applicationSupport = try #require(text.range(of: "applicationSupportDirectory"))
        let temporary = try #require(text.range(of: "NSTemporaryDirectory"))
        #expect(
            applicationSupport.lowerBound < temporary.lowerBound,
            "the queue must fall back to Application Support BEFORE tmp"
        )
    }

    // MARK: - Retry-budget durability (2026-08-18 security round, findings M10 + L26)

    /// The drain used to spend a retry attempt only in its `catch`, so a record whose page killed the
    /// app — a watchdog kill on a pathological page, or a fetch that never returned — spent nothing
    /// and was retried on every single launch, forever. The attempt is now spent BEFORE the import.
    ///
    /// The second half is the part that is easy to get wrong: the transient `aiBudgetExhausted` arm
    /// must still not consume the budget, or three resting days silently delete a good queued recipe.
    @Test func attemptIsSpentBeforeTheImportAndRefundedOnBudgetDeferral() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("shared-recipe-queue-\(UUID().uuidString)")
            .appendingPathComponent("SharedRecipeImports", isDirectory: true)
            .appendingPathComponent("PendingRecipeURLs.json")
        let queue = SharedRecipeImportQueue(fileURL: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent().deletingLastPathComponent()) }

        guard let url = URL(string: "https://example.com/recipe") else {
            Issue.record("bad fixture URL")
            return
        }
        let record = SharedRecipeImportRecord(url: url)
        #expect(queue.save([record]))

        // 1. The attempt is durable the moment it starts — the state a process that never returns
        //    leaves behind.
        #expect(queue.markAttemptStarted(record))
        #expect(queue.records().first?.attemptCount == 1)
        #expect(queue.records().first?.lastAttemptAt != nil)

        // 2. Recording the failure must NOT count a second time, or the retry budget halves.
        #expect(queue.noteFailure(record, errorDescription: "Could not import that recipe."))
        #expect(queue.records().first?.attemptCount == 1, "noteFailure burned a second attempt")
        #expect(queue.records().first?.lastErrorDescription == "Could not import that recipe.")

        // 3. A budget deferral gives the started attempt back: transient, and not the page's fault.
        #expect(queue.markAttemptStarted(record))
        #expect(queue.records().first?.attemptCount == 2, "precondition: the second attempt did not land")
        #expect(queue.markBudgetDeferred(record, dayKey: "2026-08-18", refundingStartedAttempt: true))
        #expect(queue.records().first?.attemptCount == 1, "a budget miss must not consume a retry attempt")
        #expect(queue.records().first?.budgetDeferredDayKey == "2026-08-18")
    }

    /// `markAttemptStarted` deliberately does not self-destruct at the cap the way `markAttempt` does:
    /// removing the record before the import runs would delete one that is about to succeed. The
    /// drain's own attempt-cap check removes it on the next pass, before any fetch.
    @Test func startingAnAttemptNeverDeletesTheRecord() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("shared-recipe-queue-\(UUID().uuidString)")
            .appendingPathComponent("SharedRecipeImports", isDirectory: true)
            .appendingPathComponent("PendingRecipeURLs.json")
        let queue = SharedRecipeImportQueue(fileURL: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent().deletingLastPathComponent()) }

        guard let url = URL(string: "https://example.com/recipe") else {
            Issue.record("bad fixture URL")
            return
        }
        let record = SharedRecipeImportRecord(url: url, attemptCount: SharedRecipeImportQueue.maxImportAttempts - 1)
        #expect(queue.save([record]))
        #expect(queue.markAttemptStarted(record))
        #expect(queue.records().count == 1, "the record must survive its own attempt stamp")
        #expect(queue.records().first?.attemptCount == SharedRecipeImportQueue.maxImportAttempts)
    }
}
