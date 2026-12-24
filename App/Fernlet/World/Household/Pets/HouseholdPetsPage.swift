// HouseholdPetsPage.swift
// Fernlet
//
// Pets (step 4b; the drawings' `q1`, `l1`, `z1`, `z2`, `q7`): the house's room with the pets in it, a row for each pet with its
// line ("Biscuit had a walk today" until midnight, else its kind) and Edit look, this device's switch "Show when they've had a
// walk" (not there for somebody living alone; off and with its iCloud line without iCloud), then Add a pet, or "Room for 6 pets"
// once six live here. Pets are never hungry or sad; they stand in the room and are not on the map.
//
// The page is a snapshot taken as it opens: a pet added or changed here shows at once, the walk line from the next opening.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What the look page is open on.
nonisolated struct HouseholdPetLookTarget: Equatable, Sendable {
    /// The pet, or nil for a new one.
    var pet: HouseholdPetEntry?
    /// The look it opens with.
    var look: HouseholdPetLook
    /// The tab it opens on.
    var tab = HouseholdPetLookTab.coat
    /// Whether the remove prompt opens with it (a DEBUG test scene).
    var asksToRemove = false
}

/// Pets.
///
/// **Equatable, and whoever shows it applies `.equatable()`:** the stack rebuilds a page from its destination closure on each of its
/// updates, with new closures; this one has a destination of its own and would loop (see `HouseholdGroceryPage`).
struct HouseholdPetsPage: View, Equatable {
    let board: HouseholdPetsBoard
    var actions = HouseholdPetsActions.inert
    /// What the look page opens on with the page, in a DEBUG test scene.
    var opensLook: HouseholdPetLookTarget?
    /// Whether Add a pet opens with the page, in a DEBUG test scene.
    var opensAdd = false

