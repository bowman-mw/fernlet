import SwiftUI
import Testing
@testable import Fernlet

/// The workout runner's first render stays inside an iPhone's 1 MB main-thread stack.
///
/// A Debug build keeps a copy of the view built so far for every modifier step of a `some View` property, so a
/// property's stack frame is about its view's size times its steps. On 2026-12-29 the runner's four phase pages
/// were one value inside `runner` and `body`: a lift's page used 940 KB of stack in a Debug build on the
/// simulator, 84 KB short of the crash Settings had that day (the simulator's 8 MB stack hides it). With the
/// phase's page and the exercise card boxed in an `AnyView` it uses 540 KB. These limits are the sizes
/// measured that day plus about half, so a page put back inline turns this red before it reaches a phone.
@MainActor
struct GuidedRunnerViewTypeSizeTests {

    /// The most bytes one value of each view may take.
    private static let limits: [String: Int] = [
        "body": 14_000,   // measured 9,416 bytes
        "runner": 8_800,  // 5,817
    ]

    /// Neither outer view of the runner has grown past its limit.
    @Test func runnerViewTypesStayInsideTheirLimits() {
        let sizes = GuidedWorkoutSheet.viewTypeByteSizes
        for (name, limit) in Self.limits {
            guard let size = sizes[name] else {
                Issue.record("\(name) is no longer measured")
                continue
            }
            #expect(size <= limit, "\(name) is \(size) bytes; box what was added in an AnyView")
        }
    }

    /// The phase's page is a box, so it is not copied whole into the frames above it.
    @Test func phasePageStaysBoxed() {
        #expect(GuidedWorkoutSheet.viewTypeByteSizes["phaseContent"] == MemoryLayout<AnyView>.size,
                "phaseContent is no longer an AnyView")
    }
}
