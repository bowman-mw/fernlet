// GameFeelFeedbackTests.swift
// FernletTests
//
// Game feel item 10 (2026-12-02, review page 4qcpESGYUbPFck1ABrmQU7): the World's new haptics and the
// "Game sounds" switch. The owner's picks: a knock for the item bar, paper for a panel closing, a click
// for a switch, a pop for the blue button and a log landing, a stamp's thunk, two coins, a tiny tweet for
// Sprout; Game sounds off until turned on; Private and First aid never heard; on Fewer only the stamp,
// the coins and the logs stay. Everything goes through `FernletFeedback`'s injected `perform` seam, and
// every switch read here goes to a private `UserDefaults` suite.

import Foundation
import Testing
import FernletUI
@testable import Fernlet

/// Records what a ``FernletFeedback`` was asked to play.
@MainActor
private final class GameCueLog {
    /// Every cue that reached the player, in order.
    var played: [FernletFeedbackCue] = []
    /// One player for the log's life.
    lazy var feedback = FernletFeedback(perform: { [unowned self] in played.append($0) })
}

@MainActor
@Suite struct GameFeelFeedbackTests {

    /// The events the game-feel pass added.
    private static let gameEvents: [FernletFeedbackEvent] = [
        .itemBarTab, .panelClosed, .switchFlipped, .plateBack, .quickStart, .stampLanded, .stampEarned,
        .coinsArrived, .logLanded, .mealLanded, .sproutTapped, .sproutHeld, .sproutPetted,
    ]

    /// A fresh, private defaults suite with Game sounds set to `gameSounds` (or never set) and the
    /// Haptics level set to `level` (or never set).
    private func defaults(gameSounds: Bool? = nil, level: String? = nil) throws -> UserDefaults {
        let suite = try #require(UserDefaults(suiteName: "GameFeelFeedbackTests.\(UUID().uuidString)"))
        if let gameSounds { suite.set(gameSounds, forKey: FernletGameSounds.storageKey) }
        if let level { suite.set(level, forKey: FernletHapticsLevel.storageKey) }
        return suite
    }

    // MARK: The switch

    /// Game sounds is off until the person turns it on, under a FROZEN key, and off means no game sound
    /// at all while every haptic still plays.
    @Test func gameSoundsAreOffUntilTurnedOn() throws {
        #expect(FernletGameSounds.storageKey == "fernlet.feedback.gameSounds", "a FROZEN persisted key")
        #expect(FernletGameSounds.defaultIsOn == false)
        let unset = try defaults()
        #expect(FernletGameSounds.isOn(in: unset) == false)
        let log = GameCueLog()
        let off = FernletFeedbackPreferences.resolved(in: unset)
        for event in Self.gameEvents { log.feedback.play(event, preferences: off) }
        #expect(log.played.allSatisfy { $0.sound == nil }, "a game sound played with the switch never set")
        #expect(!log.played.map(\.event).contains(.panelClosed), "the paper slide is sound only, so off plays nothing")
        #expect(log.played.count == Self.gameEvents.count - 1, "every other game event keeps its haptic")
    }

    /// With the switch on, each moment plays the owner's pick; plate Back and a stamp's banner stay silent.
    @Test func eachMomentPlaysTheOwnersPick() throws {
        let on = FernletFeedbackPreferences.resolved(in: try defaults(gameSounds: true))
        let picks: [FernletFeedbackEvent: FernletSound?] = [
            .itemBarTab: .knock, .panelClosed: .paper, .switchFlipped: .click, .plateBack: nil,
            .quickStart: .pop, .stampLanded: .stamp, .stampEarned: nil, .coinsArrived: .coin,
            .logLanded: .pop, .mealLanded: .pop, .sproutTapped: .chirp, .sproutHeld: .chirp,
            .sproutPetted: .chirp,
        ]
        for (event, sound) in picks {
            #expect(FernletFeedbackCue(event: event, preferences: on)?.sound == sound, "\(event)")
        }
        #expect(FernletSound.chirp.rawValue == "fernlet-game-chirp")
        #expect(FernletFeedbackEvent.coinsArrived.haptic == .doubleTick, "two quick ticks")
        #expect(FernletFeedbackEvent.stampLanded.haptic == .heavy && FernletFeedbackEvent.quickStart.haptic == .firm)
        #expect(FernletFeedbackEvent.panelClosed.haptic == nil, "the tab's tick already covered opening")
    }

