import FernletLook
import Foundation
import Testing
import FernletDomainModel
import SwiftUI
import AppServices
@testable import Fernlet

/// The companion on the World map (World app plan step 3): the approved pixel art, what it wears, and
/// that it is Home's companion in every way that matters (pacing, cue, lines, VoiceOver).
@MainActor
struct WorldCompanionTests {

    /// Each band draws in its own colour, with the design's mouth, in the 24 × 24 item frame round the
    /// 20 × 22 body (W-07).
    @Test func eachBandDrawsItsFaceInItsColour() {
        for state in [CompanionState.thriving, .okay, .tired, .resting, .sick] {
            let look = WorldCompanionLook(body: WorldCompanionLook.stateHex(state))
            let grid = WorldCompanionPainter.paint(state: state, look: look, pose: WorldCompanionPose())
            #expect(grid.cells.count == WorldCompanionGrid.frameWidth * WorldCompanionGrid.frameHeight)
            #expect(grid.cells.contains(WorldCompanionLook.stateHex(state)), "\(state) lost its body colour")
            #expect(grid.cells.contains(WorldCompanionPainter.ink), "\(state) has no face")
        }
        #expect(WorldCompanionPainter.mouth(for: .thriving).count == 4)
        #expect(WorldCompanionPainter.mouth(for: .okay).count == 2)
    }

    /// Resting, sick and asleep close the eyes; the others keep them open.
    @Test func lowDaysAndSleepCloseTheEyes() {
        #expect(WorldCompanionPainter.closesEyes(state: .resting, pose: WorldCompanionPose()))
        #expect(WorldCompanionPainter.closesEyes(state: .sick, pose: WorldCompanionPose()))
        #expect(WorldCompanionPainter.closesEyes(state: .thriving, pose: WorldCompanionPose(asleep: true)))
        #expect(!WorldCompanionPainter.closesEyes(state: .okay, pose: WorldCompanionPose()))
    }

    /// At night (`b1-home-night`) the companion winds down: its eyes close in the band's own colour, and
    /// the map says the night's line after a friend and an unwell day and before the weather.
    @Test func theNightWindsTheCompanionDown() {
        #expect(WorldCompanionPainter.closesEyes(state: .okay, pose: WorldCompanionPose(drowsy: true)))
        let look = WorldCompanionLook(body: WorldCompanionLook.stateHex(.okay))
        let drowsy = WorldCompanionPainter.paint(state: .okay, look: look, pose: WorldCompanionPose(drowsy: true))
        #expect(drowsy != WorldCompanionPainter.paint(state: .okay, look: look, pose: WorldCompanionPose()))
        #expect(drowsy.cells.contains(WorldCompanionLook.stateHex(.okay)), "winding down keeps the band's colour")
        let thriving = WorldCompanionLook(body: WorldCompanionLook.stateHex(.thriving))
        let sleepy = WorldCompanionPainter.paint(state: .thriving, look: thriving, pose: WorldCompanionPose(drowsy: true))
        #expect(!sleepy.cells.contains(WorldCompanionPainter.blush), "the sleepy face drops a bright day's blush")
        var facts = WorldMapLine.Facts(sky: .rain)
        let rain = WorldMapLine.line(facts)
        facts.isNight = true
        let night = WorldMapLine.line(facts)
        #expect(night != nil && night != rain, "the night speaks before the weather")
        facts.isUnwell = true
        #expect(WorldMapLine.line(facts) != night, "an unwell day speaks before the night")
        facts.stampWaiting = true
        #expect(WorldMapLine.line(facts) == nil, "a stamp just earned speaks first")
    }

    /// The breath changes the frame (two crisp frames, not a scale), and the settled pose has its own.
    @Test func theBreathAndTheSettledPoseAreTheirOwnFrames() {
        let look = WorldCompanionLook(body: 0x5E844D)
        let rest = WorldCompanionPainter.paint(state: .thriving, look: look, pose: WorldCompanionPose())
        let breath = WorldCompanionPainter.paint(state: .thriving, look: look, pose: WorldCompanionPose(breathIn: true))
        let settled = WorldCompanionPainter.paint(state: .thriving, look: look, pose: WorldCompanionPose(settled: true))
        #expect(rest != breath)
        #expect(rest != settled)
    }

    /// The whole built-in wardrobe is drawn since its pixel art was approved (phone test W-02,
    /// 2026-10-25): the sprout, the flower, the glasses, the scarf and the sleep cap (which share the
    /// clothing slot). `WorldCompanionWardrobeTests` diffs every piece against the reference painter.
    @Test func theLookDrawsTheWholeBuiltInWardrobe() {
        var appearance = CompanionAppearance()
        #expect(WorldCompanionLook(appearance: appearance, state: .okay, asleep: false).topper == .sprout)
        appearance.accessory = .glasses
        #expect(WorldCompanionLook(appearance: appearance, state: .okay, asleep: false).topper == .glasses)
        appearance.accessory = .flower
        appearance.clothing = .sleepCap
        let capped = WorldCompanionLook(appearance: appearance, state: .okay, asleep: false)
        #expect(capped.topper == .flower && capped.cap != nil && capped.scarf == nil)
        appearance.clothing = .scarf
        let scarfed = WorldCompanionLook(appearance: appearance, state: .okay, asleep: false)
        #expect(scarfed.scarf != nil && scarfed.cap == nil)
    }

    /// The body follows the band by default, wears the night colour asleep, and keeps a fixed colour.
    @Test func theBodyColourFollowsTheBandUnlessTheyPickedOne() {
        let standard = CompanionAppearance()
        #expect(WorldCompanionLook(appearance: standard, state: .tired, asleep: false).body == WorldCompanionLook.stateHex(.tired))
        #expect(WorldCompanionLook(appearance: standard, state: .tired, asleep: true).body == WorldCompanionLook.nightBody)
        var custom = CompanionAppearance()
        custom.bodyCustomColorHex = "#123456"
        #expect(WorldCompanionLook(appearance: custom, state: .tired, asleep: true).body == 0x123456)
    }

