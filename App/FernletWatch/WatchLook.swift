import SwiftUI

/// The body face's PostScript names on the watch. DM Sans lacks most Vietnamese letters, so in
/// Vietnamese they resolve to Plus Jakarta Sans of the same weight.
enum BodyFace {
    /// Whether the watch app's interface runs in Vietnamese.
    private static let isVietnamese = Bundle.main.preferredLocalizations.first?.hasPrefix("vi") == true
    /// The medium weight.
    static let medium = isVietnamese ? "PlusJakartaSans-Medium" : "DMSans-14ptMedium"
    /// The bold weight.
    static let bold = isVietnamese ? "PlusJakartaSans-Bold" : "DMSans-Bold"
}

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

    static func title(size: CGFloat) -> Font { Font.custom("Fraunces-72ptSemiBoldNonWonky", size: size, relativeTo: .title3) }
    static let name = Font.custom(BodyFace.bold, size: 15, relativeTo: .footnote)
    static let number = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 25, relativeTo: .title2)
    static let dial = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 40, relativeTo: .title)
    static let count = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 46, relativeTo: .largeTitle).monospacedDigit()
    static let tempoWord = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 38, relativeTo: .largeTitle)
    static let tempoSeconds = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 45, relativeTo: .largeTitle).monospacedDigit()
    static let breath = Font.custom("Fraunces-72ptSemiBoldNonWonky", size: 16, relativeTo: .footnote)
    static let button = Font.custom(BodyFace.bold, size: 16, relativeTo: .body)
    static let line = Font.custom(BodyFace.medium, size: 14.5, relativeTo: .footnote)
    static let lineBold = Font.custom(BodyFace.bold, size: 14.5, relativeTo: .footnote)
    static let lineBoldSmall = Font.custom(BodyFace.bold, size: 11.5, relativeTo: .footnote)
    static let tag = Font.custom(BodyFace.bold, size: 13, relativeTo: .caption2)
    static let small = Font.custom(BodyFace.medium, size: 12, relativeTo: .caption2)
}

/// A framed button: moss for the one thing to do, quiet for the rest, red for an ending.
struct WatchButtonStyle: ButtonStyle {
    /// How much the button stands out.
    enum Kind { case main, quiet, ending }
    var kind = Kind.quiet
    /// Whether it shares out the height that is left with the others beside it.
    var fills = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(WatchLook.button)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .foregroundStyle(kind == .main ? .white : kind == .ending ? WatchLook.ending : WatchLook.ink)
            .frame(maxWidth: .infinity, minHeight: 24, maxHeight: fills ? .infinity : nil)
            .padding(.vertical, fills ? 5 : 7)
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

/// A screen: what it says at the top, what to press at the bottom, and never a scroll (the owner's rule,
/// 2026-12-20: nobody should have to look for a button). When the letters are too large for both, rows that may give
/// way go first, the last first (``yielding``); then the page takes the largest text size at which everything fits.
/// A button keeps its height whatever the size.
struct WatchPage<Content: View, Buttons: View>: View {
    /// How many rows of the content may give way before the letters get smaller. Each such row reads how many have
    /// gone from `watchRowsGivenWay` in the environment.
    var yielding = 0
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons
    @Environment(\.dynamicTypeSize) private var size
    /// The room kept free at the bottom: less than watchOS keeps, and enough that the screen's round corners miss
    /// the lowest button and the page dots stay under it.
    private let bottom = 18.0

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(attempts, id: \.self) { page.dynamicTypeSize($0.size).environment(\.watchRowsGivenWay, $0.givenWay) }
        }
        .padding(.bottom, bottom)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// What is tried, in order: the person's text size with every row, then with fewer, then each smaller size
    /// without them.
    private var attempts: [WatchPageAttempt] {
        let sizes = DynamicTypeSize.allCases.reversed().filter { $0 <= size }
        let yielded = (0...max(0, yielding)).map { WatchPageAttempt(size: sizes.first ?? size, givenWay: $0) }
        return yielded + sizes.dropFirst().map { WatchPageAttempt(size: $0, givenWay: max(0, yielding)) }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 5)
            VStack(spacing: 5) { buttons }
        }
        .padding(.horizontal, 4)
    }
}

