import FernletConnections
import FernletDomainModel
import FernletLook
import FernletSocial
import FernletUI
import ProximityKit
import SwiftUI
import WorldMapStore

/// A marker on the map (design `b1-markers`, approved 2026-10-23; `ref-places-map`, approved 2026-10-25): a
/// place of the person's own, with a crisp name tag. Since the place buildings (draft 3, owner-approved
/// 2026-12-01) it stands as a little building of its kind (``building``, drawn as ``look``): a restaurant,
/// noodle bar, café, pizza place, bakery, bar or ice cream shop; a gym, boxing gym, yoga studio or pool; or a
/// workout space made from the home, apartment or hotel preset as that preset's sprite. The map widget draws
/// the same buildings (owner, 2026-12-01).
///
/// The markers the phone has data for: the person's **workout spaces**, at the pins set at their first
/// guided workout there (`SpacePinStore`), drawn as a dumbbell, and their **favourite places to eat** (three
/// meals or more logged there, "Remember places I eat out"), drawn as a bowl, in place of the approved star
/// and space pin, with no limit. Each uncovers the map about ``uncoverRadius`` around it (drawn, never
/// written into the fog). The person's own **solo photos** taken at one of them sit on its icon as a small
/// print, newest on top with a count; photos taken anywhere else keep their own marker
/// (``WorldPhotoMarkerView``, step 5c). Places friends shared and named trail starts wait for the data behind
/// them. Never friends' photos (a road trip's photos, friends' included, are their own prints with a car stamp,
/// `RoadTripPhotoMarkerView`, never on a kept place's icon).
nonisolated struct WorldMapMarker: Equatable, Identifiable, Sendable {
    /// How far around a kept place the map is uncovered, in metres ("not as much as a home or hotel").
    static let uncoverRadius = 300.0
    /// How near a photo must be to a kept place to sit on its icon, in metres.
    static let photoRadius = 75.0

    /// What the marker is.
    enum Kind: Equatable, Sendable {
        /// A workout space of the person's own.
        case space
        /// A favourite place to eat (Apple's reference, for its name), or one the person remembered (round 7).
        case eatingPlace(placeID: String)
        /// A gym the person remembered with "Remember this place" (round 7, `ref-tag-named`).
        case keptGym
    }

    let id: UUID
    let kind: Kind
    let name: String
    let point: GeoPoint
    /// The person's own photos taken here, when any have shown (newest first).
    var photos: WorldPhotoPlace? = nil
    /// The building it stands as (its seed refined by what's logged there); nil for the kind's fallback.
    var building: PlaceBuilding? = nil
    /// How it's drawn: its building in the colours its neighbours leave it, or a space's preset sprite; nil
    /// until dressed (``FernletStore/worldDressedMarkers(_:)``).
    var look: WorldMarkerLook? = nil
    /// How it would stand with none of the person's picks (the Customize sheet's Automatic).
    var automaticLook: WorldMarkerLook? = nil

    /// The space whose marker is nearest a precise `fix` within the pins' match radius (100 m), or nil.
    /// In memory, over markers already read: the blue button asks on every map update.
    @MainActor
    static func space(near fix: WorldFix?, in markers: [WorldMapMarker]) -> UUID? {
        guard let fix, fix.isPrecise else { return nil }
        return markers.filter { $0.kind == .space }
            .map { (id: $0.id, metres: $0.point.distance(to: fix.point)) }
            .filter { $0.metres <= SpacePinStore.matchRadius }
            .min { $0.metres < $1.metres }?.id
    }

    /// The space standing at the gym the person arrived at (owner, 2026-12-02): the one whose marker is nearest
    /// the gym within the pins' match radius (100 m), so a gym linked to a space shows that space's card from as
    /// far as the arrival offer reaches, not only within 100 m of the pin. Nil for a restaurant, no offer, or no
    /// space that near. In memory, over markers already read.
    @MainActor
    static func space(atArrival offer: WorldArrivalOffer?, in markers: [WorldMapMarker]) -> UUID? {
        guard let offer, offer.kind == .gym else { return nil }
        return markers.filter { $0.kind == .space }
            .map { (id: $0.id, metres: $0.point.distance(to: offer.point)) }
            .filter { $0.metres <= SpacePinStore.matchRadius }
            .min { $0.metres < $1.metres }?.id
    }
}

