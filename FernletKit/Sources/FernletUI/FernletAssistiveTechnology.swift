//
//  FernletAssistiveTechnology.swift
//  FernletUI
//
//  The platform accessibility seam: which assistive technologies are running, from `UIAccessibility`
//  on iOS and `NSWorkspace` on the Mac.
//

#if canImport(UIKit)
import UIKit

/// The assistive technologies running now. Read at the moment of use, never cached: each can be turned
/// on mid-session.
enum FernletAssistiveTechnology {
    /// Whether VoiceOver is on.
    static var isVoiceOverRunning: Bool { UIAccessibility.isVoiceOverRunning }
    /// Whether Switch Control is on.
    static var isSwitchControlRunning: Bool { UIAccessibility.isSwitchControlRunning }
}
#else
import AppKit

/// The assistive technologies running now. Read at the moment of use, never cached: each can be turned
/// on mid-session.
enum FernletAssistiveTechnology {
    /// Whether VoiceOver is on.
    static var isVoiceOverRunning: Bool { NSWorkspace.shared.isVoiceOverEnabled }
    /// Whether Switch Control is on.
    static var isSwitchControlRunning: Bool { NSWorkspace.shared.isSwitchControlEnabled }
}
#endif
