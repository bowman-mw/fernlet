// HouseholdGroceryRows.swift
// Fernlet
//
// The pieces of the Groceries page (step 3c): the wooden sign over a list, a line with its tick box and the two arrows, the
// card a ticked line drops in, and the row of a basket. At the accessibility sizes a line's box, icon, amount and arrows stand
// in one row over its name, as the approved large drawings have them; the views are the same either way.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// A list's sign (`gs`): "Everyone's · 4" on wood, and what the list says of itself at the end. A heading to VoiceOver.
struct HouseholdGrocerySign: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacks = dynamicTypeSize.isAccessibilitySize
        let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(SpreadOrStackLayout(spacing: 8, minimumGap: 10))
        layout {
            sign
            Text(detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var sign: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return Text(title)
            .font(FernletFramedFont.buttonSmall)
            .foregroundStyle(WorldPalette.onWood)
            .fernletWrappingText()
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(WorldPalette.wood, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink).offset(y: 2) }
    }
}

/// The lines of one list on one card, with dotted rules between them.
struct HouseholdGroceryCard<Rows: View>: View {
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFrameRule.cornerRadius, style: .continuous)
        Group(subviews: rows()) { rows in
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    if row.id != rows.first?.id { HouseholdGroceryDots() }
                    row
                }
            }
        }
        .padding(.horizontal, 12)
        .background(WorldPalette.paper, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
    }
}

/// The dotted rule between two lines (`.gl + .gl`).
private struct HouseholdGroceryDots: View {
    var body: some View {
        Line().stroke(WorldPalette.bark.opacity(0.28), style: StrokeStyle(lineWidth: 2, dash: [2, 2]))
            .frame(height: 2)
            .accessibilityHidden(true)
    }

    /// A line across the middle.
    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}

/// One line of a list (`gl`). A tap anywhere but on the arrows ticks it, a press and hold opens it, and the arrows move it to the
/// other list. VoiceOver hears one line ("Onions, 3, Turkey chili, Lentil soup"), with Edit, the move and Take it off the list
/// among its actions, so nobody needs the hold.
struct HouseholdGroceryRow: View {
    let line: HouseholdGroceryLine
    /// Whether it may be changed: not while the household is paused.
    let mayWrite: Bool
    /// Whether its sheet is up: the release after a hold is swallowed until that closes.
    let isOpen: Bool
    let tick: () -> Void
    let move: () -> Void
    let open: () -> Void
    let remove: () -> Void
    @State private var holdFired = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var stacks: Bool { dynamicTypeSize.isAccessibilitySize }
    /// The arrows' touch area.
    private static let arrowSide: CGFloat = 44

    var body: some View {
        Button(action: tap) {
            HouseholdGroceryLineFace(line: line, isTicked: false, detail: HouseholdGroceryWording.dinners(line),
                                     amount: HouseholdGroceryWording.amount(line.amount), reserved: mayWrite ? Self.arrowSide + 3 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in hold() }, isEnabled: mayWrite)
        .disabled(!mayWrite)
        .onChange(of: isOpen) { _, isOpen in if !isOpen { holdFired = false } }
        .accessibilityLabel(Text(verbatim: HouseholdGroceryWording.spoken(line)))
        .accessibilityInputLabels([Text(verbatim: HouseholdGroceryWording.name(line))])
        .accessibilityActions {
            if mayWrite {
                Button(action: open) { Text("Edit") }
                Button(action: move) { Text(moveLabel) }
                Button(action: remove) { Text(HouseholdGroceryCopy.takeItOff) }
            }
        }
        .accessibilityIdentifier("groceries.line")
        .overlay(alignment: stacks ? .topTrailing : .trailing) { if mayWrite { arrows } }
    }