    /// Equal on what it draws; the closures are the host's and do not count.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.board == rhs.board && lhs.opensLook == rhs.opensLook && lhs.opensAdd == rhs.opensAdd
    }

    @State private var target: HouseholdPetLookTarget?
    @State private var showsLook = false
    @State private var showsAdd = false
    @State private var picked: HouseholdPetKind?
    @State private var hasOpened = false
    /// This device's switch as set here, until the board has it.
    @State private var walkLine: Bool?
    /// The pets as changed here since the page opened.
    @State private var mine: [HouseholdPetEntry]?

    var body: some View {
        let pets = mine ?? board.pets
        TimelineView(.everyMinute) { timeline in
            HouseholdPageColumn {
                if let notice = board.notice, notice != .noICloud || board.walkSwitch != .needsICloud {
                    HouseholdHouseNotice(notice: notice, household: board.household, device: board.device)
                        .accessibilityIdentifier("household.pets.notice")
                }
                HouseholdHouseRoomScene(room: board.room, people: board.people, pets: pets.map(\.look),
                                        isEvening: Self.isEvening(board, at: timeline.date), picture: HouseholdPetsCopy.picture)
                if !pets.isEmpty { rows(pets) }
                switchSection
                addOrFull(count: pets.count)
            }
        }
        .fernletPushedPage(HouseholdPetsCopy.title)
        .navigationDestination(isPresented: $showsLook) { look }
        .sheet(isPresented: $showsAdd, onDismiss: openPicked) {
            HouseholdPetAddSheet { kind in picked = kind }.worldDesignLanguage()
        }
        .onAppear(perform: opened)
        .onChange(of: board.pets) { _, _ in mine = nil }
        .accessibilityIdentifier("household.pets.page")
    }

    /// Whether to draw the evening: the board's when it says, else dusk and night by the clock.
    static func isEvening(_ board: HouseholdPetsBoard, at date: Date) -> Bool {
        board.isEvening ?? [.dusk, .night].contains(CompanionDayPhase.current(date: date))
    }

    private func opened() {
        guard !hasOpened else { return }
        hasOpened = true
        if let opensLook {
            target = opensLook
            showsLook = true
        } else if opensAdd {
            showsAdd = true
        }
    }

    // MARK: - Rows

    private func rows(_ pets: [HouseholdPetEntry]) -> some View {
        FernletFramedSection(header: nil) {
            // R2: six pets at most.
            ForEach(pets) { pet in
                HouseholdPetRow(pet: pet, editLook: board.mayWrite ? { open(pet) } : nil)
            }
        }
    }

    private func open(_ pet: HouseholdPetEntry) {
        target = HouseholdPetLookTarget(pet: pet, look: pet.look)
        showsLook = true
    }

    /// After the add sheet closed on a kind: the new pet's look.
    private func openPicked() {
        guard let kind = picked else { return }
        picked = nil
        target = HouseholdPetLookTarget(pet: nil, look: HouseholdPetAddSheet.sample(kind), tab: .coat)
        showsLook = true
    }

    // MARK: - The switch

    @ViewBuilder private var switchSection: some View {
        switch board.walkSwitch {
        case .hidden:
            EmptyView()
        case .needsICloud:
            HouseholdPetsWalkSwitchRow(isOn: .constant(false), line: HouseholdPetsCopy.switchNeedsICloud)
                .disabled(true)
            HouseholdNote(text: Text(HouseholdPetsCopy.waitNote(board.device)))
                .accessibilityIdentifier("household.pets.waitNote")
        case .off, .on:
            HouseholdPetsWalkSwitchRow(isOn: Binding(get: { walkLine ?? (board.walkSwitch == .on) }, set: { isOn in
                walkLine = isOn
                actions.setWalkLine(isOn)
            }), line: HouseholdPetsCopy.switchLine)
            .disabled(!board.mayWrite)
        }
    }

    // MARK: - Add a pet

    @ViewBuilder private func addOrFull(count: Int) -> some View {
        if board.isFull || count >= HouseholdBounds.maxPets {
            HouseholdNoticeCard(sprite: HouseholdHouseSprites.paw, title: Text(HouseholdPetsCopy.fullTitle(HouseholdBounds.maxPets)),
                                detail: Text(HouseholdPetsCopy.fullLine))
                .accessibilityIdentifier("household.pets.full")
        } else if board.mayWrite {
            HouseholdPageButton(title: Text(HouseholdPetsCopy.add), sprite: WorldSprites.plus) { showsAdd = true }
                .accessibilityIdentifier("household.pets.add")
        }
    }

    // MARK: - The look

    @ViewBuilder private var look: some View {
        if let target {
            HouseholdPetLookPage(household: board.household, pet: target.pet, start: target.look, tab: target.tab, mayWrite: board.mayWrite,
                                 asksToRemove: target.asksToRemove,
                                 write: { look in written(look, for: target.pet) },
                                 remove: { removed(target.pet) },
                                 report: { reason in reported(target.pet, reason) })
                .equatable()
        }
    }

    private func written(_ look: HouseholdPetLook, for pet: HouseholdPetEntry?) {
        var pets = mine ?? board.pets
        if let pet, let index = pets.firstIndex(where: { $0.id == pet.id }) {
            pets[index].look = look
            actions.change(pet.id, look)
        } else if pet == nil {
            actions.add(look)
        }
        mine = pets
    }

    private func removed(_ pet: HouseholdPetEntry?) {
        guard let pet else { return }
        mine = (mine ?? board.pets).filter { $0.id != pet.id }
        actions.remove(pet.id)
    }

    private func reported(_ pet: HouseholdPetEntry?, _ reason: ReportReason) {
        guard let pet else { return }
        var pets = mine ?? board.pets
        if let index = pets.firstIndex(where: { $0.id == pet.id }) { pets[index].isReported = true }
        mine = pets
        actions.report(pet.id, reason)
    }
}

/// "Show when they've had a walk", with its line: one stop for VoiceOver, its name, its line, then on or off.
struct HouseholdPetsWalkSwitchRow: View {
    @Binding var isOn: Bool
    let line: LocalizedStringResource

    var body: some View {
        FernletFramedSection(header: nil) {
            Toggle(isOn: $isOn) {
                HouseholdRowLabel(icon: .sprite(WorldSprites.shoe), title: Text(HouseholdPetsCopy.switchTitle), detail: Text(line))
            }
            .accessibilityIdentifier("household.pets.walkSwitch")
        }
    }
}
