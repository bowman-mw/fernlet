import Foundation
import Testing
import FernletDomainModel
import FernletSocial
@testable import Fernlet

/// The Album's friend bubbles and month signs (game feel item 14, approved by the owner on 2026-12-02): a friend's
/// bubble keeps the photos that friend TOOK ("we can filter by who took the photo"), the row never shows this phone,
/// the order is newest photo first, and the tiles fall into one run per month with "Tonight" leading this month.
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

    private static func post(_ photos: [FriendPhotoPayload], cover: Int = 0, startedAt: Date? = nil) -> FriendPhotoWallPost {
        let session = startedAt.map {
            FriendPhotoSessionMetadata(id: UUID(), meshID: nil, meshName: "Picnic", startedAt: $0, participants: [])
        }
        return FriendPhotoWallPost(id: UUID(), session: session, photos: photos, coverPhoto: photos[cover])
    }

    // MARK: Who gets a bubble

    @Test func rowHoldsEveryoneWhoTookAPhotoButThisPhone() {
        let posts = [
            Self.post([Self.photo(Self.sam, "Sam Reyes", Self.at(2026, 11, 3)), Self.photo(Self.me, "Me", Self.at(2026, 11, 3)),
                       Self.photo(nil, "Old", Self.at(2026, 11, 3))]),
            Self.post([Self.photo(Self.ana, "Ana", Self.at(2026, 10, 1)), Self.photo(Self.sam, "Sammy", Self.at(2026, 12, 1))]),
        ]
        let friends = AlbumFriendFilter.friends(in: posts, excluding: Self.me)
        #expect(friends.map(\.fingerprint) == [Self.sam, Self.ana])
        #expect(friends.first?.photoCount == 2)
        #expect(friends.first?.rawName == "Sammy")
        #expect(friends.first?.latest == Self.at(2026, 12, 1))
    }

    @Test func rowTiesGoAToZThenByFingerprint() {
        let day = Self.at(2026, 11, 3)
        let posts = [Self.post([Self.photo("fp-z", "Zoe", day), Self.photo("fp-b", "Ben", day), Self.photo("fp-a", "Ben", day)])]
        #expect(AlbumFriendFilter.friends(in: posts, excluding: Self.me).map(\.fingerprint) == ["fp-a", "fp-b", "fp-z"])
    }

    // MARK: What a bubble keeps

    @Test func friendBubbleKeepsOnlyThePhotosTheyTook() throws {
        let samFirst = Self.photo(Self.sam, "Sam", Self.at(2026, 11, 3))
        let anaCover = Self.photo(Self.ana, "Ana", Self.at(2026, 11, 3))
        let samSecond = Self.photo(Self.sam, "Sam", Self.at(2026, 11, 4))
        let hangout = Self.post([anaCover, samFirst, samSecond], cover: 0)
        let anaOnly = Self.post([Self.photo(Self.ana, "Ana", Self.at(2026, 10, 1))])

        let kept = AlbumFriendFilter.posts([hangout, anaOnly], for: .friend(Self.sam))
        let only = try #require(kept.first)
        #expect(kept.count == 1)
        #expect(only.id == hangout.id)
        #expect(only.photos.map(\.id) == [samFirst.id, samSecond.id])
        // Ana's cover isn't Sam's, so the tile shows Sam's first photo.
        #expect(only.coverPhoto.id == samFirst.id)
    }

    @Test func friendBubbleKeepsTheCoverWhenItIsTheirs() throws {
        let samCover = Self.photo(Self.sam, "Sam", Self.at(2026, 11, 3))
        let hangout = Self.post([Self.photo(Self.ana, "Ana", Self.at(2026, 11, 3)), samCover], cover: 1)
        let kept = try #require(AlbumFriendFilter.posts([hangout], for: .friend(Self.sam)).first)
        #expect(kept.coverPhoto.id == samCover.id)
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
