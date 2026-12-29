// HouseholdCodePieces.swift
// Fernlet
//
// The pieces every code screen is built of (household spec section 15, the drawings' `qr`, `cam`, `turn`, `meter`,
// `nt`): the moving code on white in the framed card as today's verify code is drawn (`VerifyQRViews.swift`), the
// camera that reads the other device's code (today's VisionKit viewfinder in its continuous mode), the line that
// names which device to point where, and the pieces meter.

import FernletHousehold
import FernletLook
import FernletUI
import Foundation
import SwiftUI
import UIKit
import Vision

/// A code on screen: each of its pieces one QR code, a few a second, round and round. One piece stands still.
/// Under Reduce Motion it still moves, since it carries the keys. Drawn on white in the framed card, white in dark
/// mode too, and kept out of Smart Invert, because a camera reads dark modules on light.
struct HouseholdMovingCodeView: View {
    /// The QR codes' texts, one a piece.
    let payloads: [String]
    /// The pieces drawn, for ``payloads``.
    @State private var images: [UIImage] = []
    /// The payloads ``images`` were drawn for.
    @State private var drawnFor: [String] = []

    /// How long each piece shows: four a second.
    static let pieceSeconds = 0.25

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.pieceSeconds)) { context in
            card(Self.image(of: images, at: context.date))
        }
        .onAppear(perform: draw)
        .onChange(of: payloads) { _, _ in draw() }
        .accessibilityElement()
        .accessibilityLabel(Text(HouseholdCodeCopy.theCode))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("household.code.qr")
    }

    /// The white framed card round one piece.
    private func card(_ image: UIImage?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        return ZStack {
            Color.white
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .padding(16)
        .frame(maxWidth: 300)
        .background(Color.white, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 3))
        .accessibilityIgnoresInvertColors()
        .frame(maxWidth: .infinity)
    }

    /// The piece showing at `date`.
    static func image(of images: [UIImage], at date: Date) -> UIImage? {
        guard !images.isEmpty else { return nil }
        let index = Int(date.timeIntervalSinceReferenceDate / pieceSeconds) % images.count
        return images[index]
    }

    /// Draws every piece once, at medium correction (`QRCodeRenderer`).
    private func draw() {
        guard drawnFor != payloads else { return }
        drawnFor = payloads
        images = payloads.compactMap { payload in QRCodeRenderer.image(for: payload) }
    }
}

/// The camera reading the other device's code: VisionKit's viewfinder in its continuous mode, QR codes only. In
/// its framed window (`c1b`, `c4b`) it is one picture for VoiceOver, "Camera"; behind a code shown it reads the
/// next code unseen, and is hidden from VoiceOver.
struct HouseholdCodeCameraView: View {
    /// Whether it is the camera's window, or runs behind the code shown.
    let isShown: Bool
    /// Each new payload a code in view shows.
    let onPayload: (String) -> Void
    /// Whether any code is in view, each time that changes.
    let onInView: (Bool) -> Void
    /// The camera stopped (access taken away, or another app took it).
    let onUnavailable: () -> Void

    var body: some View {
        let scanner = BarcodeDataScannerView(symbologies: [.qr], continuous: true, onPayload: onPayload,
                                             onUnavailable: onUnavailable, onInView: onInView)
        if isShown {
            scanner
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 3))
                .frame(height: 230)
                .accessibilityElement()
                .accessibilityLabel(Text(HouseholdCodeCopy.camera))
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("household.code.camera")
        } else {
            scanner
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}

/// The camera's window while the camera can't run yet (asking for access, or a DEBUG test scene): its dark frame
/// and the aiming frame, with nothing behind.
struct HouseholdCodeCameraStandIn: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(WorldPalette.rgb(0x17130F))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.rgb(0xFFF1CF).opacity(0.85), lineWidth: 3)
                .padding(.horizontal, 66).padding(.vertical, 20))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 3))
            .frame(height: 230)
            .accessibilityElement()
            .accessibilityLabel(Text(HouseholdCodeCopy.camera))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("household.code.camera")
    }
}

/// The one sentence a screen gives: which device to point where, in the accent box with this device's picture.
/// A heading for VoiceOver.
struct HouseholdCodeTurnLine: View {
    /// The sentence.
    let words: LocalizedStringResource
    /// This device, for its picture.
    let kind: HouseholdDeviceKind

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            WorldSpriteView(sprite: HouseholdCodeSprites.device(kind), scale: 2)
            Text(words)
                .font(Font.custom(FernletFontName.dmSansBold, size: 16.5, relativeTo: .body))
                .foregroundStyle(WorldPalette.onAccent)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(WorldPalette.accent, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("household.code.turn")
    }
}

/// How many of a moving code's pieces the camera has read: a bar, one picture for VoiceOver ("2 of 3 pieces").
struct HouseholdCodeMeter: View {
    /// How far it has come.
    let progress: HouseholdCodeProgress

    var body: some View {
        let share = progress.count > 0 ? min(1, Double(progress.received) / Double(progress.count)) : 0
        GeometryReader { proxy in
            WorldPalette.moss
                .frame(width: proxy.size.width * share)
        }
        .frame(height: 14)
        .background(WorldPalette.paperShade)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .animation(.easeOut(duration: 0.2), value: progress)
        .accessibilityElement()
        .accessibilityLabel(Text(HouseholdCodeCopy.pieces(progress.received, of: progress.count)))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("household.code.meter")
    }
}

/// A screen's line under the code or the camera.
struct HouseholdCodeNote: View {
    /// The words.
    let words: LocalizedStringResource

    var body: some View {
        Text(words)
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
