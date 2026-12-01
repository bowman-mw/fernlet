import FernletDomainModel
import FernletExchange
import Foundation
import Testing
@testable import Fernlet

/// The Messages FILE attachment (2026-11-30, approved 2026-11-13): an item too long for a card's
/// 5,000-character URL goes into the conversation as its `.fernletrecipe` / `.fernletplan`
/// (`ExchangeMessageFile`), and Fernlet on the receiving iPhone opens that file into the same review
/// a card opens (`FernletExchangeFileItem`, `ExchangeFileOpenRequest`).
///
/// What is pinned here:
/// - **the trigger** — an item the card builder refuses for size builds a file, byte for byte the
///   packet's own encoding (what the Shortcuts export writes, so an older build imports it there);
/// - **the opener is total** — the sender's file opens as that item, and an unknown extension,
///   damaged, mislabelled or oversize bytes are `.invalid`, never an empty review;
/// - **the inbox cap is unchanged** — a file-borne record is held in memory, and the App Group
///   inbox still refuses a packet past the card's 12 KiB;
/// - the file name rule, the one-slot outgoing folder, the app's open request and the "Send in
///   Messages" offer.
///
/// What it cannot see: Messages. `MSConversation.insertAttachment`, the attachment bubble, Quick Look
/// and Share › Fernlet are hardware rows in `Docs/MessagesExtensionReleaseChecklist.md`.
@MainActor
@Suite(.serialized)
struct MessagesFileAttachmentTests {

    // MARK: - Sender: too long for a card → the exchange file

    @Test func aRecipeTooLongForACardBuildsItsRecipeFile() throws {
        let packet = try RecipeExchangePacket(recipe: RecipeMessagesCardOfferTests.oversizeRecipe(),
                                              foodItems: [], includesNotes: true)
        #expect(throws: ExchangePacketError.self) { try ExchangeMessageEnvelope(recipe: packet).messageURL() }

        let file = try ExchangeMessageFile(recipe: packet)
        #expect(file.kind == .recipe)
        #expect(file.data == (try packet.encodedData()), "the file is the packet's own bytes — the Shortcut's file")
        #expect(file.filename == "Forty-five long steps.fernletrecipe")
        #expect(file.typeIdentifier == "com.mbo.fernlet.recipe")
        #expect(file.data.count > ExchangeLimits.maxMessagePacketBytes)
    }

    @Test func aPlanTooLongForACardBuildsItsPlanFileWithTheSendersDay() throws {
        let packet = try Self.longPlanPacket(startDayKey: "2026-12-05")
        #expect(throws: ExchangePacketError.self) {
            try ExchangeMessageEnvelope(workoutPlan: packet, scheduledStartDayKey: "2026-12-05").messageURL()
        }
        let file = try ExchangeMessageFile(workoutPlan: packet)
        #expect(file.kind == .workoutPlan)
        #expect(file.filename == "Twelve weeks of notes.fernletplan")
        #expect(file.typeIdentifier == "com.mbo.fernlet.workout-plan")

