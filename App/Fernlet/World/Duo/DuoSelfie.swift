import AVFoundation
import AVKit
import FernletUI
import SwiftUI

/// When the disposable camera may show its picture on the closed half's screen of an open iPhone Duo (`duo-camera-selfie`).
/// It faces other people, so it is on only while the person asked for it and Fernlet is in front with the camera running:
/// the app leaving the front, a prompt or a review over the camera, the phone folding, or the camera stopping turns it off,
/// and it stays off until they ask again.
nonisolated enum DuoSelfieRules {
    /// - Parameters:
    ///   - isOpen: The phone lies open; closed, the outer screen is the app itself.
    ///   - isInFront: The scene is active: not locked, not in the app switcher, nothing of iOS's over it.
    ///   - isCovered: Something of Fernlet's is over the camera.
    ///   - canShoot: The camera is allowed and running.
    static func mayShow(isOpen: Bool, isInFront: Bool, isCovered: Bool, canShoot: Bool) -> Bool {
        isOpen && isInFront && !isCovered && canShoot
    }
}

/// The outer screen while it is the viewfinder: the main camera's picture, what it is, the way back, and the shutter. The
/// controls are the camera's own, handed in, so a shot counts and winds exactly as it does inside.
struct DuoSelfieScreen<Controls: View>: View {
    let session: AVCaptureSession
    /// The viewfinder's openness: it fades until the film is wound.
    let openness: Double
    let onBack: () -> Void
    @ViewBuilder let controls: Controls

    /// The camera's own dark, the same in light and dark mode.
    private static var dark: Color { WorldPalette.rgb(0x14100C) }

    var body: some View {
        ZStack {
            Self.dark.ignoresSafeArea()
            CameraPreviewView(session: session)
                .opacity(openness)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            LinearGradient(colors: [.clear, Self.dark.opacity(0.82)], startPoint: .top, endPoint: .bottom)
                .frame(height: 250)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                titleRow
                Spacer(minLength: 0)
                controls
                Text(DuoCopy.selfieLine)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.gameCream)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
        }
        .environment(\.fernletFramedLook, WorldTheme.framedLook)
        .environment(\.fernletFold, FernletFold(isOuter: true, stripHeight: DuoLayout.plateHeight, clockWidth: 184))
        .fernletFullWidthOnFold()
    }

    private var titleRow: some View {
        HStack(spacing: 12) {
            WorldCloseButton(action: onBack)
                .accessibilityLabel(Text(DuoCopy.backInside))
                .accessibilityInputLabels([Text(DuoCopy.backInside), Text(WorldCloseButton.label)])
            DuoCameraPill(text: Text(DuoCopy.selfieTitle))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .fernletTitleRowInStrip(clearsClock: true, trailingInset: 18, topInset: 0)
    }
}

/// Words over the camera's picture: cream on a dark pill (`.lbl`).
struct DuoCameraPill: View {
    let text: Text

    var body: some View {
        text
            .font(FernletFramedFont.button)
            .foregroundStyle(WorldPalette.gameCream)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(WorldPalette.rgb(0x1E1A16).opacity(0.78), in: RoundedRectangle(cornerRadius: 9))
    }
}

extension View {
    /// Shows `content` on the outer screen of an open iPhone Duo while `isOn`; iOS turns `isOn` off when it takes the screen
    /// back. The Camera Control then shoots too. Nothing on any other iPhone, or before iOS 27.1.
    @ViewBuilder
    func duoSelfie(isOn: Binding<Bool>, onCameraControl: @escaping () -> Void, @ViewBuilder content: @escaping () -> some View) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            self
                .onCameraCaptureEvent(isEnabled: isOn.wrappedValue) { event in
                    if event.phase == .ended { onCameraControl() }
                }
                .sceneAccessory { CameraCaptureAccessory(isEnabled: isOn, content: content) }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
