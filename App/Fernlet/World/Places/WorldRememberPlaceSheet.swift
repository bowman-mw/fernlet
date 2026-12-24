import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// Why the Remember this place sheet is open.
nonisolated enum WorldPlaceSheetMode: Identifiable, Equatable {
    /// "Remember this place" at a spot Fernlet refused (`ref-tag-home` → `ref-tag-name`), or a home or
    /// hotel set from Settings (`ref-home-settings`), the pin starting at `start` with `kind` picked.
    case remember(start: GeoPoint, kind: WorldTagKind)
    /// "Remember this place" beside the blue button (round 7, `ref-tag-home` d2): the spot the person stays
    /// at, refused (`ref-tag-name`), with no Apple name (`ref-tag-unnamed`) or named (`ref-tag-named`).
    case spot(WorldRememberSpot)
    /// "Put on the map" for a Just you photo that kept no place (`ref-tag-photo`).
    case photo(id: UUID, start: GeoPoint, takenAt: Date)
    /// A home or the hotel from Settings: move, rename or remove it; the hotel checks out.
    case edit(HomePlace)
    /// "Check in at …" on the blue button after a drive ended at a hotel (owner's pick HOTEL-name, 2026-12-01): Hotel
    /// picked, the pin at the hotel, the name filled in from Apple Maps for the person to keep or change; only the
    /// name they confirm is kept ("Your hotel" when left empty).
    case checkIn(WorldHotelOffer)

    var id: String {
        switch self {
        case .remember(let start, let kind): "remember-\(kind.rawValue)-\(start.latitude),\(start.longitude)"
        case .spot(let spot): "spot-\(spot.id)"
        case .photo(let id, _, _): "photo-\(id)"
        case .edit(let place): "edit-\(place.id)"
        case .checkIn(let offer): "checkIn-\(offer.point.latitude),\(offer.point.longitude)"
        }
    }
}

/// The sheet that keeps a place the person chose (approved 2026-10-25): `ref-tag-name` ("Remember this
/// place": a small map with the pin at their spot, their own name, the lock note, Remember it),
/// `ref-home-set` (its "This is: A place · Home · Hotel" row, "Make it home" or "Check in here"),
/// `ref-tag-photo` (titled "Put on the map", the pin starting where the map is, the name optional) and
/// Settings' edits of a home or the hotel (move, rename, remove, check out). The blue button's hotel check-in
/// opens it with Hotel picked and no "This is" row (owner's pick HOTEL-name, 2026-12-01).
///
/// Round 7 (draft 2) gives the spot beside the blue button three cases: a spot Fernlet won't name (blank,
/// "Name it", the careful note), one with no Apple name (blank, "Name it, like “Our flat”", a nudge toward
/// Home) and a named place (Apple's name filled in and editable; kept unchanged, only Apple's reference is
/// stored). Name sits above "This is" in all of them, as the approved page draws it.
///
/// Fernlet never suggests Apple's name for a spot it refused: the name field starts empty (a home starts
/// as "Home"; a hotel stayed at before, within 150 m, starts with its own name). The blue button's check-in starts
/// with Apple's name for the hotel, which is never stored as it is: only what the field holds on "Check in here" is
/// kept, "Your hotel" when it is empty. The pin is the small map's
/// middle: moving the map moves the spot. Full height, paper, Cancel top left.
struct WorldRememberPlaceSheet: View {
    var store: FernletStore
    let mode: WorldPlaceSheetMode
    let onClose: () -> Void
    @State private var camera: WorldCamera
    @State private var kind: WorldTagKind
    @State private var name: String
    /// The name Fernlet last filled in (``filledName(for:mode:at:in:)``): while the field still holds it, picking
    /// another kind fills that kind's instead; a name the person typed stays.
    @State private var lastFilledName: String
    @State private var choosesReplacement = false
    /// "A gym" (owner-approved 2026-12-01): the workout space picked to stand here, the move L2 asks about, and
    /// whether Your spaces is open to add one (L3).
    @State private var gymSpace: UUID?
    @State private var moveAsk: WorldSpaceMoveAsk?
    @State private var addsSpace = false

