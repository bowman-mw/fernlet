// HouseholdCodeCamera.swift
// Fernlet
//
// What the codes ask of the device itself: whether it can read the household's codes (plan section 18: today's
// scanner never asks whether scanning is supported, so this one must, and say so), the owner check before the
// keys are handed over, and the screen brightness while a code shows.

import AVFoundation
import FernletDomainModel
import FernletLock
import SwiftUI
import UIKit
import VisionKit

/// Asks whether the camera can read codes: a device whose camera VisionKit can't scan with is told so (`f_scan`),
/// and one where the person has not let Fernlet use the camera is sent to Settings (`f_cam`). The first time, iOS
/// asks the person for the camera here.
nonisolated enum HouseholdCodeCamera {
    /// Whether the camera can read codes now.
    @MainActor
    static func readiness() async -> HouseholdCameraReadiness {
        guard DataScannerViewController.isSupported else { return .cannotScan }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            return .denied
        case .notDetermined:
            guard await AVCaptureDevice.requestAccess(for: .video) else { return .denied }
        case .authorized:
            break
        @unknown default:
            break
        }
        return DataScannerViewController.isAvailable ? .ready : .cannotScan
    }
}

extension HouseholdCodeHostNeeds {
    /// The owner check before code 4, for ``verifyOwner``: Face ID, Touch ID or the passcode, with a new
    /// `LAContext` each time (`LocalAuthenticationDeviceOwnerVerifier`). The ceremony refuses `.passcodeNotSet`.
    static func checkDeviceOwner() async -> DeviceOwnerVerification {
        let reason = AddressedCopy.plain(HouseholdCodeCopy.ownerCheckReason)
        return await LocalAuthenticationDeviceOwnerVerifier(localizedReason: reason).verifyDeviceOwner()
    }
}

/// Turns the screen up to full brightness while a code shows and puts it back where it was after, so the other
/// device's camera reads the code in any light. Only while Fernlet is in front; iOS restores it itself when Fernlet
/// leaves.
private struct ScreenBrightnessModifier: ViewModifier {
    /// Whether a code shows.
    let isActive: Bool
    @Environment(\.scenePhase) private var scenePhase
    /// The brightness before it was turned up, while it is.
    @State private var restore: CGFloat?

    func body(content: Content) -> some View {
        content
            .onAppear(perform: apply)
            .onDisappear(perform: release)
            .onChange(of: isActive) { _, _ in apply() }
            .onChange(of: scenePhase) { _, _ in apply() }
    }

    /// Full brightness while a code shows and Fernlet is in front; otherwise as it was.
    private func apply() {
        guard isActive, scenePhase == .active, let screen = Self.screen else { return release() }
        if restore == nil { restore = screen.brightness }
        screen.brightness = 1
    }

    /// Puts the brightness back, once.
    private func release() {
        guard let restore, let screen = Self.screen else { return }
        screen.brightness = restore
        self.restore = nil
    }

    /// The screen of the scene in front (brightness is the device's main screen's).
    private static var screen: UIScreen? {
        UIApplication.shared.connectedScenes.lazy
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .screen
    }
}

extension View {
    /// Full screen brightness while `active` and Fernlet is in front, put back after (a code on screen).
    func brightensScreen(_ active: Bool) -> some View {
        modifier(ScreenBrightnessModifier(isActive: active))
    }
}
