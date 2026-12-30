import SwiftUI
import Testing
@testable import Fernlet

/// The recipe book's and the recipe editor's first renders stay well inside an iPhone's 1 MB main-thread stack.
///
/// A Debug build keeps a copy of the view built so far for every modifier step of a `some View` property, so a
/// property's stack frame is about its view's size times its steps. On 2026-12-29 the book's contents were one
/// value of 9.8 KB inside `bookPage` (14.6 KB, thirteen steps), `bookContent`, `bookBody` and `body`: opening
/// the book used 732 KB of stack in a Debug build on the simulator (whose 8 MB stack hides an overflow), and
/// the editor 545 KB. With the contents, the page and the editor's fields boxed in `AnyView`s, neither goes
/// deeper than launching Home does (387 KB). These limits are the sizes measured that day plus about half, so
/// a page put back inline turns this red before it reaches a phone.
@MainActor
struct RecipeBookViewTypeSizeTests {

    /// The most bytes one value of each of the book's views may take.
    private static let bookLimits: [String: Int] = [
        "body": 940,                        // measured 624 bytes
        "bookBody": 880,                    // 586
        "bookContent": 170,                 // 113
        "bookPageWithDestinations": 7_300,  // 4,875: the page's own frame only
        "contentsColumns": 14_600,          // 9,761: the contents' own frame only, no modifier steps
    ]

    /// The most bytes one value of each of the editor's views may take.
    private static let editorLimits: [String: Int] = [
        "body": 8_800,           // measured 5,843 bytes
        "recipeContent": 8_200,  // 5,472
    ]

    /// None of the book's outer views has grown past its limit.
    @Test func bookViewTypesStayInsideTheirLimits() {
        Self.expect(RecipeBookSheet.viewTypeByteSizes, inside: Self.bookLimits)
    }

    /// The book's contents and its page are boxes, so neither is copied whole into the frames above it.
    @Test func bookContentsAndPageStayBoxed() {
        for name in ["contentsPage", "bookPage"] {
            #expect(RecipeBookSheet.viewTypeByteSizes[name] == MemoryLayout<AnyView>.size, "\(name) is no longer an AnyView")
        }
    }

    /// Neither outer view of the editor has grown past its limit.
    @Test func editorViewTypesStayInsideTheirLimits() {
        Self.expect(RecipeSheet.viewTypeByteSizes, inside: Self.editorLimits)
    }

    /// The editor's scrolling fields are a box.
    @Test func editorFieldsStayBoxed() {
        #expect(RecipeSheet.viewTypeByteSizes["editorFields"] == MemoryLayout<AnyView>.size,
                "editorFields is no longer an AnyView")
    }

    /// Records each view of `sizes` that is over its limit, or no longer measured.
    private static func expect(_ sizes: [String: Int], inside limits: [String: Int]) {
        for (name, limit) in limits {
            guard let size = sizes[name] else {
                Issue.record("\(name) is no longer measured")
                continue
            }
            #expect(size <= limit, "\(name) is \(size) bytes; box what was added in an AnyView")
        }
    }
}