    /// No older event gained a game sound, and no event carries both kinds of sound.
    @Test func onlyTheGameEventsAreHeardUnderGameSounds() {
        for event in FernletFeedbackEvent.allCases where !Self.gameEvents.contains(event) {
            #expect(event.gameSound == nil, "\(event) gained a game sound")
        }
        for event in FernletFeedbackEvent.allCases {
            #expect(event.sound == nil || event.gameSound == nil, "\(event) carries two sounds")
        }
    }

    /// A Private page or First aid passes `quiet`: the haptic plays, the sound never does.
    @Test func aQuietSurfaceKeepsItsHapticAndLosesTheSound() throws {
        let suite = try defaults(gameSounds: true)
        let quiet = FernletFeedbackPreferences.resolved(quiet: true, in: suite)
        #expect(quiet.gameSoundsEnabled == false)
        let flip = try #require(FernletFeedbackCue(event: .switchFlipped, preferences: quiet))
        #expect(flip.haptic == .selection && flip.sound == nil)
        #expect(FernletFeedbackCue(event: .panelClosed, preferences: quiet) == nil, "closing Private is silent")
        #expect(FernletFeedbackPreferences.resolved(in: suite).gameSoundsEnabled)
    }

    /// The Haptics level still governs every haptic, and Game sounds never brings one back.
    @Test func fewerKeepsTheStampTheCoinsAndTheLogs() throws {
        let fewer = FernletFeedbackPreferences.resolved(in: try defaults(level: "fewer"))
        let kept = Self.gameEvents.filter { FernletFeedbackCue(event: $0, preferences: fewer)?.haptic != nil }
        #expect(Set(kept) == [.stampLanded, .stampEarned, .coinsArrived, .logLanded, .mealLanded])

        let offWithSounds = FernletFeedbackPreferences.resolved(in: try defaults(gameSounds: true, level: "off"))
        let tab = try #require(FernletFeedbackCue(event: .itemBarTab, preferences: offWithSounds))
        #expect(tab.haptic == nil && tab.sound == .knock, "the level governs haptics, the switch the sound")
        #expect(!offWithSounds.isSilent)
    }

    // MARK: The coin count

    /// The count counts up only when the balance rose since it was last shown; a first count, an
    /// unchanged one or coins spent just record the number.
    @Test func theCoinCountCountsUpOnlyFromALowerCountShown() throws {
        #expect(CoinArrivalMemory.storageKey == "fernlet.coins.lastShown", "a FROZEN persisted key")
        #expect(CoinArrivalMemory.countUpStart(balance: 12, lastShown: 9) == 9)
        #expect(CoinArrivalMemory.countUpStart(balance: 12, lastShown: nil) == nil)
        #expect(CoinArrivalMemory.countUpStart(balance: 12, lastShown: 12) == nil)
        #expect(CoinArrivalMemory.countUpStart(balance: 5, lastShown: 12) == nil)

        let suite = try defaults()
        #expect(CoinArrivalMemory.record(7, in: suite) == nil, "the first count shown is only recorded")
        #expect(CoinArrivalMemory.record(9, in: suite) == 7)
        #expect(CoinArrivalMemory.record(9, in: suite) == nil, "counted in once")
        CoinArrivalMemory.clearAll(in: suite)
        #expect(suite.object(forKey: CoinArrivalMemory.storageKey) == nil)
    }

    // MARK: The files