extension FernletStore {
    /// The person's pinned workout spaces as map markers, nearest to `fix` first (VoiceOver's order).
    /// None in a decoy, and none that cannot be read now.
    func worldSpaceMarkers(near fix: WorldFix?) -> [WorldMapMarker] {
        guard !duressSessionActive else { return [] }
        let pins: [UUID: GeoPoint]
        do {
            pins = try worldSpacePins.all()
        } catch {
            return []
        }
        let markers = settings.workoutLocations.compactMap { location -> WorldMapMarker? in
            guard let point = pins[location.id] else { return nil }
            // A space still named as the home, apartment or hotel preset stands as that preset's sprite (G5–G7).
            let template = LocationTemplate.all.first { $0.name == location.name }?.id
            let look = template.flatMap { WorldMarkerLook.spaceTemplates.contains($0) ? WorldMarkerLook.space(templateID: $0) : nil }
            return WorldMapMarker(id: location.id, kind: .space, name: location.displayedName, point: point,
                                  building: look == nil ? worldTrainingBuilding(seed: nil, at: location.id) : nil, look: look)
        }
        guard let here = fix?.point else { return markers }
        return markers.sorted { here.distance(to: $0.point) < here.distance(to: $1.point) }
    }

    /// Every kept place's marker (`ref-places-map`): the pinned workout spaces and the favourite places to
    /// eat, nearest to `fix` first, each with the solo photos taken there; and the photos taken anywhere
    /// else, on their own markers. None in a decoy.
    func worldPlaceMarkers(near fix: WorldFix?) -> (markers: [WorldMapMarker], loosePhotos: [WorldPhotoPlace]) {
        guard !duressSessionActive else { return ([], []) }
        let eating = worldPlaces.eatingPlaces.filter(\.isFavourite).map { place in
            WorldMapMarker(id: place.id, kind: .eatingPlace(placeID: place.placeID),
                           name: place.label ?? worldPlaces.eatingNames[place.id] ?? "", point: place.point,
                           building: place.standingBuilding)
        }
        let spaces = worldSpaceMarkers(near: nil)
        var markers = spaces + eating
        // L4 (owner-approved 2026-12-01): a remembered gym standing at one of the person's spaces folds into it.
        markers += worldKeptPlaceMarkers(besides: eating).filter { !$0.foldsIntoSpace(among: spaces) }
        // DEBUG scene `places` (`ref-places-map`): three kept places round the person, display only.
        if WorldPlacesTestScenes.scenes.contains("places") {
            markers += WorldPlacesTestScenes.markers(near: worldLocation.latest?.point ?? WorldPlacesTestScenes.laurelhurst)
        }
        markers = worldDressedMarkers(markers)
        var loose: [WorldPhotoPlace] = []
        for group in worldPhotoMarkers(near: nil) {
            guard let index = markers.indices.min(by: { markers[$0].point.distance(to: group.point) < markers[$1].point.distance(to: group.point) }),
                  markers[index].point.distance(to: group.point) <= WorldMapMarker.photoRadius else {
                loose.append(group)
                continue
            }
            let held = markers[index].photos?.photoIDs ?? []
            markers[index].photos = WorldPhotoPlace(id: markers[index].photos?.id ?? group.id, point: markers[index].point,
                                                    photoIDs: held + group.photoIDs)
        }
        guard let here = fix?.point else { return (markers, loose) }
        return (markers.sorted { here.distance(to: $0.point) < here.distance(to: $1.point) },
                loose.sorted { here.distance(to: $0.point) < here.distance(to: $1.point) })
    }

    /// The cells drawn uncovered around the homes, the hotel and the kept places (round 6): about 1 km round a
    /// home and 500 m round the hotel, in soft lumps seeded by the place's id (owner's pick D1, 2026-12-01:
    /// `LumpyClearing`), and a 300 m circle round a place to eat or train. Drawn only, never written into the fog.
    func worldUncoveredCells(markers: [WorldMapMarker]) -> Set<HexCell> {
        guard !duressSessionActive else { return [] }
        var cells = Set<HexCell>()
        for base in worldHomes.bases {
            cells.formUnion(MercatorHexGrid.lumpyDisc(around: base.point, radius: base.uncoverRadius, shape: LumpyClearing(id: base.id)))
        }
        for marker in markers { cells.formUnion(MercatorHexGrid.disc(around: marker.point, radius: WorldMapMarker.uncoverRadius)) }
        return cells
    }
}