/// One way ``WatchPage`` tries to fit: a text size, and how many rows have given way.
struct WatchPageAttempt: Hashable {
    let size: DynamicTypeSize
    let givenWay: Int
}

extension EnvironmentValues {
    /// How many of a ``WatchPage``'s rows that may give way have gone, the last row first.
    @Entry var watchRowsGivenWay = 0
}

/// A screen's name in the top left corner, beside the clock. A page opened over another has its close or back
/// button there, so its name goes under the clock, where watchOS puts it. The pages of Today (watch plan step 11) keep the
/// name beside the clock, with an arrow before it that goes back.
struct WatchTitle: ViewModifier {
    let title: Text
    var color = WatchLook.moss
    var isOpened = false
    /// What the arrow does; nil for no arrow.
    var back: (() -> Void)?
    /// The row's height and the room under it, the screen's round corner, and the clock's width.
    private static let row = 20.0, gap = 8.0, corner = 12.0, clock = 64.0, edge = 24.0

    /// One line whatever the text size: it shares its row, and shrinks before it is cut.
    private var name: some View {
        title.font(WatchLook.name).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// The arrow and the name. A finger may land anywhere on them, and a little above and below.
    @ViewBuilder private func row(width: Double) -> some View {
        HStack(spacing: 4) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.backward").font(.system(size: 14, weight: .bold)).foregroundStyle(color)
                        .frame(width: width, height: Self.row + 2 * Self.gap, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Back"))
                .accessibilityIdentifier("watch.back")
                .frame(width: 11, height: Self.row, alignment: .leading)
            }
            name.accessibilityAddTraits(.isHeader).allowsHitTesting(false)
        }
        .frame(width: width, height: Self.row, alignment: .leading)
    }

    /// watchOS's swipe from the left edge goes with its back button, so this stands in for it.
    private var backSwipe: some Gesture {
        DragGesture(minimumDistance: 20).onEnded { drag in
            guard drag.startLocation.x < Self.edge, drag.translation.width > 60,
                  abs(drag.translation.height) < drag.translation.width / 2 else { return }
            back?()
        }
    }

    func body(content: Content) -> some View {
        if isOpened {
            content
                .navigationTitle { name }
                .navigationBarTitleDisplayMode(.inline)
        } else {
            // Drawn in the clock's row: a toolbar item there keeps a second row empty under it.
            content
                .contentShape(.rect)
                .simultaneousGesture(backSwipe, isEnabled: back != nil)
                // watchOS keeps a row for its own back button, drawn or not, unless told there is none.
                .navigationBarBackButtonHidden()
                .toolbar(.hidden, for: .navigationBar)
                .overlay {
                    GeometryReader { room in
                        row(width: max(0, room.size.width - Self.corner - Self.clock))
                            .offset(x: Self.corner, y: -Self.row - Self.gap)
                    }
                }
        }
    }
}

extension Text {
    /// A screen's heading. It stops growing two sizes before the largest: past that "entrenamiento?" no longer
    /// fits the small watch in one piece.
    func watchHeading(size: CGFloat = 19) -> some View {
        font(WatchLook.title(size: size)).foregroundStyle(WatchLook.ink).minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .accessibilityAddTraits(.isHeader)
    }

    /// A line in the middle of its row, also when it wraps.
    func watchCentredLine() -> some View {
        watchLine().multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }

    /// A line under a heading.
    func watchLine(_ color: Color = WatchLook.dim) -> some View {
        font(WatchLook.line).foregroundStyle(color).minimumScaleFactor(0.7)
    }
}