    /// The sheet for `mode`.
    init(store: FernletStore, mode: WorldPlaceSheetMode, onClose: @escaping () -> Void) {
        self.store = store
        self.mode = mode
        self.onClose = onClose
        let start = Self.start(of: mode, in: store.worldHomes)
        _camera = State(initialValue: WorldCamera(center: start.point, distance: 450))
        _kind = State(initialValue: start.kind)
        // The blue button's check-in opens with its own start name (a past stay's, else Apple's); every other mode
        // opens with `start`'s. Either way it is the name Fernlet filled in.
        var openingName = start.name
        if case .checkIn(let offer) = mode { openingName = store.worldHotelCheckInStart(offer).name }
        _name = State(initialValue: openingName)
        _lastFilledName = State(initialValue: openingName)
    }

    /// Where the pin starts, the kind picked and the name the field starts with, for `mode`, with the person's homes
    /// and hotels in `book`.
    static func start(of mode: WorldPlaceSheetMode, in book: HomeBook) -> (point: GeoPoint, kind: WorldTagKind, name: String) {
        switch mode {
        case .remember(let point, let picked): (point, picked, filledName(for: picked, mode: mode, at: point, in: book))
        case .photo(_, let point, _): (point, .place, "")
        case .spot(let spot): (spot.point, .place, filledName(for: .place, mode: mode, at: spot.point, in: book))
        case .edit(let place): (place.point, place.kind == .home ? .home : .hotel, place.label)
        case .checkIn(let offer): (offer.point, .hotel, "")
        }
    }

