import DiaryStore
import FernletExchange
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet
@testable import FernletDomainModel
@testable import FernletExerciseArt

/// A bundled exercise's stored name is its key for good, and the name a screen draws can change (exercise
/// names, option A, 2026-12-22). These pin both halves: every place that draws shows the drawn name, and a
/// drawn or former English name finds the exercise's history, progression, preferences, how-to and swap.
///
/// The pack holds one real case, "Calf raise" drawn as "Calf raise (body weight)", which these use end to end.
/// Former names, which no pack has yet, are tried on an index and a scratch pack.
@Suite(.serialized) @MainActor
struct ExerciseStoredNamesTests {
    private static let stored = "Calf raise"
    private static let drawn = "Calf raise (body weight)"

    // MARK: - The index

    private static func index(
        _ stored: [String], drawn: [String: String] = [:], former: [String: [String]] = [:]
    ) -> ExerciseNameIndex {
        ExerciseNameIndex(storedNames: stored, drawnNames: drawn, formerNames: former)
    }

    @Test func drawnAndFormerNamesFindTheStoredOne() {
        let index = Self.index(["Bench press", "Dip"], drawn: ["Bench press": "Barbell bench", "Dip": "Dip"],
                               former: ["Bench press": ["Flat  Bench"]])
        #expect(index.storedName(forFolded: "barbell bench") == "Bench press")
        #expect(index.storedName(forFolded: "flat bench") == "Bench press")
        #expect(index.storedName(forFolded: "bench press") == nil, "a stored name is itself, not a spelling")
        #expect(index.storedName(forFolded: "dip") == nil)
        #expect(index.spellings(of: "Bench press") == ["barbell bench", "flat bench"])
    }

    /// A stored name always means itself, and a spelling two exercises claim means neither.
    @Test func aSpellingThatCouldBeTwoExercisesIsNone() {
        let index = Self.index(["Bench press", "Dip", "Row"], drawn: ["Bench press": "Dip", "Dip": "Press"],
                               former: ["Row": ["press"]])
        #expect(index.storedName(forFolded: "dip") == nil)
        #expect(index.storedName(forFolded: "press") == nil)
    }

    @Test(arguments: [
        ("Bench press - 3 x 8", "Bench press"), ("Bench press", "Bench press"), ("Bench press: 3x8", "Bench press"),
        ("Bench press 3x8 @95", "Bench press"), ("BARBELL bench 3x8", "Barbell bench"), ("Dip (slow) - 3 x 8", "Dip"),
    ]) func aLineIsReadByItsExercise(line: String, spelled: String) throws {
        let index = Self.index(["Bench press", "Dip"], drawn: ["Bench press": "Barbell bench"])
        let named = try #require(index.leadingName(in: line))
        #expect(named.text.lowercased() == spelled.lowercased())
        #expect(named.stored == (spelled == "Dip" ? "Dip" : "Bench press"))
    }

    /// Prose, a longer name and a typed spelling are the person's own words.
    @Test(arguments: ["Dip into the pool", "Dip-belt squat - 3 x 8", "Bench press with pause - 3 x 8", "bench press - 3 x 8",
                      "Warm-up", "", " Dip"])
    func otherWordsAreNotAnExercise(line: String) {
        #expect(Self.index(["Bench press", "Dip"]).leadingName(in: line) == nil)
    }

    // MARK: - Lookups

