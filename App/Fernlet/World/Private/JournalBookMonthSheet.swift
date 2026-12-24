import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The Journal book's month (owner, 2026-12-02), opened from the middle of the bar: a veil over the book and,
/// just above the bar, the journal's own month calendar (``JournalCalendarCard``: the same fills, legend,
/// month arrows and "Today" return) in its frame. A tap on a day turns the book to that day; the caller
/// closes the sheet. A tap on the veil, or VoiceOver's escape, closes it. The day the book is open at is
/// ringed as it is in the week strip.
///
/// The card scrolls inside the room above the bar when it is taller than that room (the largest text sizes).
struct JournalBookMonthSheet: View {
    @Binding var displayedMonth: Date
    /// The shown month's days, for the cells' fills.
    let allDays: [String: FernletDay]
    let todayKey: String
    /// The day key of the page the book is open at.
    let shownKey: String
    /// Turns to a day (its day key).
    let onPick: (String) -> Void
    let onClose: () -> Void
    /// The card's own height, so a card shorter than the room is only as tall as itself.
    @State private var cardHeight: CGFloat?

    /// The bar's room under the card: the bar, the gap under it and a little air above it.
    private static var barRoom: CGFloat { 58 }
    /// The card's height before it has been measured: about a six-week month at the standard text size.
    private static var expectedHeight: CGFloat { 400 }
    /// Under the card inside its scroll, so the frame's solid shadow is not clipped.
    private static var shadowRoom: CGFloat { 4 }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                WorldPalette.ink.opacity(0.35)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClose)
                    .accessibilityHidden(true)
                card(room: max(proxy.size.height - Self.barRoom - 12, 120))
                    .padding(.horizontal, 18)
                    .padding(.bottom, Self.barRoom - Self.shadowRoom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    /// The framed calendar, as tall as itself up to `room`.
    private func card(room: CGFloat) -> some View {
        ScrollView(.vertical) {
            JournalCalendarCard(displayedMonth: $displayedMonth, allDays: allDays, todayKey: todayKey,
                                shownKey: shownKey, onDayTapped: onPick)
                .padding(.bottom, Self.shadowRoom)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: min(cardHeight ?? Self.expectedHeight, room))
    }
}
