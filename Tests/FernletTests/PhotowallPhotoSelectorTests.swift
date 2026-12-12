import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

@MainActor
struct PhotowallPhotoSelectorTests {
    @Test func nextLaunchPrefersPhotosNotShownOnPreviousLaunch() {
        let defaults = makeDefaults()
        let photos = (0..<8).map { index in
            FriendPhotoPayload(imageData: Data([UInt8(index)]), senderName: "Friend")
        }
        let selector = PhotowallPhotoSelector(
            defaults: defaults,
            historyKey: "previous",
            ranking: StablePhotowallPhotoRanking()
        )

        let first = selector.selectPhotoIDs(from: photos, count: 4, context: context)
        let second = selector.selectPhotoIDs(from: photos, count: 4, context: context)

        #expect(Set(first).isDisjoint(with: Set(second)))
    }

    @Test func rankingStrategyControlsSelectionOrder() {
        let defaults = makeDefaults()
        let photos = (0..<4).map { index in
            FriendPhotoPayload(imageData: Data([UInt8(index)]), senderName: "Friend")
        }
        let selector = PhotowallPhotoSelector(
            defaults: defaults,
            historyKey: "ranked",
            ranking: ReversePhotowallPhotoRanking()
        )

        let selected = selector.selectPhotoIDs(from: photos, count: 4, context: context)

        #expect(selected == photos.reversed().map(\.id))
    }

    /// One photo fills one print; the first photos to arrive later fill the empty ones and move nothing.
    @Test func emptyPrintsTakeNewPhotosAndFilledOnesStay() {
        let first = candidate(.justYou), later = [candidate(.friend), candidate(.roadTrip)]
        let empty = (0..<4).map { PhotowallSeed(caption: "", rotation: 0, colorIndex: $0, photo: nil) }
        let one = PhotowallSeed.filling(empty, with: [first])
        #expect(one.map(\.photoID) == [first.id, nil, nil, nil])
        let three = PhotowallSeed.filling(one, with: later)
        #expect(three.map(\.photoID) == [first.id, later[0].id, later[1].id, nil])
    }

    /// A photo deleted since leaves its print empty, for the next one to take; the others stay.
    @Test func aPrintWhosePhotoIsGoneIsEmptied() {
        let gone = candidate(.justYou), kept = candidate(.friend)
        let wall = PhotowallSeed.filling(
            (0..<3).map { PhotowallSeed(caption: "", rotation: 0, colorIndex: $0, photo: nil) }, with: [gone, kept])
        let emptied = PhotowallSeed.emptying(wall) { $0.id == kept.id }
        #expect(emptied.map(\.photoID) == [nil, kept.id, nil])
        #expect(emptied.map(\.id) == wall.map(\.id), "the prints themselves stay")
    }

    /// Filling a print remembers the whole wall, so the next launch rotates all of it.
    @Test func fillingRemembersWhatTheWallAlreadyShows() {
        let defaults = makeDefaults()
        let selector = PhotowallPhotoSelector(defaults: defaults, historyKey: "kept", ranking: StablePhotowallPhotoRanking())
        let shown = candidate(.friend), new = candidate(.justYou)
        _ = selector.selectPhotos(from: [new], count: 3, context: context, keeping: [shown.id])
        #expect(defaults.stringArray(forKey: "kept") == [shown.id.uuidString, new.id.uuidString])
    }

    private func candidate(_ source: PhotowallCandidate.Source) -> PhotowallCandidate {
        PhotowallCandidate(id: UUID(), source: source, takenAt: Date(timeIntervalSince1970: 0), isFavorite: false)
    }

    private var context: PhotowallSelectionContext {
        PhotowallSelectionContext(selectedAt: Date(timeIntervalSince1970: 0), derivedSignals: [], recentActivityNames: [])
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "PhotowallPhotoSelectorTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}

private struct StablePhotowallPhotoRanking: PhotowallPhotoRanking {
    func rankedCandidates<Photo: Identifiable>(
        from photos: [Photo],
        context: PhotowallSelectionContext
    ) -> [Photo] where Photo.ID == UUID {
        _ = context
        return photos
    }
}

private struct ReversePhotowallPhotoRanking: PhotowallPhotoRanking {
    func rankedCandidates<Photo: Identifiable>(
        from photos: [Photo],
        context: PhotowallSelectionContext
    ) -> [Photo] where Photo.ID == UUID {
        _ = context
        return photos.reversed()
    }
}
