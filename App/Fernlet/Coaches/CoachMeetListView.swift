import FernletLook
import FernletUI
import SwiftUI

/// "Looking for your coach": nobody is near by yet.
struct CoachMeetNobodyPage: View {
    var body: some View {
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.leaf, title: CoachMeetCopy.nobody, sentence: CoachMeetCopy.nobodySentence, fill: WorldPalette.sage)
            CoachMeetLines(header: CoachMeetCopy.notShowingUp,
                           lines: [CoachMeetCopy.helpRadios, CoachMeetCopy.helpRoom, CoachMeetCopy.helpNumber].map { .check($0) })
        } footer: {
            CoachMeetFoot(text: CoachMeetCopy.onlyWhileOpen)
        }
    }
}

/// The coaches near by, each with the number to look for on their screen.
struct CoachMeetListPage: View {
    let rows: [CoachMeetingRow]
    let knowsSomeone: Bool
    let onChoose: (CoachMeetingRow.ID) -> Void

    var body: some View {
        CoachMeetPage {
            CoachMeetMapPicture()
            CoachLinkText(knowsSomeone ? CoachMeetCopy.pick + " " + CoachMeetCopy.noScan : CoachMeetCopy.pick)
            FernletFramedSection(header: Text(verbatim: CoachMeetCopy.nearby)) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { place, row in
                    Button { onChoose(row.id) } label: { CoachMeetListRow(row: row, fill: CoachMeetBadge.fill(at: place)) }
                        .buttonStyle(FernletRowButtonStyle(showsChevron: !row.isDialling))
                        .accessibilityIdentifier("coachMeet.row")
                }
            }
            CoachLinkNote(CoachMeetCopy.never)
        } footer: {
            CoachMeetFoot(text: CoachMeetCopy.onlyWhileOpen)
        }
    }
}

/// One coach near by. The number is plain, big and has no tiles: those are the safety code's.
struct CoachMeetListRow: View {
    let row: CoachMeetingRow
    let fill: Color
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 12) {
            layout {
                CoachMeetBadge(name: row.name, fill: fill)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: CoachLinkCopy.titled(CoachMeetName.inSentence(row.name))).font(FernletFramedFont.rowTitleBold).fernletWrappingText()
                    Text(verbatim: row.isSaved ? CoachMeetCopy.yourCoach : CoachMeetCopy.notPaired)
                        .font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: row.number)
                    .font(CoachMeetFont.digits).monospacedDigit().foregroundStyle(WorldPalette.bark)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityLabel(Text(verbatim: CoachMeetCopy.spokenNumber(row.number)))
            }
            if row.isDialling { ProgressView().tint(WorldPalette.mossInk) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Fernlet's leaf and a coach's sign, joined by a dotted line over a field of hexagons. Decoration.
struct CoachMeetMapPicture: View {
    private static let side: CGFloat = 46

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: 12)
        ZStack {
            WorldPalette.sage
            Canvas { context, size in
                let width = Self.side * 0.866
                for line in 0...Int(size.height / (Self.side * 0.75)) + 1 {
                    for column in 0...Int(size.width / width) + 1 {
                        let x = CGFloat(column) * width - (line.isMultiple(of: 2) ? 0 : width / 2) - width / 2
                        let hexagon = CGRect(x: x, y: CGFloat(line) * Self.side * 0.75 - Self.side / 2, width: width, height: Self.side)
                        context.stroke(WorldCornerHexShape().path(in: hexagon), with: .color(WorldPalette.moss.opacity(0.35)), lineWidth: 1.5)
                    }
                }
            }
            HStack(spacing: 10) {
                WorldSpriteView(sprite: WorldSprites.leaf, scale: 5)
                Line().stroke(WorldPalette.iconInk, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 8])).frame(width: 62, height: 3)
                WorldSpriteView(sprite: WorldSprites.dumbbell, scale: 3)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(WorldPalette.woodLow, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(WorldPalette.ink, lineWidth: 2))
            }
        }
        .frame(height: 150)
        .clipShape(frame)
        .overlay(frame.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityHidden(true)
    }

    /// The dots between the phone and the coach's device.
    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }
}
