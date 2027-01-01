import CoreText
import FernletDomainModel
import FernletFoundation
import FernletLook
import Foundation
import Testing
@testable import Fernlet

/// The rules behind the watch's faces, cards and controls (watch plan step 11, picks B to F), run here because the iPhone
/// app compiles them, and the watch widgets' words and pictures, read off disk: that target has no tests of its own.
/// Nothing here is proof on a watch.
@MainActor
@Suite struct WatchPieceTests {
    typealias List = WatchListTests
    private static let folder = "App/FernletWatchWidgets/"

    static func shared(_ change: (inout WatchList) -> Void = { _ in }) -> WatchShared {
        var list = List.list()
        change(&list)
        var shared = WatchShared()
        shared.take(WatchListBody(list: list))
        return shared
    }

    // MARK: Sprout

    /// Five states, asleep, and the name alone. Asleep goes first and says nothing of the day.
    @Test func sproutSaysTheDaysStateOrAsleep() {
        let states: [CompanionState: WatchSproutWord] = [.thriving: .thriving, .okay: .okay, .tired: .tired, .resting: .resting, .sick: .sick]
        for (state, word) in states {
            let shared = Self.shared { $0.state = state.rawValue }
            #expect(WatchSproutWord(shared.today(at: List.at(10))) == word)
            #expect(WatchSproutWord(shared.today(at: List.at(23))) == .asleep)
            #expect(WatchSproutWord(shared.today(at: List.at(9, dayAfter: 1))) == .nameOnly, "yesterday's state is not today's")
        }
        #expect(WatchSproutWord(WatchShared().today(at: List.morning)) == .nameOnly)
        #expect(Set(states.values).union([.asleep, .nameOnly]) == Set(WatchSproutWord.allCases))
    }

    // MARK: Water

    @Test func theRingFillsToTheTargetAndNoFurther() {
        #expect(WatchDrops.share(bottles: 0, target: 4) == 0)
        #expect(WatchDrops.share(bottles: 2, target: 4) == 0.5)
        #expect(WatchDrops.share(bottles: 9, target: 4) == 1)
        #expect(WatchDrops.share(bottles: 2, target: 0) == 0 && WatchDrops.share(bottles: -1, target: 4) == 0)
    }

    /// The iPhone widget's rule, value for value: eight drops at most, one drop and "9 / 12" past that or at the largest text.
    @Test func theDropsFollowTheIPhonesRule() throws {
        #expect(WatchDrops(bottles: 2, target: 4, largestText: false) == .row(full: 2, of: 4))
        #expect(WatchDrops(bottles: 6, target: 4, largestText: false) == .row(full: 4, of: 4))
        #expect(WatchDrops(bottles: 2, target: 8, largestText: false) == .row(full: 2, of: 8))
        #expect(WatchDrops(bottles: 9, target: 12, largestText: false) == .count(9, of: 12))
        #expect(WatchDrops(bottles: 2, target: 4, largestText: true) == .count(2, of: 4))
        #expect(WatchDrops(bottles: 1, target: 0, largestText: false) == .count(1, of: 0))
        #expect(try RepoRoot.source("App/FernletWidgets/WidgetHeartsAndDrops.swift").contains("static let maxDrops = \(WatchDrops.mostDrops)"))
    }

    // MARK: Breathe's half hour

    /// 22:00 to 22:30 until the person sets their own, each night, and over at bedtime itself.
    @Test func windingDownIsTheHalfHourBeforeBedtime() {
        let night = WatchBedtime.standard
        let windows = night.windDowns(after: List.morning, nights: 3, calendar: List.calendar)
        #expect(windows == (0..<3).map { DateInterval(start: List.at(22, dayAfter: $0), end: List.at(22, 30, dayAfter: $0)) })
        for (hour, minute, winding) in [(21, 59, false), (22, 0, true), (22, 29, true), (22, 30, false), (23, 30, false), (10, 0, false)] {
            #expect(night.isWindingDown(at: List.at(hour, minute)) == winding, "\(hour):\(minute)")
        }
        // Looked at from inside it, tonight's is still the first.
        #expect(night.windDowns(after: List.at(22, 10), nights: 1).first == windows.first)
    }

