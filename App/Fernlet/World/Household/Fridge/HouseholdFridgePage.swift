// HouseholdFridgePage.swift
// Fernlet
//
// The fridge, in a household (step 4d): the picture of it, then every tub newest first, each with who cooked it and its age,
// Eat and Gone under it; a tub opens its own page. It clears itself: a tub leaves at the start of its fifth day. Filled only by
// leftovers, from Put away on the table and Leftovers in the Food tray.
//
// The page is there only while there is a fridge: paused, left, or after the duress code, it closes.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What the fridge's page can have open over it, in a DEBUG test scene.
nonisolated enum HouseholdFridgeOpening: Equatable, Sendable {
    /// The sheet for how much of this tub.
    case eat(HouseholdDishKey)
    /// This tub's page.
    case tub(HouseholdDishKey)
}

/// The fridge's page.
///
/// **Equatable, and whoever pushes it applies `.equatable()`:** it has a destination of its own (see `HouseholdTablePage`).
struct HouseholdFridgePage: View, Equatable {
    var store: FernletStore
    /// Hears which meal was added, for the logged strip.
    var reporter = MealLogReporter.none
    /// What opens with the page in a DEBUG test scene, and the moment it plays at.
    var opening: HouseholdFridgeOpening?
    var fixedNow: Date?

    /// Equal on what it draws; the closures are the host's and do not count.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.store === rhs.store && lhs.opening == rhs.opening && lhs.fixedNow == rhs.fixedNow
    }

    @State private var tubKey: HouseholdDishKey?
    @State private var tapped: HouseholdFridgeTub?
    @State private var eating: HouseholdFridgeTub?
    @State private var hasOpened = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fernletToastPresenter) private var toasts

    private var household: HouseholdState { store.household }
    private var board: HouseholdFridgeBoard { store.household.fridge }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = fixedNow ?? timeline.date
            let tubs = board.shown(at: now)
            HouseholdPageColumn {
                HouseholdFridgeScene(tubs: board.sceneTubs(at: now))
                if board.catchUpIsOff { HouseholdFridgeSwitchNotice(device: board.device, turnOn: turnOn) }
                if tubs.isEmpty {
                    HouseholdFridgeNothing()
                } else {
                    // R2: bounded by the tubs a household keeps within 4 days.
                    ForEach(tubs) { HouseholdTubCard(tub: $0, board: board, now: now, handlers: handlers) }
                    HouseholdNote(text: Text(HouseholdFridgeCopy.rule)).accessibilityIdentifier("fridge.rule")
                }
            }
        }
        .fernletPushedPage(HouseholdFridgeCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $tubKey) { key in
            if let tub = board.tub(key) ?? tapped {
                HouseholdFridgeTubPage(store: store, tub: tub, reporter: reporter, fixedNow: fixedNow).equatable()
            }
        }
        .sheet(item: $eating) { tub in
            HouseholdFridgeEatSheet(household: household, tub: tub, reporter: reporter, now: fixedNow ?? Date()).worldDesignLanguage()
        }
        .onAppear(perform: opened)
        .onChange(of: board.isOn, initial: true) { _, isOn in if !isOn { leave() } }
        .accessibilityIdentifier("fridge.page")
    }

    private var handlers: HouseholdTubHandlers {
        .over(household, toasts: toasts, eat: { eating = $0 }, open: { (tapped, tubKey) = ($0, $0.key) })
    }

    private func opened() {
        guard !hasOpened else { return }
        hasOpened = true
        switch opening {
        case .eat(let key): eating = board.tub(key)
        case .tub(let key): (tapped, tubKey) = (board.tub(key), key)
        case nil: break
        }
    }

    private func leave() {
        eating = nil
        dismiss()
    }

    private func turnOn() {
        let actions = household.fridgeActions
        Task { @MainActor in if await !actions.turnOnCatchUp() { FernletFeedback.system.play(.failed) } }
    }
}

/// "Nothing in the fridge", and how things get in.
struct HouseholdFridgeNothing: View {
    var body: some View {
        VStack(spacing: 10) {
            HouseholdHeading(text: Text(HouseholdFridgeCopy.nothing))
            Text(HouseholdFridgeCopy.nothingLine)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
                .accessibilityIdentifier("fridge.nothing")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
    }
}

/// "Catch up in person is off": leftovers neither come nor go on this device, and Turn it on.
struct HouseholdFridgeSwitchNotice: View {
    /// This device's word ("iPhone").
    let device: String
    let turnOn: () -> Void

    var body: some View {
        HouseholdNoticeCard(sprite: WorldSprites.waves, title: Text(HouseholdTableCopy.switchOffTitle), detail: Text(HouseholdFridgeCopy.switchOffLine(device)), buttons: {
            HouseholdSmallButton(title: Text(HouseholdTableCopy.turnItOn), action: turnOn).accessibilityIdentifier("fridge.notice.turnOn")
        })
        .accessibilityIdentifier("fridge.notice")
    }
}

extension HouseholdTubHandlers {
    /// The buttons over the household's actions: Gone is said on the strip, with Undo. `then` runs once a tub has gone.
    @MainActor
    static func over(_ household: HouseholdState, toasts: FernletToastPresenter?, then: @escaping () -> Void = {},
                     eat: @escaping (HouseholdFridgeTub) -> Void, open: @escaping (HouseholdFridgeTub) -> Void) -> HouseholdTubHandlers {
        HouseholdTubHandlers(eat: eat, gone: { tub in
            let actions = household.fridgeActions
            Task { @MainActor in
                guard await actions.gone(tub.key) else {
                    FernletFeedback.system.play(.failed)
                    return
                }
                toasts?.show(household.fridgeStrip(HouseholdFridgeCopy.gone, dish: tub.name, undo: .gone(tub.key)))
                then()
            }
        }, open: open)
    }
}
