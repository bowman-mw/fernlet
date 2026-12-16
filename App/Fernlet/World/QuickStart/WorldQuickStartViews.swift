import FernletDomainModel
import FernletUI
import SwiftUI
import WorldMapStore

/// The quick start's teal, the one colour the blue button and its leading choice wear (the design
/// kit's `--g-teal` family). Dark mode deepens it, so the cream text on the leading choice clears AA
/// (4.5:1 for its 13.5-pt line) where the kit's dark teal would not.
nonisolated enum WorldQuickStartPalette {
    /// The button's face and the leading choice's fill.
    static let teal = WorldPalette.adaptive(light: 0x5FB8C9, dark: 0x2C6B78)
    /// The button's frame.
    static let tealEdge = WorldPalette.adaptive(light: 0x24505E, dark: 0x0E2B33)
    /// The inset shade along the bottom.
    static let tealLow = WorldPalette.adaptive(light: 0x3F95A8, dark: 0x1F525D)
    /// The inset light along the button's top.
    static let tealHigh = WorldPalette.adaptive(light: 0x9ADDEA, dark: 0x4C93A2)
    /// Text on the leading choice: deep teal on light (6.1:1), cream on dark.
    static let onTeal = WorldPalette.adaptive(light: 0x10303A, dark: 0xF2FBFD)
    /// The icon tile on the leading choice.
    static let tileOnTeal = Color(.sRGB, red: 36 / 255, green: 80 / 255, blue: 94 / 255, opacity: 0.55)
}

/// The quick start's type: DM Sans throughout, as the approved card draws it (heading 19 pt bold,
/// choice names 16 pt bold, lines 13.5 to 14 pt), each scaling with Dynamic Type.
nonisolated enum WorldQuickStartType {
    static let heading = Font.custom(FernletFontName.dmSansBold, size: 19, relativeTo: .title3)
    static let note = Font.custom(FernletFontName.dmSans, size: 14, relativeTo: .subheadline)
    static let optionTitle = FernletFramedFont.button
    static let optionDetail = FernletFramedFont.note
}

/// The blue quick-start button, bottom right over the map (design `b1-home-day`: 60 × 60 pt, teal in
/// its own dark frame, a white pixel icon). It quick-starts what the person usually does where they
/// stand (``WorldQuickStart``); it never badges, buzzes or notifies. When its action changes to the
/// camera, a workout or a run, the word slides out beside it for 30 seconds, every time
/// (``WorldQuickStartLabel``), and VoiceOver hears "Quick start, Camera" as its name.
struct WorldQuickStartButton: View {
    let glyph: WorldQuickStartGlyph
    /// What VoiceOver hears after the name when the button has news ("Sam is nearby. Start a hangout
    /// or an activity."), nil otherwise.
    var spokenStatus: String? = nil
    /// "Trip to Honolulu" on the day of a calendar flight, at its airport (World-Airports-Spec §10.7): it slides
    /// out for 3 seconds, and the name says it ("Quick start, Trip to Honolulu").
    var tripLabel: String? = nil
    /// "Check in at the Ace" after a drive ended at a hotel (owner, 2026-11-15), or "Log a meal here" / "Start a
    /// workout here" on arriving at a restaurant or gym (owner, 2026-11-27): it slides out for 30 seconds, and the
    /// name says it ("Quick start, Check in at the Ace").
    var checkInLabel: String? = nil
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            WorldSpriteView(sprite: Self.sprite(for: glyph), scale: dynamicTypeSize.isAccessibilitySize ? 5 : 4)
                .frame(width: 60, height: 60)
                .background(WorldQuickStartPalette.teal, in: RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottom) { WorldQuickStartPalette.tealLow.frame(height: 4).padding(.horizontal, 3).padding(.bottom, 3) }
                .overlay(alignment: .top) { WorldQuickStartPalette.tealHigh.frame(height: 3).padding(.horizontal, 3).padding(.top, 3) }
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldQuickStartPalette.tealEdge, lineWidth: 3))
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(.sRGB, red: 20 / 255, green: 40 / 255, blue: 50 / 255, opacity: 0.4)).offset(y: 3)
                }
        }
        .buttonStyle(.plain)
        // Refinement 6 (`ref-blue-how`): the action's word slides out when it changes; the name always says it.
        .worldQuickStartLabel(for: glyph, tripTo: tripLabel, checkIn: checkInLabel)
        .accessibilityLabel(Text(verbatim: WorldQuickStartLabel.buttonName(for: glyph, trip: tripLabel ?? checkInLabel)))
        .accessibilityValue(Text(verbatim: spokenStatus ?? ""))
        .accessibilityHint(Text(WorldQuickStartCopy.buttonHint))
        .accessibilityInputLabels([Text(WorldQuickStartCopy.buttonLabel)])
        .accessibilityIdentifier("world.quickStart")
    }

    /// The pixel icon for each glyph.
    static func sprite(for glyph: WorldQuickStartGlyph) -> WorldSprite {
        switch glyph {
        case .walk: WorldSprites.pair
        case .space: WorldSprites.dumbbell
        case .rest: WorldSprites.rest
        case .camera: WorldSprites.disposableCamera
        case .trail: WorldSprites.tree
        case .run: WorldSprites.runner
        case .friends: WorldSprites.pair
        case .eat: WorldSprites.bowl
        case .car: WorldDriveSprites.car
        case .transit(let label): WorldDriveSprites.sprite(for: label)
        }
    }
}

