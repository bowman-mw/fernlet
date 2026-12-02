import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Sprout on a panel's plate (Game feel item 1, approved 2026-12-02): the reaction faces painted over the
/// app's painter, the reactions' frames, and the 48 approved lines with the rules they were approved under.
@MainActor
struct WorldPlateSproutTests {
    private static let states: [CompanionState] = [.thriving, .okay, .tired, .resting, .sick]
    private static let awake: [CompanionState] = [.thriving, .okay, .tired]
    private static let faces = WorldPlateFace.allCases

    private static func look(_ state: CompanionState, _ change: (inout WorldCompanionLook) -> Void = { _ in }) -> WorldCompanionLook {
        var look = WorldCompanionLook(body: WorldCompanionLook.stateHex(state))
        change(&look)
        return look
    }

    private static func layout(_ state: CompanionState, _ look: WorldCompanionLook) -> WorldCompanionFaceLayout {
        let body = WorldCompanionBody(state: state, shape: look.shape, color: look.body, pose: WorldCompanionPose(), increasedContrast: false)
        return WorldCompanionFaceLayout(body: body, face: .state(state, pose: WorldCompanionPose()))
    }

    // MARK: - Sprout's own day comes first

    /// Awake on a thriving, okay or tired day it reacts; asleep, winding down, resting or sick it doesn't.
    @Test func itReactsOnlyWhenAwakeAndUp() {
        for state in Self.awake { #expect(WorldPlatePainter.reacts(state: state, pose: WorldCompanionPose())) }
        for state in [CompanionState.resting, .sick] { #expect(!WorldPlatePainter.reacts(state: state, pose: WorldCompanionPose())) }
        #expect(!WorldPlatePainter.reacts(state: .thriving, pose: WorldCompanionPose(asleep: true)))
        #expect(!WorldPlatePainter.reacts(state: .okay, pose: WorldCompanionPose(drowsy: true)))
    }

    /// A Sprout that doesn't react is painted exactly as the map paints it, whatever reaction is asked for.
    @Test func aRestingSproutIsTheMapsOwnPicture() {
        let poses = [WorldCompanionPose(), WorldCompanionPose(asleep: true), WorldCompanionPose(drowsy: true)]
        for state in Self.states {
            for pose in poses where !WorldPlatePainter.reacts(state: state, pose: pose) {
                let look = Self.look(state) { $0.side = .mug }
                let plain = WorldCompanionPainter.paint(state: state, look: look, pose: pose)
                for face in Self.faces {
                    let plate = WorldPlatePainter.paint(state: state, look: look, pose: pose, face: face, prop: .bottle)
                    #expect(plate == plain, "\(state) \(pose) \(face)")
                }
            }
        }
    }

    // MARK: - The faces

    /// With no face and no prop the plate's picture is the painter's.
    @Test func withNothingAskedItIsThePaintersPicture() {
        for state in Self.awake {
            let look = Self.look(state) { $0.scarf = WorldCompanionLook.scarfRed }
            #expect(WorldPlatePainter.paint(state: state, look: look, pose: WorldCompanionPose(), face: nil, prop: nil)
                == WorldCompanionPainter.paint(state: state, look: look, pose: WorldCompanionPose()))
        }
    }

    /// Round, bare eyes become the glad face's arcs over its smile, and a tired day's lid goes with them.
    @Test func theGladFaceDrawsArcsAndASmile() {
        for state in Self.awake {
            let look = Self.look(state), layout = Self.layout(state, look)
            let grid = WorldPlatePainter.paint(state: state, look: look, pose: WorldCompanionPose(), face: .glad, prop: nil)
            let cells = WorldPlatePainter.cells(of: .glad, eye: layout.eye, mouth: layout.mouth)
            for (x, y) in cells.eyes + cells.mouth {
                #expect(grid.color(x: x, y: y) == WorldCompanionPainter.ink, "\(state) (\(x), \(y))")
            }
            // The round eye's lower cell is body again: the arc's top sits a row above it.
            #expect(grid.color(x: 7, y: layout.eye + 1) != WorldCompanionPainter.ink, "\(state)")
            if let cheeks = layout.cheeks {
                #expect(grid.color(x: cheeks.left, y: layout.mouth + cheeks.rowOffset) == WorldCompanionPainter.blush)
            }
        }
    }

    /// Every other eye style, and eyes behind glasses, stay as painted: only the mouth changes (the owner's
    /// rule for the petted face, 2026-11-15).
    @Test func otherEyesAndGlassesKeepTheirEyes() {
        var looks = WorldCompanionEyes.allCases.filter { $0 != .round }.map { eyes in Self.look(.okay) { $0.eyes = eyes } }
        looks.append(Self.look(.okay) { $0.topper = .glasses })
        for look in looks {
            let plain = WorldCompanionPainter.paint(state: .okay, look: look, pose: WorldCompanionPose())
            for face in Self.faces {
                let plate = WorldPlatePainter.paint(state: .okay, look: look, pose: WorldCompanionPose(), face: face, prop: nil)
                for y in 0..<WorldCompanionGrid.frameHeight {
                    for x in 0..<WorldCompanionGrid.frameWidth {
                        let piece = plain.piece(frameX: x, y: y)
                        guard piece == .eye || piece == .glasses else { continue }
                        #expect(plate.piece(frameX: x, y: y) == piece && plate.frameColor(x: x, y: y) == plain.frameColor(x: x, y: y),
                                "\(look.eyes) \(look.topper) \(face) (\(x), \(y))")
                    }
                }
            }
        }
    }

