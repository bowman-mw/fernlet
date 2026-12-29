import FernletLook
import FernletUI
import SwiftUI

/// "Sam's new key": asks for the number the coach tells, and says whether it matched.
struct CoachLinkNewKeyPage: View {
    let key: CoachLinkNewKey
    let store: FernletStore
    let onClose: () -> Void
    @State private var typed = ""
    /// Why the check came to nothing.
    @State private var refusal: CoachLinkRefusal?

    var body: some View {
        WorldPanelFrame(panel: .settings, title: CoachLinkCopy.newKey(key.coachName), icon: FriendsSprites.people, onClose: onClose) {
            Group {
                if let refusal {
                    CoachLinkRefusalView(refusal: refusal, onClose: onClose)
                } else {
                    page.id(key.step)
                }
            }
        }
        .accessibilityIdentifier("coachLink.newKey")
    }

    @ViewBuilder private var page: some View {
        switch key.step {
        case .ask: ask
        case .matches: matches
        case .wrong: wrong
        }
    }

    private var ask: some View {
        ScrollViewReader { page in
            CoachMeetPage {
                CoachMeetHead(sprite: WorldSprites.lock, title: CoachLinkCopy.didChange(key.coachName), coach: key.coachName,
                              sentence: CoachLinkCopy.typeTheNumber(key.coachName))
                CoachLinkNumberField(typed: $typed, label: CoachLinkCopy.numberField(key.coachName)) {
                    page.scrollTo(CoachLinkNumberField.place, anchor: .center)
                }
                .id(CoachLinkNumberField.place)
                CoachMeetLines(lines: askLines)
            } footer: {
                CoachLinkButton(title: CoachLinkCopy.checkNumber, identifier: "coachLink.key.check", action: check)
                    .disabled(typed.count < CoachLinkNumberField.length)
                CoachLinkButton(title: String(localized: "Not now"), kind: .secondary, identifier: "coachLink.close", action: onClose)
            }
        }
    }

    /// A phone that has no key of this coach's yet has no old one to stay locked to.
    private var askLines: [CoachMeetLines.Line] {
        let ask = CoachMeetLines.Line(sprite: FriendsSprites.bubble, tint: nil, text: CoachLinkCopy.askInPerson(key.coachName))
        guard key.replacesKey else { return [ask] }
        return [ask, .init(sprite: WorldSprites.lock, tint: nil, text: CoachLinkCopy.staysLocked)]
    }

    private var matches: some View {
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.check, tint: CoachLinkPalette.icon, title: CoachLinkCopy.matches,
                          sentence: CoachLinkCopy.nowLocked(key.coachName), fill: WorldPalette.sage)
            CoachMeetLines(lines: [.check(CoachLinkCopy.restStays)])
        } footer: {
            CoachLinkButton(title: String(localized: "Done"), identifier: "coachLink.close", action: onClose)
        }
    }

    private var wrong: some View {
        CoachMeetPage {
            CoachMeetHead(title: CoachLinkCopy.noMatch, sentence: CoachLinkCopy.maybeNotFrom(key.coachName)) { CoachLinkMark(text: "≠", size: 46) }
            CoachMeetLines(lines: [
                .init(sprite: FriendsSprites.bubble, tint: nil, text: CoachLinkCopy.checkWith(key.coachName)),
                .init(sprite: WorldSprites.xx, tint: WorldPalette.iconInk, text: CoachLinkCopy.stillDifferent(key.coachName)),
            ])
        } footer: {
            CoachLinkButton(title: CoachLinkCopy.typeAgain, identifier: "coachLink.key.again") {
                typed = ""
                key.askAgain()
            }
            CoachLinkButton(title: String(localized: "Close"), kind: .secondary, identifier: "coachLink.close", action: onClose)
        }
    }

    private func check() {
        refusal = key.check(typed, in: store)
        if refusal == nil, key.step == .matches { FernletFeedback.system.play(.done) }
    }
}

/// Six boxes for six digits, three and three. One text field lies over them, so a paste and Delete work as anywhere, and VoiceOver finds one field.
struct CoachLinkNumberField: View {
    static let length = 6
    /// The field's place on its page, to scroll to.
    static let place = "coachLink.key.field"

    @Binding var typed: String
    let label: String
    /// Asks the page to show the boxes: while they are typed in, the keyboard and the buttons leave little room.
    let onNeedsShowing: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<Self.length, id: \.self) { place in box(place) }
        }
        // The row is as wide as the phone lets it be.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        .overlay {
            TextField(text: $typed, prompt: Text(verbatim: "")) { Text(verbatim: label) }
                .labelsHidden()
                .keyboardType(.numberPad)
                .focused($isFocused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { isFocused = true }
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityIdentifier(Self.place)
        }
        .onGeometryChange(for: CGFloat.self) { $0.bounds(of: .scrollView)?.height ?? 0 } action: { _ in
            if isFocused { onNeedsShowing() }
        }
        .onChange(of: isFocused) { _, focused in
            if focused { onNeedsShowing() }
        }
        .onChange(of: typed) { _, new in
            let digits = Self.digits(in: new)
            if digits != new { typed = digits }
        }
    }

    /// The first six digits of `text`, whichever digits the keyboard writes.
    static func digits(in text: String) -> String {
        String(text.compactMap(\.wholeNumberValue).filter { (0...9).contains($0) }.map(String.init).joined().prefix(length))
    }

    private func box(_ place: Int) -> some View {
        let digits = Array(typed), isNext = isFocused && place == min(digits.count, Self.length - 1)
        return Text(verbatim: place < digits.count ? String(digits[place]) : " ")
            .font(Font.custom(FernletFontName.frauncesSemiBold, size: 28, relativeTo: .title))
            .monospacedDigit()
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .foregroundStyle(WorldPalette.bark)
            .frame(maxWidth: 46, minHeight: 56)
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isNext ? WorldPalette.moss : WorldPalette.ink, lineWidth: isNext ? 3 : 2))
            .padding(.leading, place == Self.length / 2 ? 9 : 0)
    }
}
