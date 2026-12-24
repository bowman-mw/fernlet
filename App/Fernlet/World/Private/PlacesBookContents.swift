import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The Places book's contents (owner, 2026-12-02), opened from the middle of the bar: a veil over the book
/// and, just above the bar, a framed list in the passport's contents' look (``PassportContents``). One row
/// per kept day in page order (the day's name, its stops) and a last row, "Places you return to", with how
/// many places. The current page's row is marked and selected; a tap on a row turns there and closes the
/// list; a tap on the veil (or VoiceOver's escape) closes it. It opens scrolled to the current page's row
/// and scrolls when the days outgrow the room.
struct PlacesBookContents: View {
    let book: PlacesBookModel
    /// The page the book is open at.
    let current: Int
    /// Turns to a page; the caller closes the list.
    let onPick: (Int) -> Void
    let onClose: () -> Void
    /// The rows' own height, so a short list is only as tall as its rows.
    @State private var rowsHeight: CGFloat?
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A row's least height: the touch target.
    private static var rowHeight: CGFloat { 44 }
    /// The bar's room under the list: the bar, the gap under it and a little air above it.
    private static var barRoom: CGFloat { 58 }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                WorldPalette.ink.opacity(0.35)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClose)
                    .accessibilityHidden(true)
                list(room: max(proxy.size.height - Self.barRoom - 24, Self.rowHeight * 3))
                    .padding(.horizontal, 18)
                    .padding(.bottom, Self.barRoom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottom)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    /// The framed list, as tall as its rows up to `room`.
    private func list(room: CGFloat) -> some View {
        let rows = book.rows
        let wanted = rowsHeight ?? CGFloat(rows.count) * Self.rowHeight
        return ScrollViewReader { reader in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        rowButton(row, isFirst: row.page == rows.first?.page)
                            .id(row.page)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { reader.scrollTo(current, anchor: .center) }
        }
        .frame(height: min(wanted, room))
        .background(RoundedRectangle(cornerRadius: 10).fill(WorldPalette.paperLight))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(PassportBookCopy.contents))
    }

    /// One row: the page's name on the left and its count on the right (under the name at the accessibility
    /// text sizes), marked when it is the open page.
    private func rowButton(_ row: PlacesBookModel.Row, isFirst: Bool) -> some View {
        let isCurrent = row.page == current
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return Button { onPick(row.page) } label: {
            layout {
                PlacesBookPageName(page: row.kind).text
                    .font(Font.custom(FernletFontName.dmSansBold, size: 13.5, relativeTo: .footnote))
                    .foregroundStyle(WorldPalette.bark)
                    .multilineTextAlignment(.leading)
                if !stacked { Spacer(minLength: 8) }
                detail(of: row)
                    .font(Font.custom(FernletFontName.dmSans, size: 13.5, relativeTo: .footnote))
                    .foregroundStyle(WorldPalette.dim)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
            .background(isCurrent ? WorldPalette.sage : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .overlay(alignment: .top) {
            if !isFirst { WorldPalette.rule.frame(height: 1).accessibilityHidden(true) }
        }
    }

    /// The number on a row's right: a day's stops ("4 stops"), or how many places you return to.
    private func detail(of row: PlacesBookModel.Row) -> Text {
        switch row.kind {
        case .day: Text(verbatim: WorldPlacesCopy.stopCount(row.count))
        case .nothingYet, .returnedTo: Text(row.count, format: .number)
        }
    }
}

/// A Places page's name, as the bar under the book and the contents say it: the day's name ("Today",
/// "Yesterday", or the weekday and date), "Where you've been" for the first page while nothing is kept, or
/// "Places you return to".
struct PlacesBookPageName {
    let page: PlacesBookModel.Page

    /// The name in the person's language.
    var string: String {
        switch page {
        case .day(let day): WorldPlacesCopy.dayName(day)
        case .nothingYet: AddressedCopy.plain(WorldPlacesCopy.title)
        case .returnedTo: AddressedCopy.plain(WorldPlacesCopy.returnedTitle)
        }
    }

    /// The name as text.
    var text: Text { Text(verbatim: string) }
}
