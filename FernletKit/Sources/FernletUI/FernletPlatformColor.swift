//
//  FernletPlatformColor.swift
//  FernletUI
//
//  The platform colour seam: `UIColor` on iOS, `NSColor` on the Mac, under one name, with the few
//  operations whose spelling or behaviour differs. The palette (`FernletTheme.swift`) and the tokens
//  (`FernletUIComponents.swift`) are written once against it.
//
//  On iOS the three names below ARE UIKit's types, so nothing about the iOS palette passes through an
//  extra layer.
//
//  Two AppKit differences this file absorbs:
//  - An `NSColor` that is not in an RGB colour space raises when asked for its components, where a
//    `UIColor` answers false. The Mac side converts to sRGB first and reports nil when it can't.
//  - An `NSColor`'s dynamic provider is handed an `NSAppearance`, which carries the interface style and
//    Increase Contrast together as one name.
//

import SwiftUI

#if canImport(UIKit)
import UIKit

/// The platform's colour class.
public typealias FernletPlatformColor = UIColor
/// The platform's light or dark setting.
public typealias FernletInterfaceStyle = UIUserInterfaceStyle
/// The platform's Increase Contrast setting; `.high` is on.
public typealias FernletInterfaceContrast = UIAccessibilityContrast

nonisolated extension FernletPlatformColor {
    /// A colour worked out each time it is drawn, from the interface style and Increase Contrast.
    ///
    /// `resolve` runs on whatever thread resolves the trait collection, SwiftUI's off-main render
    /// thread included. The `@Sendable` on both closures is what keeps it off this module's
    /// `defaultIsolation(MainActor.self)`; without it the Swift 6 executor check traps there.
    static func adaptive(
        _ resolve: @escaping @Sendable (FernletInterfaceStyle, FernletInterfaceContrast) -> FernletPlatformColor
    ) -> FernletPlatformColor {
        UIColor { @Sendable trait in resolve(trait.userInterfaceStyle, trait.accessibilityContrast) }
    }

    /// The system's page colour: the last resort when a stored hex and the built-in one both fail.
    static var systemPage: FernletPlatformColor { .systemBackground }

    /// The red, green, blue and alpha components, or nil when the colour has no RGB form.
    var rgbComponents: (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return (red, green, blue, alpha)
    }

    /// The hue, saturation, brightness and alpha components, or nil when the colour has no such form.
    var hsbComponents: (hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat)? {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 1
        guard getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else { return nil }
        return (hue, saturation, brightness, alpha)
    }
}
#else
import AppKit

/// The platform's colour class.
public typealias FernletPlatformColor = NSColor

/// Light or dark, as UIKit's `UIUserInterfaceStyle` names them.
public nonisolated enum FernletInterfaceStyle: Sendable {
    /// Not stated; the palette draws light.
    case unspecified
    /// Light.
    case light
    /// Dark.
    case dark
}

/// The Increase Contrast setting, as UIKit's `UIAccessibilityContrast` names it.
public nonisolated enum FernletInterfaceContrast: Sendable {
    /// Not stated; the palette draws its normal inks.
    case unspecified
    /// Off.
    case normal
    /// On.
    case high
}

nonisolated extension FernletPlatformColor {
    /// A colour worked out each time it is drawn, from the interface style and Increase Contrast, both
    /// read from the appearance AppKit is drawing with. `resolve` may run on any thread, so it is
    /// `@Sendable`, as on iOS.
    static func adaptive(
        _ resolve: @escaping @Sendable (FernletInterfaceStyle, FernletInterfaceContrast) -> FernletPlatformColor
    ) -> FernletPlatformColor {
        NSColor(name: nil) { @Sendable appearance in
            let name = appearance.bestMatch(from: [
                .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
            ])
            let isDark = name == .darkAqua || name == .accessibilityHighContrastDarkAqua
            let isHigh = name == .accessibilityHighContrastAqua || name == .accessibilityHighContrastDarkAqua
            return resolve(isDark ? .dark : .light, isHigh ? .high : .normal)
        }
    }

    /// The system's page colour: the last resort when a stored hex and the built-in one both fail.
    static var systemPage: FernletPlatformColor { .windowBackgroundColor }

    /// The red, green, blue and alpha components in sRGB, or nil when the colour has no RGB form.
    var rgbComponents: (red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat)? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        return (color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent)
    }

    /// The hue, saturation, brightness and alpha components, or nil when the colour has no such form.
    var hsbComponents: (hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat)? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        return (color.hueComponent, color.saturationComponent, color.brightnessComponent, color.alphaComponent)
    }
}
#endif

nonisolated extension Color {
    /// A SwiftUI colour over ``FernletPlatformColor/adaptive(_:)``: what every adaptive token is.
    static func adaptive(
        _ resolve: @escaping @Sendable (FernletInterfaceStyle, FernletInterfaceContrast) -> FernletPlatformColor
    ) -> Color {
        Color(FernletPlatformColor.adaptive(resolve))
    }
}
