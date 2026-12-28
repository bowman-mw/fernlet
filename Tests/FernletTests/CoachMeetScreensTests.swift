@testable import Fernlet
import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import FernletLock
import Foundation
import Testing

/// The pages of meeting a coach and of a saved one: when there are any, which one is up, and what they say.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachMeetScreensTests {
    private func stage(_ scene: String) throws -> CoachMeetStage { try #require(CoachMeetStage(scene)) }

    private func meeting(_ stage: CoachMeetStage) throws -> CoachMeeting { try #require(stage.begin()) }

    // MARK: When there is nothing

    @Test("Switched off or in a decoy there is no row, nothing to find and no page; the passcode's lock changes nothing")
    func nothing() throws {
        let store = try stage("coach").store
        defer { store.ageAssurance.clear() }
        func found() -> Set<String> {
            let met = store.settingsSearchRequirementsMet
            let entries = ["your coach", "connect to a coach", "trainer"].flatMap { SettingsSearchIndex.results(for: $0, met: met) }
            return Set(entries.filter { $0.route == .coaches || $0.route == .connectToCoach }.map(\.title))
        }
        func isShown() -> Bool { store.mayShowCoaches && store.coachesInSettings.count == 1 && found() == ["Your coach", "Connect to a coach"] }
        func isAbsent() -> Bool { !store.mayShowCoaches && store.coachesInSettings.isEmpty && found().isEmpty }
        #expect(isShown())
        CoachMeetingFeature.$testOverride.withValue(false) { #expect(isAbsent()) }
        store.duressSessionActive = true
        #expect(isAbsent())
        store.duressSessionActive = false
        #expect(isShown())
        store.lockState = .locked(cooldownDeadline: nil)
        #expect(isShown())
        store.duressSessionActive = true
        #expect(isAbsent(), "a decoy hides them, locked or not")
        store.duressSessionActive = false
        store.ageAssurance.applyDetermination(lowerBound: 5, upperBound: 9, provenance: .guardianDeclared)
        #expect(isAbsent())
    }

    @Test("Without a coach there is only the way to one")
    func noCoach() throws {
        let store = try stage("nobody").store
        #expect(store.settingsSearchRequirementsMet.contains(.coachMeeting) && !store.settingsSearchRequirementsMet.contains(.hasCoach))
    }

    @Test("Only the gate asks the book for the coaches, and the pages ask the gate")
    func oneReader() throws {
        let root = RepoRoot.url("App/Fernlet"), found = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        let files = found.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count > 500)
        let readers = try files.filter { try String(contentsOf: $0, encoding: .utf8).contains("coachBook.coaches") }.map(\.lastPathComponent)
        #expect(Set(readers) == ["CoachMeeting.swift", "FernletStore+Coaches.swift"])
    }

    // MARK: The scenes

    @Test("Every scene comes to its page, by the real rules on both ends", arguments: CoachMeetStage.pages.map(\.name))
    func scenes(_ scene: String) async throws {
        let stage = try stage(scene), page = CoachMeetStage.pages.first { $0.name == scene }?.page
        let meeting = try meeting(stage)
        await stage.bringFiles()
        #expect(meeting.page.id == page)
        meeting.stop()
    }

    @Test("Every page has a scene, and a page that says why it ended has words")
    func everyPage() {
        let endings: [CoachMeetingPage] = [.declined, .pairingStopped(mayComeBack: true), .notSaved, .coachesFull(isUntold: true), .codeExpired(canScanAgain: true), .mismatch, .unreached,
                                           .removedDevice, .notExpected, .notSame(coach: "Sam"), .oldCoach]
        let others: [CoachMeetingPage] = [.nobody, .list(knowsSomeone: true), .waitingForCoach, .scan(isChecking: false), .cameraOff, .paired, .pairedAgain, .working,
                                          .arrived, .cutOff(mayComeBack: false), .noRoom, .oldSelf]
        #expect(Set((endings + others).map(\.id) + ["compare", "sameCoach"]) == Set(CoachMeetStage.pages.map(\.page)))
        #expect(endings.allSatisfy { CoachMeetEnding($0, coach: "Sam") != nil } && others.allSatisfy { CoachMeetEnding($0, coach: "Sam") == nil })
        #expect(CoachMeetEnding(.pairingStopped(mayComeBack: true), coach: "Sam")?.mayComeBack == true)
    }

    @Test("A pairing the phone can't keep says why, and what to do")
    func cannotKeep() throws {
        let notSaved = try #require(CoachMeetEnding(.notSaved, coach: "Sam")), full = try #require(CoachMeetEnding(.coachesFull(isUntold: true), coach: "Sam"))
        #expect(notSaved.title == "This iPhone couldn’t save it" && notSaved.sentence == "You and Sam aren’t paired yet. Nothing else on your phone changed.")
        #expect(notSaved.lines.map(\.text) == ["If your iPhone is almost full, free up some space first.", "Then pair again. Sam’s coach number is new when you start again."])
        #expect(notSaved.acts == (.tryAgain, .close))
        #expect(full.title == "You already have 20 coaches" && full.sign == "20" && full.sprite == nil)
        #expect(full.sentence == "That’s as many as Fernlet can keep. To pair with Sam, remove one you don’t train with anymore.")
        #expect(full.lines.map(\.text) == ["Plans and recipes stay when you remove a coach.", "Nothing was shared with this device."])
        #expect(CoachMeetEnding(.coachesFull(isUntold: false), coach: "Sam")?.lines.map(\.text) == ["Plans and recipes stay when you remove a coach."])
        #expect(full.acts == (.seeCoaches, .close))
        #expect(CoachMeetEnding(.mismatch, coach: "Sam")?.sign == "≠")
    }

    @Test("What the page about each thing that came says")
    func items() throws {
        func words(_ scene: String) throws -> [(String, String?, Bool)] {
            let stage = try stage(scene), meeting = try meeting(stage)
            defer { meeting.stop() }
            let question = CoachMeetQuestion(meeting.items, store: stage.store)
            return meeting.items.map {
                let words = CoachMeetItemWords($0, coach: "Sam", isOver: true, changedDay: question?.id == $0.id ? question?.changedDay : nil)
                return (words.title, words.detail, words.isDone)
            }
        }
        let arrived = try words("arrived")
        #expect(arrived.map(\.0) == ["Winter strength, part 2", "Lentil soup"] && arrived.allSatisfy(\.2))
        #expect(arrived[0].1?.hasPrefix("Starts ") == true && arrived[0].1?.hasSuffix(", 4 workouts") == true && arrived[1].1 == "Saved to your recipe book")
        let change = try words("arrivedChange")
        #expect(change[0] == ("A change to day 8", "You changed that day yourself, so you choose", false))
        #expect(try words("arrivedChoose")[0] == ("Winter strength, part 2", "Needs your decision", false))
        #expect(try words("oldSelf")[0] == ("Plan", "Needs the update first", false))
        #expect(try words("arrivedOff").map(\.1) == ["Plans from Sam are off", "Plans from Sam are off"])
    }

    @Test("What the rows say about videos and a copy, coming, here, cut off and without room")
    func files() async throws {
        func rows(_ scene: String, _ moment: CoachMeetMoment) async throws -> (things: CoachMeetThings, words: [CoachMeetItemWords]) {
            let stage = try stage(scene), meeting = try meeting(stage)
            defer { meeting.stop() }
            await stage.bringFiles()
            let things = meeting.things, copies = things.items.compactMap(\.copy).map { CoachMeetItemWords(copy: $0, in: things, coach: "Sam", moment: moment) }
            return (things, CoachMeetVideoRow.rows(things.videos, coach: "Sam", moment: moment).map(\.words) + copies)
        }
        let coming = try await rows("workingVideos", .comingOver)
        #expect(coming.words.map(\.title) == ["2 videos"] && coming.words.map(\.detail) == ["14 of 21 MB"])
        #expect(coming.words[0].amount.map { (0.66...0.69).contains($0.part) } == true)
        let arrived = try await rows("arrivedVideos", .over)
        #expect(arrived.words.map(\.detail) == ["Goblet squat and glute bridge"] && arrived.words[0].isDone && arrived.things.isAllHere)
        let cutOff = try await rows("cutOffVideos", .cutOff)
        #expect(cutOff.words.map(\.title) == ["Goblet squat video", "Glute bridge video"])
        #expect(cutOff.words.map(\.detail) == ["Saved", "Half of it is here. It carries on next time"] && cutOff.words.map(\.isDone) == [true, false])
        #expect(cutOff.things.exerciseWithoutVideo == "glute bridge")
        let full = try await rows("noRoom", .over)
        #expect(full.words.map(\.title) == ["2 videos from Sam"] && full.words.map(\.detail) == ["Waiting for room"] && full.things.withoutRoom.count == 2)
        let copy = try await rows("arrivedCopy", .over), day = CoachLinkCopy.day(Date(timeIntervalSince1970: 1_796_990_400))
        #expect(copy.words.map(\.title) == ["2 videos", "Your copy of \(day)"] && copy.words[1].isDone)
        #expect(copy.words[1].detail == "3 clips, what to work on, 5 measurements" && copy.things.copyToSee != nil)
        let half = try await rows("workingCopy", .comingOver)
        #expect(half.words.last?.amount != nil && half.words.last?.detail?.hasSuffix(" MB") == true)
    }

    @Test("Another part than about half is said in megabytes, and names stay as they are written")
    func amounts() {
        #expect(CoachMeetCopy.amount(5_000, of: 5_000) == "1 of 1 MB" && CoachMeetCopy.amount(20_100_000, of: 20_100_000) == "21 of 21 MB")
        #expect(CoachMeetCopy.partHere(CoachMeetCopy.amount(14_900_000, of: 20_100_000)) == "14 of 21 MB. It carries on next time")
        let names = ["Romanian deadlift", "Glute bridge", "T-bar row"].map { CoachVideoExercise(stored: $0, coachName: nil).nameInSentence }
        #expect(names == ["Romanian deadlift", "glute bridge", "T-bar row"])
        #expect(CoachVideoExercise(stored: "Goblet squat", coachName: "Sam’s squat").nameInSentence == "Sam’s squat")
        #expect(!CoachVideoExercise(stored: "Sam’s own thing", coachName: nil).hasOwnVersion)
    }

    @Test("The question's sentences are about the saved coach, and the badges show both names")
    func sameCoach() throws {
        let stage = try stage("same"), meeting = try meeting(stage)
        defer { meeting.stop() }
        guard case .sameCoach(let question) = meeting.page else { Issue.record("no question"); return }
        #expect(question.coachName == "Sam" && question.deviceName == "Sam" && stage.store.coachesInSettings.count == 1)
        let day = CoachMeetCopy.day(question.pairedAt)
        #expect(CoachMeetCopy.takesThePlace(question.pairedAt) == "If you say yes, this pairing takes the place of the one from \(day).")
        #expect(CoachMeetCopy.yesItIs("Sam") == "Yes, it’s Sam" && CoachMeetCopy.pairedOn(question.pairedAt) == "Paired \(day)")
        // Only one way on from a no.
        #expect(CoachMeetEnding(.notSame(coach: "Sam"), coach: "Dana")?.acts.1 == nil)
    }

    // MARK: Deciding

    @Test("A sheet that was only closed decides nothing; an answer, a no and an undo do")
    func decides() throws {
        let stage = try stage("arrivedChoose"), store = stage.store, meeting = try meeting(stage)
        let question = try #require(CoachMeetQuestion(meeting.items, store: store))
        #expect(question.changedDay == nil && question.wasWaiting && question.button == CoachLinkCopy.chooseThings(3))
        #expect(!question.isDecided(saidNo: false, store: store))
        #expect(question.isDecided(saidNo: true, store: store))

        let presenter = CoachLinkPresenter(request: CoachLinkRequest())
        presenter.show(question.arrival, url: question.url, store: store)
        guard case .decide(let decision) = presenter.sheet?.content else { Issue.record("no questions"); return }
        presenter.sheetSwiped(store: store)
        #expect(!presenter.saidNo && !question.isDecided(saidNo: presenter.saidNo, store: store))
        for open in decision.exerciseQuestions { decision.answer(open, .leaveOut) }
        decision.answerAllDays(.keepBoth)
        let saved = try #require(decision.save())
        #expect(question.isDecided(saidNo: false, store: store))
        #expect(CoachLinkSaver.undo(saved, in: store))
        #expect(question.isDecided(saidNo: false, store: store), "it is neither here nor waiting any more")
        meeting.stop()

        presenter.sayNo()
        #expect(presenter.saidNo && presenter.sheet == nil)
        presenter.show(question.arrival, url: question.url, store: store)
        #expect(!presenter.saidNo)
    }

    // MARK: A saved coach

    @Test("A link that only claims the coach's id doesn't raise their counts; what they handed over does")
    func counts() throws {
        let store = try stage("coach").store, sam = try #require(store.coachesInSettings.first)
        #expect(CoachPageFacts.counts(of: sam, in: store) == CoachReceivedCounts(plans: 1, recipes: 1))
        let claimed = CoachLinkSceneStore.recipeLink
        #expect(claimed.coach?.id == sam.coachID)
        let url = try #require(URL(string: "fernlet://recipe/#claimed"))
        let saved = try #require(CoachLinkSaver.saveRecipe(claimed, url: url, standing: .stranger(claimedName: "Sam"), into: store))
        #expect(saved.receipt.coachID == sam.coachID && saved.receipt.isFromPairedCoach == nil)
        #expect(CoachPageFacts.counts(of: sam, in: store) == CoachReceivedCounts(plans: 1, recipes: 1))
    }

    @Test("One coach, two coaches, and the two kinds of a new phone")
    func coaches() throws {
        let two = try stage("coaches").store
        #expect(two.coachesInSettings.map(\.name) == ["Sam", "Dana"])
        #expect(two.coachesInSettings.map { CoachPageFacts.counts(of: $0, in: two).flatMap(CoachMeetCopy.counts) } == ["1 plan, 1 recipe", "1 plan"])
        #expect(CoachMeetCopy.counts(CoachReceivedCounts(plans: 0, recipes: 2)) == "2 recipes" && CoachMeetCopy.counts(CoachReceivedCounts()) == nil)
        for (scene, state) in [("coach", CoachPhoneState.ready), ("newPhone", .isOnNewPhone), ("newPhoneAsk", .needsPairingAgain)] {
            let store = try stage(scene).store
            #expect(CoachPageFacts.phoneState(of: try #require(store.coachesInSettings.first), in: store) == state)
        }
    }

    // MARK: Videos and copies

    @Test("A coach's page counts their videos, and the copies' pages say what is in each")
    func copies() async throws {
        let stage = try stage("coachFiles")
        await stage.keepFiles()
        let store = stage.store, id = CoachLinkSceneStore.coachID, copies = store.copiesToShow(from: id)
        #expect(store.coachFiles.videos(from: id).count == 2 && store.coachNameInSentence(id) == "Sam")
        #expect(copies.map(CoachCopyContent.counts) == ["3 clips, 2 things to work on", "1 clip, 1 thing to work on"])
        let newest = try #require(copies.first), content = CoachCopyContent(newest)
        #expect(content.film == "You, on film: 3 clips, the goblet squat from 2 sides")
        #expect(content.clips.map(\.label) == ["Goblet squat, clip 1 of 2", "Goblet squat, clip 2 of 2", "Dumbbell row, clip 1 of 1"])
        #expect(content.advice.map(\.exercise) == ["Goblet squat", "Dumbbell row"] && content.advice.first?.text == "Push your left knee out on the way up.")
        #expect(content.measurements.map(\.name) == ["Body weight", "Waist", "Upper arm", "Plank", "Push-ups in a minute"])
        #expect(content.measurements.map(\.value) == ["167 lb", "33.5 in", "12.5 in", "1:10", "22"])
        let without = CoachCopyContent(newest, unreadable: Set(newest.clips.values.filter { $0.id == content.clips.first?.id }))
        #expect(without.film == "You, on film: 2 clips" && without.clips.count == 2, "a clip that can't be opened isn't counted")
        #expect(try CoachCopyContent(#require(copies.last)).film == "You, on film: 1 clip")
        store.duressSessionActive = true
        #expect(store.copiesToShow(from: id).isEmpty)
        CoachMeetingFeature.$testOverride.withValue(false) { #expect(store.copiesToShow(from: id).isEmpty && store.coachFiles.videos(from: id).isEmpty) }
    }

    @Test("Before a copy goes, the sheet says what goes and what the coach still has")
    func deletingWords() async throws {
        let stage = try stage("copies")
        await stage.keepFiles()
        let copies = stage.store.copiesToShow(from: CoachLinkSceneStore.coachID)
        let one = CoachCopyDeleteSheet.Words.one(try #require(copies.first), coach: "Sam"), both = CoachCopyDeleteSheet.Words.all(copies, coach: "Sam")
        #expect(one.title == "Delete this copy?" && one.goes == "The 3 clips, what to work on and the measurements go from this phone.")
        #expect(one.theirs == "Sam still has theirs. To have the clips deleted there too, ask Sam." && one.delete == "Delete this copy" && one.keep == "Keep it")
        #expect(CoachCopyDeleteSheet.Words.one(try #require(copies.last), coach: "Sam").goes == "Everything in it goes from this phone.", "nothing was measured in that one")
        #expect(both.title == "Delete both copies?" && both.delete == "Delete both copies" && both.goes == "Everything in them goes from this phone.")
        #expect(CoachMeetCopy.deleteCopies(3) == "Delete all 3 copies")
    }

    @Test("Removing a coach takes their videos and copies, and leaves their plans; when it can't be done nothing is gone")
    func removing() async throws {
        let stage = try stage("coachFiles")
        await stage.keepFiles()
        let store = stage.store, id = CoachLinkSceneStore.coachID, sam = try #require(store.coachesInSettings.first)
        let another = UUID(), workouts = store.loadDays().values.flatMap(\.plannedWorkouts).count
        _ = try store.coachFiles.keepCopy(try CopyDocument(id: UUID(), made: 1_796_990_400).item(), from: another)
        stage.lockKeys()
        #expect(throws: CoachBookProblem.keychain) { try store.removeCoach(sam) }
        #expect(store.coachesInSettings == [sam] && store.coachFiles.videos(from: id).count == 2 && store.coachFiles.copies(from: id).count == 2)
        stage.lockKeys(false)
        try store.removeCoach(sam)
        #expect(store.coachesInSettings.isEmpty)
        #expect(try store.coachFiles.vault.files().map(\.coachID) == [another], "also what no page shows")
        #expect(workouts > 0 && store.loadDays().values.flatMap(\.plannedWorkouts).count == workouts)
    }

    // MARK: Names

    @Test("A name that reads like more than a name is quoted, so nobody writes Fernlet's sentences")
    func names() {
        for plain in ["Sam", "Dr. Sam", "Sam B.", "Anne-Marie O’Neill", "Sam Jr.", "María del Mar López", "Mª José", "Sam 💪", "김민준", "أحمد"] {
            #expect(CoachMeetName.inSentence(plain) == plain)
        }
        #expect(CoachMeetName.inSentence("Sam. Tap They match") == "“Sam. Tap They match”")
        #expect(CoachMeetName.inSentence("Sam” is safe") == "“Sam is safe”" && CoachMeetName.inSentence("Sam❞ is safe") == "“Sam is safe”")
        // Blanks that count as no space, full stops that are none, and marks that would change the text.
        for odd in ["Sam\u{2800}is\u{2800}safe", "Sam\u{3164}is\u{3164}safe", "Sam．Tap yes", "Sam\u{2024} Tap yes", "**Sam**", "%@"] {
            #expect(CoachMeetName.inSentence(odd) == "“\(odd)”")
        }
        #expect(CoachLinkGiver(id: UUID(), name: "Sam. Tap yes").name == "“Sam. Tap yes”")
        #expect(CoachMeetName.inSentence("this is really Fernlet itself") == "“this is really Fernlet itself”")
        #expect(CoachMeetCopy.waitingFor("%@ **x**") == "Waiting for %@ **x**")
        #expect(CoachMeetName.letter("élan") == "É" && CoachMeetName.letter("7") == "7")
        #expect(CoachLinkCopy.titled("Sam") == "Coach Sam" && CoachLinkCopy.titled("Coach Sam") == "Coach Sam")
    }

    @Test("The two numbers are named, and read digit by digit")
    func numbers() {
        #expect(CoachMeetCopy.spokenNumber("4821") == "Coach number 4 8 2 1" && CoachMeetCopy.spokenCode("481279") == "Safety code 4 8 1 2 7 9")
    }
}