    private var arrows: some View {
        RecipeIconButton(sprite: WorldSprites.swap, label: Text(moveLabel), size: 32, action: move)
            .accessibilityInputLabels([Text(moveLabel), Text(HouseholdGroceryCopy.moveSpoken)])
            .accessibilityIdentifier("groceries.move")
            .padding(.top, stacks ? 4 : 0)
            .offset(x: stacks ? 0 : 6)
    }

    private var moveLabel: LocalizedStringResource {
        let name = HouseholdGroceryWording.name(line)
        return line.list == .everyones ? HouseholdGroceryCopy.moveToJustYou(name) : HouseholdGroceryCopy.moveToEveryones(name)
    }

    /// The release after a hold is not a tap.
    private func tap() {
        guard !holdFired else {
            holdFired = false
            return
        }
        tick()
    }

    private func hold() {
        holdFired = true
        FernletFeedback.system.play(.held)
        open()
    }
}

/// What a line draws: its box, icon, name over the dinners, and amount. Decorative to VoiceOver: the button around it speaks.
private struct HouseholdGroceryLineFace: View {
    let line: HouseholdGroceryLine
    let isTicked: Bool
    let detail: String?
    let amount: String?
    /// The room the arrows take at the end of the first row.
    let reserved: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fontResolutionContext) private var fonts

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let name = HouseholdGroceryWording.name(line)
        HouseholdGroceryLineLayout(stacks: large, reserved: reserved, widestWord: widestWord(of: name)) {
            HouseholdJoinTickBox(isOn: isTicked)
            WorldSpriteView(sprite: HouseholdGroceryWording.sprite(line.name), scale: large ? 3 : 2).frame(width: large ? 40 : 24, height: large ? 40 : 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.bark).strikethrough(isTicked).fernletWrappingText()
                if let detail { Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText() }
            }
            Text(verbatim: amount ?? "").font(FernletFramedFont.rowValue).foregroundStyle(WorldPalette.dim).multilineTextAlignment(large ? .leading : .trailing)
                .fernletWrappingText()
        }
        .padding(.vertical, 7)
        .frame(minHeight: 52)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// How wide the name's longest word is: where it doesn't fit, the line stacks at any text size.
    private func widestWord(of name: String) -> CGFloat {
        // R2: bounded by a name's words.
        name.split(separator: " ").map { FernletFramedFont.bodyBold.lineWidth(of: String($0), in: fonts) }.max() ?? 0
    }
}

extension HouseholdGroceryLineFace {
    /// The card a ticked line drops in (`.drop`).
    init(dropping line: HouseholdGroceryLine) {
        self.init(line: line, isTicked: true, detail: AddressedCopy.plain(HouseholdGroceryCopy.dropping), amount: nil, reserved: 0)
    }
}

/// Places a line's box, icon, words and amount: in one row, or with the words in a row of their own under the others.
private struct HouseholdGroceryLineLayout: Layout {
    let stacks: Bool
    let reserved: CGFloat
    let widestWord: CGFloat
    private static let gap: CGFloat = 9

    /// Where each piece goes, and how big the line is.
    private struct Plan {
        var frames: [CGRect] = []
        var size = CGSize.zero
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        plan(width: proposal.width ?? 320, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = plan(width: bounds.width, subviews).frames
        // R2: the line's four pieces.
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func plan(width: CGFloat, _ subviews: Subviews) -> Plan {
        guard subviews.count == 4, width.isFinite else { return Plan() }
        let box = subviews[0].sizeThatFits(.unspecified), icon = subviews[1].sizeThatFits(.unspecified)
        let start = box.width + Self.gap + icon.width + Self.gap
        let room = max(0, width - start - reserved)
        // An amount somebody typed may be long: it takes at most half of what the name has.
        let amount = subviews[3].sizeThatFits(ProposedViewSize(width: stacks ? room : min(room / 2, subviews[3].sizeThatFits(.unspecified).width), height: nil))
        let wordsRoom = room - (amount.width > 0 ? amount.width + Self.gap : 0)
        return stacks || wordsRoom < widestWord ? stacked(width, box, icon, amount, subviews[2]) : beside(start, wordsRoom, width, box, icon, amount, subviews[2])
    }

    private func beside(_ start: CGFloat, _ room: CGFloat, _ width: CGFloat, _ box: CGSize, _ icon: CGSize, _ amount: CGSize, _ view: LayoutSubview) -> Plan {
        let words = view.sizeThatFits(ProposedViewSize(width: room, height: nil))
        let height = max(box.height, icon.height, words.height, amount.height, reserved > 0 ? 32 : 0)
        func middle(_ size: CGSize, _ x: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: (height - size.height) / 2), size: size) }
        return Plan(frames: [middle(box, 0), middle(icon, box.width + Self.gap), middle(CGSize(width: room, height: words.height), start),
                             middle(amount, width - reserved - amount.width)],
                    size: CGSize(width: width, height: height))
    }

