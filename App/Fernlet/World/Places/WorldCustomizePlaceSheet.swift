import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// Customize a place (owner-approved 2026-12-01, review page `KfN6BmKQcf5GPyi81ZJo7A` draft 1, with C1 + C2,
/// P1, building + colours + name, own family only): a paper sheet with the place's building and name tag as
/// they'll stand on the map, its own family's buildings under Automatic, the wall and (for a shop) awning
/// colours, its name on the map, and Back to automatic. Cancel top left drops every change; Done top right
/// keeps them. The person's picks always win over the automatic ones and stay on this iPhone.
struct WorldCustomizePlaceSheet: View {
    var store: FernletStore
    /// The place as the map drew it (its automatic look).
    let marker: WorldMapMarker
    /// Its name as the map shows it.
    let shownName: String
    let onClose: () -> Void
    @State private var choice: PlaceBuildingChoice
    @State private var name: String
    /// Your space (the gym link, owner-approved 2026-12-01): the space picked to stand here, whether the list
    /// shows, the move L2 asks about, and whether Your spaces is open to add one (L3).
    @State private var linkSpace: UUID?
    @State private var showsSpaces = false
    @State private var moveAsk: WorldSpaceMoveAsk?
    @State private var addsSpace = false

    /// The sheet for `marker`, starting from the person's picks for it so far.
    init(store: FernletStore, marker: WorldMapMarker, shownName: String, onClose: @escaping () -> Void) {
        self.store = store
        self.marker = marker
        self.shownName = shownName
        self.onClose = onClose
        let saved = store.worldPlaces.buildingChoices.first { $0.id == marker.id }
        _choice = State(initialValue: saved ?? PlaceBuildingChoice(id: marker.id))
        _name = State(initialValue: shownName)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                preview
                section(WorldCustomizeCopy.building) { buildingPicker }
                if case .building(let building, _, _) = shownLook {
                    section(WorldCustomizeCopy.colours) { colourPicker(hasAwning: WorldPlaceBuildingArt.standard(building).body.hasAwning) }
                }
                if !marker.kind.isEatingPlace {
                    section(WorldGymLinkCopy.yourSpace) { spaceSection }
                }
                section(WorldCustomizeCopy.nameOnMap) { nameField }
                Button(action: resetToAutomatic) {
                    Text(WorldCustomizeCopy.backToAutomatic).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .font(FernletFramedFont.fieldBold)
                .foregroundStyle(WorldPalette.mossInk)
                .underline()
                .accessibilityIdentifier("worldCustomize.reset")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(WorldCustomizeCopy.title), onCancel: onClose, onDone: { save() })
        }
        .fernletSheet()
        .modifier(WorldSpaceMoveConfirm(ask: $moveAsk) { save(moving: true) })
        .modifier(WorldNewSpacePresenter(store: store, isPresented: $addsSpace) { added in
            linkSpace = added
            showsSpaces = true
        })
    }

    /// Your space: a remembered gym links to one of the person's spaces; a space's spot shows which space
    /// stands here, with Change.
    @ViewBuilder private var spaceSection: some View {
        if showsSpaces {
            WorldSpacePicker(spaces: store.worldSpacesToLink(near: marker.point).filter { $0.id != marker.id }, picked: $linkSpace) {
                addsSpace = true
            }
        } else if marker.kind == .space {
            HStack(spacing: 10) {
                Text(verbatim: WorldGymLinkCopy.linked(shownName))
                    .font(FernletFramedFont.fieldBold)
                    .foregroundStyle(WorldPalette.bark)
                Spacer(minLength: 8)
                Button { showsSpaces = true } label: { Text(WorldGymLinkCopy.change) }
                    .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                    .accessibilityIdentifier("worldCustomize.changeSpace")
            }
        } else {
            Button { showsSpaces = true } label: {
                Text(WorldGymLinkCopy.linkRow).frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .accessibilityIdentifier("worldCustomize.linkSpace")
        }
    }

    /// The building and name tag as they'll stand, on the map's ground, and why it's the building it is.
    private var preview: some View {
        VStack(spacing: 6) {
            WorldPlaceBuildingView(marker: previewMarker)
            WorldNameTag(name: name.isEmpty ? shownName : name)
            Text(verbatim: WorldCustomizeCopy.why(look: shownLook, picked: choice.building != nil))
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(WorldPalette.rgb(0xE4E1D3), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement(children: .combine)
    }

    /// Automatic, then the family's buildings, four to a row.
    private var buildingPicker: some View {
        let offered = WorldBuildingPicks.offered(for: marker.kind)
        return VStack(spacing: 8) {
            WorldCustomizeChip(isPicked: choice.building == nil, label: AddressedCopy.plain(WorldCustomizeCopy.automatic)) {
                choice.building = nil
            } content: { EmptyView() }
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(0..<((offered.count + 3) / 4), id: \.self) { row in
                    GridRow {
                        ForEach(Array(offered.dropFirst(row * 4).prefix(4).enumerated()), id: \.offset) { _, look in
                            buildingChip(look)
                        }
                    }
                }
            }
        }
    }

    /// One building to pick, drawn small with its name.
    private func buildingChip(_ look: WorldMarkerLook) -> some View {
        let token = WorldBuildingPicks.token(for: look)
        return WorldCustomizeChip(isPicked: choice.building == token, label: WorldCustomizeCopy.name(of: look)) {
            choice.building = token
        } content: {
            WorldSpriteView(sprite: WorldCustomizeChipArt.sprite(for: look), scale: WorldCustomizeChipArt.scale(for: look))
                .frame(height: 36)
        }
    }

    /// The wall swatches and, for a shop, the awning's; a second tap on a picked one returns it to automatic.
    private func colourPicker(hasAwning: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WorldSwatchRow(title: WorldCustomizeCopy.wall, tokens: WorldPlaceBuildingArt.Wall.allCases.map { ($0.rawValue, $0.rgb) },
                           picked: $choice.wall, spoken: WorldCustomizeCopy.colourName)
            if hasAwning {
                WorldSwatchRow(title: WorldCustomizeCopy.awning, tokens: WorldPlaceBuildingArt.Awning.allCases.map { ($0.rawValue, $0.rgb) },
                               picked: $choice.awning, spoken: WorldCustomizeCopy.colourName)
            }
        }
    }

    /// The name on the map: the same rename as in Where you've been.
    private var nameField: some View {
        HStack(spacing: 8) {
            WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
            TextField(AddressedCopy.plain(WorldCustomizeCopy.nameOnMap), text: $name,
                      prompt: .fieldPrompt(verbatim: shownName))
                .font(FernletFramedFont.fieldBold)
                .foregroundStyle(WorldPalette.bark)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .accessibilityIdentifier("worldCustomize.name")
        }
        .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 10))
        .frame(minHeight: 44)
        .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 2))
    }

    /// A titled part of the sheet.
    private func section<Content: View>(_ title: LocalizedStringResource, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(FernletFramedFont.note.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(WorldPalette.dim)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// The marker as it would stand with the picks so far.
    private var previewMarker: WorldMapMarker {
        var shown = marker
        shown.look = WorldBuildingPicks.preview(automatic: marker.automaticLook ?? marker.look ?? .standard(marker.kind.fallbackBuilding),
                                                kind: marker.kind, choice: choice)
        return shown
    }

    private var shownLook: WorldMarkerLook {
        previewMarker.look ?? .standard(marker.kind.fallbackBuilding)
    }

    private func resetToAutomatic() {
        choice = PlaceBuildingChoice(id: marker.id)
    }

    /// Keeps the picks and the name, stands the picked space here when one was picked (asking first when it's on
    /// the map elsewhere, unless `moving` says the person said Move), then closes.
    private func save(moving: Bool = false) {
        if let space = linkSpace, space != marker.id, !moving, let metres = store.worldSpacePinDistance(space, from: marker.point) {
            moveAsk = WorldSpaceMoveAsk(spaceName: store.worldSpaceName(space), metres: metres)
            return
        }
        store.worldCustomizePlace(marker, choice: choice, name: name, shownName: shownName)
        if let space = linkSpace, space != marker.id {
            store.worldStandSpace(space, inPlaceOf: marker)
        }
        onClose()
    }
}

/// One choice on the Customize sheet: a framed tile, sage with a moss ring when picked, at least 44 pt.
struct WorldCustomizeChip<Content: View>: View {
    let isPicked: Bool
    let label: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        Button(action: action) {
            VStack(spacing: 2) {
                content()
                Text(verbatim: label)
                    .font(.custom(FernletFontName.dmSansBold, size: 12, relativeTo: .caption))
                    .foregroundStyle(WorldPalette.bark)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 6)
            .background(isPicked ? WorldPalette.sage : WorldPalette.paperLight, in: shape)
            .overlay { if isPicked { shape.inset(by: 2).strokeBorder(WorldPalette.moss, lineWidth: 2) } }
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 2))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

/// The small pictures on the Customize sheet's building chips.
nonisolated enum WorldCustomizeChipArt {
    /// A chip's small picture of `look`.
    static func sprite(for look: WorldMarkerLook) -> WorldSprite {
        switch look {
        case .building(let building, let wall, let awning): WorldPlaceBuildingArt.sprite(for: building, wall: wall, awning: awning)
        case .space(let templateID): YourSpacesSprites.sprite(forTemplate: templateID)
        }
    }

    /// Points per pixel for a chip's picture: a building 27 pixels tall, a preset 9.
    static func scale(for look: WorldMarkerLook) -> CGFloat {
        if case .space = look { return 3.5 }
        return 4.0 / 3.0
    }
}

/// A row of colour swatches; a second tap on the picked one returns it to automatic.
struct WorldSwatchRow: View {
    let title: LocalizedStringResource
    let tokens: [(String, UInt32)]
    @Binding var picked: String?
    let spoken: (String) -> String

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .frame(minWidth: 56, alignment: .leading)
            ForEach(tokens, id: \.0) { token, rgb in
                Button { picked = picked == token ? nil : token } label: {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(WorldPalette.rgb(rgb))
                        .frame(width: 32, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorldPalette.ink, lineWidth: 2))
                        .padding(3)
                        .overlay { if picked == token { RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.moss, lineWidth: 3) } }
                        .frame(minWidth: 40, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: spoken(token)))
                .accessibilityAddTraits(picked == token ? .isSelected : [])
            }
        }
    }
}

