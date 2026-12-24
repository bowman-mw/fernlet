import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// One kept day's page of the Places book (owner, 2026-12-02; `b2-where-been`'s day card laid straight on the
/// paper): the header row "Where you've been" and "kept 30 days", the day's name, "Out and about" when the
/// person left home and got back, the sketch of the day drawn by Fernlet alone, the stops in time order
/// between hairlines, and on the newest day the note on what is collected. "Delete this day" is pinned at
/// the foot.
///
/// A tap on a stop (or its VoiceOver action) asks to delete it (W-14, `ref-del-stop`), with the same dialog
/// and words as before.
struct PlacesBookDayPage: View {
    let day: Date
    let stops: [PlaceStop]
    let places: [PlaceRecord]
    /// The names Apple Maps gave again for this look, by place id.
    let names: [UUID: WorldPlaceName]
    var store: FernletStore
    /// Whether this is the newest day, which carries the note on what is collected.
    let showsNote: Bool
    /// The homes and hotel, for the leaves and returns on the timeline (round 6, `ref-home-where`).
    var homes: HomeBook = .empty
    /// How long the person was out and about that day, when they left and got back.
    var outAndAbout: TimeInterval? = nil
    /// Deletes one stop, after its dialog.
    let onDeleteStop: (PlaceStop) -> Void
    /// Asks to delete the whole day (its confirmation follows).
    let onDeleteDay: () -> Void
    /// The stop whose delete dialog is up.
    @State private var deletingStop: PlaceStop?

    var body: some View {
        PrivateBookPage(title: Text(WorldPlacesCopy.title), detail: Text(WorldPlacesCopy.kept)) {
            VStack(alignment: .leading, spacing: 4) {
                PrivateBookTitle(Text(verbatim: WorldPlacesCopy.dayName(day)))
                if let outAndAbout { WorldOutAndAboutLine(duration: outAndAbout) }
            }
            WorldDaySketch(lines: lines, points: points)
                .frame(height: 130)
                .accessibilityHidden(true)
            stopList
            if showsNote { PlacesBookNote(WorldPlacesCopy.note) }
        } foot: {
            // The pixel bin and the words in the warning ink; the page's confirmation asks first.
            PrivateBookFootLink(title: WorldPlacesCopy.deleteThisDay, sprite: WorldSprites.bin, spriteLeads: true,
                                ink: Color.terracottaInk, action: onDeleteDay)
        }
        .modifier(WorldStopDeleteDialog(stop: $deletingStop, title: title(of:), message: message(of:), onDelete: onDeleteStop))
    }

    /// The day's stops, a hairline above each.
    private var stopList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(stops) { stop in
                PassportBookPalette.rule.frame(height: 1)
                    .accessibilityHidden(true)
                Button { deletingStop = stop } label: {
                    WorldPlaceStopRow(stop: stop, title: title(of: stop), detail: detail(of: stop), spoken: spoken(of: stop))
                        .padding(.vertical, 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAction(named: Text(WorldPlacesDeleteCopy.deleteStop)) { deletingStop = stop }
            }
        }
    }

    /// What deleting `stop` does, for its dialog.
    private func message(of stop: PlaceStop) -> String? {
        WorldPlacesDeleteCopy.stopMessage(stop, place: places.first { $0.id == stop.placeID }, name: title(of: stop), homes: homes)
    }

    /// The day's saved walk and run lines, as they are on this iPhone now.
    private var lines: [[GeoPoint]] {
        stops.compactMap { stop in stop.workoutID.flatMap { store.worldRoute(for: $0)?.map(\.point) } }
            .filter { $0.count >= 2 }
    }

    /// The day's places' points.
    private var points: [GeoPoint] {
        stops.compactMap { stop in places.first { $0.id == stop.placeID }?.point }
    }

    /// A stop's bold line: a home's or hotel's own name for a leave or a return, else the place's.
    private func title(of stop: PlaceStop) -> String {
        guard stop.kind != .leftHome && stop.kind != .cameHome else {
            let label = stop.placeID.flatMap(homes.place)?.label ?? ""
            return label.isEmpty ? WorldHomeCopy.defaultHomeName : label
        }
        let place = places.first { $0.id == stop.placeID }
        return WorldPlacesCopy.stopTitle(stop, place: place, name: place.flatMap { names[$0.id] })
    }

    /// The line under it (a bike ride's minutes from its cycling workout, `ref-ride-timeline`).
    private func detail(of stop: PlaceStop) -> String {
        let place = places.first { $0.id == stop.placeID }
        return WorldPlacesCopy.stopDetail(stop, name: place.flatMap { names[$0.id] }, minutes: store.worldRideMinutes(for: stop))
    }

    /// What VoiceOver reads for a bike ride's row, in words; nil for every other stop (its parts combined).
    private func spoken(of stop: PlaceStop) -> String? {
        guard stop.kind == .ride else { return nil }
        return WorldPlacesCopy.spokenRide(at: stop.at, title: title(of: stop), metres: stop.metres,
                                          minutes: store.worldRideMinutes(for: stop))
    }
}

/// The first page of the Places book while nothing is kept (and in a decoy, and before Private opens it):
/// the day pages' header row, "Nothing here yet" and the note on what is collected.
struct PlacesBookEmptyPage: View {
    var body: some View {
        PrivateBookPage(title: Text(WorldPlacesCopy.title), detail: Text(WorldPlacesCopy.kept)) {
            PrivateBookTitle(Text(WorldPlacesCopy.emptyTitle))
            PlacesBookNote(WorldPlacesCopy.note)
        }
    }
}

/// A quiet line of words on a Places page (the note on what is collected, the empty places line).
struct PlacesBookNote: View {
    private let words: LocalizedStringResource

    init(_ words: LocalizedStringResource) {
        self.words = words
    }

    var body: some View {
        Text(words)
            .font(PassportBookType.rowSmall)
            .foregroundStyle(PassportBookPalette.dim)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The Places book's own pixel art, as the approved page draws it.
nonisolated enum PlacesBookSprites {
    /// A small one-colour house, beside "Out and about" (drawn in the page's moss).
    static let house = WorldSprite(rows: ["...k...", "..kkk..", ".kkkkk.", "kkkkkkk", ".k...k.", ".k.k.k.", ".kkkkk."],
                                   palette: ["k": WorldSprite.ink])
}