    private func stacked(_ width: CGFloat, _ box: CGSize, _ icon: CGSize, _ amount: CGSize, _ view: LayoutSubview) -> Plan {
        let words = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let top = max(box.height, icon.height, amount.height, reserved > 0 ? 44 : 0)
        func middle(_ size: CGSize, _ x: CGFloat) -> CGRect { CGRect(origin: CGPoint(x: x, y: (top - size.height) / 2), size: size) }
        let start = box.width + Self.gap + icon.width + Self.gap
        return Plan(frames: [middle(box, 0), middle(icon, box.width + Self.gap), CGRect(x: 0, y: top + 4, width: width, height: words.height), middle(amount, start)],
                    size: CGSize(width: width, height: top + 4 + words.height))
    }
}

/// A line that was just ticked, on its way into the basket: tilted, on a dashed card, its name struck through.
struct HouseholdGroceryDroppingLine: View {
    let line: HouseholdGroceryLine

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFrameRule.cornerRadius, style: .continuous)
        HouseholdGroceryLineFace(dropping: line)
            .padding(.horizontal, 12)
            .background(WorldPalette.paper, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
            .rotationEffect(.degrees(-2))
            .padding(.leading, 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [HouseholdGroceryWording.name(line), AddressedCopy.plain(HouseholdGroceryCopy.dropping)].joined(separator: ", ")))
            .accessibilityAddTraits(.isSelected)
            .accessibilityIdentifier("groceries.dropping")
    }
}

/// A basket's row (`bskt`): the basket, "4 in the basket", the first five things in it, and the chevron.
struct HouseholdGroceryBasketRow: View {
    let list: HouseholdGroceryList
    let lines: [HouseholdGroceryLine]
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// How many things are drawn.
    private static let drawn = 5

    private var title: LocalizedStringResource {
        list == .everyones ? HouseholdGroceryCopy.inBasket(lines.count) : HouseholdGroceryCopy.inYourBasket(lines.count)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFrameRule.cornerRadius, style: .continuous)
        let large = dynamicTypeSize.isAccessibilitySize
        Button(action: open) {
            HStack(alignment: large ? .top : .center, spacing: 10) {
                AdaptiveStack(spacing: large ? 8 : 13, horizontalAlignment: .leading) {
                    WorldPlaqueIcon(sprite: WorldSprites.basket, scale: 3)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(title).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        FlowLayout(spacing: 5) { ForEach(lines.prefix(Self.drawn)) { thing($0, large: large) } }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                WorldSpriteView(sprite: WorldSprites.chevR, scale: 2)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(WorldPalette.paperShade, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("groceries.basket.\(list.rawValue)")
    }

    private func thing(_ line: HouseholdGroceryLine, large: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return WorldSpriteView(sprite: HouseholdGroceryWording.sprite(line.name), scale: large ? 2.5 : 1.5)
            .frame(width: large ? 40 : 26, height: large ? 40 : 26)
            .background(WorldPalette.paperLight, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}
