import SwiftUI
import Testing
@testable import Fernlet

/// Settings' Privacy & Data page stays well inside an iPhone's 1 MB main-thread stack.
///
/// A Debug build keeps a copy of the view built so far for every modifier step of a `some View` property, so a
/// property's stack frame is about its view's size times its steps. On 2026-12-29 the page's controls were one
/// value of 17.3 KB inside `content`, `screenContent` (18.3 KB) and `body` (21.1 KB) and both alert wrappers:
/// the page used 683 KB of stack at its Face ID check and 792 KB once verified, in a Debug build on the
/// simulator (whose 8 MB stack hides an overflow). With the controls and the sealed-backup lines boxed in
/// `AnyView`s it goes no deeper than launching Home does (387 KB). These limits are the sizes measured that
/// day plus about half, so the controls put back inline turn this red before the page reaches a phone.
@MainActor
struct PrivacyDataViewTypeSizeTests {

    /// The most bytes one value of each view may take.
    private static let limits: [String: Int] = [
        "body": 8_700,                   // measured 5,792 bytes
        "screenContent": 4_500,          // 2,987
        "content": 3_000,                // 2,017
        "privacyControlsStack": 16_000,  // 10,720: the controls' own frame only, three steps
        "sealedBackupStatusLines": 9_900,  // 6,600: the lines' own frame only, no modifier steps
    ]

    /// None of the page's outer views has grown past its limit.
    @Test func privacyDataViewTypesStayInsideTheirLimits() {
        let sizes = PrivacyDataSettingsView.viewTypeByteSizes
        for (name, limit) in Self.limits {
            guard let size = sizes[name] else {
                Issue.record("\(name) is no longer measured")
                continue
            }
            #expect(size <= limit, "\(name) is \(size) bytes; box what was added in an AnyView")
        }
    }

    /// The controls and the sealed-backup lines are boxes, so neither is copied whole into the frames above it.
    @Test func controlsAndBackupLinesStayBoxed() {
        for name in ["privacyControls", "sealedBackupStatusBanner"] {
            #expect(PrivacyDataSettingsView.viewTypeByteSizes[name] == MemoryLayout<AnyView>.size,
                    "\(name) is no longer an AnyView")
        }
    }
}
