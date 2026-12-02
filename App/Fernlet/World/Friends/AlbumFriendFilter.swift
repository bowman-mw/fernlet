import Foundation
import FernletDomainModel
import FernletSocial

/// Which photos the Album's grid shows (game feel item 14, approved by the owner on 2026-12-02): every tile, your
/// own, or the photos one friend took.
///
/// A friend's photos are the ones they TOOK, by the photo's verified sender (owner, 2026-12-02: "we can filter by who
/// took the photo, not whos in the photo"). Who is in a photo is never worked out.
nonisolated enum AlbumFilter: Hashable, Sendable {
    /// Every tile.
    case all
    /// Your own photos: the "Just you" sets, the road trips and the "Tonight" tile.
    case justYou
    /// The photos the friend with this fingerprint took.
    case friend(String)

    /// Whether the "Tonight" tile (solo photos still held) shows under this filter.
    var showsHeldTile: Bool {
        if case .friend = self { return false }
        return true
    }

    /// Whether the "Just you" sets and the road trips' sets show under this filter.
    var showsOwnSets: Bool { showsHeldTile }
}

/// One friend in the Album's bubble row: someone who took at least one photo in the Album, never you.
///
/// Worked out afresh from the photos the Album already holds each time the page draws; nothing here is stored.
nonisolated struct AlbumFriend: Identifiable, Equatable, Sendable {
    /// The friend's fingerprint: their identity, and how a photo's sender is matched.
    let fingerprint: String
    /// The name on their newest photo, as it came (untrusted wire text; the row resolves it before showing it).
    let rawName: String
    /// When their newest photo was added: their place in the row.
    let latest: Date
    /// How many of the Album's photos they took.
    let photoCount: Int

    var id: String { fingerprint }

    /// The same friend with one more photo counted; a newer photo also brings its name and date.
    func adding(_ photo: FriendPhotoPayload) -> AlbumFriend {
        let newer = photo.addedAt > latest
        return AlbumFriend(fingerprint: fingerprint, rawName: newer ? photo.senderName : rawName,
                           latest: newer ? photo.addedAt : latest, photoCount: photoCount + 1)
    }
}

/// One month's run of the Album's tiles, under its wooden sign (game feel item 14).
struct AlbumMonth<Post: Identifiable>: Identifiable where Post.ID == UUID {
    /// The month as `yyyy-MM`: stable across redraws.
    let id: String
    /// The first moment of the month, which the sign names.
    let start: Date
    /// The month's tiles, newest first.
    var entries: [FriendsAlbumEntry<Post>]
    /// Whether the "Tonight" tile leads this month (it belongs to the month it is now).
    var leadsWithHeldTile: Bool
}

/// The Album's friend bubbles and month signs as pure values (game feel item 14): who gets a bubble and in what
/// order, what a filter keeps, and how the tiles fall into months. Pure, so the tests pin it.
enum AlbumFriendFilter {
    /// Everyone who took a photo in `posts`, never `local` (this phone) and never a photo with no verified sender:
    /// newest photo first, ties by name and then fingerprint.
    static func friends(in posts: [FriendPhotoWallPost], excluding local: String) -> [AlbumFriend] {
        var found: [String: AlbumFriend] = [:]
        // R2: bounded by the Album's photos (the photo shelf's cap).
        for photo in posts.flatMap(\.photos) {
            guard let fingerprint = photo.senderFingerprint, !fingerprint.isEmpty, fingerprint != local else { continue }
            found[fingerprint] = found[fingerprint]?.adding(photo)
                ?? AlbumFriend(fingerprint: fingerprint, rawName: photo.senderName, latest: photo.addedAt, photoCount: 1)
        }
        return found.values.sorted(by: rowOrder)
    }

    /// The row's order: the newest photo first; then A to Z; then by fingerprint, so equal names keep one order.
    nonisolated static func rowOrder(_ lhs: AlbumFriend, _ rhs: AlbumFriend) -> Bool {
        if lhs.latest != rhs.latest { return lhs.latest > rhs.latest }
        let byName = lhs.rawName.localizedStandardCompare(rhs.rawName)
        if byName != .orderedSame { return byName == .orderedAscending }
        return lhs.fingerprint < rhs.fingerprint
    }

