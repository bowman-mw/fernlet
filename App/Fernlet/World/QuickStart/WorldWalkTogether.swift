// WorldWalkTogether.swift
// Fernlet
//
// Walks together on the walk's screens (household step 4c; drawings j1-j6, k1-k4, m1-m4): the blue button's card ("Mike is on a
// walk", "Join Mike's walk", "On your walk" with "Walk with Mike", "Friends nearby" and then "Let people join", and "Mike's walk isn't
// close by anymore"), the question as a walk starts (``WorldWalkStartCard``: who is coming along, and whether people may join), the
// walk bar ("Rae came too!", "With Rae", "Ending yours doesn't end Mike's.") and Move's "With Rae". The rules are plain values
// (``WorldWalkTogether``); the store fills ``WorldWalksTogether`` from `HouseholdState.walks`. Nothing here shows in a decoy, or
// without a household.

import FernletDomainModel
import FernletLook
import FernletUI
import Foundation
import SwiftUI

// MARK: - What the card reads

/// A walk to join as the card offers it: whose, and their companion's face.
nonisolated struct WorldWalkOfferRow: Hashable, Sendable {
    /// The walker's device (``HouseholdWalkJoinable/id``).
    let id: String
    /// The walker's first name.
    let name: String
    /// Their companion's look; Sprout's own is drawn without it.
    let look: CompanionAppearance?

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(name)
    }
}

/// Walks together's words on the card, other than its rows.
nonisolated enum WorldWalkCardNote: Equatable, Sendable {
    /// "Mike's walk isn't close by anymore" / "You can start your own.", on top (k3).
    case gone(String)
    /// "Yours keeps going. Mike is added to it.", under the "Walk with" rows (k4).
    case keepsGoing(String)
}

/// What the card knows of walks together.
nonisolated struct WorldWalksTogether: Equatable, Sendable {
    /// The walks close by to join, the earliest first.
    var offers: [WorldWalkOfferRow] = []
    /// Whether the person's own walk is open to others; nil with none, or one that can't be opened.
    var ownWalk: HouseholdWalksSwitch?
    /// The walker whose walk went while the card was open, or was gone when tapped.
    var gone: String?

    /// The board as the card reads it, with the walk that went, `gone`.
    init(_ board: HouseholdWalksBoard, gone: String?) {
        offers = board.offers.map { WorldWalkOfferRow(id: $0.id, name: $0.name, look: $0.look) }
        ownWalk = board.ownWalk
        self.gone = gone
    }

    /// Nothing (tests, scenes).
    init(offers: [WorldWalkOfferRow] = [], ownWalk: HouseholdWalksSwitch? = nil, gone: String? = nil) {
        self.offers = offers
        self.ownWalk = ownWalk
        self.gone = gone
    }
}

/// The card's rules for walks together (household step 4c). Never in a decoy.
///
/// - Not walking, with walks to join: the heading names the walkers, a "Join Mike's walk" row for each leads, then the usual rows
///   (j3, k1, k2). Whether people may join one's own walk is asked after it is chosen, not here (owner, 2026-12-17).
/// - Walking, with walks to join: "On your walk", a "Walk with Mike" row for each, the note, then the card's own rows (k4).
/// - Walking: "Friends nearby" opens the walk to people close by; once it is open, "Let people join" stands there, on, to close it.
/// - A walk that went: its notice on top of whichever card (k3).
nonisolated enum WorldWalkTogether {
    /// `card` with walks together's rows, for `context`.
    static func card(_ card: WorldQuickStartCard?, context: WorldQuickStartContext) -> WorldQuickStartCard? {
        guard let walks = context.walks, !context.isDecoy else { return card }
        switch context.activity {
        case .walking, .running: return walking(card, walks: walks, running: context.activity == .running)
        case .none: return still(card, walks: walks)
        case .workout, .driving: return card
        }
    }

    /// On one's own walk: "Walk with Mike" for each walk close by, the note, then the card's own rows.
    private static func walking(_ card: WorldQuickStartCard?, walks: WorldWalksTogether, running: Bool) -> WorldQuickStartCard? {
        var options = card?.options ?? []
        if let own = walks.ownWalk {
            if own.isOn {
                options.append(.letPeopleJoin(own))
            } else {
                options = options.filter { $0 != .friendsNearby } + [.openWalk]
            }
        }
        guard !walks.offers.isEmpty || !options.isEmpty else { return card }
        return WorldQuickStartCard(heading: card?.heading ?? (running ? .running : .walking), note: card?.note,
                                   options: walks.offers.map { .walkWith($0) } + options,
                                   walkNote: walks.offers.first.map { .keepsGoing($0.name) })
    }

    /// Before a walk, on a card that offers Walk or run together: the walks to join first.
    private static func still(_ card: WorldQuickStartCard?, walks: WorldWalksTogether) -> WorldQuickStartCard? {
        guard let card, card.options.contains(.walkTogether) else { return card }
        let gone = walks.gone.map { WorldWalkCardNote.gone($0) }
        guard walks.offers.isEmpty else {
            return WorldQuickStartCard(heading: .walkers(walks.offers.map(\.name)), note: nil,
                                       options: walks.offers.map { .joinWalk($0) } + card.options, walkNote: gone)
        }
        return WorldQuickStartCard(heading: card.heading, note: card.note, options: card.options, walkNote: gone)
    }
}

