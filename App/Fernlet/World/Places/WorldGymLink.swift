import FernletDomainModel
import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// Gyms and your spaces, linked (owner-approved 2026-12-01, review page `YbKcSUMvmLoCGm2AJjmZ6D` draft 1, picks
/// L1 both sheets, L2 ask, L3 a new space here, L4 fold automatically). A remembered gym and a workout space
/// (Your spaces) used to be two separate things that could stand side by side on one corner. Linking stands the
/// space at the gym's spot: the space's pin moves there (``SpacePinStore``, on this iPhone only), and a remembered
/// gym within a pin's match radius folds into the space, so the map draws one building whose card knows the
/// equipment and today's plan. Nothing new syncs, and Apple's name is never stored.
extension FernletStore {
    /// How far `spaceID`'s spot on the map is from `point`, in metres, when it has one more than a pin's match
    /// radius away (the move L2 asks about); nil when it has no spot or already stands here.
    func worldSpacePinDistance(_ spaceID: UUID, from point: GeoPoint) -> Double? {
        guard let pin = worldSpacePin(for: spaceID) else { return nil }
        let metres = pin.distance(to: point)
        return metres > SpacePinStore.matchRadius ? metres : nil
    }

    /// Stands workout space `spaceID` at `point` (L1): its pin moves here, and the building picks of a remembered
    /// gym that folds into it carry over when the space has none. Nothing in a decoy. Whether it was kept.
    @discardableResult
    func worldLinkSpace(_ spaceID: UUID, at point: GeoPoint) -> Bool {
        guard !duressSessionActive, point.isValid, settings.workoutLocations.contains(where: { $0.id == spaceID }) else { return false }
        let linked: Bool
        do {
            linked = try worldSpacePins.setPin(point, for: spaceID)
        } catch {
            FernletAuditLog.log("worldMap.pin.linkFailed")
            return false
        }
        guard linked else { return false }
        let folded = worldPlaces.keptPlaces.filter { $0.icon == .gym && $0.point.distance(to: point) <= SpacePinStore.matchRadius }
        let choices = worldPlaces.buildingChoices
        if !choices.contains(where: { $0.id == spaceID }),
           let carried = folded.lazy.compactMap({ gym in choices.first { $0.id == gym.id } }).first {
            worldPlaces.chooseBuilding(PlaceBuildingChoice(id: spaceID, building: carried.building, wall: carried.wall, awning: carried.awning))
        }
        return true
    }

    /// Workout space `id`'s name as drawn, empty when it's gone.
    func worldSpaceName(_ id: UUID) -> String {
        settings.workoutLocations.first { $0.id == id }?.displayedName ?? ""
    }

    /// The workout spaces as rows to link (`settings.workoutLocations` order), each with where it stands now
    /// relative to `point`.
    func worldSpacesToLink(near point: GeoPoint) -> [WorldSpaceToLink] {
        settings.workoutLocations.map { location in
            let pin = worldSpacePin(for: location.id)
            return WorldSpaceToLink(id: location.id, name: location.displayedName,
                                    metresAway: pin.map { $0.distance(to: point) })
        }
    }
}

extension WorldMapMarker {
    /// Whether this is a remembered gym standing within a space pin's match radius of one of `spaces`' markers
    /// (L4: it folds into the space, which is drawn alone).
    func foldsIntoSpace(among spaces: [WorldMapMarker]) -> Bool {
        guard kind == .keptGym else { return false }
        return spaces.contains { $0.kind == .space && $0.point.distance(to: point) <= SpacePinStore.matchRadius }
    }
}

/// One workout space on a "Which of your spaces?" list: its name, and how far its spot is from here (nil: no
/// spot yet).
nonisolated struct WorldSpaceToLink: Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let metresAway: Double?
}

/// "Which of your spaces?" (L1, L3): each space with where it stands now, then "+ New space here", which opens
/// Your spaces' approved add steps. One pick at a time; the picked row in sage with a moss ring.
struct WorldSpacePicker: View {
    let spaces: [WorldSpaceToLink]
    @Binding var picked: UUID?
    let onNewSpace: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(spaces) { space in
                row(title: space.name, detail: WorldGymLinkCopy.whereItIs(space.metresAway), isPicked: picked == space.id) {
                    picked = space.id
                }
            }
            row(title: AddressedCopy.plain(WorldGymLinkCopy.newSpace), detail: AddressedCopy.plain(WorldGymLinkCopy.newSpaceDetail),
                isPicked: false, action: onNewSpace)
                .accessibilityIdentifier("worldGym.newSpace")
        }
    }

    /// One framed row, at least 44 pt.
    private func row(title: String, detail: String, isPicked: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(FernletFramedFont.fieldBold)
                    .foregroundStyle(WorldPalette.bark)
                Text(verbatim: detail)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            .background(isPicked ? WorldPalette.sage : WorldPalette.paperLight, in: shape)
            .overlay { if isPicked { shape.inset(by: 2).strokeBorder(WorldPalette.moss, lineWidth: 2) } }
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// Opens Your spaces at its add step (L3, "+ New space here") and hands back the space that was added, if any,
/// once the sheet closes.
struct WorldNewSpacePresenter: ViewModifier {
    var store: FernletStore
    @Binding var isPresented: Bool
    let onAdded: (UUID) -> Void
    @State private var before: Set<UUID> = []

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: handBack) {
                WorkoutLocationSetupView(store: store, startsAdding: true)
            }
            .onChange(of: isPresented) { _, open in
                if open { before = Set(store.settings.workoutLocations.map(\.id)) }
            }
    }

    /// The newest space that wasn't there before the sheet opened.
    private func handBack() {
        guard let added = store.settings.workoutLocations.last(where: { !before.contains($0.id) }) else { return }
        onAdded(added.id)
    }
}