    /// The name Fernlet fills in for `kind` with the pin at `point`: "Home" for a home; for a hotel, the name of the
    /// hotel stayed at before within 150 m (`HomeBook/pastHotel(near:)`, the person's own name, never Apple's),
    /// else nothing; for a place, the spot's Apple name (round 7), else nothing. Used both when the sheet opens
    /// ("Check in at a hotel" from Settings opens on Hotel, state-map gap `remember-place-sheet#0`) and when a chip
    /// is picked, so the two can't disagree.
    static func filledName(for kind: WorldTagKind, mode: WorldPlaceSheetMode, at point: GeoPoint, in book: HomeBook) -> String {
        switch kind {
        case .home: return WorldHomeCopy.defaultHomeName
        case .hotel: return book.pastHotel(near: point)?.label ?? ""
        case .place, .gym:
            guard case .spot(let spot) = mode else { return "" }
            return spot.appleName ?? ""
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    WorldPinMap(store: store, camera: $camera)
                    Text(mode.isPhoto ? WorldHomeCopy.photoHint : WorldHomeCopy.pinHint)
                        .font(FernletFramedFont.note)
                        .foregroundStyle(WorldPalette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    nameField
                    if mode.offersKind { kindRow }
                    if mode.offersKind, kind == .gym { gymSection }
                    FernletNotice(text: Text(verbatim: note)) { FernletIcon(.lock) }
                    if case .edit(let place) = mode { WorldBaseEditActions(store: store, place: place, onDone: onClose) }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
            // The design's full-width primary ("Remember it", "Make it home", "Check in here").
            FernletSheetFooter {
                Button { save() } label: { Text(verbatim: saveLabel).frame(maxWidth: .infinity) }
                    .buttonStyle(ActionPillButtonStyle(.primary))
                    .disabled(!canSave)
                    .accessibilityIdentifier("worldTag.save")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(verbatim: title), onCancel: onClose)
        }
        .fernletSheet()
        .fernletPrompt(Text(WorldHomeCopy.replaceTitle), isPresented: $choosesReplacement, tone: .ask) {
            for home in store.worldHomes.homes {
                FernletPromptButton(Text(verbatim: home.label)) { saveHome(replacing: home.id) }
            }
            FernletPromptButton("Cancel", role: .cancel)
        }
        .onChange(of: kind) { _, picked in kindChanged(picked) }
        .modifier(WorldSpaceMoveConfirm(ask: $moveAsk) { saveGym(moving: true) })
        .modifier(WorldNewSpacePresenter(store: store, isPresented: $addsSpace) { gymSpace = $0 })
    }

    /// "Which of your spaces?" under "A gym" (L1, L3).
    private var gymSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(verbatim: AddressedCopy.plain(WorldGymLinkCopy.whichSpace)).padding(.top, 4)
            WorldSpacePicker(spaces: store.worldSpacesToLink(near: camera.center), picked: $gymSpace) { addsSpace = true }
        }
    }

    /// The name over its field, and the line under it for the spot's case (round 7).
    private var nameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(verbatim: AddressedCopy.plain(WorldHomeCopy.nameLabel)).padding(.top, 4)
            // VoiceOver reads the name typed or filled in from Apple Maps as the field's value.
            TextField(text: $name, prompt: .fieldPrompt(verbatim: promptText)) {
                Text(WorldHomeCopy.nameLabel)
            }
            .sheetTextInput()
            .accessibilityIdentifier("worldTag.name")
            if let line = nameLine {
                Text(line)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "This is: A place · Home · Hotel", and the line under it. VoiceOver: "This is, A place, selected,
    /// 1 of 3."
    private var kindRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(verbatim: AddressedCopy.plain(WorldHomeCopy.thisIs)).padding(.top, 4)
            HStack(spacing: 8) {
                ForEach(Array(WorldTagKind.allCases.enumerated()), id: \.element) { index, option in
                    Button { kind = option } label: { Text(WorldHomeCopy.kind(option)) }
                        .buttonStyle(ChipButtonStyle(selected: kind == option))
                        .accessibilityAddTraits(kind == option ? .isSelected : [])
                        .accessibilityValue(Text(verbatim: WorldHomeCopy.kindPosition(index + 1, of: WorldTagKind.allCases.count)))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(WorldHomeCopy.thisIs))
            if let line = kindLine {
                Text(verbatim: line)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension WorldRememberPlaceSheet {
    /// The sheet's title.
    private var title: String {
        mode.isPhoto ? AddressedCopy.plain(WorldHomeCopy.putOnMap) : AddressedCopy.plain(WorldHomeCopy.sheetTitle)
    }

    /// The line under the kind: how many homes, or the hotel this one replaces.
    private var kindLine: String? {
        switch kind {
        case .place: return nil
        case .home: return WorldHomeCopy.homeCount(store.worldHomes.homes.count)
        case .hotel: return store.worldHomes.hotel.map { WorldHomeCopy.hotelReplaces($0.label) }
        case .gym: return nil
        }
    }

    /// The empty name field's prompt as shown: "Your hotel" at the blue button's check-in (the name it checks in
    /// under when left empty), else ``prompt``.
    private var promptText: String {
        mode.isCheckIn ? WorldHomeCopy.defaultHotelName : AddressedCopy.plain(prompt)
    }

    /// The empty name field's prompt: "Name it" at a spot Fernlet won't name, "Name it, like “Our flat”" at
    /// one with no Apple name, "Optional" for a photo, else "Name".
    private var prompt: LocalizedStringResource {
        if mode.isPhoto { return WorldHomeCopy.optional }
        guard case .spot(let spot) = mode, kind == .place else { return WorldHomeCopy.nameLabel }
        switch spot.kind {
        case .refused: return WorldHomeCopy.promptRefused
        case .unnamed, .named: return WorldHomeCopy.promptUnnamed
        }
    }

    /// The line under the name for a spot remembered as a place: the nudge toward Home where Apple has no
    /// name, or where a named place's name came from (also at the blue button's check-in, while the field
    /// started with Apple's name).
    private var nameLine: LocalizedStringResource? {
        if case .checkIn(let offer) = mode {
            return store.worldHotelCheckInStart(offer).fromAppleMaps ? WorldHomeCopy.namedLine : nil
        }
        guard case .spot(let spot) = mode, kind == .place else { return nil }
        switch spot.kind {
        case .refused: return nil
        case .unnamed: return WorldHomeCopy.unnamedLine
        case .named: return spot.appleName == nil ? WorldHomeCopy.unnamedLine : WorldHomeCopy.namedLine
        }
    }

    /// The lock note for a place: the careful note at a spot Fernlet won't name (and everywhere draft 1
    /// used it), the icon note at a restaurant, else the kept note.
    private var placeNote: String {
        guard case .spot(let spot) = mode else { return AddressedCopy.plain(WorldHomeCopy.tagNote) }
        switch spot.kind {
        case .refused: return AddressedCopy.plain(WorldHomeCopy.tagNote)
        case .unnamed: return AddressedCopy.plain(WorldHomeCopy.keptNote)
        case .named: return AddressedCopy.plain(spot.category == .foodAndDrink ? WorldHomeCopy.iconNote : WorldHomeCopy.keptNote)
        }
    }

    /// The lock note for the kind.
    private var note: String {
        switch kind {
        case .place: placeNote
        case .home: WorldHomeCopy.homeNote(companion: store.worldCompanionName)
        case .hotel: AddressedCopy.plain(WorldHomeCopy.hotelNote)
        case .gym: AddressedCopy.plain(WorldGymLinkCopy.gymNote)
        }
    }

    /// The main button's word.
    private var saveLabel: String {
        if mode.isPhoto { return AddressedCopy.plain(WorldHomeCopy.putOnMap) }
        if case .edit = mode { return String(localized: "Save") }
        switch kind {
        case .place, .gym: return AddressedCopy.plain(WorldHomeCopy.rememberIt)
        case .home: return AddressedCopy.plain(WorldHomeCopy.makeHome)
        case .hotel: return AddressedCopy.plain(WorldHomeCopy.checkInHere)
        }
    }

    /// Whether the main button works: a spot on the globe, and a name unless it is a photo's or the blue button's
    /// check-in (an empty name checks in as "Your hotel").
    private var canSave: Bool {
        camera.center.isValid && (mode.isPhoto || mode.isCheckIn || PlaceRecord.validLabel(name) != nil)
            && (kind != .gym || !mode.offersKind || gymSpace != nil)
    }

    /// Picking Home starts the name as "Home"; picking Hotel near a hotel stayed at before starts it with
    /// that hotel's name (where the pin is now). A name the person typed stays.
    private func kindChanged(_ picked: WorldTagKind) {
        guard name.isEmpty || name == lastFilledName else { return }
        let filled = Self.filledName(for: picked, mode: mode, at: camera.center, in: store.worldHomes)
        name = filled
        lastFilledName = filled
    }

    /// Keeps the spot as the mode and kind say, then closes.
    private func save() {
        let point = camera.center
        switch (mode, kind) {
        case (.photo(let id, _, let takenAt), _):
            finish(store.putSoloPhotoOnMap(id, at: point, named: name, takenAt: takenAt))
        case (.checkIn, _): finish(store.checkInAtWorldHotelOffer(named: name, at: point))
        case (.edit(let place), _):
            var moved = place
            moved.label = PlaceRecord.validLabel(name) ?? place.label
            moved.point = point
            finish(place.kind == .home ? store.saveWorldHome(moved) : store.checkInWorldHotel(moved))
        case (.spot(let spot), .place): finish(store.rememberWorldSpot(spot, named: name, at: point))
        case (_, .place): finish(store.rememberWorldPlace(named: name, at: point))
        case (_, .home):
            guard !Self.asksWhichHomeToReplace(store.worldHomes) else {
                choosesReplacement = true
                return
            }
            saveHome(replacing: nil)
        case (_, .hotel): finish(store.checkInWorldHotel(HomePlace(kind: .hotel, label: name, point: point)))
        case (_, .gym): saveGym(moving: false)
        }
    }

    /// "A gym": remembers the spot as a place, then stands the picked space here. A space already on the map
    /// elsewhere asks first (L2) unless `moving` says the person said Move.
    private func saveGym(moving: Bool) {
        guard let spaceID = gymSpace else { return }
        let point = camera.center
        if !moving, let metres = store.worldSpacePinDistance(spaceID, from: point) {
            moveAsk = WorldSpaceMoveAsk(spaceName: store.worldSpaceName(spaceID), metres: metres)
            return
        }
        let remembered: Bool
        if case .spot(let spot) = mode {
            remembered = store.rememberWorldSpot(spot, named: name, at: point)
        } else {
            remembered = store.rememberWorldPlace(named: name, at: point)
        }
        finish(store.worldLinkSpace(spaceID, at: point) && remembered)
    }

    /// Whether making a new home asks which one it replaces (`ref-home-set`): two are kept already.
    static func asksWhichHomeToReplace(_ book: HomeBook) -> Bool {
        book.homes.count >= HomeBook.maxHomes
    }

    /// Makes the spot a home, in place of `replacing` when two are kept.
    private func saveHome(replacing: UUID?) {
        finish(store.saveWorldHome(HomePlace(kind: .home, label: name, point: camera.center), replacing: replacing))
    }

    /// Plays the outcome and closes.
    private func finish(_ saved: Bool) {
        FernletFeedback.system.play(saved ? .done : .failed)
        onClose()
    }
}

extension WorldPlaceSheetMode {
    /// Whether this is a photo's "Put on the map".
    var isPhoto: Bool {
        if case .photo = self { return true }
        return false
    }

    /// Whether this is the blue button's hotel check-in.
    var isCheckIn: Bool {
        if case .checkIn = self { return true }
        return false
    }

    /// Whether the "This is" row shows: only while remembering a spot.
    var offersKind: Bool {
        switch self {
        case .remember, .spot: true
        case .photo, .edit, .checkIn: false
        }
    }
}

/// The small framed map on the sheet (170 pt): Apple's muted map with the fog the person lifted, and the
/// pixel pin fixed in its middle, so moving the map moves the spot. VoiceOver reads it as "Map, pin at
/// your spot"; the spot starts where they stand, which needs no moving.
struct WorldPinMap: View {
    var store: FernletStore
    @Binding var camera: WorldCamera
    @Environment(\.colorScheme) private var colorScheme

    /// How far up the small map keeps Apple's credit (its bottom layout margin).
    static let creditInset: CGFloat = 6

    var body: some View {
        WorldMapStack(kind: .appleMuted, camera: $camera,
                      ground: WorldGround(lifted: store.duressSessionActive ? [] : store.worldFog.visibleCells,
                                          driven: store.duressSessionActive ? [] : store.worldFog.drivenCells),
                      phase: .day, darkMode: colorScheme == .dark, creditInset: Self.creditInset) { _, size in
            // On the spot the sheet keeps: MapKit's camera centre, the middle of the area above the credit's
            // inset (W-12), where the fog now lines up with the tiles.
            WorldSpriteView(sprite: WorldSprites.pin, scale: 4)
                .position(x: size.width / 2, y: (size.height - Self.creditInset) / 2 - 14)
                .allowsHitTesting(false)
        }
        .frame(height: 170)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(WorldHomeCopy.mapLabel))
        .accessibilityIdentifier("worldTag.map")
    }
}

/// A home's or the hotel's edit actions on the sheet from Settings: the hotel checks out (remembered for a
/// welcome back); either can be removed (its circle fogs again except where the person has been).
struct WorldBaseEditActions: View {
    var store: FernletStore
    let place: HomePlace
    let onDone: () -> Void

    var body: some View {
        FernletFramedSection(header: nil) {
            if place.kind == .hotel {
                Button {
                    FernletFeedback.system.play(store.checkOutWorldHotel() ? .done : .failed)
                    onDone()
                } label: { FernletRowLabel(title: Text(WorldHomeSettingsCopy.checkOut)) }
                .buttonStyle(FernletRowButtonStyle(showsChevron: false))
                .accessibilityIdentifier("worldHome.checkOut")
            }
            Button {
                FernletFeedback.system.play(store.removeWorldHome(place.id) ? .done : .failed)
                onDone()
            } label: { FernletRowLabel(title: Text(WorldHomeSettingsCopy.remove(place.kind)), destructive: true) }
            .buttonStyle(FernletRowButtonStyle(showsChevron: false))
            .accessibilityIdentifier("worldHome.remove")
        }
        .padding(.top, 6)
    }
}
