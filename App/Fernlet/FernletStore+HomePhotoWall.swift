import FernletDomainModel
import FernletSocial
import Foundation
import PrivateMediaStore
import ProximityKit

// MARK: - PhotowallCandidate

/// One photo Home's photo wall may show: a friend's from a hangout, one of this person's own "Just you"
/// photos once it shows, or one from a road trip (owner, 2026-12-11: the wall shows those too, so someone
/// whose only set is their own is not left with four empty prints).
struct PhotowallCandidate: Identifiable, Equatable {
    /// Where the photo is kept, which says where its thumbnail is read and what opens it.
    enum Source: Equatable {
        case friend
        case justYou
        case roadTrip
    }

    let id: UUID
    let source: Source
    let takenAt: Date
    let isFavorite: Bool
}

// MARK: - Home's photo wall

/// The store's half of Home's four prints: what they may show, and filling the empty ones.
///
/// **Decoy:** a duress decoy is offered friends' photos only, as before, and a print already chosen from
/// this person's own photos draws empty while the decoy is up (``homePrint(at:)``).
extension FernletStore {

    /// How many prints the wall has.
    static let homePrintCount = 4

    /// Every photo the wall may show now. A "Just you" photo waits for its night, as in the Album, and a
    /// road trip photo hidden from the map stays off Home too.
    func photowallCandidates(now: Date = .now) -> [PhotowallCandidate] {
        let favorites = meshFeatures.photos.allFavoritePhotoIDs
        let friends = meshFeatures.photos.meshPhotos.map {
            PhotowallCandidate(id: $0.id, source: .friend, takenAt: $0.addedAt, isFavorite: favorites.contains($0.id))
        }
        guard !duressSessionActive else { return friends }
        let own = soloPhotos(visibleAt: now).map {
            PhotowallCandidate(id: $0.id, source: .justYou, takenAt: $0.takenAt, isFavorite: $0.isFavorite == true)
        }
        let trips = (roadTripPhotos.index()?.photos ?? []).filter { $0.isHidden != true }.map {
            PhotowallCandidate(id: $0.id, source: .roadTrip, takenAt: $0.takenAt, isFavorite: $0.isFavorite == true)
        }
        return friends + own + trips
    }

    /// Empties each print whose photo is gone (deleted, reported or hidden since), then gives each empty print
    /// one that is not on the wall yet and leaves the others as they are: the first photos show as soon as they
    /// arrive, and a deleted one goes, not at the next launch. Nothing before the launch built the wall. Call it
    /// only while protected data can be read: a locked read finds no photos at all.
    func fillEmptyHomePrints(now: Date = .now) {
        guard !photowallSeeds.isEmpty else { return }
        let candidates = photowallCandidates(now: now)
        // A decoy is not offered this person's own photos, so it must not read them as gone.
        let kept = PhotowallSeed.emptying(photowallSeeds) { photo in
            (duressSessionActive && photo.source != .friend) || candidates.contains { $0.id == photo.id }
        }
        if kept.map(\.photoID) != photowallSeeds.map(\.photoID) { photowallSeeds = kept }
        let shown = photowallSeeds.compactMap(\.photoID)
        guard shown.count < photowallSeeds.count else { return }
        let fresh = candidates.filter { !shown.contains($0.id) }
        guard !fresh.isEmpty else { return }
        let picked = PhotowallPhotoSelector().selectPhotos(
            from: fresh, count: photowallSeeds.count - shown.count,
            context: photowallContext(favorites: fresh, now: now), keeping: shown)
        photowallSeeds = PhotowallSeed.filling(photowallSeeds, with: picked)
    }

    /// What the wall's ranking weighs.
    func photowallContext(favorites candidates: [PhotowallCandidate], now: Date = .now) -> PhotowallSelectionContext {
        PhotowallSelectionContext(
            selectedAt: now,
            derivedSignals: derivedSignals,
            recentActivityNames: day.workouts.map(\.name),
            favoriteIDs: Set(candidates.filter(\.isFavorite).map(\.id))
        )
    }

    /// Adds the open iPhone Duo's two extra prints, empty, after the iPhone's four (`duo-home`), then fills them. An
    /// ordinary iPhone never asks, so its four prints and how they are picked stay as they are.
    func makeRoomForDuoPrints(now: Date = .now) {
        let missing = WorldPhotoPrints.wallLayout.count - photowallSeeds.count
        guard !photowallSeeds.isEmpty, missing > 0 else { return }
        photowallSeeds += (0..<missing).map { PhotowallSeed(caption: "", rotation: 0, colorIndex: $0 % 4) }
        fillEmptyHomePrints(now: now)
    }

    /// Print `index`'s photo, or nil for an empty print (one of this person's own while a decoy is up).
    func homePrint(at index: Int) -> PhotowallCandidate? {
        guard photowallSeeds.indices.contains(index), let photo = photowallSeeds[index].photo else { return nil }
        return duressSessionActive && photo.source != .friend ? nil : photo
    }

    /// The thumbnail of a print that is not a friend's photo; nil in a decoy, or when it can't be read.
    func ownPrintThumbnail(for photo: PhotowallCandidate) -> Data? {
        guard !duressSessionActive else { return nil }
        switch photo.source {
        case .friend:
            return nil
        case .justYou:
            // The roll hands out bytes only for what its last read showed, so a fresh roll is read first.
            return soloPhotos().contains { $0.id == photo.id } ? soloCameraRoll().thumbnailData(for: photo.id) : nil
        case .roadTrip:
            return roadTripPhotoThumbnail(photo.id)
        }
    }
}