/// Home's hooks for photos and Customize, as one modifier: a place's photos (with their Customize button when a
/// building opened them, P1), the Customize sheet, and reading the places again when the picks or the spaces change.
struct WorldCustomizeHooks: ViewModifier {
    var store: FernletStore
    @Binding var openPhotoPlace: WorldPhotoPlace?
    let photoMarker: WorldMapMarker?
    @Binding var customizing: WorldMapMarker?
    @Binding var pendingCustomize: WorldMapMarker?
    let onRefresh: () -> Void

    func body(content: Content) -> some View {
        content
            .modifier(WorldPhotoPlacePresenter(store: store, place: $openPhotoPlace, customizes: photoMarker.map(store.worldShownName),
                                               onCustomize: { pendingCustomize = photoMarker; openPhotoPlace = nil },
                                               onDismissed: { customizing = pendingCustomize; pendingCustomize = nil }))
            .modifier(WorldCustomizePresenter(store: store, marker: $customizing, onDismissed: onRefresh))
            .onChange(of: store.worldPlaces.buildingChoices) { onRefresh() }
            .onChange(of: store.settings.workoutLocations) { onRefresh() }
    }
}

/// Presents the Customize sheet over Home for the place it's opened for; `onDismissed` runs once it closes (the
/// map reads its places again: a linked space's spot may have moved).
struct WorldCustomizePresenter: ViewModifier {
    var store: FernletStore
    @Binding var marker: WorldMapMarker?
    var onDismissed: () -> Void = {}

