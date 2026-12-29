// HouseholdTableLineViews.swift
// Fernlet
//
// The line about the household's shared table (step 3b) wherever a finished cook or a logged meal shows: under the logged
// strip, on All done, and on the finished-cook card on Food. Where it stands is read again each time it draws, so a tap on Take
// off turns it to "Just your dinner" in its place. With no table there is no line, and each of those is today's. Also the strips
// the table raises itself: after Not now, after Take off and after All eaten.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

extension HouseholdState {
    /// What a strip that is only about a dish is known by.
    static let tableStripIdentifier = "tableToast"

    /// The strip's extra line for a meal that was just logged; `nil` without one.
    func tableToastLine(meal: UUID, type: MealType?) -> FernletToastLine? {
        guard table.isOn, let line = tableActions.line(meal, type) else { return nil }
        return toastLine(line)
    }

    /// The same in words, for what VoiceOver is told when the strip comes up.
    func spokenTableLine(meal: UUID, type: MealType?) -> String? {
        guard table.isOn, let line = tableActions.line(meal, type) else { return nil }
        return HouseholdTableWording.spoken(line, in: table)
    }

    /// The line of the cook of `recipe` that is finished and not answered; `nil` without one.
    func tableCookLine(recipe: UUID) -> FernletToastLine? {
        guard table.isOn, let line = tableActions.cookLine(recipe) else { return nil }
        return toastLine(line)
    }

    /// `line` in words, with its button.
    func toastLine(_ line: HouseholdTableLine) -> FernletToastLine {
        let words = HouseholdTableWording.line(line, in: table)
        return FernletToastLine(text: Text(words.text), detail: words.detail.map { Text($0) }, action: words.action.map { Text($0) }, identifier: "table.line",
                                onAction: { [weak self] in self?.turn(line) }) {
            WorldSpriteView(sprite: HouseholdJoinSprites.pot, scale: 1.8)
        }
    }

    /// Take off, or Put on the table. VoiceOver hears where the dish stands now; a tap that could not be written down is felt.
    private func turn(_ line: HouseholdTableLine) {
        let actions = tableActions
        Task { @MainActor [weak self] in
            let isDone = await actions.turn(line)
            guard let self else { return }
            FernletFeedback.system.play(isDone ? .moved : .failed)
            guard isDone, let now = actions.line(line.mealID, line.meal) else { return }
            FernletAnnouncer.system.announce(.status, resolved: HouseholdTableWording.spoken(now, in: table))
        }
    }

    /// The strip after Not now on All done: the dish with its icon, and the line. No Undo, for nothing was logged. `nil` where
    /// there is no line to show.
    func tableNotNowStrip(_ dish: HouseholdTableNotNow) -> FernletToastItem? {
        guard table.isOn, let line = tableActions.line(dish.mealID, nil) else { return nil }
        let spoken = [dish.dish, HouseholdTableWording.spoken(line, in: table)].joined(separator: ", ")
        var item = FernletToastItem(title: Text(verbatim: dish.dish), spoken: spoken, identifier: Self.tableStripIdentifier, landing: nil) {
            WorldSpriteView(sprite: dish.icon.sprite, scale: 3)
        }
        item.line = { [weak self] in self?.tableToastLine(meal: dish.mealID, type: nil) }
        return item
    }

    /// The strip after Take off or All eaten on the table's pages, with Undo.
    func tableStrip(_ words: LocalizedStringResource, dish: HouseholdTableDish) -> FernletToastItem {
        let actions = tableActions
        return FernletToastItem(title: Text(words), detail: Text(verbatim: dish.name), spoken: [AddressedCopy.plain(words), dish.name].joined(separator: ", "),
                                identifier: Self.tableStripIdentifier, landing: .moved, onUndo: {
            Task { @MainActor in
                if await !actions.putBack(dish.key) { FernletFeedback.system.play(.failed) }
            }
        }) {
            WorldSpriteView(sprite: HouseholdTableWording.icon(dish).sprite, scale: 3)
        }
    }
}

extension FernletToastPresenter {
    /// Takes down a strip about a dish on the table, whoever holds it up; any other stays.
    func takeDownTableStrip() {
        if current?.identifier == HouseholdState.tableStripIdentifier { dismiss() }
    }
}

/// The line by itself, in a section of its own on All done.
struct HouseholdTableLineCard: View {
    let line: FernletToastLine

    var body: some View {
        // The row brings its own height for a finger: the section adds little to it.
        FernletCard { FernletToastLineRow(line).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, -10) }
    }
}
