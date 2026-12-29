import Foundation
import SwiftUI
import Testing
@testable import Fernlet

/// Settings' first render stays inside an iPhone's 1 MB main-thread stack.
///
/// A Debug build keeps a copy of the view built so far for every modifier step of a `some View` property, so a
/// property's stack frame is about its view's size times its steps, and the Swift runtime walks a type's whole
/// name, level by level, the first time it builds it. On 2026-12-29 Settings' tile menu was one value of 11 KB
/// inside `body` (26.6 KB, a name of 83,472 characters): opening Settings used 1,092 KB of stack in a Debug
/// build and crashed on the phone with EXC_BAD_ACCESS code 2 (the simulator's 8 MB stack hid it), and 630 KB in
/// a Release build. With the page, the Form and each group of tiles boxed in an `AnyView` it uses 188 KB.
/// These limits are the sizes measured that day plus about half, so a new row fits and a page put back
/// inline, or a new group left unboxed, turns this red before it reaches a phone.
@MainActor
struct SettingsViewTypeSizeTests {

    /// The most bytes one value of each view may take, and the most characters its type's name may have.
    private static let limits: [String: (bytes: Int, nameLength: Int)] = [
        "body": (6_000, 45_000),              // measured 3,971 bytes and 29,684 characters
        "settingsRoot": (1_600, 5_000),       // 1,057 and 3,255
        "settingsContent": (512, 1_600),      // 330 and 1,018
        "searchResultsList": (512, 1_600),    // 328 and 926
        "settingsTilesPage": (3_500, 3_000),  // 2,320 and 1,807: the page's own frame only
        "settingsFormPage": (16_000, 8_000),  // 11,640 and 5,556: the Form's own frame only, four steps
    ]

    /// The views that must stay boxed: the two first pages and every group of tiles.
    private static let boxed = ["settingsTiles", "settingsForm", "yourDayTiles", "friendsTiles", "dataSourcesTiles",
                                "privacyTiles", "advancedTiles"]

    /// No view Settings builds as it opens has grown past its limit.
    @Test func settingsViewTypesStayInsideTheirLimits() {
        let sizes = Dictionary(SettingsSheet.viewTypeSizes.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for (name, limit) in Self.limits {
            guard let size = sizes[name] else {
                Issue.record("\(name) is no longer measured")
                continue
            }
            #expect(size.byteSize <= limit.bytes, "\(name) is \(size.byteSize) bytes; box what was added in an AnyView")
            #expect(size.nameLength <= limit.nameLength, "\(name)'s type name is \(size.nameLength) characters")
        }
    }

    /// The first pages and each group of tiles are boxes, so none is copied whole into the frames above it.
    @Test func pagesAndTileGroupsStayBoxed() {
        let sizes = Dictionary(SettingsSheet.viewTypeSizes.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        for name in Self.boxed {
            #expect(sizes[name]?.byteSize == MemoryLayout<AnyView>.size, "\(name) is no longer an AnyView")
            #expect(sizes[name]?.nesting == 0, "\(name) is no longer an AnyView")
        }
    }
}
