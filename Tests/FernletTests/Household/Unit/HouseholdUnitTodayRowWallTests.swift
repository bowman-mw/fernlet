// HouseholdUnitTodayRowWallTests.swift
// A source wall. Plan section 11, "Today rows": "the transport protocol takes lasting rows only; a
// source test that no `HouseholdToday*` symbol is in CloudKitSync". Today rows (dishes on the table,
// tubs, walks) arrive with step 3 and pass only in person. This wall is written now, before they
// exist, so that no API that seals a row or hands one to a carrier can come to accept one later by
// accident: such a change has to edit this test, in view of a reviewer.

import Foundation
import Testing

@Suite struct HouseholdUnitTodayRowWallTests {
    private static let banned = "HouseholdToday"

    /// The text of one declaration: from the first line that holds `opening` to the brace that
    /// closes the first `{` after it. `nil` when the declaration is not found.
    private func declaration(_ opening: String, in text: String) -> String? {
        guard let start = text.range(of: opening) else { return nil }
        var depth = 0
        var seenBrace = false
        var index = start.lowerBound
        while index < text.endIndex {
            let character = text[index]
            if character == "{" {
                depth += 1
                seenBrace = true
            } else if character == "}" {
                depth -= 1
                if seenBrace, depth == 0 { return String(text[start.lowerBound ... index]) }
            }
            index = text.index(after: index)
        }
        return nil
    }

