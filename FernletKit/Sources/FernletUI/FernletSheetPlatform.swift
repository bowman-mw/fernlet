//
//  FernletSheetPlatform.swift
//  FernletUI
//
//  The platform sheet seam. An iOS sheet slides up to full height and is dragged by its grabber; a Mac
//  sheet hangs inside its window, takes its size from its content and cannot be dragged away.
//

import SwiftUI

#if os(iOS)
/// What a sheet can do here.
nonisolated enum FernletSheetPlatform {
    /// Whether a sheet is dragged by a grabber, so the framed sheet draws its wooden one.
    static let hasGrabber = true
}

extension View {
    /// Does nothing on iOS, where a sheet's height comes from its detents.
    func fernletSheetRoom() -> some View { self }
}
#else
/// What a sheet can do here.
nonisolated enum FernletSheetPlatform {
    /// Whether a sheet is dragged by a grabber: never on the Mac, so the framed sheet draws none.
    static let hasGrabber = false
}

extension View {
    /// Gives a sheet room for a form: a Mac sheet is only as large as its content asks, and a scrolling
    /// one asks for almost nothing. A sheet that wants more sets a larger frame of its own.
    func fernletSheetRoom() -> some View {
        frame(minWidth: 480, minHeight: 560)
    }
}
#endif