    /// Every game sound ships in FernletUI, and nowhere else, as a mono 16-bit WAV under half a second.
    @Test func everyGameSoundShipsShort() throws {
        for sound in [FernletSound.knock, .paper, .click, .pop, .stamp, .coin, .chirp] {
            let url = try #require(sound.fileURL, "\(sound.fileName) is not in FernletUI's bundle")
            #expect(Bundle.main.url(forResource: sound.rawValue, withExtension: FernletSound.fileExtension) == nil,
                    "\(sound.fileName) is in the app bundle as well")
            let data = try Data(contentsOf: url)
            let header = [UInt8](data.prefix(44))
            #expect(header.count == 44 && header[22] == 1 && header[34] == 16, "\(sound) is not mono 16-bit")
            let byteRate = header[28...31].reversed().reduce(0) { $0 << 8 | Int($1) }
            #expect(Double(data.count - 44) / Double(byteRate) < 0.5, "\(sound) is half a second or longer")
        }
    }

    // MARK: The call sites (source pins)

    /// Each moment plays its event where the person acts, and nowhere that fires on its own.
    @Test func theMomentsPlayWhereThePersonActs() throws {
        let bar = try RepoRoot.source("App/Fernlet/World/Shell/WorldItemBar.swift")
        #expect(bar.contains("FernletFeedback.system.play(.itemBarTab)\n            onOpen(panel)"))
        let plate = try RepoRoot.source("FernletKit/Sources/FernletUI/FernletPlateNavigation.swift")
        #expect(plate.contains("guard !isHeld, let index = topIndex else { return }"))
        #expect(plate.contains("FernletFeedback.system.play(.plateBack)"))
        let toggle = try RepoRoot.source("FernletKit/Sources/FernletUI/FernletFramedLook.swift")
        #expect(toggle.contains("Button { flipped.wrappedValue.toggle() }"))
        #expect(toggle.contains("Toggle(isOn: flipped)"), "VoiceOver's flip must tick too")
        #expect(toggle.contains("FernletFeedback.system.play(.switchFlipped, quiet: quietSounds)"))
        let home = try RepoRoot.source("App/Fernlet/World/Home/WorldMapHome.swift")
        #expect(home.contains("FernletFeedback.system.play(.quickStart)\n        openCard(spaceID: hereSpaceID)"))
        let stamps = try RepoRoot.source("App/Fernlet/World/Passport/Book/PassportStampsPage.swift")
        #expect(stamps.contains("FernletFeedback.system.play(.stampLanded)"))
        let content = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(content.components(separatedBy: "onClose: closeWorldPanelByHand").count == 6, "five plates")
        #expect(content.contains("play(.panelClosed, quiet: worldOverlay == nil && selectedTab == .personal)"))
        #expect(content.contains("landedWithCaveat ? .caveat : .mealLanded"))
    }

    /// Private and First aid are quiet surfaces, and the coin memory is cleared by Delete everything and
    /// never fed by a duress session.
    @Test func privateAndFirstAidAreQuietAndCoinsRespectTheWipeAndDuress() throws {
        let content = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(content.components(separatedBy: ".fernletQuietSounds()").count == 6,
                "the Private hub, the journal, the period and intimacy logs and First aid")
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("CoinArrivalMemory.clearAll()"))
        let shop = try RepoRoot.source("App/Fernlet/FriendShopView.swift")
        #expect(shop.contains("FriendsCoinPill(balance: store.coinBalance, countsUp: !store.duressSessionActive)"))
        let customize = try RepoRoot.source("App/Fernlet/CompanionCustomizationSheet.swift")
        #expect(customize.contains("CustomizeCoinPill(balance: store.coinBalance, countsUp: !store.duressSessionActive)"))
        let passport = try RepoRoot.source("App/Fernlet/World/Passport/Sprout/PassportSproutControls.swift")
        #expect(passport.contains("PassportCoinsChip(coins: model.coins, countsUp: !model.isDecoy)"))
        let page = try RepoRoot.source("App/Fernlet/SoundsHapticsSettingsView.swift")
        #expect(page.contains("@AppStorage(FernletGameSounds.storageKey)"))
    }
}
