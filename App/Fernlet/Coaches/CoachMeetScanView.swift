import FernletLook
import FernletUI
import SwiftUI
import Vision

/// "Point at the code on Sam's screen": the camera, reading QR codes and nothing else.
struct CoachMeetScanPage: View {
    let name: String
    /// A code was read, and the coach's device looks at the answer to it.
    let isChecking: Bool
    /// Whether the camera may run; nil keeps its frame empty.
    let readiness: () async -> HouseholdCameraReadiness?
    let onCode: (String) -> Void
    let onRefused: () -> Void
    let onCancel: () -> Void
    @State private var isReady = false

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachLinkText(CoachMeetCopy.pointAt(coach))
            window
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: CoachMeetCopy.camera(coach)))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("coachMeet.camera")
            CoachMeetFoot(text: CoachMeetCopy.noPicture)
        } footer: {
            CoachLinkButton(title: String(localized: "Cancel"), kind: .secondary, identifier: "coachMeet.cancel", action: onCancel)
        }
        .task {
            switch await readiness() {
            case .ready: isReady = true
            case .denied, .cannotScan: onRefused()
            case nil: break
            }
        }
    }

    private var window: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        return ZStack {
            WorldPalette.rgb(0x17130F)
            if isReady, !isChecking {
                BarcodeDataScannerView(symbologies: [.qr], continuous: true, onPayload: onCode, onUnavailable: onRefused)
            }
            CoachMeetCorners().stroke(WorldPalette.gameCream, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)).padding(48)
            if isChecking { ProgressView().controlSize(.large).tint(WorldPalette.gameCream) }
        }
        .frame(height: 400)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 3))
    }
}

/// The four corners that say where to hold the code.
struct CoachMeetCorners: Shape {
    private static let arm: CGFloat = 34

    func path(in rect: CGRect) -> Path {
        Path { path in
            for (x, y, right, down) in [(rect.minX, rect.minY, 1.0, 1.0), (rect.maxX, rect.minY, -1, 1), (rect.maxX, rect.maxY, -1, -1), (rect.minX, rect.maxY, 1, -1)] {
                path.move(to: CGPoint(x: x, y: y + Self.arm * down))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + Self.arm * right, y: y))
            }
        }
    }
}

/// iOS doesn't let Fernlet use the camera, and how to change that.
struct CoachMeetCameraOffPage: View {
    let name: String
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetHead(sprite: FriendsSprites.camera, tint: WorldPalette.iconInk, title: CoachMeetCopy.cameraOff, sentence: CoachMeetCopy.whyCamera(coach))
            FernletFramedSection(header: Text(verbatim: CoachMeetCopy.turnOn)) {
                ForEach(Array(CoachMeetCopy.cameraSteps.enumerated()), id: \.offset) { place, step in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(verbatim: (place + 1).formatted()).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.mossInk)
                        CoachLinkText(step)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                }
            }
        } footer: {
            CoachLinkButton(title: String(localized: "Open Settings"), identifier: "coachMeet.settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            CoachLinkButton(title: String(localized: "Not now"), kind: .secondary, identifier: "coachMeet.close", action: onClose)
        }
    }
}
