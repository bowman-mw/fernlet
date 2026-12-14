import FernletUI
import SwiftUI

/// The inside of a Private book's page (owner, 2026-12-02): a header row in the passport's small capitals (the
/// page's name in moss on the left, an optional detail in the quiet colour on the right, a hairline under), a
/// middle that scrolls inside the book with a fade at its foot while more lies below, and a foot row pinned
/// under the scroll.
///
/// The middle stacks `content`'s parts 9 pt apart and is at least as tall as the room it has, so a part that
/// asks for all the height (ruled lines down to the foot) gets it. At the accessibility text sizes the foot is
/// no longer pinned: it joins the end of the scrolling content, so the person's words keep the room. The text
/// size is not capped here (the passport caps its pages at the first accessibility size): these are the
/// person's own words.
///
/// The header is one VoiceOver element with the header trait.
struct PrivateBookPage<Content: View, Foot: View>: View {
    private let title: Text
    private let detail: Text?
    private let content: Content
    private let foot: Foot
    /// Whether content lies below the scroll's lower edge (the fade shows then).
    @State private var hasMoreBelow = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Whether this page lies left of the spine (the open iPhone Duo).
    @Environment(\.privateBookPageIsLeft) private var isLeft

    /// Between the header, the middle's parts and the foot.
    private static var gap: CGFloat { 9 }

    init(title: Text, detail: Text? = nil, @ViewBuilder content: () -> Content, @ViewBuilder foot: () -> Foot) {
        self.title = title
        self.detail = detail
        self.content = content()
        self.foot = foot()
    }

    var body: some View {
        let hasFoot = Foot.self != EmptyView.self
        let pinsFoot = hasFoot && !typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Self.gap) {
            header
            middle(joinsFoot: hasFoot && !pinsFoot)
            if pinsFoot {
                foot.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // The passport page's own padding, with its foot's 12 pt (no page number to clear).
        .padding(EdgeInsets(top: 12, leading: isLeft ? 14 : 23, bottom: 12, trailing: isLeft ? 23 : 12))
    }

    /// The header row and its hairline; side by side while both fit, else stacked. One child set in one layout,
    /// so a text-size change keeps each text's identity.
    private var header: some View {
        VStack(spacing: 6) {
            SpreadOrStackLayout(spacing: 4, minimumGap: 12) {
                title.foregroundStyle(PassportBookPalette.moss).tracking(1.5)
                    .fernletWrappingText()
                detail?.foregroundStyle(PassportBookPalette.dim).tracking(0.9)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(PrivateBookType.header)
            .textCase(.uppercase)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            PassportBookPalette.rule.frame(height: 1.5)
                .accessibilityHidden(true)
        }
    }

    /// The scrolling middle, with the foot at its end when it is not pinned.
    private func middle(joinsFoot: Bool) -> some View {
        GeometryReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    content
                    if joinsFoot { foot }
                }
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height - $0.visibleRect.maxY > 2 } action: { _, more in
                hasMoreBelow = more
            }
        }
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [PassportBookPalette.paper.opacity(0), PassportBookPalette.paper],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 40)
                .opacity(hasMoreBelow ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: hasMoreBelow)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

extension PrivateBookPage where Foot == EmptyView {
    /// A page with no foot row: the scroll runs to the page's bottom padding.
    init(title: Text, detail: Text? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, detail: detail, content: content, foot: { EmptyView() })
    }
}