/// The card the blue button opens (the design's `.qs` card, `b1-qs-*`): paper in a 3-pt ink frame over
/// the map's bottom right, the heading with a ✕, the line, and the choices, the first leading in teal.
struct WorldQuickStartCardView: View {
    let card: WorldQuickStartCard
    let onChoose: (WorldQuickStartOption) -> Void
    let onClose: () -> Void
    /// The household whose home gym today's plan is for, where the card starts that plan (step 3d).
    var household: HouseholdState?
    /// The household's house card's row (step 4a): "Sprout's house is here" and Manage; nil on every other card.
    var houseRow: WorldQuickStartHouseRow?
    /// "Coming along?" and the household's pets (step 4b), on a card that offers Walk or run together; nil without pets.
    var comingAlong: WorldWalkPetsPick?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Over the map the card grows with text size up to the first accessibility size (the approved
        // largest-text card), and scrolls when its choices outgrow the space above the blue button.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .scrollBounceBehavior(.basedOnSize)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 370 : 316, alignment: .leading)
        .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(WorldPalette.ink, lineWidth: 3))
        .background {
            RoundedRectangle(cornerRadius: 13).fill(Color(.sRGB, red: 40 / 255, green: 20 / 255, blue: 8 / 255, opacity: 0.35)).offset(y: 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("world.quickStart.card")
    }

    /// The heading with its ✕, the line, and the choices.
    private var content: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: WorldQuickStartCopy.heading(card.heading))
                    .font(WorldQuickStartType.heading)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                FernletCloseButton(action: onClose)
            }
            if let note = card.note {
                Text(verbatim: WorldQuickStartCopy.note(note))
                    .font(WorldQuickStartType.note.weight(note == .restingCounts ? .semibold : .regular))
                    .foregroundStyle(note == .restingCounts ? WorldPalette.bark : WorldPalette.dim)
                    .fernletWrappingText()
            }
            if let household { HouseholdGymPlanCard(household: household) }
            if let houseRow {
                WorldCloseUpHomeLine(sprite: HouseholdHouseSprites.house2, scale: 2,
                                     line: AddressedCopy.plain(HouseholdHouseCopy.houseIsHere(houseRow.companion)), onManage: houseRow.onManage)
            }
            if case .gone(let name) = card.walkNote { WorldWalkGoneNotice(name: name) }
            ForEach(Array(card.options.enumerated()), id: \.element) { index, option in
                if option == .goIntoHouse {
                    WorldQuickStartGoButton(title: WorldQuickStartCopy.title(option)) { onChoose(option) }
                } else if case .letPeopleJoin(let letJoin) = option {
                    WorldWalkLetJoinRow(letJoin: letJoin) { _ in onChoose(option) }
                } else {
                    WorldQuickStartOptionRow(option: option, leads: Self.leads(option, at: index)) { onChoose(option) }
                }
                if case .keepsGoing(let name) = card.walkNote, isLastWalkWith(index) { WorldWalkKeepsGoingNote(name: name) }
            }
            if let comingAlong { WorldWalkPetsCardChips(pick: comingAlong) }
        }
        .padding(12)
    }

    /// Whether a choice leads (teal): the first, and every walk to join or to walk with, as the drawings frame them (household
    /// step 4c, k1).
    nonisolated static func leads(_ option: WorldQuickStartOption, at index: Int) -> Bool {
        index == 0 || option.walker != nil
    }

    /// Whether the row at `index` is the last "Walk with" row (household step 4c), the note's place.
    private func isLastWalkWith(_ index: Int) -> Bool {
        guard case .walkWith = card.options[index] else { return false }
        return index + 1 == card.options.count || card.options[index + 1].walker == nil
    }
}

/// The household's house card's row (step 4a): whose house it is, and what Manage does.
struct WorldQuickStartHouseRow {
    /// The companion's name, for "Sprout's house is here".
    let companion: String
    /// Opens Homes and hotels.
    let onManage: () -> Void
}

/// "Go in" on the household's house card (step 4a): one teal button, the house's way in.
struct WorldQuickStartGoButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(WorldQuickStartType.optionTitle)
                .foregroundStyle(WorldQuickStartPalette.onTeal)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(WorldQuickStartPalette.teal, in: RoundedRectangle(cornerRadius: 11))
                .overlay(alignment: .bottom) { WorldQuickStartPalette.tealLow.frame(height: 4).padding(.horizontal, 3).padding(.bottom, 3) }
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(WorldPalette.ink, lineWidth: 3))
                .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("world.quickStart.goIntoHouse")
    }
}

