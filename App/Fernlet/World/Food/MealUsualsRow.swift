import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Log meal's usuals, under the three helpers (owner, 2026-12-02): the meals logged at least twice in
/// the chosen meal cell, as one or two rows of five framed slots. One tap logs a usual as it was last
/// time; press and hold offers "Don't show here", and "Hidden meals" under the row brings one back
/// (owner, 2026-12-19).
///
/// With no usuals for the cell it draws five dashed empty slots and says how a meal lands here. The
/// rows come from ``MealUsualsBoard``, worked out when the sheet opens: this view ranks nothing.
///
/// **Equatable, and Log meal applies `.equatable()`.** The sheet's body runs on every keystroke in "What
/// did you eat?", and its closures are new each time; equality ignores them, so the usuals are not drawn
/// again while the person types unless the chosen cell, its row or the hidden meals really changed.
struct MealUsualsSection: View, Equatable {
    /// The chosen meal cell: it words the label and the empty line.
    let type: MealType
    /// The cell's usuals, in display order (at most ``MealUsuals/limit``).
    let usuals: [MealUsual]
    /// Where the row leans (a known place the person is at, or after a workout), or nil: it names the
    /// tag beside the label and marks the usuals logged there before, which the board already put first.
    var lean: MealUsualsContext?
    /// The meals taken off every cell's row, with a name to show; none, and there is no line for them.
    var hidden: [HiddenMealUsual] = []
    /// A usual was tapped: log it again.
    let onLog: (MealUsual) -> Void
    /// "Don't show here" was chosen for a usual.
    let onHide: (MealUsual) -> Void
    /// "Show again" was chosen for a hidden usual.
    let onShow: (HiddenMealUsual) -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Slots per row at the standard text sizes.
    static let columns = 5

    /// The same section while the cell, its usuals and the hidden ones are the same; the three actions are ignored (they
    /// only reach the sheet's own state, which a skipped body still reaches through them).
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.type == rhs.type && lhs.usuals == rhs.usuals && lhs.lean == rhs.lean && lhs.hidden == rhs.hidden
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if usuals.isEmpty {
                emptySlots
                caption(Text(MealUsualsCopy.emptyHint(for: type)))
            } else {
                slots
                caption(Text("Tap one to log it as it was last time."))
            }
            if !hidden.isEmpty { MealUsualsHiddenMenu(hidden: hidden, onShow: onShow) }
        }
    }

    /// The label, and beside it the tag that says where the row leans. The tag shows only when a usual in
    /// this cell was logged there before, so it never names a place the row does not lean toward. Under
    /// the label at the accessibility text sizes.
    private var header: some View {
        AdaptiveStack(spacing: 8, horizontalAlignment: .leading) {
            SectionLabel(MealUsualsCopy.title(for: type))
            if let lean, usuals.contains(where: { lean.preferredNames.contains($0.key) }) {
                Spacer(minLength: 0)
                MealUsualsLeanTag(lean: lean)
            }
        }
    }

    /// The mark a usual wears when it was logged where the row leans, or nil.
    private func mark(for usual: MealUsual) -> WorldSprite? {
        guard let lean, lean.preferredNames.contains(usual.key) else { return nil }
        return MealUsualsLeanArt.sprite(for: lean.kind)
    }

    /// The usuals in five equal columns; one under another at the accessibility text sizes. One grid
    /// over one set of slots, so a slot keeps its identity when the text size crosses the line.
    private var slots: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        return EqualColumnGrid(columns: stacked ? 1 : Self.columns, horizontalSpacing: 8, verticalSpacing: stacked ? 8 : 10) {
            ForEach(usuals) { usual in
                MealUsualSlot(usual: usual, mark: mark(for: usual), markValue: lean.map { MealUsualsCopy.markValue(for: $0.kind) },
                              onLog: { onLog(usual) }, onHide: { onHide(usual) })
            }
        }
    }

    /// Five dashed empty slots: where usuals will land. Decoration.
    private var emptySlots: some View {
        EqualColumnGrid(columns: Self.columns, horizontalSpacing: 8, verticalSpacing: 0) {
            ForEach(0..<Self.columns, id: \.self) { _ in
                RoundedRectangle(cornerRadius: MealUsualSlot.cornerRadius, style: .continuous)
                    .strokeBorder(look?.dim ?? Color.slate, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(maxWidth: .infinity)
                    .frame(height: MealUsualSlot.tileHeight)
            }
        }
        .accessibilityHidden(true)
    }

    private func caption(_ text: Text) -> some View {
        text
            .font(FernletFramedFont.note)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
    }
}