/// One kept place on the map (`ref-places-map`, buildings from draft 3): its building, the photos taken
/// there on its board as a small print with a count when there are more than one, and its name tag
/// underneath, one button. Tapping it opens those photos when there are any, else its card; a long press
/// opens Customize straight away (owner's pick C2, 2026-12-01), as does VoiceOver's "Customize" action. Where
/// tags would overlap, the tag hides until the map is zoomed in enough for it (``WorldNameTagLayout``); its
/// space stays, so the building doesn't jump. VoiceOver: "Hoshi Noodle Bar, a noodle bar. 3 of your photos." /
/// "Full gym, a gym".
struct WorldMapMarkerView: View {
    let marker: WorldMapMarker
    /// A place to eat's name as Apple Maps gave it again (in memory), when the person hasn't named it.
    var resolvedName: String? = nil
    /// Whether its name tag has room to show.
    var showsTag = true
    let onOpen: () -> Void
    var onCustomize: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 4) {
            WorldPlaceBuildingView(marker: marker)
            if !name.isEmpty {
                WorldNameTag(name: name)
                    .opacity(showsTag ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: showsTag)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .onLongPressGesture(minimumDuration: 0.45) { onCustomize?() }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: WorldPlaceIconCopy.spoken(marker, name: name)))
        .accessibilityInputLabels(name.isEmpty ? [] : [Text(verbatim: name)])
        .accessibilityAction { onOpen() }
        .accessibilityAction(named: Text(WorldCustomizeCopy.open)) { onCustomize?() }
        .accessibilityIdentifier(marker.kind.isEatingPlace ? "world.marker.eating" : "world.marker.space")
    }

    /// The tag's name: the marker's own, else the one Apple Maps gave again.
    private var name: String {
        marker.name.isEmpty ? (resolvedName ?? "") : marker.name
    }
}

/// A photo print on a place's icon (newest on top), with a count badge when it holds more than one. Drawn,
/// never decoded from the photo itself (the map draws no one's picture on its tiles).
struct WorldMiniPrint: View {
    let count: Int

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Rectangle()
                .fill(WorldPalette.rgb(0xE2C08E))
                .frame(width: 20, height: 15)
                .padding(EdgeInsets(top: 3, leading: 3, bottom: 6, trailing: 3))
                .background(WorldPalette.rgb(0xFFFDF8))
                .rotationEffect(.degrees(6))
                .shadow(color: WorldPalette.ink.opacity(0.35), radius: 2, x: 0, y: 2)
            if count > 1 {
                Text(count, format: .number)
                    .font(Font.custom(FernletFontName.dmSansBold, size: 11, relativeTo: .caption2))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(WorldPalette.rgb(0x46683A), in: Capsule())
                    .overlay(Capsule().strokeBorder(WorldPalette.rgb(0xFFFDF8), lineWidth: 2))
                    .offset(x: 6, y: -6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// What VoiceOver says for a kept place's icon (`ref-places-map`).
nonisolated enum WorldPlaceIconCopy {
    /// "Hoshi Noodle Bar, a noodle bar. 3 of your photos." / "Full gym, a gym".
    static func spoken(_ marker: WorldMapMarker, name shown: String) -> String {
        let name = shown.isEmpty ? AddressedCopy.plain(unnamedPlace) : shown
        let place: String
        if case .space? = marker.look {
            place = kind(.gym, name: name)
        } else {
            place = kind(marker.building ?? marker.kind.fallbackBuilding, name: name)
        }
        guard let count = marker.photos?.photoIDs.count, count > 0 else { return place }
        let photos = String(localized: "worldMarker.yourPhotos", defaultValue: "\(count) of your photos.",
                            comment: "World Home, VoiceOver: after a place's name, how many of the person's own photos were taken there. Plural on the number (1 of your photos.)")
        return "\(place). \(photos)"
    }

    /// "Name, a café": a place's name and the kind of building it stands as (place buildings, 2026-12-01).
    static func kind(_ building: PlaceBuilding, name: String) -> String {
        switch building {
        case .restaurant: String(localized: "worldMarker.restaurant", defaultValue: "\(name), a restaurant",
                                 comment: "World Home, VoiceOver: a favourite place to eat on the map; its name")
        case .noodles: String(localized: "worldMarker.noodles", defaultValue: "\(name), a noodle bar",
                              comment: "World Home, VoiceOver: a place to eat drawn as a noodle bar on the map; its name")
        case .cafe: String(localized: "worldMarker.cafe", defaultValue: "\(name), a café",
                           comment: "World Home, VoiceOver: a place drawn as a café on the map; its name")
        case .pizza: String(localized: "worldMarker.pizza", defaultValue: "\(name), a pizza place",
                            comment: "World Home, VoiceOver: a place to eat drawn as a pizza place on the map; its name")
        case .bakery: String(localized: "worldMarker.bakery", defaultValue: "\(name), a bakery",
                             comment: "World Home, VoiceOver: a place drawn as a bakery on the map; its name")
        case .bar: String(localized: "worldMarker.bar", defaultValue: "\(name), a bar",
                          comment: "World Home, VoiceOver: a place drawn as a bar on the map; its name")
        case .iceCream: String(localized: "worldMarker.iceCream", defaultValue: "\(name), an ice cream shop",
                               comment: "World Home, VoiceOver: a place drawn as an ice cream shop on the map; its name")
        case .gym: String(localized: "worldMarker.gym", defaultValue: "\(name), a gym",
                          comment: "World Home, VoiceOver: a workout space's icon on the map; its name")
        case .boxing: String(localized: "worldMarker.boxing", defaultValue: "\(name), a boxing gym",
                             comment: "World Home, VoiceOver: a place to train drawn as a boxing gym on the map; its name")
        case .yoga: String(localized: "worldMarker.yoga", defaultValue: "\(name), a yoga studio",
                           comment: "World Home, VoiceOver: a place to train drawn as a yoga studio on the map; its name")
        case .pool: String(localized: "worldMarker.pool", defaultValue: "\(name), a pool",
                           comment: "World Home, VoiceOver: a place to train drawn as a swimming pool on the map; its name")
        }
    }

    /// A place to eat whose name can't be had (offline, and not named by the person).
    static let unnamedPlace = LocalizedStringResource("worldMarker.unnamedEating", defaultValue: "A place you eat",
                                                      comment: "World Home: a favourite place to eat whose name can't be shown (offline) and that the person hasn't named")
}

/// A crisp name tag on the map (the kit's tag: paper in a 3-pt ink frame, 15 pt bold).
struct WorldNameTag: View {
    let name: String

    var body: some View {
        Text(verbatim: name)
            .font(Font.custom(FernletFontName.dmSansBold, size: 15, relativeTo: .subheadline))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .foregroundStyle(WorldPalette.bark)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorldPalette.ink, lineWidth: 3))
    }
}

/// A friend nearby, beside the companion (design `b1-home-friend`, draft 2): their companion with their
/// first name only. It comes from the presence radio's "nearby" set and the hangout's links, which say who is in
/// radio range and nothing about where: so it is drawn beside your companion, never at a position,
/// with no distance, and it goes when they leave range, with no trail.
nonisolated struct WorldNearbyFriend: Equatable, Identifiable, Sendable {
    let id: String
    let firstName: String
}

extension FernletStore {
    /// Whether the hangout holds a link with this person now. Presence rests during a hangout, so this is what
    /// knows they are here.
    func isLinkedInHangout(fingerprint: String) -> Bool {
        meshNetworkManager.slots.contains { slot in
            slot.fingerprint.map { IdentityService.fingerprintsMatch($0, fingerprint) } ?? false
        }
    }