    @Test func aDrawnNameIsTheSameKeyAsTheStoredOne() {
        let key = WorkoutExerciseCatalog.normalizedName(Self.stored)
        #expect(WorkoutExerciseCatalog.normalizedName("calf  raise (Body weight)") == key)
        #expect(WorkoutExerciseCatalog.storedName(for: Self.drawn) == Self.stored)
        #expect(WorkoutExerciseCatalog.storedName(for: "bench press") == "bench press", "a typed name stays as typed")
        #expect(WorkoutExerciseCatalog.exercise(named: Self.drawn)?.name == Self.stored)
        #expect(ExerciseHowToCatalog.entry(for: Self.drawn)?.name == Self.stored)
        #expect(ExerciseHowToCatalog.displayName(for: Self.drawn) == ExerciseHowToCatalog.displayName(for: Self.stored))
        #expect(ExerciseAnimationCatalog.entry(forExerciseName: Self.drawn) == ExerciseAnimationCatalog.entry(forExerciseName: Self.stored))
        #expect(WorkoutRestGuidance.movementPattern(forExerciseNamed: Self.drawn)
                == WorkoutRestGuidance.movementPattern(forExerciseNamed: Self.stored))
        #expect(WorkoutExerciseCatalog.search("(body weight)").first?.name == Self.stored)
        #expect(WorkoutRecentChipRules.catalogTarget(forLoggedName: Self.drawn) == Self.stored)
    }

    /// No drawn name takes another exercise's place, so no bundled name's key moved.
    @Test func everyStoredNameKeepsItsOwnKey() {
        for exercise in WorkoutExerciseCatalog.baseExercises {
            #expect(WorkoutExerciseCatalog.normalizedName(exercise.name) == WorkoutExerciseCatalog.foldedName(exercise.name))
            #expect(WorkoutExerciseCatalog.storedName(for: exercise.name) == exercise.name)
            #expect(WorkoutPlanLine.displayed("\(exercise.displayName) - 3 x 8") == "\(exercise.displayName) - 3 x 8")
        }
    }

    /// The person's own exercise of that name is theirs, and keeps its name, key and history.
    @Test func aCustomExerciseKeepsADrawnName() {
        let before = WorkoutExerciseCatalog.customExercises
        defer { WorkoutExerciseCatalog.registerCustomExercises(before) }
        let own = ExerciseTarget(name: Self.drawn, primaryMuscles: [.calves], secondaryMuscles: [], equipment: .bodyweight)
        WorkoutExerciseCatalog.registerCustomExercises(before + [own])
        #expect(WorkoutExerciseCatalog.storedName(for: Self.drawn) == Self.drawn)
        #expect(WorkoutExerciseCatalog.normalizedName(Self.drawn) != WorkoutExerciseCatalog.normalizedName(Self.stored))
        #expect(WorkoutPlanLine.displayed("\(Self.drawn) - 3 x 8") == "\(Self.drawn) - 3 x 8")
        #expect(WorkoutExerciseCatalog.otherNames(of: Self.stored).isEmpty)
    }

    // MARK: - History, progression, preferences

    @Test func historyUnderEitherNameIsOneLift() throws {
        var first = FernletDay(date: "2026-12-01")
        first.workouts = [Self.workout("\(Self.stored) - 3 x 12")]
        var second = FernletDay(date: "2026-12-03")
        second.workouts = [Self.workout("\(Self.drawn) - 3 x 15")]
        let entries = FernletStore.rollUpExerciseHistory(days: [first, second]).entries
        #expect(entries.map(\.name) == [Self.stored])
        #expect(entries.first?.lastReps == "15")
        #expect(FernletStore.exerciseHistoryEntry(named: Self.drawn, days: [first])?.name == Self.stored)
        let date = try #require(FernletDate.date(fromDayKey: second.date))
        #expect(WorkoutLoadContextBuilder.liftKeys(second, date: date) == [WorkoutExerciseCatalog.normalizedName(Self.stored)])
    }

    @Test func progressionIsKeptUnderTheStoredName() {
        let store = makeTestStore()
        store.recordCompletedExercises([Self.drawn, Self.stored])
        #expect(store.settings.workoutProgression == [Self.stored: 1])
        store.recordCompletedExercises([Self.drawn])
        #expect(store.settings.workoutProgression == [Self.stored: 2])
        store.diary.decrementCompletedExercises([Self.drawn])
        #expect(store.settings.workoutProgression == [Self.stored: 1])
    }

    @Test func preferencesAreKeptUnderTheStoredName() {
        var preferences = WorkoutExercisePreferences()
        let didHide = preferences.hide(Self.drawn)
        #expect(didHide)
        #expect(preferences.hidden == [Self.stored])
        #expect(preferences.isHidden(Self.stored) && preferences.isHidden(Self.drawn))
        let didPair = preferences.setAlternate(Self.drawn, for: "Seated calf raise")
        #expect(didPair)
        #expect(preferences.alternate(for: "Seated calf raise") == Self.stored)
        preferences.showAgain(Self.drawn)
        #expect(preferences.hidden.isEmpty)
    }

    // MARK: - Plans and lines read back

    @Test func aPlanNamingADrawnExerciseMeansTheStoredOne() {
        let matcher = CoachPlanExerciseMatcher(catalog: WorkoutExerciseCatalog.baseExercises)
        #expect(matcher.match(Self.drawn) == .same(as: Self.stored))
        #expect(matcher.target(named: Self.drawn)?.name == Self.stored)
        #expect(matcher.match(Self.stored) == .known)
    }

    /// A logged line that names an exercise as drawn reopens as that exercise, with nothing left over.
    @Test func aLineWithADrawnNameReopens() throws {
        let row = try #require(WorkoutSheetRules.exerciseEntries(from: "\(Self.drawn) - 3 x 12").first)
        #expect(row.exercise.name == Self.stored)
        #expect(row.sets == "3" && row.reps == "12")
        #expect(row.details.isEmpty)
    }

    // MARK: - Drawing

    @Test func aLiftLineDrawsTheDrawnName() {
        #expect(WorkoutPlanLine.displayed("\(Self.stored) - 3 x 12") == "\(Self.drawn) - 3 x 12")
        #expect(WorkoutPlanLine.displayed("\(Self.drawn) - 3 x 12") == "\(Self.drawn) - 3 x 12", "never drawn twice")
        #expect(WorkoutPlanLine.displayed(Self.stored) == Self.drawn)
        #expect(WorkoutPlanLine.displayed("Calf raise with a pause - 3 x 12") == "Calf raise with a pause - 3 x 12")
    }

    @Test func repeatingAWorkoutNamesItsExercisesAsDrawn() {
        let lifts = Self.workout("\(Self.stored) - 3 x 12\nBench press - 3 x 8")
        #expect(LogAgainCard.drawnExercises(of: lifts) == [Self.drawn, "Bench press"])
        #expect(lifts.exerciseLines.first == "\(Self.stored) - 3 x 12", "the stored line is unchanged")
        #expect(LogAgainCard.drawnExercises(of: Self.workout(Self.stored)) == [Self.drawn])
    }

    /// Text for a person has the drawn name; what a Fernlet reads back has the stored one, whichever was logged.
    @Test(arguments: ["Calf raise", "Calf raise (body weight)"]) func aShareDrawsOneNameAndSendsTheOther(logged: String) throws {
        let share = try #require(FinishedWorkoutShare(Self.workout("\(logged) - 3 x 12")))
        let line = try #require(share.lines.first)
        #expect(line.text == "\(Self.stored) - 3 x 12")
        #expect(line.drawnName == Self.drawn)
        #expect(line.isKnown)
        #expect(share.text(named: "Legs", including: [0], includesWeights: false) == "Legs\n\(Self.drawn): 3 × 12")
        let sent = try share.packet(including: [0], includesWeights: false).encodedData()
        #expect(!String(decoding: sent, as: UTF8.self).contains(Self.drawn))
    }

    @Test func aCoachLineDrawsTheDrawnNameAndStoresTheOther() throws {
        let data = Data(#"{"name": "Calf raise", "sets": 3, "reps": "12"}"#.utf8)
        let exercise = try JSONDecoder().decode(CoachExercise.self, from: data)
        #expect(exercise.line == "\(Self.stored) - 3 x 12")
        #expect(exercise.displayLine == "\(Self.drawn) - 3 x 12")
    }

    /// The screens that showed a stored name before this change read the lookup.
    @Test func theScreensReadTheLookup() throws {
        let sites = [
            ("App/Fernlet/WorkoutSetEditorViews.swift", "Text(verbatim: ExerciseHowToCatalog.displayName(for: draft.name))", 2),
            ("App/Fernlet/FinishedWorkoutShareSheet.swift", "Text(verbatim: line.drawnName)", 3),
            ("App/Fernlet/ExerciseSwapSheet.swift", "ExerciseHowToCatalog.displayName(for: originalName)", 1),
            ("App/Fernlet/CoachPlanReviewView.swift", "ExerciseHowToCatalog.displayName(for: group.name)", 1),
            ("App/Fernlet/CoachPlanReviewView.swift", "WorkoutMeasurementEntry.drawnLine(line, coach: coach)", 1),
        ]
        for (path, needle, count) in sites {
            #expect(try RepoRoot.source(path).components(separatedBy: needle).count - 1 == count, "\(path): \(needle)")
        }
    }

    /// The planner picks by stored names alone, so a drawn name can change with no change to a plan. Two of
    /// its files draw one, only inside the notes they write for the person.
    @Test func thePlannerNeverReadsADrawnName() throws {
        let folder = RepoRoot.url("FernletKit/Sources/FernletDomainModel")
        let planner = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("WorkoutProgram") || $0.hasPrefix("WorkoutPlanFinisher") || $0.hasPrefix("WorkoutLoadEngine") }
        #expect(planner.count >= 5)
        let notes: Set = ["WorkoutProgram+Load.swift", "WorkoutProgram+LoadNotes.swift"]
        for file in planner where !notes.contains(file) {
            let code = try RepoRoot.source("FernletKit/Sources/FernletDomainModel/\(file)")
            #expect(!code.contains("ExerciseHowToCatalog.displayName"), "\(file) reads a drawn name")
        }
    }

    private static func workout(_ exercises: String) -> Workout {
        Workout(name: "Legs", type: .lower, exercises: exercises, rpe: nil, notes: "", duration: nil, intensity: .moderate)
    }
}
