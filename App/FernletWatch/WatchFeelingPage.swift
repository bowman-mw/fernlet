import FernletDomainCore
import FernletDomainWords
import SwiftUI

/// How today feels (watch plan step 11, pick H): the iPhone's six, one tap, "Logged", and back after two seconds. It never
/// shows or says which one was tapped, nor that anything waits.
struct WatchFeelingPage: View {
    let close: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.isLuminanceReduced) private var isWristDown
    @State private var isLogged = false
    /// How long "Logged" stands.
    private static let words = Duration.seconds(2)

    var body: some View {
        Group {
            if isLogged { logged } else { question }
        }
        // No taller than its room, so the page's name stays level with the clock.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .bottom)
        // With the wrist down the page is its name alone, whoever looks at it.
        .opacity(isWristDown ? 0 : 1)
        .modifier(WatchTitle(title: Text(WatchTodayWords.feeling), back: isLogged ? nil : close))
        .task(id: isLogged) {
            guard isLogged else { return }
            WatchAnnouncer.say(WatchTodayWords.logged)
            do { try await Task.sleep(for: Self.words) } catch { return }
            close()
        }
    }

    private var question: some View {
        WatchPage(yielding: 1) {
            WatchFeelingQuestion()
        } buttons: {
            // The dot beside the word where all six words fit in one line, else over it.
            ViewThatFits(in: .horizontal) {
                grid(isBeside: true)
                grid(isBeside: false)
            }
        }
    }

    private var logged: some View {
        WatchPage {
            EmptyView()
        } buttons: {
            VStack(spacing: 6) {
                Text(WatchTodayWords.logged).watchHeading()
                Text(WatchTodayWords.onItsWay).watchCentredLine()
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func grid(isBeside: Bool) -> some View {
        VStack(spacing: 5) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 5) { ForEach(row, id: \.self) { button($0, isBeside: isBeside) } }
            }
        }
    }

    private static let rows = stride(from: 0, to: FeelingTag.allCases.count, by: 2).map {
        Array(FeelingTag.allCases[$0..<min($0 + 2, FeelingTag.allCases.count)])
    }

    private func button(_ tag: FeelingTag, isBeside: Bool) -> some View {
        Button { log(tag) } label: {
            WatchFeelingLabel(tag: tag, address: keeper.everyday.today(at: Date()).address, isBeside: isBeside)
        }
        .buttonStyle(WatchFeelingButtonStyle())
        .accessibilityIdentifier("watch.feeling.\(tag.rawValue)")
    }

    private func log(_ tag: FeelingTag) {
        guard !isLogged, keeper.everyday.feel(tag) else { return }
        keeper.tapWrist()
        isLogged = true
    }
}

/// "How's today feeling?" It gives up its second line before the words of the buttons get smaller.
struct WatchFeelingQuestion: View {
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        Text("How's today feeling?").watchHeading().lineLimit(givenWay == 0 ? 2 : 1)
    }
}

/// A feeling's colour and word. The word carries the meaning.
struct WatchFeelingLabel: View {
    let tag: FeelingTag
    let address: TermOfAddress
    let isBeside: Bool

    var body: some View {
        if isBeside {
            HStack(spacing: 5) {
                WatchFeelingDot(colour: WatchFeelingLook.colour(of: tag), side: 12, ring: 1.5)
                // As wide as the widest of the six, so all six stand the same way.
                ZStack(alignment: .leading) {
                    ForEach(FeelingTag.allCases, id: \.self) { word($0).fixedSize().hidden() }
                    word(tag)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 2) {
                WatchFeelingDot(colour: WatchFeelingLook.colour(of: tag), side: 10, ring: 1.5)
                word(tag).minimumScaleFactor(0.6)
            }
        }
    }

    private func word(_ tag: FeelingTag) -> some View {
        Text(verbatim: tag.label(addressing: address)).font(WatchLook.tag).foregroundStyle(WatchLook.ink).lineLimit(1)
    }
}

/// A quiet button that holds two rows of the smallest watch's grid.
struct WatchFeelingButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 28)
            .padding(.vertical, 4)
            .padding(.horizontal, 7)
            .background(WatchLook.card, in: .rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(WatchLook.cardLine, lineWidth: 1.5) }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect(cornerRadius: 11))
    }
}

/// A round dot of a feeling's colour in a cream ring.
struct WatchFeelingDot: View {
    let colour: Color
    let side: Double
    let ring: Double

    var body: some View {
        Circle().fill(colour).overlay { Circle().strokeBorder(WatchLook.ink, lineWidth: ring) }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

/// The six feelings' colours, as the approved page draws the iPhone's on the watch's black.
enum WatchFeelingLook {
    static let sun = Color(red: 0.910, green: 0.722, blue: 0.290)

    static func colour(of tag: FeelingTag) -> Color {
        switch tag {
        case .bright: sun
        case .good: Color(red: 0.498, green: 0.639, blue: 0.369)
        case .neutral: Color(red: 0.651, green: 0.604, blue: 0.541)
        case .quiet: Color(red: 0.490, green: 0.573, blue: 0.639)
        case .tired: Color(red: 0.796, green: 0.561, blue: 0.561)
        case .hard: Color(red: 0.769, green: 0.412, blue: 0.290)
        }
    }
}