/// "Hidden meals · 2" at the trailing end under the usuals: opens the hidden meals' names under "Show
/// again", and a tap on one brings it back. Never drawn for none.
private struct MealUsualsHiddenMenu: View {
    /// The hidden usuals, by name.
    let hidden: [HiddenMealUsual]
    /// One was chosen.
    let onShow: (HiddenMealUsual) -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletMenu {
            FernletMenuSection(Text("Show again")) {
                for usual in hidden {
                    FernletMenuButton(Self.row(usual.meal.shownName), identifier: "meal.usuals.showAgain") { onShow(usual) }
                }
            }
        } label: {
            Text("Hidden meals \u{00B7} \(hidden.count)")
                .font(FernletFramedFont.noteBold)
                .foregroundStyle(look?.link ?? WorldPalette.mossInk)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Hidden meals, \(hidden.count)"))
        .accessibilityIdentifier("meal.usuals.hidden")
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// A row's name, which VoiceOver reads with what a tap does.
    private static func row(_ name: String) -> Text {
        Text(verbatim: name).accessibilityLabel(Text("\(name), Show again"))
    }
}

/// One usual: a framed slot holding the meal's pixel art, and the meal's name under it. At the
/// accessibility text sizes it is a full-width framed row, the art before the name.
///
/// One `Button`, named "Log <name> again" as Recent's Log is. Press and hold (or VoiceOver's actions)
/// offers "Don't show here". The slot plays no feedback: the meal-logged toast does.
struct MealUsualSlot: View {
    /// The usual this slot logs.
    let usual: MealUsual
    /// The small mark of a usual logged where the row leans (a house, a pin, a dumbbell), or nil.
    var mark: WorldSprite?
    /// What VoiceOver adds for a marked usual ("Logged here before").
    var markValue: LocalizedStringKey?
    /// The slot was tapped.
    let onLog: () -> Void
    /// "Don't show here" was chosen.
    let onHide: () -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The tile's height at the standard text sizes (``LogSheetSlot``'s).
    static let tileHeight: CGFloat = 60
    /// The frame's corners.
    static let cornerRadius: CGFloat = 8
    /// A stacked slot's least height (the accessibility text sizes): a framed row.
    private static let stackedMinHeight: CGFloat = 54
    /// The room a stacked slot gives its art, so the names line up.
    private static let stackedArtWidth: CGFloat = 40

    var body: some View {
        Button(action: onLog) { face }
            .buttonStyle(MealUsualPressStyle())
            // The paper menu; VoiceOver's action is declared below, so the menu adds none.
            .fernletContextMenu(addsActions: false) {
                FernletMenuButton("Don't show here", action: onHide)
            }
            .accessibilityLabel("Log \(usual.meal.shownName) again")
            .accessibilityValue(spokenValue)
            // Press and hold has no VoiceOver or Switch Control gesture of its own here.
            .accessibilityAction(named: "Don't show here", onHide)
            .accessibilityInputLabels([Text(verbatim: usual.meal.shownName)])
    }

    /// The amount a tap logs again, when it was not one serving; nil otherwise.
    private var amount: ChosenAmount? {
        usual.meal.loggedAmount.flatMap { $0.choice == .oneServing ? nil : $0.choice }
    }

    /// The tag's short words: the number for servings ("1½"), the whole amount for anything else ("310 g").
    private var amountTag: String? {
        amount.map { $0.unit == .servings ? AmountNumber.display($0.quantity) : AmountText.text($0) }
    }

    /// The mark and the amount, for VoiceOver.
    private var spokenValue: Text {
        let place = mark == nil ? nil : markValue.map { Text($0) }
        let amount = amount.map { Text(verbatim: AmountText.text($0)) }
        switch (place, amount) {
        case let (place?, amount?): return Text("\(place), \(amount)")
        case let (place?, nil): return place
        case let (nil, amount?): return amount
        case (nil, nil): return Text(verbatim: "")
        }
    }

    /// The meal's dish icon by the Recipe book's rules (``DishArt``): a word in its name, then its main
    /// ingredient, then the plain dish. The same icon the meal wears on today's tray.
    private var dishSprite: WorldSprite {
        let lines = usual.meal.componentSnapshots.map { (name: $0.name, macros: $0.macros) }
        return DishArt.icon(forDishNamed: usual.meal.name, mainIngredient: DishArt.mainIngredient(of: lines)).sprite
    }

    /// The tile over the name, or the art before the name inside one frame. The art and the name are
    /// the same two views either way; only where the frame is drawn changes.
    private var face: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                             : AnyLayout(VStackLayout(alignment: .center, spacing: 5))
        return layout {
            WorldSpriteView(sprite: dishSprite, scale: 3)
                .frame(width: stacked ? Self.stackedArtWidth : nil)
                .frame(maxWidth: stacked ? nil : .infinity)
                .frame(height: stacked ? nil : Self.tileHeight)
                .background { if !stacked { MealUsualPlate() } }
                .overlay(alignment: .topLeading) { if !stacked, let mark { MealUsualMark(sprite: mark) } }
                .overlay(alignment: .bottomTrailing) { if !stacked, let amountTag { MealUsualAmountTag(text: amountTag) } }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: usual.meal.shownName)
                    .font(stacked ? FernletFramedFont.chip : FernletFramedFont.tag)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .multilineTextAlignment(stacked ? .leading : .center)
                    .lineLimit(stacked ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: stacked ? .leading : .center)
                // The tile's tag, in words, where the art has no tile of its own.
                if stacked, let amount {
                    Text(verbatim: AmountText.text(amount))
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? WorldPalette.dim)
                        .fernletWrappingText()
                }
            }
        }
        .padding(.horizontal, stacked ? 12 : 0)
        .padding(.vertical, stacked ? 9 : 0)
        .frame(maxWidth: .infinity, minHeight: stacked ? Self.stackedMinHeight : nil)
        .background { if stacked { MealUsualPlate() } }
        // Fills its place in the grid from the top, so the tiles of a row sit level whatever the names.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
    }
}