    /// Across midnight, a bedtime after midnight, one the person moved, and no night at all.
    @Test func windingDownFollowsTheBedtimeOverMidnight() {
        let late = WatchBedtime(bedtimeMinute: 10, wakeMinute: 480)
        #expect(late.windDowns(after: List.at(20), nights: 1) == [DateInterval(start: List.at(23, 40), end: List.at(0, 10, dayAfter: 1))])
        #expect(late.isWindingDown(at: List.at(23, 50)) && late.isWindingDown(at: List.at(0, 5, dayAfter: 1)))
        #expect(!late.isWindingDown(at: List.at(0, 10, dayAfter: 1)))
        let midnight = WatchBedtime(bedtimeMinute: 0, wakeMinute: 420)
        #expect(midnight.windDowns(after: List.at(20), nights: 1) == [DateInterval(start: List.at(23, 30), end: List.at(0, dayAfter: 1))])
        let moved = WatchBedtime(Self.shared { $0.bedtimeMinute = 1_260 }.list)
        #expect(moved.isWindingDown(at: List.at(20, 45)) && !moved.isWindingDown(at: List.at(22, 10)))
        let none = WatchBedtime(bedtimeMinute: 600, wakeMinute: 600)
        #expect(none.windDowns(after: List.morning, nights: 3).isEmpty && !none.isWindingDown(at: List.at(9, 45)))
        #expect(WatchBedtime.standard.windDowns(after: List.morning, nights: 0).isEmpty)
    }

    // MARK: When a piece changes