    /// Whether a heart to this person goes over the hangout's own link and arrives now: they are linked, take
    /// hearts, and can be addressed.
    func heartTravelsOverHangout(to fingerprint: String) -> Bool {
        let hearts = meshFeatures.hearts
        return hearts.hasLiveHeartSlot(forFingerprint: fingerprint) && hearts.canSendSessionHeart(toFingerprint: fingerprint)
    }

    /// Friends presence hears nearby, or the hangout is linked with, by first name (at most two; none in a decoy).
    var worldNearbyFriends: [WorldNearbyFriend] {
        guard !duressSessionActive, settings.allowNearbyPresence else { return [] }
        let presence = presenceManager
        return trustedProximityPeers
            .filter { presence.isReachable(fingerprint: $0.fingerprint) || isLinkedInHangout(fingerprint: $0.fingerprint) }
            .prefix(Self.worldNearbyFriendLimit)
            .map { WorldNearbyFriend(id: $0.fingerprint,
                                     firstName: PeerNameDisplay.firstName($0.displayName, fingerprint: $0.fingerprint,
                                                                          placeholder: .met, in: .fernlet)) }
    }

    /// The most friends drawn beside the companion.
    static let worldNearbyFriendLimit = 2
}

/// A nearby friend's companion and name tag. VoiceOver: "Sam, nearby."
struct WorldNearbyFriendView: View {
    let friend: WorldNearbyFriend

    var body: some View {
        VStack(spacing: 4) {
            WorldCompanionSprite(state: .thriving,
                                 look: WorldCompanionLook(appearance: .standard, state: .thriving, asleep: false),
                                 isActive: false)
            WorldNameTag(name: friend.firstName)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.spoken(friend)))
        .accessibilityInputLabels([Text(verbatim: friend.firstName)])
        .accessibilityIdentifier("world.friend")
    }

    /// What VoiceOver says: "Sam, nearby."
    static func spoken(_ friend: WorldNearbyFriend) -> String {
        String(localized: "worldFriend.nearby", defaultValue: "\(friend.firstName), nearby",
               comment: "World Home, VoiceOver: a friend's companion beside yours; their first name")
    }
}
