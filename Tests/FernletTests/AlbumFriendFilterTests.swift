import Foundation
import Testing
import FernletDomainModel
import FernletSocial
@testable import Fernlet

/// The Album's friend bubbles and month signs (game feel item 14, approved by the owner on 2026-12-02): a friend's
/// bubble keeps every hangout that friend was at, whole ("i prefer the hangouts they were at over who took the
/// photos"), the row never shows this phone, the order is newest hangout first, and the tiles fall into one run per
/// month with "Tonight" leading this month.
@MainActor
struct AlbumFriendFilterTests {

    // MARK: Fixtures

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }

    private static let me = "fp-me"
    private static let sam = "fp-sam"
    private static let ana = "fp-ana"

    private static func at(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    private static func photo(_ sender: String?, _ name: String, _ date: Date,
                              session: FriendPhotoSessionMetadata? = nil) -> FriendPhotoPayload {
        FriendPhotoPayload(imageData: Data(), addedAt: date, senderName: name, senderFingerprint: sender, session: session)
    }

    private static func post(_ photos: [FriendPhotoPayload], cover: Int = 0, startedAt: Date? = nil,
                             people: [(String, String)] = []) -> FriendPhotoWallPost {
        let participants = people.map { FriendPhotoSessionParticipant(fingerprint: $0.0, displayName: $0.1) }
        let session = startedAt.map {
            FriendPhotoSessionMetadata(id: UUID(), meshID: nil, meshName: "Picnic", startedAt: $0, participants: participants)
        }
        return FriendPhotoWallPost(id: UUID(), session: session, photos: photos, coverPhoto: photos[cover])
    }

    // MARK: Who gets a bubble

    @Test func rowHoldsEveryoneAtAHangoutButThisPhone() {
        let posts = [
            // Ana was there and took nothing; Sam took both photos; this phone is on the list too.
            Self.post([Self.photo(Self.sam, "Sam", Self.at(2026, 11, 3)), Self.photo(Self.sam, "Sam", Self.at(2026, 11, 3))],
                      startedAt: Self.at(2026, 11, 3), people: [(Self.me, "Me"), (Self.sam, "Sam Reyes"), (Self.ana, "Ana")]),
            Self.post([Self.photo(Self.sam, "Sammy", Self.at(2026, 12, 1))], startedAt: Self.at(2026, 12, 1),
                      people: [(Self.me, "Me"), (Self.sam, "Sammy")]),
        ]
        let friends = AlbumFriendFilter.friends(in: posts, excluding: Self.me)
        #expect(friends.map(\.fingerprint) == [Self.sam, Self.ana])
        #expect(friends.first?.photoCount == 3)
        #expect(friends.first?.rawName == "Sammy")
        #expect(friends.first?.latest == Self.at(2026, 12, 1))
        #expect(friends.last?.photoCount == 2)
    }

    @Test func aPostWithNoRecordedSessionCountsItsSenders() {
        let old = Self.post([Self.photo(Self.sam, "Sam", Self.at(2026, 9, 1)), Self.photo(nil, "Old", Self.at(2026, 9, 1))])
        let people = AlbumFriendFilter.people(in: old)
        #expect(people.map(\.fingerprint) == [Self.sam])
    }

    @Test func rowTiesGoAToZThenByFingerprint() {
        let day = Self.at(2026, 11, 3)
        let posts = [Self.post([Self.photo(Self.me, "Me", day)], startedAt: day,
                               people: [("fp-z", "Zoe"), ("fp-b", "Ben"), ("fp-a", "Ben")])]
        #expect(AlbumFriendFilter.friends(in: posts, excluding: Self.me).map(\.fingerprint) == ["fp-a", "fp-b", "fp-z"])
    }

    // MARK: What a bubble keeps

    @Test func friendBubbleKeepsEveryHangoutTheyWereAtWhole() {
        let picnic = Self.post([Self.photo(Self.ana, "Ana", Self.at(2026, 11, 3)), Self.photo(Self.me, "Me", Self.at(2026, 11, 3))],
                               startedAt: Self.at(2026, 11, 3), people: [(Self.me, "Me"), (Self.sam, "Sam"), (Self.ana, "Ana")])
        let anaOnly = Self.post([Self.photo(Self.ana, "Ana", Self.at(2026, 10, 1))], startedAt: Self.at(2026, 10, 1),
                                people: [(Self.me, "Me"), (Self.ana, "Ana")])

        let kept = AlbumFriendFilter.posts([picnic, anaOnly], for: .friend(Self.sam))
        // Sam took none of the picnic's photos but was there: the whole hangout shows, cover and all.
        #expect(kept.map(\.id) == [picnic.id])
        #expect(kept.first?.photos.count == 2)
        #expect(kept.first?.coverPhoto.id == picnic.coverPhoto.id)
        #expect(AlbumFriendFilter.posts([picnic, anaOnly], for: .friend(Self.ana)).map(\.id) == [picnic.id, anaOnly.id])
    }

    @Test func allKeepsEveryPostAndJustYouKeepsNone() {
        let posts = [Self.post([Self.photo(Self.sam, "Sam", Self.at(2026, 11, 3))])]
        #expect(AlbumFriendFilter.posts(posts, for: .all).map(\.id) == posts.map(\.id))
        #expect(AlbumFriendFilter.posts(posts, for: .justYou).isEmpty)
        #expect(AlbumFilter.all.showsHeldTile && AlbumFilter.justYou.showsOwnSets)
        #expect(!AlbumFilter.friend(Self.sam).showsHeldTile && !AlbumFilter.friend(Self.sam).showsOwnSets)
    }

    @Test func aBubbleWhoseFriendOrPhotosHaveGoneFallsBackToAll() {
        let sam = AlbumFriend(fingerprint: Self.sam, rawName: "Sam", latest: Self.at(2026, 11, 3), photoCount: 1)
        #expect(AlbumFriendFilter.effective(.friend(Self.sam), friends: [sam], hasOwnPhotos: false) == .friend(Self.sam))
        #expect(AlbumFriendFilter.effective(.friend(Self.ana), friends: [sam], hasOwnPhotos: true) == .all)
        #expect(AlbumFriendFilter.effective(.justYou, friends: [sam], hasOwnPhotos: false) == .all)
        #expect(AlbumFriendFilter.effective(.justYou, friends: [], hasOwnPhotos: true) == .justYou)
    }

    // MARK: Month signs

    @Test func tilesFallIntoOneRunPerMonthNewestFirst() {
        let entries: [FriendsAlbumEntry<FriendPhotoWallPost>] = [
            .post(Self.post([Self.photo(Self.sam, "Sam", Self.at(2026, 11, 30))], startedAt: Self.at(2026, 11, 28))),
            .post(Self.post([Self.photo(Self.sam, "Sam", Self.at(2026, 11, 2))])),
            .post(Self.post([Self.photo(Self.ana, "Ana", Self.at(2026, 8, 9))])),
        ]
        let months = AlbumFriendFilter.months(entries, date: { AlbumFriendFilter.date(of: $0) }, heldTileAt: nil, calendar: Self.calendar)
        #expect(months.map(\.id) == ["2026-11", "2026-08"])
        #expect(months.map(\.entries.count) == [2, 1])
        #expect(months.allSatisfy { !$0.leadsWithHeldTile })
    }

    @Test func tonightLeadsThisMonthOrGetsItsOwnOnTop() {
        let november: [FriendsAlbumEntry<FriendPhotoWallPost>] = [.post(Self.post([Self.photo(Self.sam, "Sam", Self.at(2026, 11, 2))]))]
        let same = AlbumFriendFilter.months(november, date: { AlbumFriendFilter.date(of: $0) }, heldTileAt: Self.at(2026, 11, 20),
                                            calendar: Self.calendar)
        #expect(same.map(\.id) == ["2026-11"])
        #expect(same.first?.leadsWithHeldTile == true)

        let later = AlbumFriendFilter.months(november, date: { AlbumFriendFilter.date(of: $0) }, heldTileAt: Self.at(2026, 12, 2),
                                             calendar: Self.calendar)
        #expect(later.map(\.id) == ["2026-12", "2026-11"])
        #expect(later.first?.entries.isEmpty == true)
        #expect(later.first?.leadsWithHeldTile == true)

        let nothingElse = AlbumFriendFilter.months([FriendsAlbumEntry<FriendPhotoWallPost>](), date: { AlbumFriendFilter.date(of: $0) },
                                                   heldTileAt: Self.at(2026, 12, 2), calendar: Self.calendar)
        #expect(nothingElse.map(\.id) == ["2026-12"])
    }

    @Test func signNamesTheMonthAloneThisYearAndAddsTheYearBefore() {
        let english = Locale(identifier: "en_US")
        let now = Self.at(2026, 12, 2)
        #expect(AlbumFriendFilter.monthTitle(Self.at(2026, 12, 1), now: now, calendar: Self.calendar, locale: english) == "December")
        #expect(AlbumFriendFilter.monthTitle(Self.at(2025, 10, 1), now: now, calendar: Self.calendar, locale: english) == "October 2025")
        let spanish = AlbumFriendFilter.monthTitle(Self.at(2026, 10, 1), now: now, calendar: Self.calendar, locale: Locale(identifier: "es_ES"))
        #expect(spanish == "octubre")
    }
}
