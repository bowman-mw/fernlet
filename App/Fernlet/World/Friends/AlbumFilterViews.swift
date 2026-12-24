import FernletConnections
import FernletDomainModel
import FernletLook
import FernletSocial
import ProximityKit
import FernletUI
import SwiftUI

/// One bubble's person in the Album's row, ready to draw: their first name, their photo count, and their companion
/// when their phone shared its look (else nil, drawn as the plain companion).
struct AlbumBubbleFriend: Identifiable, Equatable {
    /// The friend's fingerprint (``AlbumFriend/fingerprint``).
    let fingerprint: String
    /// Their first name, already resolved for display (never a fingerprint).
    let name: String
    /// How many of the Album's photos come from hangouts they were at.
    let photoCount: Int
    /// Their companion as their phone last shared it ("Share your vibe", kept 30 days); nil when none is known.
    let look: WorldCompanionLook?

    var id: String { fingerprint }

    /// A friend's companion when no look is known: the same shape, undressed, in paper colours.
    static let plainLook = WorldCompanionLook(body: 0xE6DCC6, topper: .none)

    /// The row's people for `friends`, read from what the phone already holds: a kept friend's own name before the
    /// photo's, and the look `FriendStateCache` kept. A decoy shows no looks, as a phone with Share your vibe off.
    @MainActor
    static func resolve(_ friends: [AlbumFriend], store: FernletStore) -> [AlbumBubbleFriend] {
        let kept = store.trustedProximityPeers.filter { $0.revokedAt == nil && $0.blockedAt == nil }
        return friends.map { friend in
            let keptName = kept.first { $0.fingerprint == friend.fingerprint }?.displayName
            let name = PeerNameDisplay.firstName(keptName ?? friend.rawName, fingerprint: friend.fingerprint,
                                                 placeholder: .met, in: .fernlet)
            let appearance = store.duressSessionActive ? nil : store.cachedFriendState(fingerprint: friend.fingerprint)?.appearance
            let look = appearance.map { WorldCompanionLook(appearance: $0, state: .thriving, asleep: false) }
            return AlbumBubbleFriend(fingerprint: friend.fingerprint, name: name, photoCount: friend.photoCount, look: look)
        }
    }
}

/// The row of round bubbles under the Album's search field (game feel item 14): All, Just you (when there are photos
/// of your own), then each friend who was at a hangout here. Tapping one filters the grid; tapping the picked one again
/// goes back to All. The row scrolls sideways and scrolls away with the page.
struct AlbumBubbleRow: View {
    let friends: [AlbumBubbleFriend]
    /// Whether the "Just you" bubble shows: only when you have photos of your own.
    let showsJustYou: Bool
    /// Your companion at a moment, for the "Just you" bubble: drawn as on the map, never as a friend's look.
    let ownCompanion: (Date) -> WorldCompanionNow
    @Binding var selection: AlbumFilter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The first bubble's name. Its own key, not the shared "All": in Spanish the photos take "Todas" while
    /// the Recipe book's filter, which owns the bare key, takes "Todo".
    private static let allName = LocalizedStringResource("album.bubble.all", defaultValue: "All",
                                                         comment: "Album: the first filter bubble, showing every photo")

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                AlbumBubble(isSelected: selection == .all, action: { pick(.all) }) { _ in
                    WorldSpriteView(sprite: WorldSprites.photo, scale: 3)
                } name: {
                    Text(Self.allName)
                }
                .accessibilityLabel(Text("All photos", comment: "Album: VoiceOver name of the All filter bubble"))
                .accessibilityInputLabels([Text(Self.allName)])
                .accessibilityIdentifier("album.bubble.all")
                if showsJustYou { justYouBubble }
                ForEach(friends) { friendBubble($0) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .accessibilityIdentifier("album.bubbles")
    }

    /// Your own photos: your companion as you dressed it.
    private var justYouBubble: some View {
        AlbumBubble(isSelected: selection == .justYou, action: { pick(.justYou) }) { diameter in
            // Each minute, for the night; the day's changes redraw it by themselves.
            TimelineView(.everyMinute) { timeline in
                WorldCompanionSprite(now: ownCompanion(timeline.date), isActive: false, pixelScale: diameter / 30)
            }
        } name: {
            Text("Just you")
        }
        .accessibilityLabel(Text("Just you"))
        .accessibilityInputLabels([Text("Just you")])
        .accessibilityIdentifier("album.bubble.justYou")
    }

    /// One friend: their companion (or the plain one) and their first name.
    private func friendBubble(_ friend: AlbumBubbleFriend) -> some View {
        let filter = AlbumFilter.friend(friend.fingerprint)
        return AlbumBubble(isSelected: selection == filter, action: { pick(filter) }) { diameter in
            WorldCompanionSprite(state: .thriving, look: friend.look ?? AlbumBubbleFriend.plainLook, isActive: false,
                                 pixelScale: diameter / 30)
        } name: {
            Text(verbatim: friend.name)
        }
        .accessibilityLabel(Text("\(friend.name), \(friend.photoCount) photos",
                                 comment: "Album: VoiceOver name of a friend's filter bubble: their first name, then how many of the Album's photos are from hangouts they were at"))
        .accessibilityInputLabels([Text(verbatim: friend.name)])
        .accessibilityIdentifier("album.bubble.friend")
    }

