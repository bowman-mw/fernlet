// HouseholdFoodScanStep.swift
// Fernlet
//
// "How much?" after a scan (household step 2e). Something the person saved themself opens today's sheet. Somebody else's says
// who added it, offers the others with the same barcode where their numbers differ ("Sam saved this one too"), "The label
// looks different", and that only the person sees how much they had. A tap on another one switches to it on the same sheet;
// a version saved here is the one the sheet goes on with. Nothing is stored until Log, and then only in the meal.

import FernletDomainModel
import FernletHousehold
import FernletUI
import FoodCatalog
import SwiftUI

/// The amount sheet for what a scan found.
struct HouseholdFoodScanStep: View {
    var store: FernletStore
    let onCancel: () -> Void
    /// The food on the sheet when Log was tapped, and how much of it.
    let onLog: (FoodItem, LoggedAmount) -> Void
    @State private var scan: FoodScan
    @State private var version: HouseholdFoodVersionDraft?
    private let initialServings: Double

    init(store: FernletStore, scan: FoodScan, onCancel: @escaping () -> Void, onLog: @escaping (FoodItem, LoggedAmount) -> Void) {
        self.store = store
        self.onCancel = onCancel
        self.onLog = onLog
        _scan = State(initialValue: scan)
        initialServings = BarcodeServingMemory.lastServings(for: scan.food.barcode) ?? 1
    }

    private var board: HouseholdFoodBoard { store.household.foods }
    /// The entry of the food on the sheet, while it is somebody else's and the household's products show here.
    private var theirs: HouseholdFoodEntry? { board.isOn ? board.entry(scan.food.id).flatMap { $0.isMine ? nil : $0 } : nil }

    var body: some View {
        BarcodeServingStepView(foodItem: scan.food, initialServings: initialServings, extras: extras, onCancel: onCancel) { onLog(scan.food, $0) }
            .sheet(item: $version) { draft in
                HouseholdFoodEditor(store: store, editing: .version(draft)) { saved in
                    version = nil
                    scan = Self.scan(scan, after: saved, found: saved.barcode.flatMap(store.foodCatalog.scan))
                }
                .worldDesignLanguage()
            }
            // The household is off the screens (left, switched off, the duress code): nothing of somebody else's stays up.
            .onChange(of: board.isOn) { _, isOn in
                guard !isOn else { return }
                version = nil
                if scan.place == .household { onCancel() }
            }
    }

    private var extras: HowMuchExtras {
        guard board.isOn else { return HowMuchExtras() }
        let theirs = theirs
        let hasMore = !scan.others.isEmpty || theirs != nil
        return HowMuchExtras(
            tag: theirs.flatMap(\.addedBy).map { person in
                AnyView(HouseholdRecipeChip(face: board.looks[person.member], isMe: person.isMe, text: Text(HouseholdFoodWording.tag(person))).accessibilityIdentifier("howMuch.addedBy"))
            },
            more: hasMore ? AnyView(HouseholdFoodScanOthers(
                others: scan.others, board: board, makeAVersion: theirs?.key.map { key in { version = store.household.foodActions.versionDraft(key) } },
                pick: { scan = Self.scan(scan, pickingAt: $0) })) : nil,
            note: theirs.map { _ in Text(HouseholdFoodCopy.onlyYouSeeHowMuch) })
    }

    /// The scan after the other one at `index` was picked: the one before takes its place, so the row stays where it was and
    /// now names who saved that.
    static func scan(_ scan: FoodScan, pickingAt index: Int) -> FoodScan {
        guard scan.others.indices.contains(index) else { return scan }
        var others = scan.others
        let picked = others[index]
        others[index] = scan.food
        return FoodScan(food: picked, place: .household, others: others)
    }

    /// The scan after a version was saved: what the same barcode finds now, when that is the person's version, else the version
    /// with the one it was made from beside it.
    static func scan(_ scan: FoodScan, after saved: FoodItem, found: FoodScan?) -> FoodScan {
        if let found, found.food.id == saved.id { return found }
        let others = ([scan.food] + scan.others).filter { !$0.hasSameNumbers(as: saved) }
        return FoodScan(food: saved, place: .own, others: others)
    }
}

/// Under the amount: who else saved this barcode with other numbers, each a tap away, and The label looks different.
private struct HouseholdFoodScanOthers: View {
    let others: [FoodItem]
    let board: HouseholdFoodBoard
    /// Opens the editor of the person's own version; nil where the food on the sheet is theirs.
    let makeAVersion: (() -> Void)?
    let pick: (Int) -> Void

    var body: some View {
        if !others.isEmpty {
            FernletFramedSection {
                // By place, not by food: the row a person tapped keeps VoiceOver's focus, and now names the other one.
                ForEach(Array(others.enumerated()), id: \.offset) { index, food in
                    HouseholdButtonRow(label: label(food)) {
                        FernletFeedback.system.play(.tick)
                        pick(index)
                    }
                    .accessibilityLabel(Text(verbatim: AddressedCopy.plain(title(food)) + ", " + spoken(food)))
                    .accessibilityIdentifier("howMuch.savedToo")
                }
            }
        }
        if let makeAVersion { HouseholdLabelDifferentButton(action: makeAVersion) }
    }

    private func label(_ food: FoodItem) -> HouseholdRowLabel {
        let person = board.tag(food.id) ?? board.listing.me, grams = Self.grams(food)
        return HouseholdRowLabel(icon: .face(person.flatMap { board.looks[$0.member] }, isMe: person?.isMe == true), title: Text(title(food)),
                                 detail: Text("\(serving(food)) · P\(grams.protein)g C\(grams.carbs)g F\(grams.fat)g"))
    }

    /// "Sam saved this one too"; the person's own, after switching away from it, says You.
    private func title(_ food: FoodItem) -> LocalizedStringResource {
        guard let person = board.tag(food.id), !person.isMe else { return HouseholdFoodCopy.youSavedThisToo }
        return HouseholdFoodCopy.savedThisToo(HouseholdRecipeBoard.name(person))
    }

    /// "45 g, protein 5 grams, carbs 31 grams, fat 3 grams".
    private func spoken(_ food: FoodItem) -> String {
        let grams = Self.grams(food)
        return String(localized: "\(serving(food)), protein \(grams.protein) grams, carbs \(grams.carbs) grams, fat \(grams.fat) grams")
    }

    private func serving(_ food: FoodItem) -> String { HouseholdFoodWording.serving(food) ?? AmountText.servings(1) }

    private static func grams(_ food: FoodItem) -> (protein: String, carbs: String, fat: String) {
        let exact = food.exactMacros
        return (MacroGramEntry.display(exact.protein), MacroGramEntry.display(exact.carbs), MacroGramEntry.display(exact.fat))
    }
}