// `nonisolated` like the type: WorldQuickStartCopy (nonisolated) calls it, and Xcode 26's default MainActor
// isolation otherwise makes the extension's members main-actor isolated (a hard error there, accepted by Xcode 27).
nonisolated extension WorldWalkTogether {
    /// Whether `option` is the switch "Let people join".
    static func isSwitch(_ option: WorldQuickStartOption) -> Bool {
        if case .letPeopleJoin = option { return true }
        return false
    }
}

// MARK: - The card's words

extension WorldQuickStartOption {
    /// The walker of a "Join" or "Walk with" row; nil for every other choice.
    nonisolated var walker: WorldWalkOfferRow? {
        switch self {
        case .joinWalk(let row), .walkWith(let row): row
        default: nil
        }
    }
}

/// Walks together's rows' words, for ``WorldQuickStartCopy``.
nonisolated enum WorldWalkTogetherCopy {
    /// A row's name.
    static func title(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .joinWalk(let row): AddressedCopy.plain(HouseholdWalksCopy.join(row.name))
        case .walkWith(let row): AddressedCopy.plain(HouseholdWalksCopy.walkWith(row.name))
        default: AddressedCopy.plain(HouseholdWalksCopy.letPeopleJoin)
        }
    }

    /// A row's line.
    static func detail(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .letPeopleJoin(let letJoin): AddressedCopy.plain(reach(letJoin.reach))
        case .openWalk: AddressedCopy.plain(HouseholdWalksCopy.openWalk)
        default: AddressedCopy.plain(HouseholdWalksCopy.closeBy)
        }
    }

    /// Who can join, under the switch.
    static func reach(_ reach: HouseholdWalksReach) -> LocalizedStringResource {
        switch reach {
        case .householdAndHangout(let name): HouseholdWalksCopy.reach(household: name)
        case .hangoutOnly(let name): HouseholdWalksCopy.reachHangoutOnly(household: name)
        }
    }
}

// MARK: - The card's rows

/// "Let people join", as a walk starts and on the walking card: the card's row frame with a switch. One stop for VoiceOver: its name, who can join, on or off.
struct WorldWalkLetJoinRow: View {
    let letJoin: HouseholdWalksSwitch
    let onToggle: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { letJoin.isOn }, set: { onToggle($0) })) {
            HStack(spacing: 11) {
                WorldSpriteView(sprite: WorldSprites.pair, scale: 3)
                    .frame(width: 44, height: 44)
                    .background(WorldQuickStartPalette.teal, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(HouseholdWalksCopy.letPeopleJoin)
                        .font(WorldQuickStartType.optionTitle)
                    Text(WorldWalkTogetherCopy.reach(letJoin.reach))
                        .font(WorldQuickStartType.optionDetail)
                }
                .foregroundStyle(WorldPalette.bark)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(WorldPalette.sage)
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))
        .frame(minHeight: 54)
        .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(WorldPalette.ink, lineWidth: 3))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("world.quickStart.letPeopleJoin")
    }
}

/// The face on a "Join" or "Walk with" row, in the row's icon tile.
struct WorldWalkOfferFace: View {
    let row: WorldWalkOfferRow
    let leads: Bool

    var body: some View {
        HouseholdFace(look: row.look, scale: 2)
            .frame(width: 44, height: 44)
            .background(leads ? WorldQuickStartPalette.tileOnTeal : WorldPalette.paper, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// "Mike's walk isn't close by anymore" / "You can start your own.", on top of the card (k3).
struct WorldWalkGoneNotice: View {
    let name: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            WorldSpriteView(sprite: WorldSprites.pair, scale: 2, tint: WorldPalette.iconInk)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(HouseholdWalksCopy.notCloseBy(name))
                    .font(WorldQuickStartType.optionTitle)
                Text(HouseholdWalksCopy.startYourOwn)
                    .font(WorldQuickStartType.optionDetail)
            }
            .foregroundStyle(WorldPalette.bark)
            .fernletWrappingText()
            Spacer(minLength: 0)
        }
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))
        .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(WorldPalette.ink, lineWidth: 3))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("world.quickStart.walkGone")
    }
}