/// The gym link's words (owner-approved 2026-12-01).
enum WorldGymLinkCopy {
    static let whichSpace = LocalizedStringResource("worldGym.whichSpace", defaultValue: "Which of your spaces?",
                                                    comment: "Remember this place and Customize: the heading over the person's workout spaces, to say which one this gym is")
    static let newSpace = LocalizedStringResource("worldGym.newSpace", defaultValue: "+ New space here",
                                                  comment: "Remember this place and Customize: makes a new workout space standing at this gym")
    static let newSpaceDetail = LocalizedStringResource("worldGym.newSpace.detail", defaultValue: "Pick a preset and your equipment",
                                                        comment: "Under '+ New space here': it opens Your spaces' preset and equipment steps")
    static let yourSpace = LocalizedStringResource("worldGym.yourSpace", defaultValue: "Your space",
                                                   comment: "Customize sheet: the heading over which workout space stands at this gym")
    static let linkRow = LocalizedStringResource("worldGym.link", defaultValue: "Link to one of your spaces",
                                                 comment: "Customize sheet for a remembered gym: shows the person's workout spaces to stand here")
    static let change = LocalizedStringResource("worldGym.change", defaultValue: "Change",
                                                comment: "Customize sheet: picks another workout space to stand at this spot")
    static let move = LocalizedStringResource("worldGym.move", defaultValue: "Move",
                                              comment: "The confirmation's button that moves a workout space's spot on the map to this gym")
    static let gymNote = LocalizedStringResource("worldGym.note", defaultValue: "Your space stands here on the map, with its equipment and today's plan. Only its spot is kept, on this iPhone.",
                                                 comment: "Remember this place, A gym picked: the lock note under the sheet")
    static let noSpot = LocalizedStringResource("worldGym.noSpot", defaultValue: "Has no spot on the map yet",
                                                comment: "Under a workout space on 'Which of your spaces?': it isn't on the map yet")
    static let standsHere = LocalizedStringResource("worldGym.here", defaultValue: "Stands here",
                                                    comment: "Under a workout space on 'Which of your spaces?': its spot is this gym already")

    /// "On the map 3.2 km away" / "Has no spot on the map yet" / "Stands here".
    static func whereItIs(_ metres: Double?) -> String {
        guard let metres else { return AddressedCopy.plain(noSpot) }
        guard metres > SpacePinStore.matchRadius else { return AddressedCopy.plain(standsHere) }
        let distance = WorldWalkCopy.distance(metres)
        return String(localized: "worldGym.away", defaultValue: "On the map \(distance) away",
                      comment: "Under a workout space on 'Which of your spaces?': how far its spot on the map is from here, e.g. 'On the map 3.2 km away'")
    }

    /// "Move Full gym here?" (L2).
    static func moveTitle(_ space: String) -> String {
        String(localized: "worldGym.move.title", defaultValue: "Move \(space) here?",
               comment: "Confirmation title when linking a gym to a workout space already on the map elsewhere; the space's name")
    }

    /// "It's on the map 3.2 km away." (L2).
    static func moveMessage(_ metres: Double) -> String {
        let distance = WorldWalkCopy.distance(metres)
        return String(localized: "worldGym.move.message", defaultValue: "It's on the map \(distance) away.",
                      comment: "Confirmation message: how far the workout space's spot on the map is from this gym, e.g. 'It's on the map 3.2 km away.'")
    }

    /// "Full gym stands here".
    static func linked(_ space: String) -> String {
        String(localized: "worldGym.linked", defaultValue: "\(space) stands here",
               comment: "Customize sheet: the workout space standing at this spot; its name, e.g. 'Full gym stands here'")
    }
}

/// The move L2 asks about: which space, and how far its spot is from here.
nonisolated struct WorldSpaceMoveAsk: Equatable, Identifiable, Sendable {
    let spaceName: String
    let metres: Double

    var id: String { "\(spaceName)-\(metres)" }
}

/// "Move Full gym here? It's on the map 3.2 km away." Move or Cancel (L2).
struct WorldSpaceMoveConfirm: ViewModifier {
    @Binding var ask: WorldSpaceMoveAsk?
    let onMove: () -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(verbatim: ask.map { WorldGymLinkCopy.moveTitle($0.spaceName) } ?? ""),
                              isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } }),
                              presenting: ask, tone: .ask) { _ in
            FernletPromptButton(Text(WorldGymLinkCopy.move)) { onMove() }
            FernletPromptButton("Cancel", role: .cancel)
        } message: { shown in
            Text(verbatim: WorldGymLinkCopy.moveMessage(shown.metres))
        }
    }
}

extension FernletStore {
    /// Stands `spaceID` at `marker`'s spot from the Customize sheet: a remembered gym folds into it (L4), and a
    /// space whose spot this was gives it up (Change), so one building stands here. That space gets a spot again
    /// at its next guided workout. Nothing in a decoy.
    func worldStandSpace(_ spaceID: UUID, inPlaceOf marker: WorldMapMarker) {
        guard !duressSessionActive, worldLinkSpace(spaceID, at: marker.point), marker.kind == .space, marker.id != spaceID else { return }
        do {
            try worldSpacePins.remove(for: marker.id)
        } catch {
            FernletAuditLog.log("worldMap.pin.unlinkFailed")
        }
        // The space that gave up its spot keeps no meals logged at it (`FernletStore+MealPlaces`).
        worldPlaces.forgetPlaceMeals(at: [marker.id])
    }
}
