//
//  FernletPhoto.swift
//  FernletUI
//
//  The platform image seam: a photograph drawn from its file's bytes.
//

import SwiftUI

/// A photograph drawn from encoded image data, filling its frame; nothing when the data is no image.
///
/// It opts out of Smart Invert, which would otherwise turn the photograph into a negative: the one case
/// where the accommodation destroys the content it is meant to help read. The chrome around a photo
/// still inverts.
struct FernletPhoto: View {
    let data: Data

    #if canImport(UIKit)
    var body: some View {
        if let picture = UIImage(data: data) {
            Image(uiImage: picture)
                .resizable()
                .scaledToFill()
                .accessibilityIgnoresInvertColors()
        }
    }
    #else
    var body: some View {
        if let picture = NSImage(data: data) {
            Image(nsImage: picture)
                .resizable()
                .scaledToFill()
                .accessibilityIgnoresInvertColors()
        }
    }
    #endif
}
