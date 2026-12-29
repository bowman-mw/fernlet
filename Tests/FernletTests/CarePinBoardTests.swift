import FernletLook
import Foundation
import Testing
import FernletDomainModel
import FernletUI
@testable import Fernlet

/// The Personal care pin board (owner, 2026-12-02): which groups are pinned up, a stamp's tilt, when
/// the whole board is stamped, what a tap feels like, the Care tile's words, and that a note never
/// draws a check for "not done".
///
/// The last two tests are source pins: a count that crept back onto the sheet, or a tile that says
/// "N of M" again, compiles and reads plausibly, so only a scan sees it.
@MainActor
struct CarePinBoardTests {

    private static func task(_ id: String, group: String, symbol: String = "checkmark.circle") -> PersonalCareTask {
        PersonalCareTask(id: id, label: id, systemImage: symbol, group: group)
    }

    // MARK: Groups

    /// Morning, Anytime, Evening, in that order, each with its own tasks in the person's order; a group
    /// with no tasks is not on the board.
    @Test func theBoardPinsUpOnlyGroupsWithTasks() {
        let tasks = [Self.task("b", group: "Evening"), Self.task("a", group: "Morning"), Self.task("c", group: "Evening")]
        let groups = CareBoardRules.groups(of: tasks)
        #expect(groups.map(\.group) == [.morning, .evening])
        #expect(groups.map { $0.tasks.map(\.id) } == [["a"], ["b", "c"]])
        #expect(CareBoardRules.groups(of: []).isEmpty)
    }

    /// A task whose group no build ever wrote is pinned under Anytime, as the rows filed it.
    @Test func anUnknownGroupIsPinnedUnderAnytime() {
        let groups = CareBoardRules.groups(of: [Self.task("x", group: "Midnight")])
        #expect(groups.map(\.group) == [.anytime])
    }

    /// The default list fills the board with every task exactly once.
    @Test func theDefaultTasksAllReachTheBoard() {
        let tasks = PersonalCareTask.defaultTasks
        let pinned = CareBoardRules.groups(of: tasks).flatMap(\.tasks).map(\.id)
        #expect(pinned.sorted() == tasks.map(\.id).sorted())
    }

    // MARK: The stamp