    func body(content: Content) -> some View {
        content.sheet(item: $marker, onDismiss: onDismissed) { opened in
            WorldCustomizePlaceSheet(store: store, marker: opened, shownName: store.worldShownName(of: opened)) { marker = nil }
        }
    }
}

extension FernletStore {
    /// The name the map shows for `marker`: its own, else Apple's given again, else "A place you eat".
    func worldShownName(of marker: WorldMapMarker) -> String {
        if !marker.name.isEmpty { return marker.name }
        return worldPlaces.eatingNames[marker.id] ?? AddressedCopy.plain(WorldPlaceIconCopy.unnamedPlace)
    }

    /// Keeps the person's picks for `marker` and, when they changed it, its name on the map (the same rename as
    /// Where you've been; a workout space is renamed in Your spaces too). A space still standing as its preset
    /// keeps that preset as a pick when renamed, so its picture doesn't change with its name. Nothing in a decoy.
    func worldCustomizePlace(_ marker: WorldMapMarker, choice: PlaceBuildingChoice, name: String, shownName: String) {
        guard !duressSessionActive else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let renamed = !trimmed.isEmpty && trimmed != shownName
        var kept = choice
        if renamed, kept.building == nil, case .space(let templateID)? = marker.look { kept.building = templateID }
        worldPlaces.chooseBuilding(kept)
        guard renamed else { return }
        switch marker.kind {
        case .space:
            guard var location = settings.workoutLocations.first(where: { $0.id == marker.id }) else { return }
            location.name = trimmed
            upsertWorkoutLocation(location)
        case .eatingPlace, .keptGym:
            if renameWorldPlace(marker.id, to: trimmed) == nil {
                worldPlaces.renameEatingPlace(marker.id, to: trimmed)
                worldPlaces.renameKeptPlace(marker.id, to: trimmed)
            }
        }
    }
}

