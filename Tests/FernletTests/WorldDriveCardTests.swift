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

    /// End ride leads, then Friends nearby; the walk, the camera and the trip wait until the person is on foot. The
    /// button shows the car.
    @Test func theDriveCardLeadsWithEndRideThenFriends() throws {
        let card = try #require(WorldQuickStart.card(for: Self.driving()))
        #expect(card.heading == .driving && card.note == nil)
        #expect(card.options == [.endRide, .friendsNearby])
        #expect(WorldQuickStart.glyph(for: Self.driving()) == .car)
    }

    /// A friend nearby: Start a hangout and Start an activity, as on foot (a passenger isn't driving).
    @Test func aFriendNearbyOnADriveOffersTheHangout() throws {
        var context = Self.driving()
        context.nearbyFriends = ["Sam"]
        let card = try #require(WorldQuickStart.card(for: context))
        #expect(card.options == [.endRide, .startSession(friend: "Sam"), .startActivity])
    }

    /// Without friends (below the minimum age, Delete everything running) End ride stands alone; a decoy shows no
    /// card at all, as during a walk.
    @Test func withoutFriendsEndRideStandsAloneAndADecoyHasNoCard() throws {
        var context = Self.driving()
        context.canMeetFriends = false
        #expect(try #require(WorldQuickStart.card(for: context)).options == [.endRide])
        context.isDecoy = true
        #expect(WorldQuickStart.card(for: context) == nil)
        #expect(WorldQuickStart.glyph(for: context) == nil)
    }

    /// End ride's words, frozen identifier, car icon, and the car's glyph slides no word out beside the button.
    @Test func endRidesWordsAndIdentifier() {
        #expect(WorldQuickStartCopy.title(.endRide) == "End ride")
        #expect(WorldQuickStartCopy.detail(.endRide) == "Ends this drive on the map now")
        #expect(WorldQuickStartCopy.heading(.driving) == "On the road")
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