        guard case .workoutPlan(let record) = FernletExchangeFileItem.resolve(data: file.data, pathExtension: "fernletplan") else {
            Issue.record("A plan file did not open as a plan.")
            return
        }
        #expect(record.packet == packet)
        #expect(record.suggestedStartDayKey == "2026-12-05", "the review opens on the sender's day, as a card's does")
    }

    @Test func aPlanWithNoFixedDaySuggestsNone() throws {
        let packet = try ExchangeMessageEnvelopeV2Tests.goldenWorkoutPacket()
        let file = try ExchangeMessageFile(workoutPlan: packet)
        guard case .workoutPlan(let record) = FernletExchangeFileItem.resolve(data: file.data, pathExtension: "fernletplan") else {
            Issue.record("A plan file did not open as a plan.")
            return
        }
        #expect(record.suggestedStartDayKey == nil)
    }

    // MARK: - Receiver: the file opens as itself, or as nothing

    @Test func theSendersRecipeFileOpensAsThatRecipeButNeverEntersTheInbox() throws {
        let packet = try RecipeExchangePacket(recipe: RecipeMessagesCardOfferTests.oversizeRecipe(),
                                              foodItems: [], includesNotes: true)
        let file = try ExchangeMessageFile(recipe: packet)
        guard case .recipe(let record) = FernletExchangeFileItem.resolve(data: file.data, pathExtension: "FernletRecipe") else {
            Issue.record("A recipe file did not open as a recipe (the extension is matched case-insensitively).")
            return
        }
        #expect(record.packet == packet)

        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(throws: ExchangePacketError.tooLarge, "the App Group inbox keeps the card's 12 KiB cap") {
            try FernletMessagesInboxStore(directory: directory).enqueue(packet)
        }
    }

    @Test func anythingElseOpensAsInvalid() throws {
        let recipe = try ExchangeMessageFile(recipe: ExchangeMessageEnvelopeV2Tests.goldenRecipePacket())
        let plan = try ExchangeMessageFile(workoutPlan: ExchangeMessageEnvelopeV2Tests.goldenWorkoutPacket())
        #expect(FernletExchangeFileItem.resolve(data: recipe.data, pathExtension: "json") == .invalid)
        #expect(FernletExchangeFileItem.resolve(data: recipe.data, pathExtension: "fernletplan") == .invalid)
        #expect(FernletExchangeFileItem.resolve(data: plan.data, pathExtension: "fernletrecipe") == .invalid)
        #expect(FernletExchangeFileItem.resolve(data: recipe.data.prefix(recipe.data.count / 2), pathExtension: "fernletrecipe") == .invalid)
        #expect(FernletExchangeFileItem.resolve(data: Data("not a recipe".utf8), pathExtension: "fernletrecipe") == .invalid)
        #expect(FernletExchangeFileItem.resolve(data: Data(), pathExtension: "fernletrecipe") == .invalid)
        let oversize = Data(repeating: 0x20, count: ExchangeLimits.maxRecipePacketBytes + 1)
        #expect(FernletExchangeFileItem.resolve(data: oversize, pathExtension: "fernletrecipe") == .invalid)

        var edited = try #require(String(data: recipe.data, encoding: .utf8))
        edited = edited.replacingOccurrences(of: "\"servings\":", with: "\"servings\":1")
        #expect(FernletExchangeFileItem.resolve(data: Data(edited.utf8), pathExtension: "fernletrecipe") == .invalid,
                "an edited file fails its hash")
    }

    @Test func theFileBoundsAreTheExchangeFileBounds() {
        #expect(FernletExchangeFileItem.maximumBytes(pathExtension: "fernletrecipe") == ExchangeLimits.maxRecipePacketBytes)
        #expect(FernletExchangeFileItem.maximumBytes(pathExtension: "FERNLETPLAN") == ExchangeLimits.maxWorkoutPlanPacketBytes)
        #expect(FernletExchangeFileItem.maximumBytes(pathExtension: "fernletmessage") == nil)
        #expect(FernletExchangeFileItem.maximumBytes(pathExtension: "") == nil)
    }

    // MARK: - File names

    @Test func fileNamesAreSafeAndBounded() {
        let recipe = ExchangeMessageFile.recipeFilenameExtension
        #expect(ExchangeMessageFile.filename(for: "Salad / dressing: v2\\b", pathExtension: recipe) == "Salad - dressing- v2-b.fernletrecipe")
        #expect(ExchangeMessageFile.filename(for: "   ", pathExtension: recipe) == "Fernlet.fernletrecipe")
        #expect(ExchangeMessageFile.filename(for: "..hidden", pathExtension: recipe) == "hidden.fernletrecipe")
        #expect(ExchangeMessageFile.filename(for: "Two\nlines", pathExtension: recipe) == "Two-lines.fernletrecipe")
        let long = ExchangeMessageFile.filename(for: String(repeating: "a", count: 200), pathExtension: recipe)
        #expect(long == String(repeating: "a", count: 60) + ".fernletrecipe")
    }

    // MARK: - The extension's one-slot outgoing folder

    @Test func theOutgoingFolderHoldsOneAttachmentAtATime() throws {
        let directory = try Self.temporaryDirectory().appendingPathComponent("Outgoing", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        let store = FernletMessagesOutgoingFileStore(directory: directory)
        let first = try ExchangeMessageFile(recipe: ExchangeMessageEnvelopeV2Tests.goldenRecipePacket())
        let second = try ExchangeMessageFile(workoutPlan: ExchangeMessageEnvelopeV2Tests.goldenWorkoutPacket())

        let firstURL = try store.write(first)
        #expect(firstURL.lastPathComponent == first.filename)
        #expect(try Data(contentsOf: firstURL) == first.data)
        let secondURL = try store.write(second)
        #expect(!FileManager.default.fileExists(atPath: firstURL.path), "a new attachment replaces the last one")
        #expect(try Data(contentsOf: secondURL) == second.data)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 1)

        #expect(store.clear())
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        #expect(store.clear(), "clearing an empty folder succeeds")
    }

    /// The wipe's call: the app clears the extension's outgoing folder under the Messages directory.
    @Test func theWipeClearsTheOutgoingAttachment() throws {
        let messages = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: messages) }
        let outgoing = messages.appendingPathComponent("Outgoing", isDirectory: true)
        let url = try FernletMessagesOutgoingFileStore(directory: outgoing)
            .write(ExchangeMessageFile(recipe: ExchangeMessageEnvelopeV2Tests.goldenRecipePacket()))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(FernletMessagesRecipeInboxCoordinator.clearOutgoingAttachment(messagesDirectory: messages))
        #expect(!FileManager.default.fileExists(atPath: outgoing.path))
    }

    // MARK: - The app: open request and review gateway

    @Test func anOpenedFileIsReviewedOnceAndLeavesNothingBehind() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = ExchangeFileOpenRequest.clearPendingRequest()
        let packet = try ExchangeMessageEnvelopeV2Tests.goldenRecipePacket()
        let file = try ExchangeMessageFile(recipe: packet)
        let url = directory.appendingPathComponent(file.filename)
        try file.data.write(to: url)

        #expect(ExchangeFileOpenRequest.request(from: url))
        guard case .recipe(let record) = ExchangeFileOpenRequest.consume() else {
            Issue.record("An opened recipe file did not resolve to its review.")
            return
        }
        #expect(record.packet == packet)
        #expect(ExchangeFileOpenRequest.consume() == nil, "one review per open")
        #expect(!FileManager.default.fileExists(atPath: ExchangeFileOpenRequest.slotDirectory().path))
        #expect(FileManager.default.fileExists(atPath: url.path), "a file outside Documents/Inbox is never removed")
    }

    @Test func anUnreadableOrForeignFileIsAnAlertOrNotOurs() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = ExchangeFileOpenRequest.clearPendingRequest()
        let garbage = directory.appendingPathComponent("Broken.fernletplan")
        try Data("{}".utf8).write(to: garbage)
        #expect(ExchangeFileOpenRequest.request(from: garbage))
        #expect(ExchangeFileOpenRequest.consume() == .invalid)

        let missing = directory.appendingPathComponent("Gone.fernletrecipe")
        #expect(ExchangeFileOpenRequest.request(from: missing))
        #expect(ExchangeFileOpenRequest.consume() == .invalid)

        #expect(!ExchangeFileOpenRequest.request(from: directory.appendingPathComponent("notes.json")))
        #expect(!ExchangeFileOpenRequest.request(from: try #require(URL(string: "fernlet://messages/recipe?id=x"))))
        #expect(ExchangeFileOpenRequest.consume() == nil)
    }

    @Test func theWipeDropsAWaitingFile() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = try ExchangeMessageFile(recipe: ExchangeMessageEnvelopeV2Tests.goldenRecipePacket())
        let url = directory.appendingPathComponent(file.filename)
        try file.data.write(to: url)
        #expect(ExchangeFileOpenRequest.request(from: url))
        #expect(ExchangeFileOpenRequest.clearPendingRequest())
        #expect(ExchangeFileOpenRequest.consume() == nil)
        #expect(!FileManager.default.fileExists(atPath: ExchangeFileOpenRequest.slotDirectory().path))
    }

    @Test func aReviewOpenedFromAFileHasNothingToClear() throws {
        let directory = try Self.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let inbox = FernletMessagesRecipeInboxCoordinator(directory: directory)
        #expect(!inbox.consume(id: UUID()), "a card's review still answers false for a record that is not there")
        #expect(FernletMessagesRecipeInboxCoordinator.openedFile.consume(id: UUID()))
        #expect(FernletMessagesRecipeInboxCoordinator.openedFile.consumeWorkout(id: UUID()))
    }

    // MARK: - The app's "Send in Messages" offer

    @Test func theShareScreenOffersTheFileForARecipeTooLongForACard() throws {
        let offer = FernletStore.messagesCardOffer(for: RecipeMessagesCardOfferTests.oversizeRecipe(), foodItems: [],
                                                   includesNotes: true)
        guard case .file(let packet) = offer else {
            Issue.record("A recipe too long for a card was not offered as a file: \(offer)")
            return
        }
        #expect((try ExchangeMessageFile(recipe: packet)).filename == "Forty-five long steps.fernletrecipe")
    }

    @Test func aRecipePastEvenTheFileBoundKeepsTheTooLongNote() {
        let steps = (0..<SharedRecipeLimits.maxSteps).map { index in
            RecipeStep(text: String((0..<52).map { _ in UUID().uuidString }.joined(separator: " ").prefix(1_900)) + " \(index)")
        }
        let recipe = RecipeDefinition(name: "Sixty very long steps", servings: 2, ingredients: [], source: "manual",
                                      createdAt: Date(timeIntervalSince1970: 1_779_664_800),
                                      updatedAt: Date(timeIntervalSince1970: 1_779_664_800), steps: steps)
        #expect(FernletStore.messagesCardOffer(for: recipe, foodItems: [], includesNotes: true) == .tooLarge)
    }

    // MARK: - Fixtures

    /// A plan of many days whose sessions carry 500 characters of incompressible notes each, starting
    /// on `startDayKey`: far past a card, well inside the plan file bound.
    static func longPlanPacket(startDayKey: String) throws -> WorkoutPlanExchangePacket {
        let note = { (0..<14).map { _ in UUID().uuidString }.joined(separator: " ").prefix(CoachPlanLimits.maxTextCharacters) }
        let days = (1...12).map { index in
            CoachPlanDay(dayIndex: index, title: "Day \(index)",
                         sessions: (0..<CoachPlanLimits.maxSessionsPerDay).map { _ in
                             CoachSession(title: "Strength", notes: String(note()))
                         })
        }
        let plan = CoachPlan(title: "Twelve weeks of notes", coachDisplayName: "Fernlet Coach",
                             startPolicy: .fixedDate(dayKey: startDayKey), days: days)
        return try WorkoutPlanExchangePacket(plan: plan)
    }

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MessagesFileAttachmentTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