    /// A timeline has an entry for each moment the piece says something else by itself, and for no other.
    @Test func eachPieceKnowsWhenItNextChanges() {
        let shared = Self.shared(), now = List.at(21)  // bed 22:00, awake 6:30
        #expect(WatchPiece.sprout.changes(shared, after: now) == [List.at(22, 30), List.at(0, dayAfter: 1), List.at(6, 30, dayAfter: 1)])
        #expect(WatchPiece.water.changes(shared, after: now) == [List.at(0, dayAfter: 1)])
        #expect(WatchPiece.workout.changes(shared, after: now) == [List.at(0, dayAfter: 1)])
        #expect(WatchPiece.breathe.changes(shared, after: now)
                == (0..<3).flatMap { [List.at(21, 30, dayAfter: $0), List.at(22, dayAfter: $0)] })
        // From inside the half hour its start is past.
        #expect(WatchPiece.breathe.changes(shared, after: List.at(21, 40)).first == List.at(22))
        #expect(WatchPiece.breathe.changes(Self.shared { $0.wakeMinute = $0.bedtimeMinute }, after: now).isEmpty)
        for piece in WatchPiece.allCases {
            let changes = piece.changes(shared, after: now)
            #expect(changes == changes.sorted() && changes.allSatisfy { $0 > now }, "\(piece)")
        }
    }

    /// Only the pieces whose content changed are drawn again: a face may redraw only so often in a day.
    @Test func aChangeRedrawsOnlyWhatItTouches() throws {
        let before = Self.shared(), now = List.morning
        func changed(_ after: WatchShared) -> Set<WatchPiece> { WatchPiece.changed(from: before, to: after, at: now) }
        #expect(changed(before).isEmpty, "the same list again redraws nothing")
        #expect(changed(Self.shared { $0.state = CompanionState.okay.rawValue }) == [.sprout])
        #expect(changed(Self.shared { $0.name = "Fern" }) == [.sprout])
        #expect(changed(Self.shared { $0.look?.bodyColorHex = "112233" }) == [.sprout])
        #expect(changed(Self.shared { $0.target = 5 }) == [.water])
        #expect(changed(Self.shared { $0.bedtimeMinute = 1_380 }) == [.sprout, .breathe])
        #expect(changed(Self.shared { $0.isRestDay = nil }) == [.workout])
        #expect(changed(Self.shared { $0.address = nil }).isEmpty, "no piece has a word that depends on it")
        var tapped = before
        let isCounted = tapped.add(WatchWaterTap(1, at: now))
        #expect(isCounted)
        #expect(changed(tapped) == [.water])
        // The iPhone then counts the bottle: the number stays, so nothing is drawn again.
        var counted = tapped
        counted.take(WatchListBody(list: { var list = List.list(); list.bottles = 4; return list }(), got: tapped.taps.map(\.id)))
        #expect(WatchPiece.changed(from: tapped, to: counted, at: now).isEmpty)
        var running = before
        running.workout = WatchWorkoutNow(running: .init(title: "Legs", exercise: "Squat", set: 1, of: 3))
        #expect(changed(running) == [.workout])
        // Erased on the iPhone: everything goes back to how it starts.
        #expect(changed(WatchShared()) == Set(WatchPiece.allCases))
    }

    /// The watch app's reloads: the changed kinds, the Water control with Water, and the Smart Stack's hint with the bedtime.
    @Test func theAppAsksForThoseReloadsAndNoOthers() throws {
        let source = try RepoRoot.source("App/FernletWatch/WatchPieceReloads.swift")
        #expect(source.contains("for piece in pieces { WidgetCenter.shared.reloadTimelines(ofKind: piece.rawValue) }"))
        #expect(source.contains("if pieces.contains(.water) { ControlCenter.shared.reloadControls(ofKind: WatchPiece.waterControl) }"))
        #expect(source.contains("if pieces.contains(.breathe) { WidgetCenter.shared.invalidateRelevance(ofKind: WatchPiece.breathe.rawValue) }"))
        #expect(!source.contains("reloadAll") && !source.contains("invalidateConfigurationRecommendations"))
        #expect(try RepoRoot.source("App/FernletWatch/FernletWatchApp.swift").contains("keeper = WatchPieceReloads.followedKeeper()"))
        let timeline = try RepoRoot.source(Self.folder + "WatchPieceTimeline.swift")
        #expect(timeline.contains("guard piece == .breathe, let shared = WatchWater.shared() else { return WidgetRelevance([]) }"))
        // The Water control's count of yesterday goes when Water's piece is made anew after midnight, and by nothing else here.
        #expect(timeline.components(separatedBy: "ControlCenter.shared.reloadControls").count == 2 && !timeline.contains("reloadTimelines"))
        #expect(timeline.contains("if piece == .water { ControlCenter.shared.reloadControls(ofKind: WatchPiece.waterControl) }"))
    }

    // MARK: What a tap opens

    @Test func eachPieceHasItsDoor() throws {
        #expect(WatchPiece.allCases.map(\.door) == [.today, .water, .workout, .breathe])
        for door in WatchDoor.allCases {
            #expect(WatchDoor(try #require(door.url)) == door)
        }
        for other in ["fernletwatch://open/", "fernletwatch://open/water/9", "fernletwatch://open/water?a=1", "fernlet://widget/water",
                      "https://open/water", "fernletwatch://close/water"] {
            #expect(WatchDoor(try #require(URL(string: other))) == nil, "\(other) opens something")
        }
        #expect(Set(WatchPiece.allCases.map(\.rawValue) + [WatchPiece.waterControl, WatchPiece.breatheControl]).count == 6)
    }

    /// A tap waits for the first screen, is answered once, and during a workout is dropped, not kept for after it.
    @Test func theDoorwayAnswersOnceAndNotDuringAWorkout() {
        let doorway = WatchDoorway()
        #expect(doorway.answer(duringWorkout: false) == nil)
        doorway.ask(for: .water)
        doorway.ask(for: .breathe)
        #expect(doorway.asked == .breathe && doorway.answer(duringWorkout: false) == .breathe)
        #expect(doorway.asked == nil && doorway.answer(duringWorkout: false) == nil)
        for door in WatchDoor.allCases {
            doorway.ask(for: door)
            #expect(doorway.answer(duringWorkout: true) == nil, "\(door) opens over a workout")
            #expect(doorway.answer(duringWorkout: false) == nil, "\(door) opens once the workout is over")
        }
    }

    // MARK: The words

    /// Every word on the page, in the three languages, and none beside them. The Spanish follows the companion, which is
    /// always "él" there, so it is the same however Fernlet addresses the person.
    @Test func theWordsAreTheApprovedOnes() throws {
        let approved: [String: (es: String, mx: String)] = [
            "%@ is thriving": same("%@ está radiante"), "%@ is doing okay": same("%@ está bien"), "%@ is tired": same("%@ está cansado"),
            "%@ is resting": same("%@ está descansando"), "%@ isn’t feeling well": same("%@ no se siente bien"),
            "%@ is asleep": same("%@ está durmiendo"),
            "Thriving": same("Radiante"), "Okay": same("Bien"), "Tired": same("Cansado"), "Resting": same("Descansando"),
            "Sick": same("Enfermo"), "Asleep": same("Dormido"),
            "Water": same("Agua"), "%lld of %lld": same("%1$lld de %2$lld"), "widget.water.fraction": same("%1$lld / %2$lld"),
            "Add a bottle of water": ("Añadir una botella de agua", "Agregar una botella de agua"),
            "Next workout": same("Siguiente entrenamiento"), "About %lld min": same("Unos %lld min"), "Rest day": same("Día de descanso"),
            "No workout ready": same("No hay entrenamiento listo"), "Workout": same("Entrenamiento"), "Done for today": same("Hecho por hoy"),
            "Set %lld of %lld": same("Serie %1$lld de %2$lld"),
            "Breathe": same("Respirar"), "Winding down": same("Bajando el ritmo"),
            "Log a bottle of water": same("Registrar una botella de agua"),
            // The iPhone control's own description (the owner, 2026-12-22).
            "Adds one bottle of water to today's Fernlet diary.": ("Añade una botella de agua al registro de hoy en Fernlet.",
                                                                   "Agrega una botella de agua al registro de hoy en Fernlet."),
            "Opens slow breathing on your watch.": same("Abre la respiración lenta en tu reloj."),
        ]
        let strings = try Self.catalog(Self.folder + "Localizable.xcstrings")
        #expect(Set(strings.keys) == Set(approved.keys).union(["widget.water.progress"]))
        for (key, words) in approved {
            #expect(Self.value(strings, key, "es") == words.es, "\(key) in Spain")
            #expect(Self.value(strings, key, "es-MX") == words.mx, "\(key) in Mexico")
            #expect(Self.value(strings, key, "es-419") == words.mx, "\(key) in Latin America")
        }
        let phone = try Self.catalog("App/FernletWidgets/Localizable.xcstrings")
        let water = try #require(strings["widget.water.progress"]?["localizations"] as? NSDictionary)
        #expect(water == phone["widget.water.progress"]?["localizations"] as? NSDictionary, "the bottles' plurals are the iPhone's")
        // The watch app holds the words of the two intents, which it runs.
        let watch = try Self.catalog("App/FernletWatch/Localizable.xcstrings")
        for key in ["Breathe", "Log a bottle of water"] { #expect(Self.value(watch, key, "es") == approved[key]?.es, "\(key)") }
    }

    /// Each state and each case says its own sentence.
    @Test func eachCaseSaysItsOwnWords() throws {
        let words = try RepoRoot.source(Self.folder + "WatchPieceWords.swift")
        let lines = ["thriving": "is thriving", "okay": "is doing okay", "tired": "is tired", "resting": "is resting",
                     "sick": "isn’t feeling well", "asleep": "is asleep"]
        #expect(Set(lines.keys).union(["nameOnly"]) == Set(WatchSproutWord.allCases.map(\.rawValue)))
        for (state, line) in lines {
            #expect(words.contains("case .\(state): return String(localized: \"\\(name) \(line)\""), "\(state)")
            #expect(words.contains("case .\(state): String(localized: \"\(state.capitalized)\""), "\(state)")
        }
        #expect(words.contains("let name = name ?? sprout") && words.contains("static let sprout = \"Sprout\""))
        for each in ["case .ready(let title, let minutes):\n            self.init(top: next, main: title, bottom: minutes.map {",
                     "self.init(top: run.title, main: run.exercise, bottom: Self.set(run))", "self.init(top: title, main: String(localized: \"Done for today\"",
                     "self.init(top: next, main: String(localized: \"Rest day\"", "self.init(top: next, main: String(localized: \"No workout ready\"",
                     "case nil:\n            self.init(main: next)"] {
            #expect(words.contains(each), "the next workout lost \(each)")
        }
        // A corner cuts what is too long, so the two long phrases have a short word, and a workout's own name never has.
        #expect(words.components(separatedBy: "brief = Self.workout").count == 3)
        #expect(words.contains("there is no workout to start.\"))\n            brief = Self.workout"))
    }

    // MARK: Pictures and letters

    /// The leaf, the dumbbell and the drop are the app's shapes.
    @Test func thePicturesAreTheApps() throws {
        let art = try RepoRoot.source(Self.folder + "WatchPieceArt.swift")
        for (name, sprite) in [("leaf", WorldSprites.leaf), ("dumbbell", WorldSprites.dumbbell), ("dropRows", WorldSprites.drop)] {
            let declared = try #require(art.components(separatedBy: "static let \(name) = ").dropFirst().first)
            let rows = try #require(declared.components(separatedBy: "[").dropFirst().first?.components(separatedBy: "]").first)
            #expect(rows.matches(of: /"([^"]+)"/).map { String($0.1) } == sprite.rows, "\(name) is not the app's")
        }
        for symbol in ["fernlet.drop.pixel", "fernlet.leaf.pixel"] {
            #expect(art.contains("\"\(symbol)\""))
            let path = Self.folder + "Assets.xcassets/\(symbol).symbolset/\(symbol).svg"
            #expect(FileManager.default.fileExists(atPath: RepoRoot.url(path).path), "\(path)")
        }
    }

    /// A font asked for by a name its file doesn't have falls back to the system's without a word.
    @Test func thePiecesLettersAreInTheFontsTheyCarry() throws {
        let plist = try #require(NSDictionary(contentsOf: RepoRoot.url(Self.folder + "Info.plist")))
        let files = try #require(plist["UIAppFonts"] as? [String])
        let project = try RepoRoot.source("App/Fernlet.xcodeproj/project.pbxproj")
        let opener = "/* Exceptions for \"FernletWidgets\" folder in \"FernletWatchWidgets\" target */ = {"
        let block = try #require(project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: ");").first)
        let carried = files.flatMap { file -> [String] in
            #expect(block.contains("Fonts/\(file)"), "\(file) is not in the target")
            let url = RepoRoot.url("App/FernletWidgets/Fonts/" + file) as CFURL
            let faces = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor] ?? []
            return faces.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
        }
        let asked = try RepoRoot.source(Self.folder + "WatchPieceLook.swift").matches(of: /"((?:DMSans|PlusJakartaSans|Fraunces)-[^"]+)"/).map { String($0.1) }
        #expect(!asked.isEmpty && Set(asked) == Set(carried), "asked for \(Set(asked).sorted()), carried \(carried.sorted())")
    }

    // MARK: Readers

    private func same(_ words: String) -> (es: String, mx: String) { (words, words) }

    private static func catalog(_ path: String) throws -> [String: [String: Any]] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url(path))) as? [String: Any]
        return try #require(object?["strings"] as? [String: [String: Any]])
    }

    private static func value(_ strings: [String: [String: Any]], _ key: String, _ language: String) -> String? {
        let localizations = strings[key]?["localizations"] as? [String: [String: Any]]
        return (localizations?[language]?["stringUnit"] as? [String: Any])?["value"] as? String
    }
}