    /// The World's pet is Home's pet: the governor answers, its cue plays and nothing else does, and the
    /// first pat begins Pats Given. (Pinned by source: the handler is a private view method.) Since Sprout's
    /// passport (World-Passport-Spec §1, round 7) the map's tap opens the book and Sprout is petted on page 1's
    /// photo, through the one shared path, `WorldCompanionPet`; the map itself no longer pets.
    @Test func theWorldsPetIsHomesPet() throws {
        let map = try RepoRoot.source("App/Fernlet/World/Home/WorldMapCompanion.swift")
        #expect(!map.contains("WorldCompanionPet.register"), "the map pets again: page 1's photo is where Sprout is petted")
        let source = try RepoRoot.source("App/Fernlet/World/Passport/Sprout/PassportSproutPage.swift")
        let pet = try #require(source.range(of: "private func pet() {")).upperBound
        let body = String(source[pet...].prefix(900))
        #expect(body.contains("WorldCompanionPet.register(governor: governor, store: store)"))
        #expect(body.contains("if let cue = HomeView.petFeedbackEvent(for: response) { FernletFeedback.system.play(cue) }"))
        #expect(body.components(separatedBy: "FernletFeedback").count == 2, "a second cue in page 1's pet handler")
        let shared = try RepoRoot.source("App/Fernlet/World/Companion/WorldCompanionCloseUp.swift")
        let register = try #require(shared.range(of: "static func register(")).upperBound
        let path = String(shared[register...].prefix(500))
        #expect(path.contains("governor.registerPet()"))
        #expect(path.contains("store.sillyStats.scheduleRetally(store: store)"))
    }

    /// Home and the map say the same thing: Home's line is the store's.
    @Test func homeAndTheMapShareTheAmbientLine() throws {
        let home = try RepoRoot.source("App/Fernlet/HomeView.swift")
        #expect(home.contains("store.companionAmbientThought(addressing: termOfAddress)"))
        let map = try RepoRoot.source("App/Fernlet/World/Home/WorldMapCompanion.swift")
        #expect(map.contains("store.companionAmbientThought(addressing: termOfAddress)"))
    }

    /// Every stamp has its own approved art (`b2-stamp-art`): nineteen distinct sprites, each a rectangle
    /// whose keys all have colours.
    @Test func everyStampHasItsOwnArt() {
        let sprites = SillyStatKind.allCases.map(WorldStampArt.sprite(for:))
        #expect(Set(sprites.map(\.rows)).count == SillyStatKind.allCases.count, "two stamps share art")
        for sprite in sprites {
            #expect(sprite.rows.allSatisfy { $0.count == sprite.width })
            #expect(Set(sprite.rows.joined()).subtracting(["."]).isSubset(of: Set(sprite.palette.keys)))
        }
    }

    /// The four prints keep the approved two-over-two layout inside the strip.
    @Test func thePrintsAreTwoOverTwo() {
        #expect(WorldPhotoPrints.layout.count == 4)
        #expect(WorldPhotoPrints.layout.allSatisfy { $0.x + 72 <= WorldPhotoPrints.size.width + 4 })
        #expect(WorldPhotoPrints.layout.allSatisfy { $0.y + 81 <= WorldPhotoPrints.size.height + 4 })
    }

    /// Perf 2026-10-31 (owner's call): Sprout's mood is read every 30 s while it is on the screen and waits off it;
    /// a new schedule (back in view) starts with an entry now.
    @Test func theMoodClockTicksEvery30SecondsOnScreenAndWaitsOffIt() {
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        var ticking = WorldMoodSchedule(isRunning: true).entries(from: start, mode: .normal).makeIterator()
        #expect([ticking.next(), ticking.next(), ticking.next()] == [start, start + 30, start + 60])
        var waiting = WorldMoodSchedule(isRunning: false).entries(from: start, mode: .normal).makeIterator()
        #expect(waiting.next() == start, "back in view or not, the first look is now")
        #expect(waiting.next() == nil, "off the screen the clock waits")
    }

    /// Home moves Sprout every map frame without running its body: two companions differing only in their actions
    /// are alike, a change of what it shows is not, and off the screen is its own measure.
    @Test func movingSproutDoesNotRedrawItsMood() {
        let store = makeTestStore()
        let one = WorldMapCompanion(store: store, isActive: true, onOpenPassport: { _ in })
        let other = WorldMapCompanion(store: store, isActive: true, onHintEnded: { _ = store }, onOpenPassport: { _ in })
        #expect(one == other)
        #expect(one != WorldMapCompanion(store: store, isActive: true, mapLine: "Rain soon", onOpenPassport: { _ in }))
        #expect(one != WorldMapCompanion(store: store, isActive: true, isOnScreen: false, onOpenPassport: { _ in }))
        #expect(one != WorldMapCompanion(store: makeTestStore(), isActive: true, onOpenPassport: { _ in }))
        let screen = CGSize(width: 440, height: 956)
        #expect(WorldMapHome.isOnScreen(CGPoint(x: 220, y: 500), in: screen))
        #expect(WorldMapHome.isOnScreen(CGPoint(x: -100, y: 1_000), in: screen), "near enough to come on with the next move")
        #expect(!WorldMapHome.isOnScreen(CGPoint(x: 220, y: -400), in: screen))
        #expect(!WorldMapHome.isOnScreen(CGPoint(x: 900, y: 500), in: screen))
    }
}
