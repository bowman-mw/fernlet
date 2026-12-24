import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// Round 6 on Home's map, behind the companion (approved 2026-10-25): Sprout's house at each home
/// (`ref-home-arrive`, its windows glowing at night, `ref-home-night`) and the hotel of the stay
/// (`ref-hotel`). None in a decoy.
///
/// In a household with its house here (step 4a) the household's home draws the bigger house and is a button: a tap opens the house's
/// card. With two homes and none picked yet both draw today's house, and both are buttons that ask which is the household's first
/// (``FernletStore/householdHouseHome``). Without a house nothing differs from before.
struct WorldHomesLayer: View {
    var store: FernletStore
    let viewport: MapViewport
    let size: CGSize
    let isNight: Bool
    /// A tap on a home that opens the house, by the home's id.
    var onHouse: (UUID) -> Void = { _ in }

    var body: some View {
        let door = store.householdHouseHome, household = store.household.house?.household ?? ""
        ZStack(alignment: .topLeading) {
            ForEach(store.worldHomes.bases) { place in
                let at = viewport.screenPoint(for: place.point, in: size)
                let house = place.kind == .home ? Self.house(for: place.id, door: door, household: household) : nil
                let offset = WorldHomeMarkerView.baseOffset(house: house)
                WorldHomeMarkerView(place: place, isNight: isNight, companion: store.worldCompanionName, house: house) { onHouse(place.id) }
                    .fixedSize()
                    .position(x: at.x + offset.width, y: at.y + offset.height)
            }
        }
    }

    /// How the home `id` stands for the household's house: the household's (the bigger house), one of two that asks (today's house,
    /// a button), or neither.
    static func house(for id: UUID, door: HouseholdHouseHome, household: String) -> WorldHomeMarkerView.House? {
        switch door {
        case .none: nil
        case .home(let home): home == id ? .households(household) : nil
        case .asks(let homes): homes.contains(id) ? .asks : nil
        }
    }

    /// Where the household's house stands on the screen now, for the map's own taps to leave alone; empty without one.
    static func housePoints(store: FernletStore, viewport: MapViewport, size: CGSize) -> [CGPoint] {
        let door = store.householdHouseHome
        return store.worldHomes.homes.filter { door.opens($0.id) }.map { place in
            let at = viewport.screenPoint(for: place.point, in: size)
            let offset = WorldHomeMarkerView.baseOffset(house: house(for: place.id, door: door, household: ""))
            return CGPoint(x: at.x + offset.width, y: at.y + offset.height)
        }
    }
}

/// Beside the companion (its feet on `point`): Sprout's suitcase while a hotel stay goes on (`ref-hotel`),
/// and the z's when it sleeps by its house at bedtime at home (`ref-home-night`). None in a decoy.
struct WorldCompanionExtras: View {
    var store: FernletStore
    let point: CGPoint
    /// Whether the companion's own bedtime has come (``WorldMapCompanion/isPastBedtime(store:at:)``), read by Home
    /// once a minute rather than on every map frame that moves these.
    let isPastBedtime: Bool

    var body: some View {
        let book = store.worldHomes
        ZStack(alignment: .topLeading) {
            if book.hotel != nil {
                WorldSuitcaseView(companion: store.worldCompanionName)
                    .fixedSize()
                    .position(x: point.x + 34, y: point.y - 10)
            }
            if isAsleepAtHome(book) {
                WorldSleepZees(companion: store.worldCompanionName)
                    .position(x: point.x + 40, y: point.y - 62)
            }
        }
    }

    /// Whether the person is at one of their homes past the companion's bedtime.
    private func isAsleepAtHome(_ book: HomeBook) -> Bool {
        guard let at = book.presence.atID, book.homes.contains(where: { $0.id == at }) else { return false }
        if WorldPlacesTestScenes.scenes.contains("asleep") { return true }
        return isPastBedtime
    }
}

/// "Remember this place" (`ref-tag-home` draft 2, round 7): the quiet framed chip beside the blue button,
/// a pixel pin and the words, with a small ✕ ("Not here") on its right, while the person has stayed more
/// than 2 minutes somewhere that isn't a home, a hotel or a place they keep. No banner, sound, haptic or
/// announcement when it appears. VoiceOver: "Remember this place, button" and "Not here, button". At the
/// largest text the words grow to about 18 pt and the ✕ is 44 pt wide; it is a 44-pt target always.
struct WorldTagPlaceButton: View {
    let onRemember: () -> Void
    let onNotHere: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onRemember) { rememberLabel }
                .buttonStyle(.plain)
                .accessibilityIdentifier("world.rememberPlace")
            Rectangle().fill(WorldPalette.ink).frame(width: 2).accessibilityHidden(true)
            Button(action: onNotHere) {
                WorldSpriteView(sprite: WorldSprites.xx, scale: 2)
                    .frame(width: dynamicTypeSize.isAccessibilitySize ? 44 : 34)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(WorldHomeCopy.notHere))
            .accessibilityIdentifier("world.rememberPlace.notHere")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 44)
        .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
    }

    /// The pin and "Remember this place".
    private var rememberLabel: some View {
        HStack(spacing: 6) {
            WorldSpriteView(sprite: WorldSprites.pin, scale: 2)
                .accessibilityHidden(true)
            Text(WorldHomeCopy.rememberButton)
                .font(Font.custom(FernletFontName.dmSansBold, size: 14, relativeTo: .subheadline))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .foregroundStyle(WorldPalette.bark)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// A menu search to open from the blue button (`b1-qs-food`'s "Find …'s menu"): the meal sheet's seed.
struct WorldMenuSearch: Identifiable {
    let id = UUID()
    let seed: MealSheetSeed
    /// The restaurant a drive ended at, when the sheet was opened from its offer (owner, 2026-12-02): a meal it
    /// logs counts there. Nil for every other opening.
    var countsAt: WorldArrivalMealPlace? = nil

    /// The reporter the meal sheet logs through: `toast`, and for a sheet opened from a drive-end restaurant's
    /// offer the meals are first counted at that restaurant on `store` (owner, 2026-12-02).
    @MainActor
    func reporter(_ toast: MealLogReporter, store: FernletStore) -> MealLogReporter {
        guard let place = countsAt else { return toast }
        return toast.first { meals, dayKey in store.noteWorldArrivalMeals(meals, loggedTo: dayKey, at: place) }
    }
}

/// Presents round 6's sheets over Home: the Remember this place sheet (`ref-tag-name`, `ref-home-set`) and
/// the meal sheet a menu search opens, whose logged meal reaches the toast.
struct WorldPlacesPresenter: ViewModifier {
    var store: FernletStore
    @Binding var placeSheet: WorldPlaceSheetMode?
    @Binding var menuSearch: WorldMenuSearch?
    let onMealsLogged: MealLogReporter

    func body(content: Content) -> some View {
        content
            .sheet(item: $placeSheet) { mode in
                WorldRememberPlaceSheet(store: store, mode: mode) { placeSheet = nil }
            }
            .sheet(item: $menuSearch) { search in
                // The meal sheet's own reporter: a meal it logs lands on the toast once it closes.
                MealSheet(store: store, onLogged: search.reporter(onMealsLogged, store: store), seed: search.seed)
                    .fernletSheetChrome(anchor: "sheet.meal", detents: [.large])
            }
    }
}