    /// Picks `filter`, or All when it is the one already picked; the grid swaps with a short fade (at once under
    /// Reduce Motion), and the selection tick plays through the feedback switchboard.
    private func pick(_ filter: AlbumFilter) {
        let next: AlbumFilter = selection == filter ? .all : filter
        guard next != selection else { return }
        FernletFeedback.system.play(.tick)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { selection = next }
    }
}

/// One round bubble: a paper circle in a 2-pt ink frame on a solid drop, the picture inside, the name under it in one
/// line; picked, a ring in the accent colour and the name in bold. Grows with Dynamic Type from 56 pt up to 76 pt.
struct AlbumBubble<Picture: View, Name: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let picture: (CGFloat) -> Picture
    @ViewBuilder let name: () -> Name
    @ScaledMetric(relativeTo: .footnote) private var scaledDiameter: CGFloat = 56

    /// A bubble that runs `action` when tapped, with `picture` drawn for the circle's diameter and `name` under it.
    init(isSelected: Bool, action: @escaping () -> Void, @ViewBuilder picture: @escaping (CGFloat) -> Picture,
         @ViewBuilder name: @escaping () -> Name) {
        self.isSelected = isSelected
        self.action = action
        self.picture = picture
        self.name = name
    }

    var body: some View {
        let diameter = min(scaledDiameter, 76)
        Button(action: action) {
            VStack(spacing: 5) {
                circle(diameter)
                name()
                    .font(isSelected ? FernletFramedFont.rowDetailBold : FernletFramedFont.rowDetail)
                    .foregroundStyle(WorldPalette.bark)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(width: diameter + 10)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The framed circle with the picture clipped inside it, and the ring when picked.
    private func circle(_ diameter: CGFloat) -> some View {
        picture(diameter)
            .frame(width: diameter, height: diameter)
            .background(WorldPalette.paper)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background(Circle().fill(WorldPalette.ink).offset(y: 2))
            .overlay {
                if isSelected {
                    Circle().strokeBorder(WorldPalette.accent, lineWidth: 3).padding(-6)
                }
            }
            .padding(6)
    }
}

/// A month's small wooden sign over its photos (game feel item 14): the App colors wood in a 2-pt ink frame on a solid
/// drop, the month in one solid colour. The grid pins the current one to the top while you scroll through its month.
/// VoiceOver reads it as a heading, so the rotor jumps month to month.
struct AlbumMonthSign: View {
    /// The month's words (``AlbumFriendFilter/monthTitle(_:now:calendar:locale:)``), already in the phone's language.
    let title: String
    @Environment(\.worldAppColors) private var appColors

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack {
            Text(verbatim: title)
                .font(FernletFramedFont.tag)
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(appColors.wood.tones.label)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(appColors.wood.tones.wood, in: shape)
                .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
                .background(shape.fill(WorldPalette.ink).offset(y: 2))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }
}

/// The empty Album (game feel item 14): the 3-across grid it will fill as dotted squares, the first holding the
/// pixel photo mark, with a hint card pointing at the blue button. The card is not a button; the Album gets none.
struct AlbumEmptyGrid: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        VStack(spacing: 2) {
            LazyVGrid(columns: columns, spacing: 2) {
                dottedTile.overlay { WorldSpriteView(sprite: WorldSprites.photo, scale: 3) }
                ForEach(0..<5, id: \.self) { _ in dottedTile }
            }
            hint
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(0..<9, id: \.self) { _ in dottedTile }
            }
        }
        .accessibilityIdentifier("album.empty")
    }

    /// One square, outlined in dots in the page's dim ink.
    private var dottedTile: some View {
        Rectangle()
            .strokeBorder(WorldPalette.dim.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }

    /// "Photos start on the map": the blue button's teal face beside two lines.
    private var hint: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        return HStack(alignment: .top, spacing: 12) {
            WorldSpriteView(sprite: WorldSprites.pair, scale: 2)
                .frame(width: 38, height: 38)
                .background(WorldQuickStartPalette.teal, in: Circle())
                .overlay(Circle().strokeBorder(WorldQuickStartPalette.tealEdge, lineWidth: FernletFramedLook.frameWidth))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Photos start on the map", comment: "Album: the empty album's hint card title")
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                Text("Tap the blue button on the map to find friends nearby or take photos on your own. They land here.",
                     comment: "Album: the empty album's hint card line; the blue button is the map's teal button")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(WorldPalette.paper, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background(shape.fill(WorldPalette.ink).offset(y: 3))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("album.emptyHint")
    }
}
