import FernletLook
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The blue button back on a drive (owner, 2026-11-30: "add back in the blue button while driving … end a ride … connecting
/// with friends, just because you're in a car doesn't mean you're driving"): the drive card's rules, End ride's drive
/// end with no hold, and its words.
@MainActor
struct WorldDriveCardTests {
    typealias Stream = WorldRidesTests.Stream

    /// Riding along in a car with walking possible, friends offered and a trip row ready.
    private static func driving() -> WorldQuickStartContext {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.canMeetFriends = true
        context.soloCameraAvailable = true
        context.tripOption = .takeATrip(companion: "Sprout")
        context.activity = .driving
        return context
    }

    // MARK: The card

    /// End ride leads, then "Train, bus or boat?", then Friends nearby; the walk, the camera and the trip wait until the
    /// person is on foot. The button shows the car.
    @Test func theDriveCardLeadsWithEndRideThenFriends() throws {
        let card = try #require(WorldQuickStart.card(for: Self.driving()))
        #expect(card.heading == .driving(nil) && card.note == nil)
        #expect(card.options == [.endRide, .rideKind(nil), .friendsNearby])
        #expect(WorldQuickStart.glyph(for: Self.driving()) == .car)
    }

    /// A friend nearby: Start a hangout and Start an activity, as on foot (a passenger isn't driving).
    @Test func aFriendNearbyOnADriveOffersTheHangout() throws {
        var context = Self.driving()
        context.nearbyFriends = ["Sam"]
        let card = try #require(WorldQuickStart.card(for: context))
        #expect(card.options == [.endRide, .rideKind(nil), .startSession(friend: "Sam"), .startActivity])
    }

    /// Without friends (below the minimum age, Delete everything running) End ride stands alone; a decoy shows no
    /// card at all, as during a walk.
    @Test func withoutFriendsEndRideStandsAloneAndADecoyHasNoCard() throws {
        var context = Self.driving()
        context.canMeetFriends = false
        #expect(try #require(WorldQuickStart.card(for: context)).options == [.endRide, .rideKind(nil)])
        context.isDecoy = true
        #expect(WorldQuickStart.card(for: context) == nil)
        #expect(WorldQuickStart.glyph(for: context) == nil)
    }

    /// End ride's words, frozen identifier, car icon, and the car's glyph slides no word out beside the button.
    @Test func endRidesWordsAndIdentifier() {
        #expect(WorldQuickStartCopy.title(.endRide) == "End ride")
        #expect(WorldQuickStartCopy.detail(.endRide) == "Ends this drive on the map now")
        #expect(WorldQuickStartCopy.heading(.driving(nil)) == "On the road")
        #expect(WorldQuickStartOptionRow.identifier(for: .endRide) == "endRide")
        #expect(WorldQuickStartOptionRow.sprite(for: .endRide) == WorldDriveSprites.car)
        #expect(WorldQuickStartButton.sprite(for: .car) == WorldDriveSprites.car)
        #expect(WorldQuickStartLabel.label(for: .car) == nil)
    }

    /// The car icon is one white colour in even rows, like the dumbbell beside it.
    @Test func theCarIconIsOneWhiteColour() {
        let car = WorldDriveSprites.car
        #expect(car.palette == ["w": 0xFFFFFF])
        #expect(Set(car.rows.map(\.count)) == [car.width])
    }

    // MARK: Train, bus or boat?

    /// One row opens the three (the owner's pick): "What are you on?" with Train, Bus and Boat, the one already said
    /// ticked as chosen.
    @Test func theRideKindRowOpensTheThree() throws {
        var context = Self.driving()
        context.picksRideKind = true
        let card = try #require(WorldQuickStart.card(for: context))
        #expect(card.heading == .rideKind && card.note == nil)
        #expect(card.options == [.rideIs(.train, chosen: false), .rideIs(.bus, chosen: false), .rideIs(.boat, chosen: false)])
        context.rideLabel = .bus
        #expect(try #require(WorldQuickStart.card(for: context)).options[1] == .rideIs(.bus, chosen: true))
    }

    /// Once said, the card reads "On a train", its row "On a train · Tap to change", and the button shows the train.
    @Test func aSaidRideNamesTheCardAndTheButton() throws {
        var context = Self.driving()
        context.rideLabel = .train
        let card = try #require(WorldQuickStart.card(for: context))
        #expect(card.heading == .driving(.train) && card.options.prefix(2) == [.endRide, .rideKind(.train)])
        #expect(WorldQuickStart.glyph(for: context) == .transit(.train))
        #expect(WorldQuickStartCopy.heading(card.heading) == "On a train")
        #expect(WorldQuickStartCopy.title(.rideKind(.train)) == "On a train")
        #expect(WorldQuickStartCopy.detail(.rideKind(.train)) == "Tap to change")
        #expect(WorldQuickStartButton.sprite(for: .transit(.train)) == WorldDriveSprites.train)
        #expect(WorldQuickStartLabel.label(for: .transit(.train)) == nil)
    }

    /// The words of the row, the three and the plate.
    @Test func theRideKindWords() {
        #expect(WorldQuickStartCopy.title(.rideKind(nil)) == "Train, bus or boat?")
        #expect(WorldQuickStartCopy.detail(.rideKind(nil)) == "Not driving? Say what you're on")
        #expect(WorldQuickStartCopy.heading(.rideKind) == "What are you on?")
        #expect(WornRideLabel.allCases.map { WorldQuickStartCopy.title(.rideIs($0, chosen: false)) } == ["Train", "Bus", "Boat"])
        #expect(WornRideLabel.allCases.map { WorldQuickStartCopy.detail(.rideIs($0, chosen: false)) }
                == ["Drawn as a rail line", "Kept as a road, never as your car", "Drawn as a ferry line"])
        #expect(WorldQuickStartCopy.detail(.rideIs(.boat, chosen: true)) == "Chosen · tap again for a car")
        #expect(WornRideLabel.allCases.map { String(localized: WorldDriveCopy.onA($0)) } == ["On a train", "On a bus", "On a boat"])
        #expect(WorldQuickStartOptionRow.identifier(for: .rideKind(.bus)) == "rideKind")
        #expect(WorldQuickStartOptionRow.identifier(for: .rideIs(.boat, chosen: true)) == "rideIs.boat")
    }

    /// Every drive icon is one white colour in even rows.
    @Test func theDriveIconsAreOneWhiteColour() {
        for sprite in [WorldDriveSprites.car] + WornRideLabel.allCases.map(WorldDriveSprites.sprite(for:)) {
            #expect(sprite.palette == ["w": 0xFFFFFF])
            #expect(Set(sprite.rows.map(\.count)) == [sprite.width])
        }
    }

    /// A drive said to be a bus takes back what it counted towards a car: a device first seen on it is no longer asked
    /// about, and one seen on earlier drives counts one drive fewer.
    @Test func aSaidRideTeachesNothingAboutTheCar() {
        let start = Stream.start
        let speaker = WorldAudioDevice(tag: "speaker", name: "Speaker", kind: .bluetooth)
        let stereo = WorldAudioDevice(tag: "stereo", name: "Camry", kind: .bluetooth)
        var book = WorldCarBook()
        book.sawDuringDrive(speaker, driveStart: start)
        #expect(book.question?.tag == "speaker")
        book.notADrive(driveStart: start)
        #expect(book.sightings["speaker"] == nil && book.question == nil)
        var other = WorldCarBook()
        other.sawDuringDrive(stereo, driveStart: start.addingTimeInterval(-86_400))
        other.sawDuringDrive(stereo, driveStart: start)
        #expect(other.sightings["stereo"]?.drives == 2)
        other.notADrive(driveStart: start)
        #expect(other.sightings["stereo"]?.drives == 1)
        other.sawDuringDrive(stereo, driveStart: start)
        #expect(other.sightings["stereo"]?.drives == 2, "said back to a car, the drive counts again")
    }

    // MARK: Planes while riding

    /// A tap on a live plane opens its card riding along too (owner, 2026-11-30); a worn way's sheet still waits until
    /// the person is on foot.
    @Test func planesOpenWhileRidingAndWaysWait() {
        #expect(WorldMapTapRule.opensPlanes(isRiding: true) && WorldMapTapRule.opensPlanes(isRiding: false))
        #expect(!WorldMapTapRule.opensWays(isRiding: true) && WorldMapTapRule.opensWays(isRiding: false))
    }

    // MARK: End ride

    /// End ride ends the drive at once, even mid-motorway, and says why (no cool-down, no quick resume). With no hold
    /// (the owner's pick), a car still moving starts a new drive after the usual hold.
    @Test func endRideEndsTheDriveNowWithNoHold() {
        var stream = Stream()
        var second = 0.0, east = 0.0
        for _ in 0..<12 {
            second += 5
            east += 75
            stream.read(east, second, speed: 15)
        }
        #expect(stream.watch.isDriving)
        stream.events += stream.watch.endByHand(at: Stream.start.addingTimeInterval(second + 1))
        #expect(!stream.watch.isDriving && stream.watch.lastDriveEnd == .byHand && stream.drivesEnded == 1)
        #expect(!WorldLocationSource.coolsDown(after: .byHand))
        for _ in 0..<12 {
            second += 5
            east += 75
            stream.read(east, second, speed: 15)
        }
        #expect(stream.watch.isDriving && stream.drivesStarted == 2, "\(stream.events)")
    }

    /// On foot End ride changes nothing.
    @Test func endRideOnFootDoesNothing() {
        var watch = WorldRideWatch()
        #expect(watch.endByHand(at: Stream.start).isEmpty)
        #expect(watch.lastDriveEnd == nil)
    }
}