/// The small amount on a usual that was not one serving ("1½"). Read by the tile, not by itself.
private struct MealUsualAmountTag: View {
    let text: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        Text(verbatim: text)
            .font(FernletFramedFont.tag)
            .foregroundStyle(look?.text ?? WorldPalette.bark)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 4)
            .background(look?.paper ?? WorldPalette.paper, in: shape)
            .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 1.5))
            .padding(3)
            .accessibilityHidden(true)
    }
}

/// A usual's frame: raised paper in a 2-pt ink frame over the chips' solid 2-pt shadow. Decoration.
private struct MealUsualPlate: View {
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: MealUsualSlot.cornerRadius, style: .continuous)
        ZStack {
            shape.fill(look?.shadow ?? WorldPalette.ink.opacity(0.22)).offset(y: 2)
            shape.fill(look?.raised ?? WorldPalette.paperLight)
            shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth)
        }
        .accessibilityHidden(true)
    }
}

/// The small framed mark on the corner of a usual logged where the row leans. Decoration: the slot's
/// accessibility value says it.
private struct MealUsualMark: View {
    /// The lean's picture.
    let sprite: WorldSprite
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        WorldSpriteView(sprite: sprite, scale: 1)
            .frame(width: 18, height: 18)
            .background {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(look?.raised ?? WorldPalette.paperLight)
                RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 1.5)
            }
            .offset(x: -5, y: -5)
            .accessibilityHidden(true)
    }
}

/// The tag beside the usuals label: where the row leans, in the place's own name ("Office") or "After a
/// workout". Plain text in a small frame; it does nothing when tapped.
struct MealUsualsLeanTag: View {
    /// Where the row leans.
    let lean: MealUsualsContext
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 5) {
            WorldSpriteView(sprite: MealUsualsLeanArt.sprite(for: lean.kind), scale: 1)
                .accessibilityHidden(true)
            name
                .font(FernletFramedFont.tag)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(look?.raised ?? WorldPalette.paperLight)
            RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 1.5)
        }
        .accessibilityElement(children: .combine)
    }

    /// The place's own name, or "After a workout".
    private var name: Text {
        if let placeName = lean.placeName { Text(verbatim: placeName) } else { Text("After a workout") }
    }
}

/// The picture of each lean: a house, a hotel, a pin for a remembered place or a place to eat, a
/// dumbbell for a workout space and for after a workout.
enum MealUsualsLeanArt {
    /// The sprite for `kind`.
    static func sprite(for kind: MealUsualsContext.Kind) -> WorldSprite {
        switch kind {
        case .home: YourSpacesSprites.house
        case .hotel: YourSpacesSprites.hotel
        case .rememberedPlace, .eatingPlace: WorldSprites.pin
        case .workoutSpace, .afterWorkout: YourSpacesSprites.dumbbell
        }
    }
}

/// A usual under a finger: it dims, as a framed chip does.
private struct MealUsualPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// The usuals section's words, one literal per meal cell so each is its own catalog entry (a sentence
/// built from a meal's name would not translate: "at breakfast", "for a snack", "before a workout").
enum MealUsualsCopy {
    /// The section label for `type`'s usuals.
    static func title(for type: MealType) -> LocalizedStringKey {
        switch type {
        case .breakfast: "Your usuals at breakfast"
        case .lunch: "Your usuals at lunch"
        case .dinner: "Your usuals at dinner"
        case .snack: "Your usuals for a snack"
        case .preWorkout: "Your usuals before a workout"
        case .postWorkout: "Your usuals after a workout"
        }
    }

    /// What VoiceOver adds to a usual that was logged where the row leans.
    static func markValue(for kind: MealUsualsContext.Kind) -> LocalizedStringKey {
        kind == .afterWorkout ? "Logged after a workout before" : "Logged here before"
    }

    /// The line under the empty slots: how a meal becomes one of `type`'s usuals.
    static func emptyHint(for type: MealType) -> LocalizedStringKey {
        switch type {
        case .breakfast: "Log a meal twice at breakfast and it lands here, ready for one tap."
        case .lunch: "Log a meal twice at lunch and it lands here, ready for one tap."
        case .dinner: "Log a meal twice at dinner and it lands here, ready for one tap."
        case .snack: "Log a meal twice as a snack and it lands here, ready for one tap."
        case .preWorkout: "Log a meal twice before a workout and it lands here, ready for one tap."
        case .postWorkout: "Log a meal twice after a workout and it lands here, ready for one tap."
        }
    }
}