    /// The tilt is the sum of the id's Unicode scalars mod 13, minus 6: always −6…+6, the same every time.
    @Test func aStampsTiltIsStableAndSmall() {
        #expect(CareBoardRules.stampTilt(forTaskID: "") == -6)
        #expect(CareBoardRules.stampTilt(forTaskID: "a") == 97 % 13 - 6)
        #expect(CareBoardRules.stampTilt(forTaskID: "ab") == (97 + 98) % 13 - 6)
        #expect(CareBoardRules.stampTilt(forTaskID: "floss") == CareBoardRules.stampTilt(forTaskID: "floss"))
        let ids = PersonalCareTask.defaultTasks.map(\.id) + ["custom-6F1C2B7E-0000-4000-8000-000000000000", "é", "🪥"]
        for id in ids {
            #expect((-6...6).contains(CareBoardRules.stampTilt(forTaskID: id)), "\(id) tilts out of range")
        }
        #expect(Set(PersonalCareTask.defaultTasks.map { CareBoardRules.stampTilt(forTaskID: $0.id) }).count > 1,
                "every default stamp sits at the same angle")
    }

    /// A long id cannot overflow the sum: the remainder is taken as it goes.
    @Test func aLongIdStillTilts() {
        let long = String(repeating: "\u{10FFFF}", count: 4_000)
        #expect((-6...6).contains(CareBoardRules.stampTilt(forTaskID: long)))
    }

    /// The slip shows only when the board has notes and every one is stamped.
    @Test func allStampedNeedsEveryNote() {
        #expect(CareBoardRules.isAllStamped(taskIDs: ["a", "b"], done: ["a", "b"]))
        #expect(CareBoardRules.isAllStamped(taskIDs: ["a"], done: ["a", "gone"]))
        #expect(!CareBoardRules.isAllStamped(taskIDs: ["a", "b"], done: ["a"]))
        #expect(!CareBoardRules.isAllStamped(taskIDs: ["a"], done: []))
        #expect(!CareBoardRules.isAllStamped(taskIDs: [], done: []))
        #expect(!CareBoardRules.isAllStamped(taskIDs: [], done: ["a"]))
    }

    /// A built-in task shows its sprite in the dashed ring; a task the person wrote shows an empty ring,
    /// never a check.
    @Test func aNoteNeverDrawsACheckForNotDone() {
        #expect(CareBoardNote.ringSprite(forSymbol: "checkmark.circle") == nil)
        #expect(CareBoardNote.ringSprite(forSymbol: "anything.else") == nil)
        #expect(CareBoardNote.ringSprite(forSymbol: "mouth") == PersonalCareSprites.sprite(forSymbol: "mouth"))
        for task in PersonalCareTask.defaultTasks {
            #expect(CareBoardNote.ringSprite(forSymbol: task.systemImage) != WorldSprites.check)
        }
    }

    // MARK: Feedback and the tile

    /// Stamping a note is `logged`, lifting a stamp is `tick` (the Home care card's pair); a tap that
    /// changed nothing is silent.
    @Test func aTapFeelsAsTheHomeCardsDoes() {
        #expect(HygieneSheet.toggleEvent(wasDone: false, isDone: true) == .logged)
        #expect(HygieneSheet.toggleEvent(wasDone: true, isDone: false) == .tick)
        #expect(HygieneSheet.toggleEvent(wasDone: false, isDone: false) == nil)
        #expect(HygieneSheet.toggleEvent(wasDone: true, isDone: true) == nil)
    }

    /// The Care tile says "none yet", then how many are stamped; the narrow tile the number alone.
    @Test func theCareTileCountsWhatWasDone() {
        #expect(CareBoardRules.tileWording(completed: 0, short: false) == .noneYet)
        #expect(CareBoardRules.tileWording(completed: 0, short: true) == .noneYet)
        #expect(CareBoardRules.tileWording(completed: -1, short: false) == .noneYet)
        #expect(CareBoardRules.tileWording(completed: 3, short: false) == .stamped(3))
        #expect(CareBoardRules.tileWording(completed: 3, short: true) == .count(3))
        #expect(CareBoardRules.tileWording(completed: 1, short: false) == .stamped(1))
    }

    /// The tile draws those words, and no longer "N of M" or "N/M".
    @Test func theCareTileNoLongerSaysOf() throws {
        let home = try RepoRoot.source("App/Fernlet/HomeView.swift")
        let start = try #require(home.range(of: "private func careState(short: Bool) -> Text {"))
        let state = home[start.lowerBound...].prefix(700)
        #expect(state.contains("CareBoardRules.tileWording(completed: store.personalCareProgress().completed, short: short)"))
        #expect(state.contains("Text(\"\\(count) stamped\")"))
        #expect(state.contains("Text(\"none yet\")"))
        #expect(!state.contains("progress.total"), "the Care tile counts against the total again")
    }

    /// The sheet shows the board with its approved lines, plays the tap's feedback through
    /// `FernletFeedback`, and shows no count of its own.
    @Test func theSheetShowsTheBoardAndNoCount() throws {
        let sheets = try RepoRoot.source("App/Fernlet/SharedSheets.swift")
        let start = try #require(sheets.range(of: "struct HygieneSheet: View {"))
        let sheet = String(sheets[start.lowerBound...])
        #expect(sheet.contains("SheetHeader(title: \"Personal care\", onDone: { dismiss() })"))
        #expect(sheet.contains("CarePinBoard(groups: CareBoardRules.groups(of: tasks), doneIDs: doneIDs, look: look, onToggle: toggle)"))
        #expect(sheet.contains("Text(\"Fresh board every morning. Nothing carries over.\")"))
        #expect(sheet.contains("Text(\"Change the notes in Settings › Personal care tasks.\")"))
        #expect(sheet.contains("FernletFeedback.system.play(event)"))
        #expect(!sheet.contains("personalCareProgress"), "the sheet counts the board")
        let board = try RepoRoot.source("App/Fernlet/World/Private/CarePinBoard.swift")
        #expect(board.contains("Text(\"All stamped for today.\")"))
        // A toggle says whether it is done; a counter (since 2026-12-11) says how far along it is.
        #expect(board.contains(".accessibilityValue(task.isCounter"))
        #expect(board.contains("? Text(\"\\(counts[task.id] ?? 0) of \\(task.targetCount)\")"))
        #expect(board.contains(": Text(isDone ? \"completed\" : \"not done yet\"))"))
        #expect(board.contains(".accessibilityAddTraits(isDone ? [.isSelected] : [])"))
        #expect(!board.contains("SillyStampBadge"), "the care stamp borrowed the Stamp book's gold disc")
        #expect(!board.contains("Image(systemName:"), "an SF Symbol on the pin board")
    }
}