    /// The hangouts' posts a filter keeps: all of them, none of them ("Just you"), or each post cut to the photos one
    /// friend took, dropping a post they took none of.
    static func posts(_ posts: [FriendPhotoWallPost], for filter: AlbumFilter) -> [FriendPhotoWallPost] {
        switch filter {
        case .all: posts
        case .justYou: []
        case .friend(let fingerprint): posts.compactMap { post($0, takenBy: fingerprint) }
        }
    }

    /// `post` with only the photos `fingerprint` took, its cover kept when it is one of theirs and else their first;
    /// nil when they took none.
    static func post(_ post: FriendPhotoWallPost, takenBy fingerprint: String) -> FriendPhotoWallPost? {
        let theirs = post.photos.filter { $0.senderFingerprint == fingerprint }
        guard let first = theirs.first else { return nil }
        let cover = theirs.contains { $0.id == post.coverPhoto.id } ? post.coverPhoto : first
        return FriendPhotoWallPost(id: post.id, session: post.session, photos: theirs, coverPhoto: cover)
    }

    /// The filter actually applied: `filter`, or All when what it names has gone (the friend's photos were deleted,
    /// or there are no photos of your own any more).
    static func effective(_ filter: AlbumFilter, friends: [AlbumFriend], hasOwnPhotos: Bool) -> AlbumFilter {
        switch filter {
        case .all: .all
        case .justYou: hasOwnPhotos ? .justYou : .all
        case .friend(let fingerprint): friends.contains { $0.fingerprint == fingerprint } ? filter : .all
        }
    }

    /// When an Album tile happened, the date the grid already sorts by: a hangout's start (else its cover's), a
    /// "Just you" day's newest photo, a road trip's newest photo.
    static func date(of entry: FriendsAlbumEntry<FriendPhotoWallPost>) -> Date {
        switch entry {
        case .post(let post): post.session?.startedAt ?? post.coverPhoto.addedAt
        case .solo(let photoSet): photoSet.date
        case .roadTrip(let photoSet): photoSet.date
        }
    }

    /// `entries` (newest first) in runs of one month each, in the same order. With `heldTileAt`, the "Tonight" tile
    /// leads the month of that moment: the newest month when it is that one, else a month of its own on top.
    static func months<Post>(_ entries: [FriendsAlbumEntry<Post>], date: (FriendsAlbumEntry<Post>) -> Date,
                             heldTileAt: Date?, calendar: Calendar) -> [AlbumMonth<Post>] {
        var months: [AlbumMonth<Post>] = []
        // R2: bounded by the entries.
        for entry in entries {
            let start = monthStart(date(entry), calendar: calendar)
            let id = monthID(start, calendar: calendar)
            if months.last?.id == id {
                months[months.count - 1].entries.append(entry)
            } else {
                months.append(AlbumMonth(id: id, start: start, entries: [entry], leadsWithHeldTile: false))
            }
        }
        guard let heldTileAt else { return months }
        let start = monthStart(heldTileAt, calendar: calendar)
        let id = monthID(start, calendar: calendar)
        if months.first?.id == id {
            months[0].leadsWithHeldTile = true
        } else {
            months.insert(AlbumMonth(id: id, start: start, entries: [], leadsWithHeldTile: true), at: 0)
        }
        return months
    }

    /// The words on a month's sign: the month alone in the year it is now ("December"), with its year otherwise
    /// ("October 2025"), in the phone's own language.
    static func monthTitle(_ start: Date, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: now)
        let month = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide)
        return start.formatted(sameYear ? month : month.year())
    }

    /// The first moment of the month `date` falls in.
    private static func monthStart(_ date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    /// A month's stable id, `yyyy-MM`.
    private static func monthID(_ start: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: start)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
}