    @Test func theRepositoryIsFoundFromThisFile() throws {
        let root = try #require(HouseholdUnitRepoRoot.url())
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("FernletKit/Package.swift").path))
        #expect(FileManager.default.fileExists(
            atPath: root.appendingPathComponent("FernletKit/Sources/FernletHousehold/HouseholdRow.swift").path))
    }

    @Test func theCarrierSeamNamesNoTodayRow() throws {
        let transport = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdTransport.swift"))
        let seam = try #require(declaration("public protocol HouseholdTransporting", in: transport))
        #expect(seam.contains("func fetch("))
        #expect(seam.contains("func save("))
        #expect(!seam.contains(Self.banned))
        let record = try #require(declaration("public nonisolated struct HouseholdSealedRecord", in: transport))
        #expect(record.contains("var payload: Data"))
        #expect(!record.contains(Self.banned))
        // Nothing else a carrier is handed may name one either: the whole seam file.
        #expect(!transport.contains(Self.banned))
    }

    @Test func nothingThatSealsARowOrFillsTheOutboxNamesATodayRow() throws {
        let outbox = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletHousehold/HouseholdReplica+Outbox.swift"))
        let replicaSeal = try #require(declaration("public func seal(_ item: HouseholdOutboxItem", in: outbox))
        #expect(replicaSeal.contains("HouseholdSealedRecord"))
        #expect(!replicaSeal.contains(Self.banned))
        let outboxFunction = try #require(declaration("public mutating func outbox(now: Date", in: outbox))
        #expect(!outboxFunction.contains(Self.banned))
        let item = try #require(declaration("public nonisolated struct HouseholdOutboxItem", in: outbox))
        #expect(item.contains("HouseholdLastingRow"))
        #expect(!item.contains(Self.banned))
        // The whole outbox file: everything in it decides what goes on a shelf.
        #expect(!outbox.contains(Self.banned))

        let sealing = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletHousehold/HouseholdSealing.swift"))
        let sealer = try #require(declaration("nonisolated enum HouseholdSealer", in: sealing))
        #expect(sealer.contains("static func seal(_ rowBytes: Data"))
        #expect(!sealer.contains(Self.banned))
        #expect(!sealing.contains(Self.banned))
    }

    @Test func theLastingRowTypeAndTheSessionThatUploadsNameNoTodayRow() throws {
        let row = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletHousehold/HouseholdRow.swift"))
        let lasting = try #require(declaration("public nonisolated enum HouseholdLastingRow", in: row))
        #expect(lasting.contains("case authored(HouseholdAuthoredRow)"))
        #expect(lasting.contains("case joint(HouseholdJointRow)"))
        #expect(!lasting.contains(Self.banned))
        // Exactly two cases: a third would be a third kind of lasting row.
        #expect(lasting.components(separatedBy: "\n    case ").count == 3)
        let session = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletHousehold/HouseholdSession.swift"))
        #expect(session.contains("transport.save("))
        #expect(!session.contains(Self.banned))
    }

    @Test func noFileInCloudKitSyncNamesATodayRow() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/CloudKitSync")
        // A wall that scanned nothing proves nothing.
        #expect(sources.count >= 10, "scanned \(sources.count) files under CloudKitSync")
        let offenders = sources.filter { $0.value.contains(Self.banned) }.keys.sorted()
        #expect(offenders.isEmpty, "\(Self.banned) in \(offenders)")
    }

    @Test func noFileOfTheCarrierTheAccountsSeamOrTheLiveUpdatesNamesATodayRow() throws {
        // Step 2b's own files, named one by one where a rename would otherwise make the glob above miss
        // one without a word: the account's seam, and the household half of CloudKitSync.
        let account = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdAccount.swift"))
        #expect(account.contains("public protocol HouseholdDrawerCarrying"))
        #expect(!account.contains(Self.banned))
        let carrier = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/CloudKitSync")
            .filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("Household") }
        #expect(carrier.count >= 12, "scanned \(carrier.count) household files under CloudKitSync")
        #expect(carrier.values.contains { $0.contains("HouseholdTransporting") }, "the shelf's carrier is among them")
        #expect(carrier.filter { $0.value.contains(Self.banned) }.isEmpty)
        // What drives the session, and the drawer, which is never the household's either.
        let core = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
        let live = core.filter {
            let name = URL(fileURLWithPath: $0.key).lastPathComponent
            return name.hasPrefix("HouseholdRefresher") || name.hasPrefix("HouseholdDrawer")
        }
        #expect(live.count >= 6, "scanned \(live.count) files of the refresher and the drawer")
        #expect(live.filter { $0.value.contains(Self.banned) }.isEmpty)
    }

    /// The files of the core that name a today row: all of them, named here one by one, so that a further one
    /// has to edit this list in view of a reviewer. No lasting row's file is among them.
    private static let todayFiles: Set<String> = [
        "HouseholdTodayBoard.swift", "HouseholdTodayBoard+Passing.swift", "HouseholdTodayBoard+Persistence.swift",
        "HouseholdTodayBoard+Shares.swift", "HouseholdTodayBoard+Writing.swift", "HouseholdTodayBounds.swift",
        "HouseholdTodayDesk.swift", "HouseholdTodayKeys.swift", "HouseholdTodayKind.swift", "HouseholdTodayMessage.swift",
        "HouseholdTodayName.swift", "HouseholdTodayRoster.swift", "HouseholdTodayRow.swift", "HouseholdTodaySchedule.swift",
        "HouseholdTodayTalk.swift",
        // Walks together (step 4c): a walk others may join and who joined, on the board.
        "HouseholdTodayWalks.swift",
        // The table (step 3b) reads the board and writes dishes on it. What a dish says and what somebody said of one are in files
        // of their own, which name neither the board nor, the first of them, the drawer (`HouseholdTableWallTests`).
        "HouseholdTableDesk.swift", "HouseholdTableDesk+Acts.swift", "HouseholdTableReading.swift",
        // The fridge (step 4d) writes "fridge", "gone" and the cook's "off", and a dish made from a logged meal. A Mine tub's own
        // file names neither the board nor a today row (`HouseholdFridgeWallTests`).
        "HouseholdTableDesk+Fridge.swift",
    ]

    /// The names of the files in `sources` that name a today row.
    private func filesNamingOne(_ sources: [String: String]) -> Set<String> {
        Set(sources.filter { $0.value.contains(Self.banned) }.map { URL(fileURLWithPath: $0.key).lastPathComponent })
    }

    @Test func onlyTheListedFilesOfTheCoreNameATodayRow() {
        let core = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
        #expect(core.count >= 60, "scanned \(core.count) files")
        #expect(filesNamingOne(core) == Self.todayFiles)
        #expect(filesNamingOne(["/x/HouseholdReplica+Outbox.swift": "take(_ row: HouseholdTodayRow)", "/x/HouseholdRow.swift": "today"])
            == ["HouseholdReplica+Outbox.swift"], "the scan finds a planted one")
    }

    @Test func noFileThatNamesATodayRowNamesWhatFillsAShelf() {
        let today = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
            .filter { Self.todayFiles.contains(URL(fileURLWithPath: $0.key).lastPathComponent) }
        #expect(today.count == Self.todayFiles.count)
        for word in ["HouseholdTransporting", "HouseholdSealedRecord", "HouseholdSealer", "HouseholdOutbox", "CloudKit", "CKRecord"] {
            let offenders = today.filter { $0.value.contains(word) }.keys.sorted()
            #expect(offenders.isEmpty, "\(word) in \(offenders)")
        }
    }

    /// The radio's files (step 3a), the only ones of FernletSocial that name a today row: they carry what the
    /// core's desk says from one phone to another and know no shelf, no drawer and no carrier.
    private static let radioFiles: Set<String> = [
        "HouseholdCatchUpInbox.swift", "HouseholdCatchUpRadio.swift", "HouseholdCatchUpRadio+Air.swift",
        "HouseholdCatchUpRadio+Connections.swift", "HouseholdCatchUpTags.swift", "HouseholdCatchUpWire.swift",
    ]

    @Test func onlyTheRadioNamesATodayRowInFernletSocialAndItKnowsNoShelf() {
        let social = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletSocial")
        #expect(social.count >= 60, "scanned \(social.count) files")
        #expect(filesNamingOne(social) == Self.radioFiles)
        let radio = social.filter { Self.radioFiles.contains(URL(fileURLWithPath: $0.key).lastPathComponent) }
        for word in ["HouseholdTransporting", "HouseholdSealedRecord", "HouseholdSealer", "HouseholdOutbox", "HouseholdDrawer",
                     "HouseholdLocalStore", "CloudKit", "CKRecord"] {
            let offenders = radio.filter { $0.value.contains(word) }.keys.sorted()
            #expect(offenders.isEmpty, "\(word) in \(offenders)")
        }
    }

    @Test func theScannerFindsTheBannedWordWhenItIsThere() {
        // The wall's own negative test: the extraction and the search do find a planted symbol.
        let planted = """
        public protocol HouseholdTransporting: Sendable {
            func save(_ rows: [HouseholdTodayRow]) async
        }
        """
        let seam = declaration("public protocol HouseholdTransporting", in: planted)
        #expect(seam?.contains(Self.banned) == true)
        #expect(declaration("public protocol Missing", in: planted) == nil)
    }
}
