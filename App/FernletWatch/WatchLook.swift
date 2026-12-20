import SwiftUI

/// The watch's colours and letters (approved 2026-12-19): cream on black, moss for what to press, Fraunces for names
/// and numbers. Always dark, as the watch is.
enum WatchLook {
    static let ink = Color(red: 0.984, green: 0.945, blue: 0.871)
    static let dim = Color(red: 0.812, green: 0.765, blue: 0.694)
    static let still = Color(red: 0.561, green: 0.522, blue: 0.463)
    static let moss = Color(red: 0.624, green: 0.808, blue: 0.525)
    static let gold = Color(red: 0.949, green: 0.757, blue: 0.306)
    static let goldFill = Color(red: 0.227, green: 0.176, blue: 0.063)
    static let mossFill = Color(red: 0.298, green: 0.478, blue: 0.251)
    static let mossLine = Color(red: 0.525, green: 0.714, blue: 0.451)
    static let card = Color(red: 0.149, green: 0.133, blue: 0.110)
    static let cardLine = Color(red: 0.427, green: 0.357, blue: 0.282)
    static let ending = Color(red: 0.941, green: 0.643, blue: 0.553)
    static let endingLine = Color(red: 0.545, green: 0.298, blue: 0.227)

    static let title = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 19, relativeTo: .title3)
    static let name = Font.custom("DMSans-Bold", size: 15, relativeTo: .footnote)
    static let number = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 25, relativeTo: .title2)
    static let dial = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 40, relativeTo: .title)
    static let count = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 46, relativeTo: .largeTitle).monospacedDigit()
    static let button = Font.custom("DMSans-Bold", size: 16, relativeTo: .body)
    static let line = Font.custom("DMSans-14ptMedium", size: 14.5, relativeTo: .footnote)
    static let lineBold = Font.custom("DMSans-Bold", size: 14.5, relativeTo: .footnote)
    static let tag = Font.custom("DMSans-Bold", size: 13, relativeTo: .caption2)
}

/// A framed button: moss for the one thing to do, quiet for the rest, red for an ending.
struct WatchButtonStyle: ButtonStyle {
    /// How much the button stands out.
    enum Kind { case main, quiet, ending }
    var kind = Kind.quiet

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(WatchLook.button)
            .multilineTextAlignment(.center)
            .foregroundStyle(kind == .main ? .white : kind == .ending ? WatchLook.ending : WatchLook.ink)
            .frame(maxWidth: .infinity, minHeight: 24)
            .padding(.vertical, 7)
            .padding(.horizontal, 6)
            .background(kind == .main ? WatchLook.mossFill : WatchLook.card, in: .rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(line, lineWidth: 1.5) }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect(cornerRadius: 11))
    }

    private var line: Color {
        switch kind {
        case .main: WatchLook.mossLine
        case .quiet: WatchLook.cardLine
        case .ending: WatchLook.endingLine
        }
    }
}

/// A screen: what it says at the top, what to press at the bottom, and a scroll when the letters are too large for
/// both to fit.
struct WatchPage<Content: View, Buttons: View>: View {
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        GeometryReader { room in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 5) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 6)
                    VStack(spacing: 6) { buttons }
                }
                .padding(.horizontal, 4)
                .frame(minHeight: room.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// A screen's name in the top left corner, beside the clock. A page opened over another has its close or back
/// button there, so its name goes under the clock, where watchOS puts it.
struct WatchTitle: ViewModifier {
    let title: Text
    var color = WatchLook.moss
    var isOpened = false
    /// The row's height and the room under it, the screen's round corner, and the clock's width.
    private static let row = 20.0, gap = 8.0, corner = 12.0, clock = 64.0

    /// One line whatever the text size: it shares its row, and shrinks before it is cut.
    private var name: some View {
        title.font(WatchLook.name).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    func body(content: Content) -> some View {
        if isOpened {
            content
                .navigationTitle { name }
                .navigationBarTitleDisplayMode(.inline)
        } else {
            // Drawn in the clock's row: a toolbar item there keeps a second row empty under it.
            content
                .toolbar(.hidden, for: .navigationBar)
                .overlay {
                    GeometryReader { room in
                        // What is scrolled up ends here instead of running through the name and the clock.
                        LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                            .frame(height: room.safeAreaInsets.top)
                            .offset(y: -room.safeAreaInsets.top)
                            .accessibilityHidden(true)
                        name.accessibilityAddTraits(.isHeader)
                            .frame(width: max(0, room.size.width - Self.corner - Self.clock), height: Self.row, alignment: .leading)
                            .offset(x: Self.corner, y: -Self.row - Self.gap)
                    }
                    .allowsHitTesting(false)
                }
        }
    }
}

extension Text {
    /// A screen's heading. It stops growing two sizes before the largest: past that "entrenamiento?" no longer
    /// fits the small watch in one piece.
    func watchHeading() -> some View {
        font(WatchLook.title).foregroundStyle(WatchLook.ink).fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityAddTraits(.isHeader)
    }

    /// A line in the middle of its row, also when it wraps.
    func watchCentredLine() -> some View {
        watchLine().multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }

    /// A line under a heading.
    func watchLine(_ color: Color = WatchLook.dim) -> some View {
        font(WatchLook.line).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}
