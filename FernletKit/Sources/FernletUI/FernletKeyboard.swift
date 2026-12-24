//
//  FernletKeyboard.swift
//  FernletUI
//
//  The platform text entry seam: the on-screen keyboard's Done button and its automatic capitals, which
//  a Mac has no use for, and the bezel a Mac draws round every text field, which a field in Fernlet's own
//  frame has no use for.
//

import SwiftUI

#if os(iOS)
import UIKit

extension View {
    /// Readies a text field for Fernlet's own frame: each sentence starts with a capital.
    func fernletTextEntry() -> some View {
        textInputAutocapitalization(.sentences)
    }
}

public extension View {
    /// A keyboard accessory toolbar carrying a single moss "Done" (checkmark) button that dismisses the
    /// keyboard globally: the numeric pads otherwise have no return key and float over the save bar.
    /// Resigning first responder app-wide (rather than a per-field `FocusState`) is what lets one
    /// modifier cover every field on a page.
    ///
    /// **Attach it in the same hosting controller as the fields** — at the root of a sheet that has
    /// no `NavigationStack`, or on the page itself when the page lives in a stack. Every page of a
    /// stack, its root included, is hosted in its own controller, and a toolbar declared OUTSIDE the
    /// stack reaches none of them: the Food tab's and the stack-wrapping sheets' Done showed on no
    /// page at all (2026-10-01, iOS 26.5). A presented sheet is a host of its own too. It inherits a
    /// Done declared AROUND the view whose `.sheet` presents it (Settings' pushed pages reach the
    /// memory editor that way), never one declared inside the content the `.sheet` modifier wraps,
    /// so a sheet presented bare declares its own at its root. From the Private hub even that never
    /// rendered, while one on a `NavigationStack` page inside the sheet did, so the hub's day and
    /// entry editors host theirs on a stack page. Declare it once per page — two in one page put
    /// two buttons in the bar.
    func keyboardDoneToolbar() -> some View {
        self.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
                    )
                } label: {
                    // `FernletUICopy` (a resolved String), not a literal: a LocalizedStringKey
                    // written inside this package resolves against Bundle.main and never sees this
                    // module's catalog. See FernletUICopy's header.
                    //
                    // The icon is a UIImage carrying its own accessibility label: the bar renders
                    // this button as a native image item and names it after the image alone, so an
                    // `Image(systemName:)` was announced as "selected" (the symbol's own label) and
                    // `.accessibilityLabel` on the button never reached the item.
                    //
                    // It deliberately carries no `.accessibilityIgnoresInvertColors()`, unlike the
                    // photographs and rendered bitmaps that modifier exists for: this is a template
                    // glyph drawn in the tint, so under Smart Invert it has to invert with the bar
                    // it sits on, as any `Image(systemName:)` does. The accessibility wall's A6 rule
                    // reads the line as a bitmap; its entry in Scripts/accessibility-allowlist.json
                    // carries this reasoning. Do not trade that entry for the modifier.
                    Label {
                        Text(verbatim: FernletUICopy.done)
                    } icon: {
                        Image(uiImage: KeyboardDoneGlyph.image())
                    }
                }
                // Tint, not `foregroundStyle`: the native item ignored the style and drew the
                // checkmark in the default ink.
                .tint(Color.moss)
            }
        }
    }
}

/// The keyboard accessory's checkmark, as a `UIImage` that names itself "Done" (localized).
///
/// ``SwiftUI/View/keyboardDoneToolbar()`` hands it to the bar because the native item the bar
/// draws takes its accessibility label from its image and nothing else: from an SF Symbol that is
/// the symbol's own description ("selected"), which is what VoiceOver read and why no query found
/// a "Done" (2026-10-01, iOS 26.5).
private enum KeyboardDoneGlyph {
    /// A template COPY of the symbol, never the symbol image itself: `UIImage(systemName:)` hands
    /// every caller the same cached instance (measured on iOS 26.5), so labelling that one would
    /// rename the checkmark everywhere UIKit draws it. `withRenderingMode` returns a new image.
    ///
    /// The template mode is load-bearing a second way: a template image has no colours of its own
    /// (the bar draws it in the button's tint), so Smart Invert inverts it with the bar like any
    /// other symbol, and the accessibility wall's A6 allowlist entry for its call site rests on
    /// exactly that. An image here that carried colours of its own would have to be decided
    /// against that rule again.
    @MainActor
    static func image() -> UIImage {
        let image = (UIImage(systemName: "checkmark.circle.fill") ?? UIImage()).withRenderingMode(.alwaysTemplate)
        image.accessibilityLabel = FernletUICopy.done
        return image
    }
}
#else
extension View {
    /// Readies a text field for Fernlet's own frame: without the Mac's bezel.
    func fernletTextEntry() -> some View { textFieldStyle(.plain) }
}

public extension View {
    /// Does nothing on the Mac, which has no on-screen keyboard to put away.
    func keyboardDoneToolbar() -> some View { self }
}
#endif