    /// A face is drawn on bare body only: everything worn stays where the painter put it.
    @Test func nothingWornIsDrawnOver() {
        let look = Self.look(.thriving) {
            $0.scarf = WorldCompanionLook.scarfRed
            $0.cap = WorldCompanionLook.capBlue
            $0.side = .mug
            $0.hair = .long
        }
        let plain = WorldCompanionPainter.paint(state: .thriving, look: look, pose: WorldCompanionPose())
        for face in Self.faces {
            let plate = WorldPlatePainter.paint(state: .thriving, look: look, pose: WorldCompanionPose(), face: face, prop: nil)
            for y in 0..<WorldCompanionGrid.frameHeight {
                for x in 0..<WorldCompanionGrid.frameWidth where plain.piece(frameX: x, y: y)?.isWorn == true {
                    #expect(plate.piece(frameX: x, y: y) == plain.piece(frameX: x, y: y)
                        && plate.frameColor(x: x, y: y) == plain.frameColor(x: x, y: y), "\(face) (\(x), \(y))")
                }
            }
        }
    }

    /// A face changes cells of the face only: the rows from the eyes to under the mouth, inside the body.
    @Test func aFaceTouchesOnlyTheFace() {
        for state in Self.awake {
            let look = Self.look(state), layout = Self.layout(state, look)
            let plain = WorldCompanionPainter.paint(state: state, look: look, pose: WorldCompanionPose())
            for face in Self.faces {
                let plate = WorldPlatePainter.paint(state: state, look: look, pose: WorldCompanionPose(), face: face, prop: nil)
                for y in 0..<WorldCompanionGrid.height {
                    for x in 0..<WorldCompanionGrid.width where plate.color(x: x, y: y) != plain.color(x: x, y: y) {
                        #expect((layout.eye...(layout.mouth + 1)).contains(y) && (5...14).contains(x), "\(state) \(face) (\(x), \(y))")
                    }
                }
            }
        }
    }

    /// Where the painter's smile sat on a belly pattern, the belly shows again, not the plain body.
    @Test func aPatternShowsWhereTheOldMouthWas() {
        let look = Self.look(.thriving) { $0.pattern = .belly }
        let layout = Self.layout(.thriving, look)
        let grid = WorldPlatePainter.paint(state: .thriving, look: look, pose: WorldCompanionPose(), face: .chewShut, prop: nil)
        let belly = WorldCompanionPainter.mix(look.body, 0xFFFFFF, 0.45)
        #expect(grid.color(x: 9, y: layout.mouth + 1) == belly)
        #expect(grid.color(x: 10, y: layout.mouth + 1) == belly)
    }

    // MARK: - The props

    /// The pencil takes the side item's place, and its other frame sits a pixel down and left.
    @Test func thePencilReplacesTheSideItem() {
        let look = Self.look(.okay) { $0.side = .mug }
        let inked = WorldPlatePainter.pencil.joined().filter { $0 != "." }.count
        func sideCells(_ grid: WorldCompanionGrid) -> [Int] {
            (0..<(WorldCompanionGrid.frameWidth * WorldCompanionGrid.frameHeight)).filter {
                grid.piece(frameX: $0 % WorldCompanionGrid.frameWidth, y: $0 / WorldCompanionGrid.frameWidth) == .side
            }
        }
        let still = WorldPlatePainter.paint(state: .okay, look: look, pose: WorldCompanionPose(), face: .lookDown, prop: .pencil(nudged: false))
        let nudged = WorldPlatePainter.paint(state: .okay, look: look, pose: WorldCompanionPose(), face: .lookDown, prop: .pencil(nudged: true))
        #expect(sideCells(still).count == inked && sideCells(nudged).count == inked)
        #expect(sideCells(nudged) == sideCells(still).map { $0 + WorldCompanionGrid.frameWidth - 1 })
    }

    /// A sip uses Sprout's own bottle in its own colour, or the water-blue one when it holds something else.
    @Test func theSipHoldsABottle() {
        let own = Self.look(.okay) { ($0.side, $0.sideColor) = (.bottle, 0xD9532F) }
        let ownGrid = WorldPlatePainter.paint(state: .okay, look: own, pose: WorldCompanionPose(), face: .sip, prop: .bottle)
        #expect(ownGrid.cellColours.contains(0xD9532F) && !ownGrid.cellColours.contains(WorldPlatePainter.water))
        let mug = Self.look(.okay) { $0.side = .mug }
        let mugGrid = WorldPlatePainter.paint(state: .okay, look: mug, pose: WorldCompanionPose(), face: .sip, prop: .bottle)
        #expect(mugGrid.cellColours.contains(WorldPlatePainter.water))
    }

    // MARK: - The reactions' frames

    /// A meal: three chews (open, shut) in 1.2 s, then the glad face to the end.
    @Test func eatingChewsThenIsGlad() {
        let faces = stride(from: 0.05, to: 1.2, by: 0.2).map { WorldPlateReaction.eat.frame(at: $0, reduceMotion: false).face }
        #expect(faces == [.chewOpen, .chewShut, .chewOpen, .chewShut, .chewOpen, .chewShut])
        #expect(WorldPlateReaction.eat.frame(at: 1.3, reduceMotion: false).face == .glad)
        #expect(WorldPlateReaction.eat.frame(at: 2.7, reduceMotion: false).face == .glad)
    }

    /// The stretch goes up tall, rests, spreads wide and rests; the hop leaves the ground and lands at rest.
    @Test func stretchingAndHoppingEndAtRest() {
        #expect(WorldPlateReaction.stretch.frame(at: 0.6, reduceMotion: false).hop == WorldHopPose(lift: 0, squash: -2))
        #expect(WorldPlateReaction.stretch.frame(at: 1.3, reduceMotion: false).hop == .rest)
        #expect(WorldPlateReaction.stretch.frame(at: 1.6, reduceMotion: false).hop == WorldHopPose(lift: 0, squash: 2))
        #expect(WorldPlateReaction.stretch.frame(at: 2.5, reduceMotion: false).hop == .rest)
        #expect(WorldPlateReaction.hop.frame(at: 0.25, reduceMotion: false).hop.lift == 5)
        #expect(WorldPlateReaction.hop.frame(at: 1.4, reduceMotion: false).hop == .rest)
        #expect(WorldPlateReaction.hopPoses.last == .rest)
    }

    /// The doze closes the eyes and shows one "z", then two; the scribble's pencil moves; the sip ends glad.
    @Test func dozingWritingAndSipping() {
        #expect(WorldPlateReaction.doze.frame(at: 0.2, reduceMotion: false) == WorldPlateFrame(drowsy: true, zees: 1))
        #expect(WorldPlateReaction.doze.frame(at: 1.2, reduceMotion: false).zees == 2)
        #expect(WorldPlateReaction.write.frame(at: 0.1, reduceMotion: false).prop == .pencil(nudged: false))
        #expect(WorldPlateReaction.write.frame(at: 0.3, reduceMotion: false).prop == .pencil(nudged: true))
        #expect(WorldPlateReaction.sip.frame(at: 0.5, reduceMotion: false) == WorldPlateFrame(face: .sip, prop: .bottle))
        #expect(WorldPlateReaction.sip.frame(at: 1.5, reduceMotion: false) == WorldPlateFrame(face: .glad, prop: .bottle))
    }

    /// Under Reduce Motion nothing moves: no chew, no hop, no squash, no scribble, one still "z".
    @Test func reduceMotionHoldsEveryReactionStill() {
        for reaction in WorldPlateReaction.allCases where reaction != .sip {
            let frames = stride(from: 0.0, to: 3.0, by: 0.05).map { reaction.frame(at: $0, reduceMotion: true) }
            #expect(Set(frames.map(\.hop.lift)) == [0] && Set(frames.map(\.hop.squash)) == [0], "\(reaction)")
            #expect(frames.allSatisfy { $0 == frames[0] }, "\(reaction)")
        }
        #expect(WorldPlateReaction.eat.frame(at: 0.1, reduceMotion: true).face == .glad)
        #expect(WorldPlateReaction.doze.frame(at: 1.2, reduceMotion: true).zees == 1)
    }

    /// Only the doze lasts as long as its sheet; every other reaction ends.
    @Test func everyReactionButTheDozeEnds() {
        for reaction in WorldPlateReaction.allCases {
            #expect((reaction.duration == nil) == (reaction == .doze), "\(reaction)")
        }
    }

    // MARK: - The lines

    private static func english(_ line: LocalizedStringResource) -> String {
        var line = line
        line.locale = Locale(identifier: "en")
        return String(localized: line)
    }

    /// The owner approved 48 lines; each has its own key.
    @Test func thereAreFortyEightLines() {
        #expect(WorldPlateLines.all.count == 48)
        #expect(Set(WorldPlateLines.all.map(\.key)).count == 48)
    }

    /// No line mentions calories, weight, a goal, a streak or what someone should do, none holds a number, and
    /// each fits the bubble (44 characters or fewer in English).
    @Test func theLinesKeepTheApprovedRules() {
        let banned = ["calorie", "kcal", "weight", "weigh", "should", "must", "streak", "goal", "need to", "don't forget", "burn"]
        for line in WorldPlateLines.all {
            let text = Self.english(line)
            #expect(text.count <= 44, "\(line.key): \(text.count)")
            let hasNumber = text.contains { $0.isNumber }
            #expect(!hasNumber, "\(line.key)")
            for word in banned { #expect(!text.lowercased().contains(word), "\(line.key) says \(word)") }
        }
    }

    /// The Private panel never has a line; an unwell day's gentle lines come before a low day's, and both
    /// before a panel's own; an empty Today and an empty Album have their own line.
    @Test func whichLineOpensAPanel() {
        let none = WorldPlateLineFacts()
        for turn in -3...9 { #expect(WorldPlateLines.opening(for: .personal, facts: none, turn: turn) == nil) }
        let unwell = WorldPlateLineFacts(isUnwell: true, isLow: true, nothingLoggedToday: true, albumIsEmpty: true)
        let low = WorldPlateLineFacts(isLow: true, nothingLoggedToday: true, albumIsEmpty: true)
        for panel in WorldPanel.allCases where panel != .personal {
            #expect(WorldPlateLines.opening(for: panel, facts: unwell, turn: 0)?.key == "plateLine.unwell.1")
            #expect(WorldPlateLines.opening(for: panel, facts: unwell, turn: 1)?.key == "plateLine.unwell.2")
            #expect(WorldPlateLines.opening(for: panel, facts: low, turn: 2)?.key == "plateLine.low.1")
        }
        let empty = WorldPlateLineFacts(nothingLoggedToday: true, albumIsEmpty: true)
        #expect(WorldPlateLines.opening(for: .today, facts: empty, turn: 5)?.key == "plateLine.today.empty")
        #expect(WorldPlateLines.opening(for: .friends, facts: empty, turn: 5)?.key == "plateLine.album.empty")
        #expect(WorldPlateLines.opening(for: .food, facts: empty, turn: 5)?.key == "plateLine.food.2")
        #expect(WorldPlateLines.opening(for: .today, facts: none, turn: 4)?.key == "plateLine.today.2")
        #expect(WorldPlateLines.opening(for: .settings, facts: none, turn: -1)?.key == "plateLine.settings.4")
    }

    /// A meal is eaten, water is sipped, most saves get a hop, and a mood, a suggestion and saved sleep get a
    /// line with no reaction (one calm line whatever the mood).
    @Test func eachMomentHasItsReactionAndLine() {
        #expect(WorldPlateMoment.mealLogged.reaction == .eat && WorldPlateMoment.waterLogged.reaction == .sip)
        for moment in [WorldPlateMoment.recipeSaved, .workoutSaved, .careTicked, .photoAdded, .lookChanged] {
            #expect(moment.reaction == .hop, "\(moment)")
        }
        for moment in [WorldPlateMoment.planSuggested, .sleepSaved, .moodPicked] { #expect(moment.reaction == nil, "\(moment)") }
        #expect(WorldPlateLines.line(for: .mealLogged, turn: 0).key == "plateLine.meal.1")
        #expect(WorldPlateLines.line(for: .mealLogged, turn: 5).key == "plateLine.meal.2")
        for turn in 0...3 { #expect(WorldPlateLines.line(for: .moodPicked, turn: turn).key == "plateLine.mood.1") }
    }

    // MARK: - When it speaks

    private static func scratchDefaults() -> UserDefaults {
        let name = "WorldPlateSproutTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// The first open of a panel each day always speaks; a later one speaks one time in five (the owner's
    /// "small chance (15-25%)").
    @Test func itSpeaksOnTheFirstOpenAndSometimesAfter() {
        #expect(WorldPlateVoice.speaksOnOpen(alreadySpoken: false, roll: 0.99))
        #expect(WorldPlateVoice.speaksOnOpen(alreadySpoken: true, roll: 0.19))
        #expect(!WorldPlateVoice.speaksOnOpen(alreadySpoken: true, roll: 0.2))
        #expect((0.15...0.25).contains(WorldPlateVoice.laterChance))
    }

    /// The day's record holds the panels spoken on today, forgets them on a new day, and Delete everything
    /// clears it and puts the switch back on.
    @Test func theDaysRecordAndTheSwitch() {
        let defaults = Self.scratchDefaults()
        #expect(WorldPlateVoice.isEnabled(in: defaults))
        #expect(WorldPlateVoice.spokenPanels(on: "2026-12-02", in: defaults).isEmpty)
        WorldPlateVoice.recordSpoken(.food, on: "2026-12-02", in: defaults)
        WorldPlateVoice.recordSpoken(.move, on: "2026-12-02", in: defaults)
        WorldPlateVoice.recordSpoken(.food, on: "2026-12-02", in: defaults)
        #expect(WorldPlateVoice.spokenPanels(on: "2026-12-02", in: defaults) == ["food", "move"])
        #expect(defaults.string(forKey: WorldPlateVoice.spokenKey) == "2026-12-02|food,move")
        #expect(WorldPlateVoice.spokenPanels(on: "2026-12-03", in: defaults).isEmpty)
        WorldPlateVoice.recordSpoken(.log, on: "2026-12-03", in: defaults)
        #expect(WorldPlateVoice.spokenPanels(on: "2026-12-03", in: defaults) == ["log"])
        defaults.set(false, forKey: WorldPlateVoice.enabledKey)
        #expect(!WorldPlateVoice.isEnabled(in: defaults))
        WorldPlateVoice.clearAll(in: defaults)
        #expect(WorldPlateVoice.isEnabled(in: defaults) && WorldPlateVoice.spokenPanels(on: "2026-12-03", in: defaults).isEmpty)
    }

    /// The keys are frozen: a rename would strand the switch.
    @Test func theStoredKeysAreFrozen() {
        #expect(WorldPlateVoice.enabledKey == "fernlet.worldPlate.linesEnabled")
        #expect(WorldPlateVoice.spokenKey == "fernlet.worldPlate.spokenToday")
    }

    /// Each set's lines come in turn within a run, and a decoy session's record of what it has said stays in
    /// memory.
    @Test func turnsAdvanceAndADecoyKeepsNothingOnDisk() {
        let hub = WorldPlateMoments()
        let day = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let first = hub.nextTurn(for: "food", at: day)
        #expect(hub.nextTurn(for: "food", at: day) == first + 1)
        #expect(hub.nextTurn(for: "move", at: day) == first)
        let before = UserDefaults.standard.string(forKey: WorldPlateVoice.spokenKey)
        #expect(!hub.hasSpoken(on: .food, dayKey: "2026-12-02", decoy: true))
        hub.recordSpoken(on: .food, dayKey: "2026-12-02", decoy: true)
        #expect(hub.hasSpoken(on: .food, dayKey: "2026-12-02", decoy: true))
        #expect(UserDefaults.standard.string(forKey: WorldPlateVoice.spokenKey) == before)
    }

    // MARK: - Noticing a moment

    /// The plate notices each kind of log by a rise in the day's counts, one moment at a time, a meal first.
    @Test func theDaysCountsBecomeMoments() {
        let base = WorldPlateDaySnapshot(day: "2026-12-02", meals: 1, bottles: 2, workouts: 1, care: 3, recipes: 4)
        func after(_ change: (inout WorldPlateDaySnapshot) -> Void) -> WorldPlateMoment? {
            var next = base
            change(&next)
            return WorldPlateDaySnapshot.moment(from: base, to: next)
        }
        #expect(after { _ in } == nil)
        #expect(after { $0.meals += 1 } == .mealLogged)
        #expect(after { $0.bottles += 1 } == .waterLogged)
        #expect(after { $0.workouts += 1 } == .workoutSaved)
        #expect(after { $0.sleep = SleepLog(hours: 8, quality: .good, note: "") } == .sleepSaved)
        #expect(after { $0.care += 1 } == .careTicked)
        #expect(after { $0.mood = .init(id: UUID(), tag: .bright) } == .moodPicked)
        #expect(after { $0.recipes += 1 } == .recipeSaved)
        // Logging a meal can save its recipe too: the meal is the moment.
        #expect(after { $0.meals += 1; $0.recipes += 1 } == .mealLogged)
    }

    /// Taking something away (Undo, Edit day) is never a moment, and nor is the day rolling over.
    @Test func removalsAndANewDayAreNotMoments() {
        let base = WorldPlateDaySnapshot(day: "2026-12-02", meals: 2, bottles: 2, workouts: 1, care: 3, recipes: 4)
        var fewer = base
        (fewer.meals, fewer.bottles, fewer.workouts, fewer.care, fewer.recipes) = (1, 1, 0, 2, 3)
        #expect(WorldPlateDaySnapshot.moment(from: base, to: fewer) == nil)
        var tomorrow = base
        (tomorrow.day, tomorrow.meals) = ("2026-12-03", 5)
        #expect(WorldPlateDaySnapshot.moment(from: base, to: tomorrow) == nil)
        var cleared = base
        cleared.sleep = SleepLog(hours: 7, quality: .good, note: "")
        #expect(WorldPlateDaySnapshot.moment(from: cleared, to: base) == nil)
    }
}

private extension WorldCompanionGrid {
    /// Every colour painted on the frame.
    var cellColours: Set<UInt32> {
        var colours: Set<UInt32> = []
        for y in 0..<Self.frameHeight {
            for x in 0..<Self.frameWidth { if let hex = frameColor(x: x, y: y) { colours.insert(hex) } }
        }
        return colours
    }
}