/// The Customize sheet's words (owner-approved 2026-12-01).
nonisolated enum WorldCustomizeCopy {
    static let title = LocalizedStringResource("worldCustomize.title", defaultValue: "Customize",
                                               comment: "World Home: the title of the sheet where the person picks how one of their places looks on the map")
    static let open = LocalizedStringResource("worldCustomize.open", defaultValue: "Customize",
                                              comment: "World Home: the button and VoiceOver action that open the sheet to pick a place's building, colours and name on the map")
    static let cardRow = LocalizedStringResource("worldCustomize.cardRow", defaultValue: "Customize this place",
                                                 comment: "World Home: the last row on a place's card; opens the sheet to pick its building, colours and name on the map")
    static let cardDetail = LocalizedStringResource("worldCustomize.cardDetail", defaultValue: "Building, colours, name on the map",
                                                    comment: "World Home: the line under 'Customize this place' on a place's card")
    static let building = LocalizedStringResource("worldCustomize.building", defaultValue: "Building",
                                                  comment: "World Home, Customize sheet: the heading over the buildings to pick from")
    static let colours = LocalizedStringResource("worldCustomize.colours", defaultValue: "Colours",
                                                 comment: "World Home, Customize sheet: the heading over the wall and awning colours")
    static let wall = LocalizedStringResource("worldCustomize.wall", defaultValue: "Wall",
                                              comment: "World Home, Customize sheet: the label before the building's wall colours")
    static let awning = LocalizedStringResource("worldCustomize.awning", defaultValue: "Awning",
                                                comment: "World Home, Customize sheet: the label before a shop's striped awning colours")
    static let nameOnMap = LocalizedStringResource("worldCustomize.name", defaultValue: "Name on the map",
                                                   comment: "World Home, Customize sheet: the heading over the place's name field")
    static let automatic = LocalizedStringResource("worldCustomize.automatic", defaultValue: "Automatic",
                                                   comment: "World Home, Customize sheet: let Fernlet pick the building from the kind of place and what's logged there")
    static let backToAutomatic = LocalizedStringResource("worldCustomize.reset", defaultValue: "Back to automatic",
                                                         comment: "World Home, Customize sheet: drops the person's building and colour picks")

    /// "Automatic: Noodles" / "Your pick: Noodles", under the preview.
    static func why(look: WorldMarkerLook, picked: Bool) -> String {
        let kind = name(of: look)
        if picked {
            return String(localized: "worldCustomize.why.picked", defaultValue: "Your pick: \(kind)",
                          comment: "World Home, Customize sheet: under the preview when the person picked the building; its name, e.g. 'Your pick: Café'")
        }
        return String(localized: "worldCustomize.why.automatic", defaultValue: "Automatic: \(kind)",
                      comment: "World Home, Customize sheet: under the preview, the building Fernlet picked; its name, e.g. 'Automatic: Noodles'")
    }

    /// A building's short name on its chip.
    static func name(of look: WorldMarkerLook) -> String {
        switch look {
        case .space(let templateID):
            return LocationTemplate.all.first { $0.id == templateID }?.displayName ?? templateID
        case .building(let building, _, _):
            return name(of: building)
        }
    }

    /// A building's short name ("Noodles").
    static func name(of building: PlaceBuilding) -> String {
        switch building {
        case .restaurant: String(localized: "worldCustomize.kind.restaurant", defaultValue: "Restaurant", comment: "World Home, Customize sheet: a building to pick")
        case .noodles: String(localized: "worldCustomize.kind.noodles", defaultValue: "Noodles", comment: "World Home, Customize sheet: a building to pick (a noodle bar)")
        case .cafe: String(localized: "worldCustomize.kind.cafe", defaultValue: "Café", comment: "World Home, Customize sheet: a building to pick")
        case .pizza: String(localized: "worldCustomize.kind.pizza", defaultValue: "Pizza", comment: "World Home, Customize sheet: a building to pick (a pizza place)")
        case .bakery: String(localized: "worldCustomize.kind.bakery", defaultValue: "Bakery", comment: "World Home, Customize sheet: a building to pick")
        case .bar: String(localized: "worldCustomize.kind.bar", defaultValue: "Bar", comment: "World Home, Customize sheet: a building to pick")
        case .iceCream: String(localized: "worldCustomize.kind.iceCream", defaultValue: "Ice cream", comment: "World Home, Customize sheet: a building to pick (an ice cream shop)")
        case .gym: String(localized: "worldCustomize.kind.gym", defaultValue: "Gym", comment: "World Home, Customize sheet: a building to pick")
        case .boxing: String(localized: "worldCustomize.kind.boxing", defaultValue: "Boxing", comment: "World Home, Customize sheet: a building to pick (a boxing gym)")
        case .yoga: String(localized: "worldCustomize.kind.yoga", defaultValue: "Yoga", comment: "World Home, Customize sheet: a building to pick (a yoga studio)")
        case .pool: String(localized: "worldCustomize.kind.pool", defaultValue: "Pool", comment: "World Home, Customize sheet: a building to pick (a swimming pool)")
        }
    }

    /// What VoiceOver says for a colour swatch ("Sage").
    static func colourName(_ token: String) -> String {
        switch token {
        case "cream": String(localized: "worldCustomize.colour.cream", defaultValue: "Cream", comment: "World Home, Customize sheet, VoiceOver: a colour swatch")
        case "sage": String(localized: "worldCustomize.colour.sage", defaultValue: "Sage", comment: "World Home, Customize sheet, VoiceOver: a colour swatch (pale green)")
        case "butter": String(localized: "worldCustomize.colour.butter", defaultValue: "Butter", comment: "World Home, Customize sheet, VoiceOver: a colour swatch (pale yellow)")
        case "rose": String(localized: "worldCustomize.colour.rose", defaultValue: "Rose", comment: "World Home, Customize sheet, VoiceOver: a colour swatch (pale pink)")
        case "sky": String(localized: "worldCustomize.colour.sky", defaultValue: "Sky", comment: "World Home, Customize sheet, VoiceOver: a colour swatch (pale blue)")
        case "stone": String(localized: "worldCustomize.colour.stone", defaultValue: "Stone", comment: "World Home, Customize sheet, VoiceOver: a colour swatch (light grey)")
        case "red": String(localized: "worldCustomize.colour.red", defaultValue: "Red", comment: "World Home, Customize sheet, VoiceOver: an awning colour swatch")
        case "green": String(localized: "worldCustomize.colour.green", defaultValue: "Green", comment: "World Home, Customize sheet, VoiceOver: an awning colour swatch")
        case "blue": String(localized: "worldCustomize.colour.blue", defaultValue: "Blue", comment: "World Home, Customize sheet, VoiceOver: an awning colour swatch")
        case "gold": String(localized: "worldCustomize.colour.gold", defaultValue: "Gold", comment: "World Home, Customize sheet, VoiceOver: an awning colour swatch")
        case "pink": String(localized: "worldCustomize.colour.pink", defaultValue: "Pink", comment: "World Home, Customize sheet, VoiceOver: an awning colour swatch")
        case "plum": String(localized: "worldCustomize.colour.plum", defaultValue: "Plum", comment: "World Home, Customize sheet, VoiceOver: an awning colour swatch")
        default: token
        }
    }
}