/// "Yours keeps going. Mike is added to it.", under the "Walk with" rows (k4).
struct WorldWalkKeepsGoingNote: View {
    let name: String

    var body: some View {
        Text(HouseholdWalksCopy.keepsGoing(name))
            .font(WorldQuickStartType.note)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .accessibilityIdentifier("world.quickStart.keepsGoing")
    }
}

// MARK: - The walk bar

/// The walk bar's people line (j4, j5): "Rae came too!" for 30 seconds, then "With Rae"; on a walk that joined Mike's, "With Mike"
/// and "Ending yours doesn't end Mike's." Its own element for VoiceOver ("Rae came too!" is said once, by the store).
struct WorldWalkTogetherLine: View {
    /// Who walks with the person.
    let walkedWith: [String]
    /// "Rae came too!" while it stands.
    let cameToo: String?
    /// Whose walk this one joined.
    let joined: String?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let cameToo { line(HouseholdWalksCopy.cameToo(cameToo), note: nil) }
            if !walkedWith.isEmpty { line(HouseholdWalksCopy.with(walkedWith), note: joined.map(HouseholdWalksCopy.endingYours)) }
        }
        .accessibilityIdentifier("world.walkBar.walkedWith")
    }

    /// One line with the people icon, and its small note.
    private func line(_ words: LocalizedStringResource, note: LocalizedStringResource?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            WorldSpriteView(sprite: WorldSprites.pair, scale: 2, tint: WorldPalette.iconInk)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(words)
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                if let note {
                    Text(note)
                        .font(FernletFramedFont.note)
                        .foregroundStyle(look?.dim ?? WorldPalette.dim)
                }
            }
            .fernletWrappingText()
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The walk bar's words with the people line under them (household step 4c), when somebody walks with the person.
    func withWalkedWith(_ board: HouseholdWalksBoard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            self
            if !board.walkedWith.isEmpty || board.cameToo != nil {
                WorldWalkTogetherLine(walkedWith: board.walkedWith, cameToo: board.cameToo?.name, joined: board.joined)
            }
        }
    }
}

// MARK: - Move

/// Move's caption for the people a walk was walked with (j6): "With Rae", the people icon, on sage, small. Not editable.
struct HouseholdWalkedWithCaption: View {
    /// The names on the workout.
    let names: [String]
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 5) {
            WorldSpriteView(sprite: WorldSprites.pair, scale: 1, tint: look?.text ?? WorldPalette.bark)
                .accessibilityHidden(true)
            Text(HouseholdWalksCopy.with(names))
                .font(FernletFramedFont.note.weight(.semibold))
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("household.walks.caption")
    }
}

// MARK: - The map's tick

/// While the card or a walk is up, walks together is read again every few seconds (the hangout's offers age out, the radio's
/// people come and go, "came too" gives way to "With Rae"); and a walk that went while the card showed it is said on the card.
struct WorldWalksWatch: ViewModifier {
    let store: FernletStore
    /// Whether the card or a walk is up.
    let isUp: Bool
    /// Whether the card is open.
    let cardIsOpen: Bool
    /// The walk that went, said on the card.
    @Binding var gone: String?
    @State private var shown: [WorldWalkOfferRow] = []

    /// How often it is read again.
    static let every: Duration = .seconds(5)

    func body(content: Content) -> some View {
        content
            .task(id: isUp) {
                guard isUp else { return }
                // R2: ends when the card and the walk are gone (the task is cancelled) or after four hours of ticks.
                for _ in 0 ..< 2_880 {
                    store.householdWalksTick()
                    do { try await Task.sleep(for: Self.every) } catch { return }
                }
            }
            .onChange(of: store.household.walks.offers.map(\.id)) { _, ids in
                let now = store.household.walks.offers
                if cardIsOpen, let went = shown.first(where: { !ids.contains($0.id) }) { gone = went.name }
                shown = now.map { WorldWalkOfferRow(id: $0.id, name: $0.name, look: $0.look) }
            }
            .onChange(of: cardIsOpen) { _, isOpen in
                if !isOpen { gone = nil }
                shown = store.household.walks.offers.map { WorldWalkOfferRow(id: $0.id, name: $0.name, look: $0.look) }
            }
    }
}