/// One choice: its pixel icon in a teal tile, its name and its line. The leading choice is teal.
struct WorldQuickStartOptionRow: View {
    let option: WorldQuickStartOption
    let leads: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                if let walker = option.walker {
                    WorldWalkOfferFace(row: walker, leads: leads)
                } else {
                    WorldSpriteView(sprite: Self.sprite(for: option), scale: 3)
                        .frame(width: 44, height: 44)
                        .background(leads ? WorldQuickStartPalette.tileOnTeal : WorldQuickStartPalette.teal,
                                    in: RoundedRectangle(cornerRadius: 9))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: WorldQuickStartCopy.title(option))
                        .font(WorldQuickStartType.optionTitle)
                    Text(verbatim: WorldQuickStartCopy.detail(option))
                        .font(WorldQuickStartType.optionDetail)
                }
                .foregroundStyle(leads ? WorldQuickStartPalette.onTeal : WorldPalette.bark)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))
            .frame(minHeight: 54)
            .background(leads ? WorldQuickStartPalette.teal : WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 11))
            .overlay(alignment: .bottom) {
                if leads { WorldQuickStartPalette.tealLow.frame(height: 4).padding(.horizontal, 3).padding(.bottom, 3) }
            }
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(WorldPalette.ink, lineWidth: 3))
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityInputLabels([Text(verbatim: WorldQuickStartCopy.title(option))])
        .accessibilityIdentifier("world.quickStart.\(Self.identifier(for: option))")
    }

    /// The pixel icon for a choice.
    static func sprite(for option: WorldQuickStartOption) -> WorldSprite {
        switch option {
        case .todaysPlan, .suggestWorkout, .backToWorkout: WorldSprites.dumbbell
        case .gentleStretch: WorldSprites.rest
        case .walkTogether: WorldSprites.pair
        case .walkSavedLine: WorldSprites.tree
        case .runSavedLine: WorldSprites.runner
        case .sessionCamera, .soloCamera: WorldSprites.disposableCamera
        case .takeATrip, .endTrip: WorldAirportSprites.suitcase
        case .startSession: WorldSprites.pair
        case .startActivity: FriendsSprites.flag
        case .friendsNearby: WorldSprites.face
        case .logUsual, .findMenu: WorldSprites.bowl
        case .loopFromDoor: WorldSprites.shoe
        case .cookSomething: WorldSprites.bowlInk
        case .customizePlace: WorldSprites.pen
        case .goIntoHouse: HouseholdHouseSprites.house2
        case .roomWorkout: WorldPlaceSprites.suitcase
        case .checkIn: WorldPlaceSprites.hotel
        case .arrival(let choice): Self.sprite(for: choice)
        case .endRide, .rideKind(nil): WorldDriveSprites.car
        case .rideKind(let label?): WorldDriveSprites.sprite(for: label)
        case .rideIs(let label, _): WorldDriveSprites.sprite(for: label)
        case .joinWalk, .walkWith, .letPeopleJoin: WorldSprites.pair
        }
    }

    /// The pixel icon for a choice on arrival at a restaurant (the bowl) or a gym (the dumbbell).
    static func sprite(for choice: WorldArrivalChoice) -> WorldSprite {
        switch choice {
        case .logMeal, .findMenu: WorldSprites.bowl
        case .startPlan, .logWorkout, .suggestWorkout: WorldSprites.dumbbell
        }
    }

    /// A stable accessibility identifier per kind of choice (a frozen token).
    static func identifier(for option: WorldQuickStartOption) -> String {
        switch option {
        case .todaysPlan: "todaysPlan"
        case .suggestWorkout: "suggest"
        case .gentleStretch: "gentleStretch"
        case .walkTogether: "walk"
        case .walkSavedLine: "savedLine"
        case .runSavedLine: "savedRun"
        case .sessionCamera: "sessionCamera"
        case .soloCamera: "soloCamera"
        case .backToWorkout: "backToWorkout"
        case .takeATrip: "takeATrip"
        case .endTrip: "endTrip"
        case .startSession: "startSession"
        case .startActivity: "startActivity"
        case .friendsNearby: "friendsNearby"
        case .logUsual: "logUsual"
        case .findMenu: "findMenu"
        case .loopFromDoor: "loopFromDoor"
        case .cookSomething: "cookSomething"
        case .customizePlace: "customizePlace"
        case .goIntoHouse: "goIntoHouse"
        case .roomWorkout: "roomWorkout"
        case .checkIn: "checkIn"
        case .arrival(.logMeal): "arrival.logMeal"
        case .arrival(.findMenu): "arrival.findMenu"
        case .arrival(.startPlan): "arrival.startPlan"
        case .arrival(.logWorkout): "arrival.logWorkout"
        case .arrival(.suggestWorkout): "arrival.suggestWorkout"
        case .endRide: "endRide"
        case .rideKind: "rideKind"
        case .rideIs(let label, _): "rideIs.\(label)"
        case .joinWalk: "joinWalk"
        case .walkWith: "walkWith"
        case .letPeopleJoin: "letPeopleJoin"
        }
    }
}
