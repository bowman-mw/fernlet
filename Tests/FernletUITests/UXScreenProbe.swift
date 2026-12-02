import UIKit
import XCTest

// MARK: - UX appearance test harness
//
// These helpers back the ScreenAppearance* suites, whose job is different from every
// other UI suite in the tree: instead of asserting behavior (does element X exist / is it
// enabled), they check that each screen *looks right* — rendered, not clipped off-screen,
// not blank, not riding under the status bar — and attach a labeled screenshot of every
// screen so the whole app can be reviewed as a gallery in one test run.
//
// What XCUITest can and can't see: it has no access to colors or fonts, so true visual
// fidelity (the warm parchment / serif "vibe") is verified by the attached screenshots.
// What it *can* check deterministically is geometry — element frames vs the screen and the
// tab bar — which is exactly the class of "this screen looks off" bug (clipped headers,
// content pushed off-screen, blank states) that motivated this suite.

/// Builds a `-completeOnboarding` app pre-seeded with representative demo content
/// (`FERNLET_UI_TEST_SEED_DEMO`) so screens render populated rather than empty, and hands it back
/// only once the launch overlay has given the screen to the app — see
/// ``waitForLaunchHandover(_:openSheet:file:line:)``.
@MainActor
enum UXTestApp {
    /// Launches the seeded app and returns once its launch overlay has handed over.
    ///
    /// - Parameters:
    ///   - sheetID: A `FernletSheet` id for `FERNLET_UI_TEST_OPEN_SHEET`, presented as launch ends.
    ///   - bypassPrivateLock: Sets `FERNLET_UI_TEST_BYPASS_PRIVATE_LOCK`.
    ///   - extraEnvironment: Further launch-environment entries.
    ///   - file: The calling test's file, so a launch that never hands over fails at the caller.
    ///   - line: The calling test's line.
    static func launch(
        openSheet sheetID: String? = nil,
        bypassPrivateLock: Bool = false,
        extraEnvironment: [String: String] = [:],
        file: StaticString = #file,
        line: UInt = #line
    ) -> XCUIApplication {
        forcePortrait()
        let app = XCUIApplication()
        app.launchArguments = ["-completeOnboarding"]
        app.launchEnvironment["FERNLET_UI_TEST_SEED_DEMO"] = "1"
        if let sheetID { app.launchEnvironment["FERNLET_UI_TEST_OPEN_SHEET"] = sheetID }
        if bypassPrivateLock { app.launchEnvironment["FERNLET_UI_TEST_BYPASS_PRIVATE_LOCK"] = "1" }
        for (key, value) in extraEnvironment { app.launchEnvironment[key] = value }
        app.launch()
        waitForLaunchHandover(app, openSheet: sheetID, file: file, line: line)
        return app
    }

    /// `LaunchScreen`'s anchor in `App/Fernlet/ContentView.swift` — a frozen token. The one view
    /// covers both launch phases (`FernletApp` while the store loads, `ContentView` while
    /// `LaunchPreparationService` prepares), so its absence means both are over.
    static let launchOverlayIdentifier = "launch.screen"

    /// The longest a launch may take to hand over before the test fails. The slowest measured was a
    /// cold launch after `simctl erase` with the Mac deep in swap, whose overlay came down about 15s
    /// into the test (2026-09-25). Four times that is headroom for a loaded machine, and only a
    /// launch that is genuinely stuck ever spends it.
    static let launchHandoverTimeout: TimeInterval = 60

    /// Blocks until the launch overlay has handed the screen to the app: the tab bar is in the tree
    /// — its Home tab hittable, unless a sheet was asked for — and `LaunchScreen`'s anchor has left
    /// it. Fails the test once, saying what it saw, when that takes longer than
    /// ``launchHandoverTimeout``.
    ///
    /// **Why `launch()` is not enough.** XCUITest's launch returns when the app first goes idle, and
    /// the app goes idle with the overlay still up — `LaunchPreparationService` is awaiting work
    /// XCUITest cannot see. Measured 2026-09-25 on a fresh iPhone 17 simulator: `launch()` returned
    /// with the overlay showing on every launch: 3.8-4.6s after it began on a cold launch, 2.7-2.8s
    /// on a warm one, up to 10.5s with the Mac under load. A test's first tap then waited for idle
    /// (2ms — already idle), missed its target, retried a second later, found the tab bar, and
    /// synthesized its event 0.2-0.9s after that with no second wait for idle. On the failing runs
    /// that put the tap about 0.2s after Home first showed in the screen recording, and under
    /// memory pressure (15.4 of 16 GB swap in use) it did nothing on 2 of 2 first runs after an
    /// erase — `ProgressPhotoUITests` then audited Home under Move's name. The waits below cannot
    /// finish before the app has taken over, because XCUITest's queries are answered on its main
    /// thread (the one that straddled the hand-over took 0.9s); after them the first action finds
    /// its target at once, and its own wait for idle comes after the hand-over rather than before
    /// it.
    ///
    /// **Sheets.** `FERNLET_UI_TEST_OPEN_SHEET` presents in the same update that removes the overlay
    /// and covers the tab bar, so a sheet launch asks only that the Home tab EXISTS (measured: under
    /// a presented sheet it does, and is not hittable). Waiting for the sheet is the test's own job:
    /// every sheet probe opens with `assertOnScreen("sheet.<id>")`.
    ///
    /// **What this does not prove.** The overlay leaves the accessibility tree at the START of its
    /// 0.45s cross-fade, not the end — a snapshot with no overlay and the whole tab bar came with a
    /// screenshot of Home still washed out — and the Home tab reports hittable from its first
    /// appearance. So this establishes that the hand-over has begun and the tab bar is live, not
    /// that the fade has finished.
    ///
    /// **Cost.** Each XCTest wait spends about a second before its first look even when its
    /// condition already holds (measured 1.06-1.21s apiece), so every step asks directly first: a
    /// launch that has already handed over costs three queries, not three seconds. Every step also
    /// gets at least a second of real looking after the deadline, so a runner that stalls mid-wait
    /// is never failed by the clock alone.
    static func waitForLaunchHandover(
        _ app: XCUIApplication,
        openSheet sheetID: String?,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        XCTContext.runActivity(named: "Wait for the launch overlay to hand over") { activity in
            let deadline = Date().addingTimeInterval(launchHandoverTimeout)
            func remaining() -> TimeInterval { max(deadline.timeIntervalSinceNow, 1) }
            // World build: Home is the map, whose status plate is the first control to hand over
            // (there is no "Home" tab button any more; the item bar names the other five).
            let homeTab = app.buttons["world.statusPlate"].firstMatch
            let overlay = app.descendants(matching: .any)[launchOverlayIdentifier]
            let tabBarUp = homeTab.exists || homeTab.waitForExistence(timeout: remaining())
            let homeReady = tabBarUp && (sheetID != nil || homeTab.isHittable
                || homeTab.wait(for: \.isHittable, toEqual: true, timeout: remaining()))
            let overlayGone = homeReady
                && (!overlay.exists || overlay.waitForNonExistence(timeout: remaining()))
            guard !overlayGone else { return }
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = "Launch overlay did not hand over"
            activity.add(screenshot)
            XCTFail(launchHandoverFailure(app, overlay: overlay, homeTab: homeTab), file: file, line: line)
        }
    }

    /// What a launch that never handed over is stuck on, and where to look first.
    private static func launchHandoverFailure(
        _ app: XCUIApplication,
        overlay: XCUIElement,
        homeTab: XCUIElement
    ) -> String {
        let stuck: String
        if app.state != .runningForeground {
            stuck = "the app is not in the foreground (state \(app.state.rawValue)) — it likely crashed"
        } else if overlay.exists {
            let lines = overlay.staticTexts.allElementsBoundByIndex.prefix(4).map(\.label)
            stuck = "the launch overlay is still up (\(lines.joined(separator: " / ")))"
        } else if !homeTab.exists {
            stuck = "the launch overlay has gone but the tab bar never appeared"
        } else {
            stuck = "the tab bar is up but its Home tab is not hittable — something covers it"
        }
        return """
            The app did not hand over from its launch overlay within \(Int(launchHandoverTimeout))s: \
            \(stuck). A cold launch after `simctl erase` on a Mac short of memory is the slowest \
            case — check `sysctl vm.swapusage` and rerun warm before blaming the app.
            """
    }

    /// Puts the simulator back in portrait before an app launches.
    ///
    /// Simulator orientation is HOST state: it survives between runs, nothing in this repo sets it,
    /// and it drifts. On 2026-08-27 both the `iPhone 17` device and `Fernlet-A11y` were found
    /// rotated to landscape mid-session, having been portrait for the preceding runs of the same
    /// binary. That matters more here than in an ordinary UI suite, because
    /// ``UXScreenProbe/auditBaselines`` freezes per-screen CLIPPING and HIT-REGION findings, and
    /// both are functions of the window the screen laid out in — a rotated simulator fails most
    /// screens in BOTH directions at once and reads exactly like a real regression.
    ///
    /// ``UXScreenProbe/isOnBaselineEnvironment(file:line:)`` is the backstop that says so out loud;
    /// this is what stops it being needed. Call it from any probe suite that builds its own
    /// `XCUIApplication` instead of going through
    /// ``launch(openSheet:bypassPrivateLock:extraEnvironment:file:line:)``.
    static func forcePortrait() {
        XCUIDevice.shared.orientation = .portrait
    }
}

/// Layout-sanity + screenshot probe for a single screen or sheet. Chainable; every
/// assertion carries a `[screen]` prefixed message so a gallery run pinpoints which screen
/// is off.
@MainActor
struct UXScreenProbe {
    let app: XCUIApplication
    let name: String
    unowned let test: XCTestCase

    /// Frame-math slack (pt) to absorb rounding / antialiasing.
    private let tolerance: CGFloat = 1.0

    /// The audit passes this probe runs: every one (``auditPasses``) unless it was made with fewer.
    private let passes: [XCUIAccessibilityAuditType]

    init(_ app: XCUIApplication, _ name: String, in test: XCTestCase,
         passes: [XCUIAccessibilityAuditType]? = nil) {
        self.app = app
        self.name = name
        self.test = test
        self.passes = passes ?? Self.auditPasses
    }

    var window: XCUIElement { app.windows.firstMatch }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    // MARK: Core assertions

    /// The anchor rendered, has a non-degenerate frame, and sits fully within the screen
    /// (not clipped off any edge). This is the workhorse "the screen looks structurally
    /// correct" check.
    @discardableResult
    func assertOnScreen(
        _ identifier: String,
        timeout: TimeInterval = 8,
        file: StaticString = #file,
        line: UInt = #line
    ) -> Self {
        assertElementOnScreen(element(identifier), "anchor '\(identifier)'", timeout: timeout, file: file, line: line)
    }

    /// Same on-screen / not-clipped checks as `assertOnScreen` but against an element the
    /// caller already has (e.g. a title `staticText` or a `Continue` button) — used where a
    /// screen has no stable identifier to key on.
    @discardableResult
    func assertElementOnScreen(
        _ el: XCUIElement,
        _ describe: String,
        timeout: TimeInterval = 8,
        file: StaticString = #file,
        line: UInt = #line
    ) -> Self {
        XCTAssertTrue(
            el.waitForExistence(timeout: timeout),
            "[\(name)] \(describe) never appeared — screen failed to render or wasn't reached",
            file: file, line: line
        )
        guard el.exists else { return self }

        let frame = el.frame
        XCTAssertTrue(
            frame.width >= 2 && frame.height >= 2,
            "[\(name)] \(describe) has a degenerate frame \(frame) — it didn't lay out",
            file: file, line: line
        )

        let bounds = window.frame
        XCTAssertGreaterThanOrEqual(frame.minX, bounds.minX - tolerance,
            "[\(name)] \(describe) is clipped past the LEFT edge (\(frame) vs \(bounds))", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, bounds.maxX + tolerance,
            "[\(name)] \(describe) is clipped past the RIGHT edge (\(frame) vs \(bounds))", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, bounds.minY - tolerance,
            "[\(name)] \(describe) is clipped past the TOP edge (\(frame) vs \(bounds))", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, bounds.maxY + tolerance,
            "[\(name)] \(describe) is clipped past the BOTTOM edge (\(frame) vs \(bounds))", file: file, line: line)
        return self
    }

    /// A header sits below the status bar / Dynamic Island rather than hidden under it.
    /// Skipped when the configuration exposes no status bar.
    @discardableResult
    func assertBelowStatusBar(
        _ identifier: String,
        file: StaticString = #file,
        line: UInt = #line
    ) -> Self {
        assertBelowStatusBarElement(element(identifier), describe: "'\(identifier)'", file: file, line: line)
    }

    @discardableResult
    func assertBelowStatusBarElement(
        _ el: XCUIElement,
        describe: String = "element",
        file: StaticString = #file,
        line: UInt = #line
    ) -> Self {
        let statusBar = app.statusBars.firstMatch
        guard statusBar.exists, el.exists else { return self }
        XCTAssertGreaterThanOrEqual(
            el.frame.minY, statusBar.frame.maxY - tolerance,
            "[\(name)] \(describe) rides under the status bar (top \(el.frame.minY) < status-bar bottom \(statusBar.frame.maxY))",
            file: file, line: line
        )
        return self
    }

    /// A header sits below chrome pinned above it (a hub's section picker) rather than sliding
    /// under it. The status-bar check alone passed while the Private hub's picker covered the top
    /// half of the Journal title, because the title was still below the status bar.
    @discardableResult
    func assertBelowElement(
        _ identifier: String,
        _ upper: XCUIElement,
        describe: String,
        file: StaticString = #file,
        line: UInt = #line
    ) -> Self {
        let el = element(identifier)
        XCTAssertTrue(upper.exists, "[\(name)] \(describe) is not on screen to measure against", file: file, line: line)
        guard upper.exists, el.exists else { return self }
        XCTAssertGreaterThanOrEqual(
            el.frame.minY, upper.frame.maxY - tolerance,
            "[\(name)] '\(identifier)' rides under \(describe) (top \(el.frame.minY) < its bottom \(upper.frame.maxY))",
            file: file, line: line
        )
        return self
    }

    /// Proves the screen isn't blank by finding an expected/seeded piece of content.
    @discardableResult
    func assertNotEmpty(
        containing text: String,
        timeout: TimeInterval = 5,
        file: StaticString = #file,
        line: UInt = #line
    ) -> Self {
        let match = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", text))
            .firstMatch
        XCTAssertTrue(
            match.waitForExistence(timeout: timeout),
            "[\(name)] expected content containing '\(text)' but found none — screen looks empty/unpopulated",
            file: file, line: line
        )
        return self
    }

    /// The passes for a sheet resting at the height of its content (``pullSheetToFullHeight(_:file:line:)``
    /// audits the same sheet with all of them): contrast, names and traits, not the ones that judge frames.
    ///
    /// **Why, measured 2026-12-02.** iOS 26 draws a sheet at a partial detent inset and scaled to 386 of the
    /// screen's 402 pt (0.96), so every frame the audit reads there is 4 % smaller than the text laid out in
    /// it and the target built to 44 pt. On Log meal, Sleep, Plan goals, Personal care and Suggest workout the
    /// full audit reported whole captions and titles as clipped at rest, and none of them once the same sheet
    /// was at full height, where it is drawn one to one.
    static let restingSheetPasses: [XCUIAccessibilityAuditType] = [.contrast, [.sufficientElementDescription, .trait]]

    /// Pulls a sheet that opens only as tall as its content up to full height, as a person would: a drag on its
    /// top edge. Fails when the sheet does not go there.
    @discardableResult
    func pullSheetToFullHeight(_ identifier: String, file: StaticString = #file, line: UInt = #line) -> Self {
        let sheet = element(identifier).firstMatch
        func isFullHeight() -> Bool { sheet.frame.width >= window.frame.width - tolerance }
        guard !isFullHeight() else { return self }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let grab = origin.withOffset(CGVector(dx: window.frame.midX, dy: sheet.frame.minY + 12))
        grab.press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: window.frame.midX, dy: 40)))
        let deadline = Date().addingTimeInterval(6)
        while !isFullHeight(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        XCTAssertTrue(isFullHeight(), "[\(name)] the sheet did not go to full height: its frame is \(sheet.frame)",
                      file: file, line: line)
        return self
    }

    // MARK: Accessibility audit — the runtime half of the §4.5 wall

    /// The audit types run on every screen: all of them, `.contrast` included since 2026-10-18.
    ///
    /// `.contrast` was subtracted until then, on a correct diagnosis: XCUITest's contrast auditor
    /// samples rendered pixels and its verdicts do not follow the WCAG ratio on this palette. It
    /// came back once two things were true. The 65 muted-`slate` sites it could never have passed
    /// were converted (and rule A8 in `Scripts/accessibility-scan.py` keeps new ones out), and its
    /// findings stopped being taken at its word: the auditor NOMINATES and
    /// `UXScreenProbe+Contrast.swift` decides, by measuring each nominated element in the
    /// screenshot against the 4.5:1 / 3:1 floors. The measurement that made that necessary, on the
    /// gallery in default light: full-strength `bark` headings rendered at 19.4:1 reported
    /// "Contrast failed", moss text at 3.73:1 reported only "nearly passed", and the Move tab's
    /// 45%-slate "Rest" captions at 1.83:1 not reported at all.
    ///
    /// `.sufficientElementDescription`, `.hitRegion`, `.dynamicType`, `.elementDetection`,
    /// `.textClipped` and `.trait` run as before. Those are the things this audit is genuinely good
    /// at — an unlabeled element, a sub-44pt target, text clipped at AX5, a control with no trait.
    static var auditTypes: XCUIAccessibilityAuditType { .all }

    /// The passes ``auditTypes`` is run in: `.contrast` alone FIRST, then the rest.
    ///
    /// **Why two passes, measured rather than guessed.** Run inside one `.all` audit on the gallery
    /// in default light, 28 of the 134 contrast issues were element-less: no element, so no frame
    /// and nothing the triage can measure, which would have left them failing the wall unjudged.
    /// Run first and alone on the same gallery, the contrast pass returned no element-less issue at
    /// all. The app changed between those two runs, so that is an observation rather than a
    /// controlled result. The likely cause is the one ``underReportingCategoryPrefixes`` records
    /// for Dynamic Type: that pass re-renders the screen at other text sizes and does not always
    /// put it back. The auditor's misjudgements did NOT go away with the separate pass — 61 issues
    /// on the same gallery still measured clear of their floor — which is why the triage exists.
    static var auditPasses: [XCUIAccessibilityAuditType] { [.contrast, auditTypes.subtracting(.contrast)] }

    /// Runs `performAccessibilityAudit` against the current screen.
    ///
    /// **This throws, and that is the correction every draft of this proposal missed.**
    /// `performAccessibilityAudit(for:_:)` is a throwing method, so the chain that calls it has to
    /// throw too — every `capture()` call site gains a `try`. The three tempting ways around that
    /// are all banned here: `try!` traps the whole run on a transient audit failure, a swallowed
    /// `try?` turns the wall into decoration, and `XCTAssertNoThrow` discards the issue handler's
    /// findings and reports only that *something* went wrong.
    ///
    /// The issue handler returns `true` to suppress an issue and `false` to fail the test.
    /// Suppression happens only through ``auditExemptions``, which carries a reason per entry — the
    /// same house rule as `Scripts/accessibility-allowlist.json` and the Power-of-10 allowlist.
    ///
    /// **The honest ceiling**, restated at the call site because this is where it gets forgotten:
    /// this audit catches unlabeled elements, sub-44pt hit regions, clipped text at large type
    /// sizes and (when enabled) low-contrast pairs. It does **not** catch focus order, a label that
    /// is present but WRONG, a missing custom action, or an unhonored Reduce Motion. Those stay
    /// manual, forever.
    @discardableResult
    func audit(file: StaticString = #file, line: UInt = #line) throws -> Self {
        var (raw, found, excused, sweep) = try runAudit()
        // The environment check comes first: on a wrong device or a rotated simulator the ratchet
        // does not run at all, so neither the retry below nor `report` has anything to say.
        attachListingIfOffBaseline(raw: raw)
        guard isOnBaselineEnvironment(file: file, line: line) else { return self }

        // ONE retry, and only for the unambiguous case: this screen has frozen findings but the
        // auditor just returned nothing at all. That is `performAccessibilityAudit` failing, not
        // the screen being fixed — a screen does not lose every finding in every category at once
        // without a code change. Measured 2026-08-27: `Settings · Nutrition targets` reported its
        // one hit-region finding on two runs and 0 raw issues on the third, and fifteen screens
        // went silent together inside a whole-`FernletUITests` invocation.
        //
        // A retry rather than an excuse, because the two are not equivalent. Excusing a zero would
        // turn a run where the auditor died into a GREEN one across every screen at once — the
        // whole wall silently passing is the failure this map exists to prevent. Retrying removes
        // the transient and leaves both directions walled; if the second pass is also empty the
        // report below still fails, saying exactly what happened.
        //
        // "Frozen findings" means walled ones (``walledEntries(of:)``): a baseline made only of
        // under-reporting lines legitimately audits to nothing, so it earns no retry either.
        if found.isEmpty && !Self.walledEntries(of: Self.auditBaselines[name] ?? []).isEmpty {
            (raw, found, excused, sweep) = try runAudit()
        }
        report(found, raw: raw, excused: excused, sweep: sweep, file: file, line: line)
        return self
    }

    /// One `performAccessibilityAudit` run: the raw descriptions, the identity set, and the contrast
    /// issues the measured triage excused (see `UXScreenProbe+Contrast.swift`), each with its number.
    private func runAudit() throws -> (raw: [String], found: Set<String>, excused: [String], sweep: ContrastSweep) {
        var raw: [String] = []
        var found: Set<String> = []
        var excused: [String] = []
        // Taken before the contrast pass, on the same screen the gallery attaches. The snapshot
        // THROWS rather than being skipped: the sweep is walled, and a sweep that read no tree has
        // measured nothing, which must not pass for a screen with no faint text.
        let root = try app.snapshot()
        let tabBar = floatingTabBarBand()
        let header = pinnedHeader(in: root)
        let footer = pinnedFooter(in: root, tabBar: tabBar)
        let keyboard = keyboardBar(in: root)
        let canvas = ContrastCanvas(app.screenshot(), pointWidth: window.frame.width, tabBar: tabBar,
                                    bars: [header, footer, keyboard].compactMap { $0 })
        var sweep = ContrastSweep()
        if let canvas {
            sweep = contrastSweep(root, in: canvas)
        } else {
            sweep.failing = ["the screenshot has no bitmap, so nothing on this screen was measured"]
        }
        sweep.occluded.insert(contentsOf: ["pinned header: \(header?.summary ?? "none")",
                                           "pinned footer: \(footer?.summary ?? "none")",
                                           "keyboard: \(keyboard?.summary ?? "none")"], at: 0)
        for pass in passes {
            try app.performAccessibilityAudit(for: pass) { issue in
                if let exemption = Self.exemption(for: issue, on: name) {
                    // Listed, never silent: an exemption is a decision someone should be able to
                    // read beside the finding it covers.
                    excused.append("\(Self.describe(issue)) — exempt: \(exemption.reason.prefix(80))…")
                    return true
                }
                if issue.auditType == .contrast {
                    let verdict = contrastVerdict(issue, in: canvas)
                    if verdict.excuse != nil {
                        excused.append("\(Self.describe(issue)) — \(verdict.summary)")
                        return true
                    }
                    raw.append("\(Self.describe(issue)) — \(verdict.summary)")
                    found.insert(Self.identity(issue))
                    return true
                }
                raw.append(Self.describe(issue))
                found.insert(Self.identity(issue))
                // Always `true`. The handler's own "report it" path (`false`) raises an issue with
                // no screen name on it, and a 26-screen gallery run then tells you something is
                // wrong without saying where. Reporting below keeps the probe's `[screen]` prefix,
                // which is the whole reason this harness exists.
                return true
            }
        }
        return (raw, found, excused, sweep)
    }

    /// The window geometry every identity in ``auditBaselines`` was recorded against: **iPhone 17
    /// in portrait**, which is what this repo's canonical `platform=iOS Simulator,name=iPhone 17`
    /// destination boots into (README, `Scripts/spm-wall-check.sh`, the pre-push hook and
    /// `.github/workflows/s3-wall.yml` all name that device).
    static let baselineWindowSize = CGSize(width: 402, height: 874)

    /// The simulator model the map was recorded on, as `SIMULATOR_MODEL_IDENTIFIER` names it.
    ///
    /// **The window frame cannot do this job, measured 2026-09-20 rather than assumed.** `iPhone 17`
    /// (`iPhone18,3`), `iPhone 17 Pro` (`iPhone18,1`) and `iPhone 16 Pro` all report 1206x2622 at
    /// @3x = 402x874 points, so ``baselineWindowSize`` passes on all three — while this repo's own
    /// `uitest-env-round-2026-08-27` lists the device as environment input number one, because
    /// identical pixel geometry still yields different findings (different safe areas, different
    /// system font metrics, a different tab-bar inset). The identifier is the only input that
    /// separates them, and it is read from the test RUNNER's process environment, where the
    /// simulator's launchd sets it. Unset means "not a simulator", which this map does not describe,
    /// so that is a mismatch too rather than a silent pass.
    static let baselineModelIdentifier = "iPhone18,3"

    /// The content size category the map was recorded at.
    ///
    /// Not cosmetic: `Text clipped` is 76 of the frozen findings and clipping is a direct function
    /// of the type size, so a run at `medium` retires half the map and a run at an accessibility
    /// size invents a screenful. `simctl ui <udid> content_size` has been observed stuck at `medium`
    /// on this repo's simulators (memory `crypto-census-phase0-2026-08-27`), which is exactly the
    /// drift a read-back in the runbook can forget and this assertion cannot.
    static let baselineContentSizeCategory: UIContentSizeCategory = .large

    /// The language and region the map was recorded in, as `language_region`.
    ///
    /// Every label in the map is English and several are dates. en_GB renders the same chip as
    /// "20 Sep" where en_US renders "Sep 20" — one normalises to a leading placeholder and the other
    /// to a trailing one, i.e. two different identities from one unchanged screen. `Docs/
    /// Localization-Plan-2026-07-19.md`'s es/fr/de work makes that a scheduled red rather than a
    /// hypothetical one.
    static let baselineLocale = "en_US"

    /// This run's simulator model identifier, or `nil` when the variable is not set.
    static var modelIdentifier: String? {
        ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
    }

    /// This run's language and region, in ``baselineLocale``'s shape.
    static var localeDescription: String {
        let language = Locale.current.language.languageCode?.identifier ?? "??"
        let region = Locale.current.region?.identifier ?? "??"
        return "\(language)_\(region)"
    }

    /// `FERNLET_UI_TEST_ALLOW_OFF_BASELINE_DEVICE=1` — run the ratchet anyway. The one legitimate
    /// use is re-recording the whole map against a deliberately chosen new device; it is an
    /// environment variable rather than a code edit so that re-record does not have to touch, and
    /// then remember to restore, this file.
    static var allowsOffBaselineDevice: Bool {
        ProcessInfo.processInfo.environment["FERNLET_UI_TEST_ALLOW_OFF_BASELINE_DEVICE"] == "1"
    }

    /// Whether this run is on the device and orientation the baselines describe — and, when it is
    /// not, ONE honest failure saying so instead of a screenful of audit deltas.
    ///
    /// **This guard is the residue of a real misdiagnosis, and the cost is why it is worth its
    /// lines.** The frozen identities are per-screen *layout* facts: which text clips, which target
    /// is under 44pt. Both are functions of the window the screen laid out in. Run the same
    /// unchanged binary on a simulator that is rotated to landscape, or on an iPhone 17 **Pro**
    /// rather than the iPhone 17 the map was recorded on, and the ratchet fails in BOTH directions
    /// on most screens at once — baseline entries stop reproducing because the layout moved, and
    /// fresh ones appear for the same reason. That pattern reads exactly like the audit engine
    /// itself having drifted under a runtime upgrade, and on 2026-08-27 it was diagnosed as that
    /// for some time before the window frame was checked. Landscape additionally suppresses
    /// `FERNLET_UI_TEST_OPEN_SHEET`'s sheet on some screens, so `assertOnScreen` fails first and the
    /// audit then measures whatever was behind it — noise on top of noise.
    ///
    /// The failure names the destination to use, because "wrong device" is not a thing the reported
    /// deltas would ever say out loud.
    ///
    /// **The window frame alone does NOT catch all of that, corrected 2026-09-20.** It catches
    /// rotation and any device with different point geometry, and nothing else: the iPhone 17, the
    /// 17 Pro and the 16 Pro are all 402x874, so for three years' worth of the devices this repo
    /// actually boots, the frame check is blind. ``baselineModelIdentifier`` is what closes that,
    /// and ``baselineContentSizeCategory`` / ``baselineLocale`` close the two other inputs that were
    /// previously left to the runner's memory. Four inputs, each measured to move findings, each
    /// named in the failure — see ``baselineEnvironmentMismatches()``.
    ///
    /// **What it still does not check.** Appearance (light/dark) and Increase Contrast. For the
    /// layout categories the 2026-09-20 re-record confirmed the whole delta reproduces byte-for-byte
    /// in dark and in light on two independent runs. Contrast DOES depend on both, and so does the
    /// walled sweep (`contrastSweep(_:in:)`), which runs in every appearance. Retaken with the Mac
    /// awake on 2026-10-18, the gallery in dark mode and under Increase Contrast was 25 of 25 green
    /// each: no swept text under 4.5:1 and no contrast finding the triage could not excuse. So
    /// another appearance does not fail it spuriously today; it can only leave ``auditExemptions``
    /// entries unused.
    private func isOnBaselineEnvironment(file: StaticString, line: UInt) -> Bool {
        let mismatches = baselineEnvironmentMismatches()
        guard !mismatches.isEmpty else { return true }
        guard !Self.allowsOffBaselineDevice else { return true }
        XCTFail("""
            [\(name)] OFF-BASELINE ENVIRONMENT — the accessibility ratchet did not run, because its \
            result would have been meaningless. Every identity in `UXScreenProbe.auditBaselines` was \
            recorded on \(Self.baselineModelIdentifier) at \(Self.baselineWindowSize) (iPhone 17, \
            portrait), content size \(Self.baselineContentSizeCategory.rawValue), \
            \(Self.baselineLocale). This run differs:
            \(mismatches.joined(separator: "\n"))

            Clipping and hit-region findings are layout facts, so any of those changes most of them \
            at once and the deltas read like a real regression when nothing regressed.

            Run this suite on the canonical destination:
                -destination 'platform=iOS Simulator,name=iPhone 17'
            on a freshly erased simulator with `xcrun simctl ui <udid> content_size large` set AND \
            read back, rather than trusting drifted host state.

            To re-record the map against a deliberately chosen new environment, set \
            FERNLET_UI_TEST_ALLOW_OFF_BASELINE_DEVICE=1.
            """, file: file, line: line)
        return false
    }

    /// Every recorded environment input this run does not match, one sentence each; empty means the
    /// run is on the environment ``auditBaselines`` describes.
    ///
    /// Bounded and allocation-free by construction: four inputs, no loop.
    private func baselineEnvironmentMismatches() -> [String] {
        var mismatches: [String] = []
        let size = window.frame.size
        if size != Self.baselineWindowSize {
            mismatches.append("  window \(size) — recorded at \(Self.baselineWindowSize)")
        }
        let model = Self.modelIdentifier
        if model != Self.baselineModelIdentifier {
            mismatches.append("""
                  simulator model \(model ?? "<unset — not a simulator>") — recorded on \
                \(Self.baselineModelIdentifier). Point geometry does NOT separate these devices; \
                this is the check that does.
                """)
        }
        let category = UIApplication.shared.preferredContentSizeCategory
        if category != Self.baselineContentSizeCategory {
            mismatches.append("""
                  content size \(category.rawValue) — recorded at \
                \(Self.baselineContentSizeCategory.rawValue)
                """)
        }
        let locale = Self.localeDescription
        if locale != Self.baselineLocale {
            mismatches.append("  locale \(locale) — recorded in \(Self.baselineLocale)")
        }
        return mismatches
    }

    /// On an off-baseline run the ratchet is skipped, so ``report(_:raw:file:line:)`` never attaches
    /// its listing. Attach the raw findings anyway — someone diagnosing why a device is off-baseline
    /// still wants to see what the audit saw.
    private func attachListingIfOffBaseline(raw: [String]) {
        guard window.frame.size != Self.baselineWindowSize, !Self.allowsOffBaselineDevice else { return }
        let attachment = XCTAttachment(string: """
            [\(name)] off-baseline run (window \(window.frame.size)) — ratchet skipped.

            -- raw (as reported, with frames) --
            \(raw.isEmpty ? "none" : raw.sorted().joined(separator: "\n"))
            """)
        attachment.name = "\(name) – accessibility audit (off-baseline)"
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }

    /// Compares this screen's findings against its baseline **as a set of issue identities**, and
    /// fails in BOTH directions: on an issue that is not in the baseline, and on a baseline entry
    /// that no longer reproduces.
    ///
    /// **Why identities and not a count.** The first version of this ratchet stored one integer per
    /// screen, and it was neither stable nor discriminating. Not discriminating, because fixing one
    /// finding while introducing another leaves the count unchanged and the wall green — the exact
    /// substitution a wall exists to catch. Not stable, because a *count* over `[String]` counts
    /// duplicates, and the two things the audit duplicates most are the least meaningful: an issue
    /// whose `element` is `nil` collapses to a bare category string (four separate "Potentially
    /// inaccessible text" lines on one sheet), and `describe` embedded the element's frame, whose
    /// float digits (`27.203980099502488`) differ between runs of the same screen. Measured on this
    /// tree at the time of writing: one full-suite run reported Home at 19 and failed Meal at 9
    /// against a ceiling of 6; the very next run of the same binary passed Meal and failed Home at
    /// 25. Neither run changed a line of app code.
    ///
    /// A `Set` of frame-free identities removes both noise sources at the source: duplicates of an
    /// element-less category collapse to one member, and the frame is not part of the key. What it
    /// costs is stated plainly in ``identity(_:)``.
    ///
    /// **Why a disappearance is a failure and not a `print`.** It was a `print` before, on the
    /// argument that a suite which fails when someone *fixes* something gets deleted. That argument
    /// is only sound when the measurement is noisy, and the fix above is what makes it quiet. The
    /// house rule everywhere else in this repo — `AccessibilityBoundaryTests`'
    /// `everyAllowlistEntryStillMatchesSomething`, the Power-of-10 allowlist — is that an entry
    /// matching nothing is a hole nobody is watching, and it is a failure. This is that rule.
    ///
    /// The one exception, carved narrowly and measured rather than assumed, is
    /// ``unreportedCategories(found:baseline:)``: one audit type genuinely under-reports, and its
    /// absences are attached to the run instead of failing it. Read that doc comment before
    /// widening the list — it names what the exception costs.
    ///
    /// **That exception is itself bounded by ``absentFromScreen(_:)``, added 2026-09-20**, so the
    /// rule above holds for EVERY frozen line: an entry is excused only while the element it names
    /// is still on the audited screen. An under-reporting auditor is the only thing the exception
    /// was ever meant to cover, and a screen the element has left is not that.
    private func report(_ found: Set<String>, raw: [String], excused: [String], sweep: ContrastSweep,
                        file: StaticString, line: UInt) {
        let baseline = Self.auditBaselines[name] ?? []
        let excusable = Self.unreportedCategories(found: found, baseline: baseline)
        let unreported = excusable.subtracting(absentFromScreen(excusable))
        let appeared = found.subtracting(baseline).sorted()
        let disappeared = baseline.subtracting(found).subtracting(unreported).sorted()
        attachListing(found: found, raw: raw, appeared: appeared, disappeared: disappeared,
                      unreported: unreported.sorted(), excused: excused, sweep: sweep.listing)

        // The measured sweep is walled on its own, before the identity ratchet: a text under the
        // floor is a defect whatever the auditor said about the screen, including nothing at all.
        if !sweep.failing.isEmpty {
            XCTFail("""
                [\(name)] \(sweep.failing.count) visible text element(s) measure under the 4.5:1 text \
                floor in this screenshot, and nothing excuses them (see `contrastSweep(_:in:)`). Ink \
                them at full strength, or, if the text passes on the Increase Contrast route, measure it \
                there and add an `AuditExemption` naming that one text:
                \(sweep.failing.joined(separator: "\n"))
                """, file: file, line: line)
        }

        // A screen with a non-empty baseline that returns NOTHING AT ALL is the auditor failing, not
        // the screen being fixed — reported as such, because the generic "no longer reproduce"
        // message below sends the reader to delete baseline lines that are perfectly accurate.
        //
        // **The measurement behind this, 2026-08-27.** `performAccessibilityAudit` degrades badly in
        // a long run. `ScreenAppearanceUITests` on its own: `Home tab` reported 13 distinct findings
        // from 14 raw. The SAME binary inside a whole-`FernletUITests` invocation: `Home tab` 0 raw,
        // `Private · Cycle (both halves)` 0 raw against a 27-entry baseline, `Sheet · Hygiene` 0
        // against 7, `Friends tab` 0 against 4 — fifteen screens at once. Every category went silent
        // together, which no combination of app fixes can do, and which is why this is attributed to
        // the auditor rather than to the app.
        //
        // **What this deliberately does NOT do.** It does not pass. A run that measured nothing has
        // validated nothing, and turning that green would make the wall lie in the one direction it
        // was built to prevent. It also does not rescue the *partial* answers seen in the same run
        // (`Food tab` 1 of 5, `Move tab` 1 of 5): a partial set is indistinguishable from a real
        // fix, so those still fail as disappearances. The practical consequence, stated plainly:
        // this wall is only meaningful when the probe suites are run in their own `xcodebuild`
        // invocation, which is the context ``auditBaselineEntries`` was recorded in and says so.
        //
        // **Only walled entries count here (2026-09-26).** A baseline made ONLY of under-reporting
        // lines — `Settings · Nutrition targets` and `Studio · Confirmation (flagged name)` —
        // audits to nothing on every run where those categories are absent, which on some simulator
        // instances is every run. That is the excuse working, not the auditor dying; judged against
        // the whole baseline it failed `Settings · Nutrition targets` on `Fernlet-A11y`.
        let walled = Self.walledEntries(of: baseline)
        if found.isEmpty && !walled.isEmpty {
            XCTFail("""
                [\(name)] the accessibility audit returned NOTHING (0 raw issues) for a screen with \
                \(walled.count) frozen baseline finding(s), TWICE — `audit(file:line:)` already \
                retried. That is almost certainly the auditor under-reporting rather than \
                \(walled.count) findings being fixed at once, so do NOT delete the baseline lines \
                on the strength of this run.

                `performAccessibilityAudit` goes silent for whole screens inside a long run: \
                measured 2026-08-27, fifteen screens returned 0 raw issues in a whole-FernletUITests \
                invocation while the same binary reported them normally with \
                `-only-testing:FernletUITests/ScreenAppearanceUITests`.

                Re-run the probe suites in their own invocation before believing any delta here.
                """, file: file, line: line)
            return
        }

        if !appeared.isEmpty {
            XCTFail("""
                [\(name)] \(appeared.count) accessibility audit finding(s) that are NOT in this \
                screen's baseline. A new finding means this change made the screen less usable at \
                large text sizes or with VoiceOver. Fix it, or — if it is genuinely not a defect — \
                add an `AuditExemption` naming it and why. Do NOT paste it into `auditBaselines`.
                \(appeared.joined(separator: "\n"))
                """, file: file, line: line)
        }
        if !disappeared.isEmpty {
            XCTFail("""
                [\(name)] \(disappeared.count) baseline finding(s) no longer reproduce. If you \
                fixed them, delete these lines from `UXScreenProbe.auditBaselines` in the SAME \
                commit — a baseline entry that matches nothing is a hole nobody is watching, and it \
                would silently absorb the next finding that happens to describe itself the same way.
                \(disappeared.joined(separator: "\n"))

                A line from an under-reporting category reaches this list only when the element it \
                names is not on the audited screen at all (see `absentFromScreen(_:)`), which is \
                the one case that is NOT the auditor going quiet. Check where this probe's scroll \
                stops before reading it as a fix.
                """, file: file, line: line)
        }
    }

    /// The entries the under-reporting exception would have excused, minus the ones it may not:
    /// those whose element has left the audited screen entirely.
    ///
    /// **This is the hole this closes, and it was a live one until 2026-09-20.** `Home · Recent
    /// bites` froze six `Dynamic Type` lines for the personal-care cards. The probe's scroll moved
    /// (the demo seed is dated relative to the wall clock, so the feed's content height is), the
    /// cards left the viewport, and the six could not fail: their category under-reports, so
    /// ``unreportedCategories(found:baseline:)`` subtracted them from the disappearance list on
    /// every run, in both appearances, for weeks. The three `Text clipped` lines for the SAME cards
    /// failed loudly on the first run after the drift, which is what made the asymmetry visible —
    /// an excused line is walled in neither direction, so nothing else ever would have.
    ///
    /// The discriminator is presence, not category: an under-reporting auditor drops a finding for
    /// an element that IS on screen, so a frozen line whose element is nowhere on the audited screen
    /// is stale baseline rather than a quiet auditor, and fails like any other disappearance.
    ///
    /// **Deliberately biased towards excusing.** Every uncertainty resolves to "still excused":
    /// a normalised label (one carrying `#` or the date placeholder) cannot be matched back to
    /// rendered text, an element-less identity names nothing to look for, matching is CONTAINS
    /// rather than equality, and only the first ``maximumPresenceChecks`` entries are checked at
    /// all. So this can only ever ADD a failure that names a specific absent element — it cannot
    /// make a screen red by being imprecise.
    private func absentFromScreen(_ excusable: Set<String>) -> Set<String> {
        var absent: Set<String> = []
        for identity in excusable.sorted().prefix(Self.maximumPresenceChecks) {
            guard let label = Self.renderedLabel(of: identity), !isRenderedOnScreen(label) else {
                continue
            }
            absent.insert(identity)
        }
        return absent
    }

    /// How many excused entries one screen's presence check will look up. Bounds the query cost on
    /// screens that carry a large Dynamic Type baseline (`Private · Cycle (both halves)` carried 23
    /// entries and `Home tab` 17 until the 2026-10-18 burn-down); anything past it stays excused,
    /// which is the safe direction.
    static let maximumPresenceChecks = 24

    /// How many elements sharing one label the presence check will examine before concluding the
    /// label is off-screen. A label repeated more than this many times is on screen by any
    /// reasonable reading.
    static let maximumPresenceMatches = 8

    /// The rendered text a frozen identity names, or `nil` when the identity does not name one that
    /// can be looked back up — no label at all, or a label normalisation has rewritten.
    static func renderedLabel(of identity: String) -> String? {
        guard let open = identity.range(of: "\u{201C}"),
              let close = identity.range(of: "\u{201D}", range: open.upperBound..<identity.endIndex)
        else { return nil }
        let label = String(identity[open.upperBound..<close.lowerBound])
        guard !label.isEmpty, !label.contains("#"), !label.contains("<date-word>") else { return nil }
        return label
    }

    /// Whether any element carrying `label` overlaps the window — i.e. whether the audited screen
    /// still renders the thing a frozen line describes.
    ///
    /// `exists` alone is not enough and that is the whole point: a card scrolled far above the
    /// viewport is still in the element tree, with a frame the window does not intersect, and the
    /// accessibility audit never saw it.
    private func isRenderedOnScreen(_ label: String) -> Bool {
        let matches = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] %@", label))
        let visible = window.frame
        let count = min(matches.count, Self.maximumPresenceMatches)
        for index in 0..<max(count, 0) where matches.element(boundBy: index).frame.intersects(visible) {
            return true
        }
        return false
    }

    /// Attaches the run's findings so the backlog is readable without re-running the audit: the raw
    /// listing (frames and duplicates included — that detail is what a fixer needs), then the
    /// identity set the wall actually compares, then the three deltas.
    private func attachListing(found: Set<String>, raw: [String],
                               appeared: [String], disappeared: [String], unreported: [String],
                               excused: [String], sweep: [String]) {
        let body = """
            [\(name)] \(found.count) distinct finding(s) from \(raw.count) raw issue(s)

            -- raw (as reported, with frames) --
            \(raw.isEmpty ? "none" : raw.sorted().joined(separator: "\n"))

            -- identities (what the ratchet compares) --
            \(found.isEmpty ? "none" : found.sorted().joined(separator: "\n"))

            -- not in baseline (FAILS) --
            \(appeared.isEmpty ? "none" : appeared.joined(separator: "\n"))

            -- baseline entries that did not reproduce (FAILS) --
            \(disappeared.isEmpty ? "none" : disappeared.joined(separator: "\n"))

            -- baseline entries excused this run: category under-reports AND the element is still \
            on screen (not walled) --
            \(unreported.isEmpty ? "none" : unreported.joined(separator: "\n"))

            -- contrast issues excused by measurement (disabled / occluded / inkClears) --
            \(excused.isEmpty ? "none" : excused.sorted().joined(separator: "\n"))

            -- measured sweep of every visible text element (walled: an unexcused one FAILS) --
            \(sweep.joined(separator: "\n"))
            """
        let attachment = XCTAttachment(string: body)
        attachment.name = "\(name) – accessibility audit"
        attachment.lifetime = .keepAlways
        test.add(attachment)
    }

    /// Audit categories this harness has **measured** to under-report: on any given run they may
    /// report all, some, or none of the issues a screen actually has.
    ///
    /// Two categories qualify, each added only after being measured across runs of an unchanged
    /// binary. `.dynamicType` was the first, and finding it is what closed the "the ratchet is red
    /// in suite and green in isolation" bug rather than papering over it: it is a *stateful* audit —
    /// the auditor has to re-render the screen at other content size categories before it can decide
    /// anything — and under load it silently returns a short answer. `Potentially inaccessible text`
    /// was the second, added 2026-08-27; its measurement is on the property below.
    ///
    /// **The measurement, in three runs of the same unchanged binary.** `Private · Cycle (both
    /// halves)` reported 23 Dynamic Type findings, then 0, while all 4 of its non-Dynamic-Type
    /// findings reproduced byte-for-byte both times. `Home tab` reported 18, then 12 — a *partial*
    /// answer, which is why this is not modelled as an all-or-nothing switch (that was the first
    /// hypothesis and the Home run refuted it). Across these runs, non-Dynamic-Type findings were
    /// stable except `.hitRegion` for the shared recipe quantity field: that finding has failed to
    /// reproduce nondeterministically in both recipe sheets on an unchanged binary. Those two
    /// entries are excluded from the frozen baseline rather than called fixed.
    ///
    /// Run those numbers back through the original bug report and they account for it completely:
    /// Home measured 19 findings in isolation and 25 in suite context, and 18 of Home's baseline
    /// entries are Dynamic Type. The "suite-order sensitivity" was never about suite order, and
    /// never about app-container state — it was this one audit type answering short.
    /// **The second category, measured 2026-08-27.** `Potentially inaccessible text` qualifies on
    /// the same evidence, and it took six runs of an unchanged binary on the pinned simulator to see
    /// it, because the subset it goes missing from is different every time. That category is frozen
    /// on seven screens (Hygiene, Meal, Saved recipe notes, Sleep, Water, Workout, Workout
    /// suggestion). Runs 3 and 4 reported it absent from Workout + Workout suggestion; run 5 from
    /// Saved recipe notes + Workout + Workout suggestion; run 6 from Meal + Water. No two runs
    /// agreed, no app code changed between them, and every OTHER category on those same screens
    /// reproduced exactly.
    ///
    /// Why this category and not the clipped-text ones next to it: `Potentially inaccessible text`
    /// is the audit's most frequently ELEMENT-LESS finding, so ``identity(_:)`` degrades it to the
    /// bare category string (that cost is documented there). An identity carrying no element is one
    /// the auditor can drop without anything else about the screen changing — which is exactly the
    /// shape of what was measured. The cost is the same cost the Dynamic Type entry already pays and
    /// should be read the same way: on any given run those seven entries may be watched in one
    /// direction only.
    ///
    /// **What its absences depend on, measured 2026-09-26.** Not the app, the clock or the locale.
    /// Newly created iPhone 17 simulators split, per boot: 4 of 6 reported the category on every
    /// run of their first boot, 2 did not (one of those did after a reboot), and `simctl erase`
    /// moved one from the first group to the second. Identical build, pixel-identical screenshots,
    /// identical element trees, identical OCR. On the three screens investigated then, the finding
    /// only appeared when element detection shared an audit with the Dynamic Type pass AND that
    /// pass left the layout changed (a page pulled up from its bottom, a control that did not
    /// shrink back). The eight older entries in this category were not re-measured. See the notes
    /// on `Home · Recent bites` in the map.
    static let underReportingCategoryPrefixes = ["Dynamic Type font sizes",
                                                 "Potentially inaccessible text"]

    /// The baseline entries that must not be read as fixed just because this run did not report
    /// them — i.e. the ones belonging to an under-reporting category.
    ///
    /// **The asymmetry is the whole design.** A finding that *appears* fails unconditionally, in
    /// every category including this one: the auditor's failure mode is under-reporting, it does not
    /// invent issues, so an appearance is always real. Only an *absence* is ambiguous, and only for
    /// the categories listed above. Every other category is still walled in both directions, so a
    /// fixed clipped label still forces its baseline line to be deleted in the same commit.
    ///
    /// **What this costs, measured — and it is more than "a fix might go unnoticed".** On any given
    /// run, whatever this excuses is baseline that is not being walled *at all*, in either
    /// direction. Observed on passing runs: **5 of Home's 18** Dynamic Type entries excused on one,
    /// **6 of 18** on another, and on one `Private · Cycle (both halves)` run **23 of 23** — the
    /// screen's entire Dynamic Type baseline. So a third of Home's Larger Text backlog is typically
    /// unwatched, and occasionally a whole screen's is. Since Dynamic Type is 46 of the 135 frozen
    /// identities, that is a materially large hole and it should be read as one.
    ///
    /// The practical consequence: a genuine Dynamic Type fix will not make this suite red, so those
    /// entries can go stale without anyone being told. They are listed in every run's attachment
    /// under the excused heading, which is where the Larger Text burn-down should be read
    /// from — but it is a weaker guarantee than the rest of the wall has, and it is weaker because
    /// the measurement is weaker, not because the criterion matters less.
    ///
    /// **One bound was added to that on 2026-09-20**, after six entries sat here unwalled for weeks
    /// while the elements they named were not on the screen at all: ``absentFromScreen(_:)`` takes
    /// an entry back out of this set when the audited screen no longer renders its element. What
    /// remains excused is what this exception was always for — an element that is on screen and
    /// whose category the auditor dropped. The
    /// alternative considered and rejected was subtracting `.dynamicType` from ``auditTypes``
    /// altogether, the way `.contrast` is: that would make the wall silent about the exact criterion
    /// the undeclared Larger Text row is blocked on.
    ///
    /// Matching is on the `compactDescription` prefix, which is Apple's wording and could change.
    /// The failure direction of that brittleness is the safe one: if the wording moves, these
    /// entries stop being recognised, stop being excused, and the wall goes **red** and loud rather
    /// than quietly permissive.
    static func unreportedCategories(found: Set<String>, baseline: Set<String>) -> Set<String> {
        var skipped: Set<String> = []
        for prefix in underReportingCategoryPrefixes {
            skipped.formUnion(baseline.filter { $0.hasPrefix(prefix) })
        }
        return skipped.subtracting(found)
    }

    /// The part of `baseline` a run is expected to reproduce: every entry OUTSIDE the
    /// ``underReportingCategoryPrefixes`` categories.
    ///
    /// Only these can prove the auditor went silent. An under-reporting line may be absent from any
    /// honest run, so a screen whose baseline is nothing but such lines audits to zero raw issues
    /// whenever they are absent, and ``audit(file:line:)`` must not read that as a dead auditor.
    static func walledEntries(of baseline: Set<String>) -> Set<String> {
        baseline.filter { entry in
            !underReportingCategoryPrefixes.contains { entry.hasPrefix($0) }
        }
    }

    /// One suppressed audit issue, matched on the audit type plus a substring of the issue's own
    /// description. Every entry states the invariant that makes it safe.
    struct AuditExemption: Sendable {
        /// The audit type the entry applies to.
        let auditType: XCUIAccessibilityAuditType
        /// A substring of `XCUIAccessibilityAuditIssue.compactDescription`.
        let descriptionContains: String
        /// When set, the element's label as ``identity(_:)`` keys it (``normalisedLabel(_:)``) must
        /// equal this, so an entry names ONE control rather than a whole audit category.
        var elementLabel: String? = nil
        /// When set, the element's accessibility identifier must equal this.
        var elementIdentifier: String? = nil
        /// When set, the probe screen's name must equal this. For a finding that names no element
        /// (an unlabelled field, or `.elementDetection`'s element-less "Potentially inaccessible
        /// text"), the screen is what keeps the entry to ONE place rather than the whole app.
        var screen: String? = nil
        /// Why this issue is not a defect.
        let reason: String

        /// Whether this entry covers `issue` on the probe screen named `screenName`. Main-actor, as
        /// the element it reads is.
        @MainActor func covers(_ issue: XCUIAccessibilityAuditIssue, on screenName: String) -> Bool {
            if let screen, screen != screenName { return false }
            guard issue.auditType.contains(auditType),
                  issue.compactDescription.contains(descriptionContains) else { return false }
            if let elementLabel, issue.element.map({ UXScreenProbe.normalisedLabel($0.label) }) != elementLabel {
                return false
            }
            if let elementIdentifier, issue.element?.identifier != elementIdentifier { return false }
            return true
        }
    }

    /// Audit issues deliberately suppressed, individually, with a reason.
    ///
    /// The measured backlog of the other categories — 119 raw issues, which collapse to **135
    /// identities across 22 screens** once duplicates and volatile values are keyed out — was **not**
    /// waved through here. It is frozen per screen in ``auditBaselines`` instead, so every one of
    /// those findings stays visible and attached to the run. This list is for the different case: a
    /// specific issue that is provably not a defect, or not a defect under the route the declaration
    /// rests on. The bar is the same as the other two walls' allowlists — state the invariant, not the
    /// inconvenience — and every exempted issue is still LISTED in the run's attachment beside its
    /// reason, so an entry never makes a finding invisible.
    ///
    /// **What is here, and why it is all contrast.** `.contrast` came back on 2026-10-18 with the
    /// measured triage in `UXScreenProbe+Contrast.swift`, which excuses the auditor's false positives
    /// by measuring them. What survives the triage on the gallery, in the default light appearance, is
    /// below: moss-family text that is under 4.5:1 by default and over it under Increase Contrast, and
    /// one piece of illustration. Entries are keyed to one control each (an identifier, or a
    /// normalised label), never to a whole category, so a NEW moss label on a gallery screen still
    /// fails the wall until someone measures it and decides.
    ///
    /// **The honest cost.** These entries are environment-shaped: in dark mode or under Increase
    /// Contrast they match nothing, because nothing there fails. An unused entry therefore cannot be
    /// failed the way the grep-wall's allowlist fails one, and an entry whose control is deleted
    /// stays here silently. Re-measure the list whenever a gallery screen changes its accents.
    static let auditExemptions: [AuditExemption] = mossTextExemptions + approvedTypeCapExemptions
        + drawnWholeClipExemptions + privateBookMonthExemptions + [
        AuditExemption(
            auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Home",
            reason: """
                THE UNSELECTED HOME TAB, ON THE INCREASE CONTRAST ROUTE. Its label is full-strength \
                `slate` over the floating bar's translucent material, so its ratio follows the page \
                under the glass: 4.43–4.50:1 rendered on the two Cycle screens in default light, where \
                that page is darkest, and 5.39:1 on the others; 4.54:1 in dark; 6.33:1 under Increase \
                Contrast, where `slate` resolves to #45535E; and under Reduce Transparency the bar is \
                solid parchment, 4.78:1. Same route as the moss entries — see \
                ``mossIncreaseContrastRoute``. Delete it if the bar's material ever stops tinting \
                with the page.
                """
        ),
        AuditExemption(
            auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "privacy.multiDevice.warning",
            reason: """
                FULL-STRENGTH SLATE ON A TERRACOTTA WASH, ON THE INCREASE CONTRAST ROUTE. Privacy & Data's \
                "Multiple devices" warning is the shared `SectionLabel` (full `slate`) over the box's \
                `terracotta` 8% wash: 4.34:1 rendered in default light, 6.19:1 in dark, and \
                6.27:1 under Increase Contrast, where `slate` resolves to #45535E. The heading \
                component is shared by ~83 call sites and carries the T1-1 heading canary, so its ink is \
                not forked for one box. Same route as ``mossIncreaseContrastRoute``.
                """
        ),
        AuditExemption(
            auditType: .contrast, descriptionContains: "Contrast", elementLabel: "z",
            reason: """
                INCIDENTAL TEXT IN AN ILLUSTRATION. The "z" is part of the companion's sleeping \
                artwork on Home (it is drawn only while the companion sleeps, which is why it appears in \
                evening runs only), set over the companion's moss body: 2.47:1 rendered in default \
                light, 5.26:1 dark, 5.55:1 under Increase Contrast. WCAG 1.4.3 exempts text that is part \
                of a picture with significant other visual content; it conveys nothing a reader needs. \
                Its Dynamic Type finding is a separate, pre-existing issue for the Larger Text row.
                """
        ),
        AuditExemption(
            auditType: .textClipped, descriptionContains: "Text clipped", elementLabel: "HOW LONG?",
            reason: """
                THE SUGGEST SHEET'S "HOW LONG?" CAPTION, CUT BY THE SCROLL VIEWPORT, NOT BY ITS WIDTH. \
                Added 2026-10-20 with the session-length menu, which sits between the readiness chips \
                and SPACE & EQUIPMENT in the configurator. The caption is the shared `SheetField` \
                caption: nine characters, no line limit and no fixed frame, so no text size can \
                truncate it. It first reported on `Sheet · Workout suggestion` and `AX5 · Sheet · \
                Workout suggestion` in the same run (bundle 3) that stopped reporting \
                `Full gym · # items` on both — the space row the new row pushed down. That is the \
                configurator's own scroll edge moving one row, the cause the baseline notes already \
                record for `ANYTHING ELSE?` and the space row. The label is drawn only on that sheet. \
                Delete this entry if the configurator stops scrolling there, or if a screenshot ever \
                shows the caption cut.
                """
        ),
        AuditExemption(
            auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Start cooking",
            reason: """
                THE WOODEN START COOKING: THE SWEEP MEASURES THE BUTTON'S INK FRAME, NOT ITS WORDS. \
                Measured 2026-11-30 from the `Food · Recipe detail` screenshot (iPhone 17, large, \
                light), pixel by pixel over the button's frame: the background is the Oak wood \
                #C98E54; the words are bark #3A2414 at 5.19:1 (3,833 pixels); the 2-pt frame and the \
                bowl sprite's outline are ink #4A2E1C at 4.40:1 (16,267 pixels), four times the \
                words' pixels, so the sweep's 90th-percentile ink lands on the frame and reports \
                4.40:1. A frame is non-text and needs 3:1. The words take the wood's own label ink \
                (`WorldPalette.onWood`), so on Walnut they are cream rather than bark. Delete this \
                entry if the button loses its frame or its words go lighter than bark.
                """
        ),
    ]

    /// What every ``drawnWholeClipExemptions`` entry rests on, measured 2026-11-30 and 2026-12-01 on
    /// iPhone 17 (iOS 26 simulator, light, the `large` text size this run uses).
    static let drawnWholeMeasurement = """
        DRAWN WHOLE: THE AUDIT'S CLIP CHECK ALONE REPORTS IT. Run one audit type at a time, the \
        finding comes from `.textClipped` and nothing else, at `large`; the same text at xxxLarge and \
        AX-XL raises no clip. The screenshot at each size shows it whole (no ellipsis, no cut glyph), \
        and macOS Vision OCR over the element's own frame reads the full words. The font scales \
        with the text size (`relativeTo:`), with no line limit or fixed height. Three fixes for the \
        cause were tried and reverted (a vertical `fixedSize` on the caption, one element for the \
        weather mark, a titled stepper on onboarding); none moved the finding, and the stepper one \
        added two. Delete the entry if a screenshot ever shows the text cut, or if the finding \
        stops reporting.
        """

    /// Findings the audit reports on text the screen draws whole — see ``drawnWholeMeasurement``.
    /// Owner's call 2026-12-01: exempt each with its evidence rather than leave the screen red. Each
    /// entry names one text (a normalised label) or, for a field with no label, one screen.
    static let drawnWholeClipExemptions: [AuditExemption] = [
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "Daily target: # bottles", screen: "Settings · Nutrition targets",
                       reason: "THE DAILY TARGET STEPPER. OCR reads \"Daily target: 4 bottles\" whole in a 338-pt row. "
                           + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "", elementIdentifier: "", screen: "Sheet · Recipe",
                       reason: "THE RECIPE SHEET'S NAME AND QUANTITY FIELDS (no label; the field names itself by its "
                           + "caption). OCR reads \"black bean bowls\" whole in the 338-pt name field, and the 64-pt "
                           + "quantity field shows \"1\" whole. " + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "", elementIdentifier: "", screen: "Sheet · Edit recipe",
                       reason: "THE EDIT RECIPE SHEET'S NAME AND QUANTITY FIELDS, the same two fields. OCR reads "
                           + "\"Demo recipe\" whole in the name field, and the quantity field shows \"1\" whole. "
                           + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "", elementIdentifier: "", screen: "Sheet · Workout",
                       reason: "THE WORKOUT SHEET'S NAME FIELD. OCR reads its placeholder \"Optional, e.g. Upper "
                           + "strength\" whole in the 334-pt field. " + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "RPE (#–#)", screen: "Sheet · Workout",
                       reason: "THE WORKOUT SHEET'S \"RPE (1–10)\" CAPTION, the shared `SheetField` caption. OCR "
                           + "reads it whole. " + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "HARD SETS PER MUSCLE", screen: "Move · Weekly totals",
                       reason: "WEEKLY TOTALS' SECTION CAPTION. OCR reads \"HARD SETS PER MUSCLE\" whole. "
                           + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "Care", screen: "Settings · Quick-log shortcuts",
                       reason: "THE QUICK-LOG \"CARE\" ROW, a four-letter word in a 370-pt row. OCR reads it whole. "
                           + drawnWholeMeasurement),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "Sleep", screen: "Settings · Quick-log shortcuts",
                       reason: "THE QUICK-LOG \"SLEEP\" ROW, a five-letter word in a 370-pt row. OCR reads it whole. "
                           + drawnWholeMeasurement),
        AuditExemption(auditType: .dynamicType, descriptionContains: "Dynamic Type font sizes are partially unsupported",
                       elementLabel: "Six tiles, in this order, in Log.", screen: "Settings · Quick-log shortcuts",
                       reason: """
                           THE QUICK-LOG LIST'S FOOT NOTE TRACKS DYNAMIC TYPE. It is \
                           `FernletFramedFont.note`, DM Sans 13.5 pt `relativeTo: .footnote`, with no cap: its \
                           frame is 52–59 pt tall at `large` and 94 pt at the accessibility sizes, and OCR reads \
                           it whole at each. Delete the entry if the note ever stops growing.
                           """),
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "Apple Weather", screen: "Settings · AI & data sources",
                       reason: "THE APPLE WEATHER MARK. It draws as the Apple logo and \"Weather\" "
                           + "(`AppleWeatherAttribution.mark`, 82.7 pt wide) and is read aloud as \"Apple Weather\" "
                           + "(`spokenMark`), a label longer than the drawn text — the likely reason the clip check "
                           + "fires. WeatherKit's terms fix the mark's form, and OCR reads the logo and \"Weather\" "
                           + "whole. " + drawnWholeMeasurement),
        AuditExemption(auditType: .elementDetection, descriptionContains: "Potentially inaccessible text",
                       screen: "Onboarding · Personal details",
                       reason: """
                           THE PERSONAL DETAILS ROWS' WORDS, SPOKEN BY THEIR CONTROLS. The audit names no \
                           element. Measured 2026-12-01 against the screen's accessibility tree: the drawn \
                           words "Weight: 170 lb", "Height: 5 ft 8 in", "SEX" and "TYPICAL ACTIVITY" sit left \
                           of their controls, outside every element's frame, and each control carries the \
                           same words (the Weight and Height steppers' label and value, the Sex and Typical \
                           activity buttons' label and value), so VoiceOver and Voice Control reach all of \
                           it; touching the words themselves finds nothing. The fix that put "Bottle"'s words \
                           inside its stepper (`FernletStepper.titled`) ADDED two clip findings here and was \
                           reverted. Delete the entry when the rows' words join their controls' elements.
                           """),
        AuditExemption(auditType: .elementDetection, descriptionContains: "Potentially inaccessible text",
                       screen: "Settings · Nutrition targets (calories pinned)",
                       reason: """
                           THE GOAL & NUTRITION PICKERS' CAPTIONS, SPOKEN BY THEIR BUTTONS. The audit names \
                           no element. Measured 2026-12-01 against the screen's accessibility tree: of every \
                           text OCR reads on the screen, only the captions "EATING PATTERN" and "GUIDANCE \
                           STYLE" have no element; they sit left of their pickers, and each picker button \
                           carries the same words as its label ("Eating pattern", value Balanced; "Guidance \
                           style", value Steady). The units "cal" and "g" and every other word have \
                           elements. Same pattern as the Personal details entry; the unpinned screen \
                           freezes the same finding in its baseline. This screen was first \
                           reached on 2026-12-01: until "Bottle" and "Daily target" passed, the test \
                           stopped on the screen before it. Delete the entry when the captions join their \
                           buttons' elements.
                           """),
    ]

    /// The month at the right of a Private book's header, on the four probes that show one. Owner's call
    /// 2026-12-02: exempt it on each screen, for the clip check alone.
    static let privateBookMonthExemptions: [AuditExemption] = [
        "Private · Journal", "Private · Cycle (both halves)", "Private · Cycle (period only)",
        "Private · Cycle (intimacy only)",
    ].map { screen in
        AuditExemption(auditType: .textClipped, descriptionContains: "Text clipped",
                       elementLabel: "<date-word> #", screen: screen,
                       reason: """
                           THE BOOK HEADER'S MONTH, DRAWN WHOLE AT EVERY TEXT SIZE. Measured 2026-12-02 on iPhone 17 \
                           (light) from the run's own recording of the audit's text-size pass: macOS Vision OCR reads \
                           "DECEMBER 2026" whole at each size it stepped through, smallest to largest (the cap height \
                           grows from 7 pt to 32 pt), beside the page's name while both fit and under it when they \
                           do not. The text has no line limit and a vertical `fixedSize`, and the header lays it out \
                           with `SpreadOrStackLayout`, which keeps its identity; neither moved the finding. Delete \
                           the entry if a screenshot ever shows the month cut, or if the finding stops reporting.
                           """)
    }

    /// The shared reason for every ``mossTextExemptions`` entry.
    static let mossIncreaseContrastRoute = """
        MOSS-FAMILY TEXT, PASSING ON THE INCREASE CONTRAST ROUTE. Plain `moss` text measures 3.74:1 \
        on parchment and 4.02:1 on cream in the default light appearance (rendered on the probe \
        screens: 3.48–4.02:1), under the 4.5:1 text floor; in dark mode the same elements measure \
        5.37:1 or more, and under Increase Contrast, where `moss` resolves to #46683A, 5.14:1 or more \
        (measured 2026-10-18 from the gallery's and the other probe suites' screenshots at each \
        element's frame, with the Mac awake). Apple's Sufficient \
        Contrast criterion accepts exactly this for an app on Apple's UI frameworks — "verify that \
        the Increase Contrast setting applies sufficient contrast" — and the declaration in \
        Docs/Accessibility-Nutrition-Labels.md rests on it. Delete the entry if this control's \
        default ink ever passes on its own.
        """

    /// The probe screens' moss-family text, one control per entry — see ``mossIncreaseContrastRoute``.
    /// The measured sweep (`contrastSweep(_:in:)`) consults these too, matching a swept text by the
    /// same normalised label or identifier, so one entry excuses one text in both halves.
    ///
    /// Labels are written as ``identity(_:)`` keys them (``normalisedLabel(_:)``: "Call 988" is
    /// "Call #", "0g" is "#g").
    /// The World design's approved Dynamic Type caps, kept by the owner on 2026-11-15 rather than let
    /// grow: the panel title plate (31 pt at most, like a system bar title) and the map's own text (the
    /// status plate's fixed steps, Sprout's bubble to AX1, the notices to AX2). The audit's Dynamic Type
    /// check reports ANY cap as "partially unsupported", so each entry names one identifier the app sets
    /// on exactly that capped text (`WorldPlateTitle` and `WorldMapCappedText` in the app); a new
    /// capped text anywhere else still fails the wall until someone decides on it.
    static let approvedTypeCapExemptions: [AuditExemption] = [
        ("world.panel.title", "THE PANEL TITLE PLATE. 25 pt Fraunces that stops at xxxLarge, 31 pt, the approved largest-text plate (`WorldType.plateTitleCap`), so a one-word title never breaks inside the word; it wraps to three lines at accessibility sizes instead of shrinking, and the long press shows it full size (Large Content Viewer)."),
        ("world.status.letter", "THE STATUS PLATE'S P, C AND F. The plate sits on the map and follows the approved design's fixed steps (`WorldType.plateTextCap`, xLarge); its whole meaning is also spoken as the plate's one label."),
        ("world.status.water", "THE STATUS PLATE'S WATER COUNT. Same plate, same approved steps (`WorldType.plateTextCap`)."),
        ("world.status.todayTab", "THE TODAY TAB UNDER THE STATUS PLATE. 13.5 pt, then 17 pt at accessibility sizes, as the approved plate draws it (`WorldTodayTab`); hidden from VoiceOver, since the plate says \"Opens Today\"."),
        ("world.notice.line", "A MAP NOTICE'S LINES. They grow to AX2 and stop (`WorldMapNotice`), so at the largest sizes a notice still leaves the map visible; VoiceOver reads them in full."),
        ("privateDateTime.words", "LOG INTIMACY'S DATE AND TIME BUTTON. Its words grow to about 19 pt (xxLarge) and stop, as approved (`ref-int-date`, `PrivateDateTimeButton`); the pickers it opens are iOS's own, at iOS's size, and VoiceOver reads each half's name and value."),
        ("privateBook.bar.words", "THE WORDS IN A PRIVATE BOOK'S BAR (owner 2026-12-02). They grow to AX2 and stop where the passport's page bar does (`PrivateBookBar`), on one line between the two arrows; text recognition reads them whole at every size, and VoiceOver reads the bar's own label and value."),
        ("world.speech", "SPROUT'S SPEECH BUBBLE ON THE MAP. It grows to AX1 and stops (`WorldSpeechBubble.typeCap`), so the bubble never covers the map at the largest sizes; VoiceOver reads it in full."),
    ].map { identifier, reason in
        AuditExemption(auditType: .dynamicType, descriptionContains: "Dynamic Type font sizes are partially unsupported",
                       elementIdentifier: identifier, reason: reason)
    }

    static let mossTextExemptions: [AuditExemption] = [
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "sheet.done",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "food.adjustTargets",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "workout.space.change",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "journal.inspiration",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Adjust",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "P #g",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "#g",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Call #",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Create",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "List",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Planner",
                       reason: mossIncreaseContrastRoute),
        // Never nominated by the auditor; the measured sweep found both (4.02:1 in default light, on
        // the Recipe and Edit recipe sheets and on Trends), and the sweep consults this list too.
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Servings",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Protein-Forward",
                       reason: mossIncreaseContrastRoute),
        // Off the gallery, on the other probe screens: onboarding's step counter, Settings' Done,
        // Nutrition targets' "Show calories" link and Reset, Home's First aid chips, the recipe
        // detail's photo prompt, and the Move log's Add tile and Edit link (2026-10-18).
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "onboarding.step",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "settings.done",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast",
                       elementIdentifier: "nutritionTargets.showCalories", reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "nutritionTargets.reset",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementIdentifier: "workout.log.edit",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Breathe",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Ground",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Worry box",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Add a photo of this recipe",
                       reason: mossIncreaseContrastRoute),
        AuditExemption(auditType: .contrast, descriptionContains: "Contrast", elementLabel: "Add",
                       reason: mossIncreaseContrastRoute),
    ]

    /// The per-screen baseline: the **exact set of issue identities** each probe screen is known to
    /// report, frozen. A ratchet in the same spirit as `Scripts/power-of-10-scan.py`'s
    /// `DENSITY_FLOOR` and `Scripts/accessibility-allowlist.json` — entries only ever come out.
    ///
    /// **Why a baseline and not a zero start.** The other two walls in this repo start clean
    /// because they were built alongside the fixes. This one could not: its first run over the
    /// probe screens found **119 raw issues**, and they are real. The breakdown, measured
    /// 2026-08-23 on iPhone 17 / iOS 26 with the standard demo seed:
    ///
    /// | Category | Count |
    /// |---|---|
    /// | Text clipped | 76 |
    /// | Dynamic Type font sizes are partially unsupported | 19 |
    /// | Hit area is too small | 15 |
    /// | Potentially inaccessible text | 7 |
    /// | Label not human | 2 |
    ///
    /// Three honest observations about that number. First, it is **not** a contradiction of the
    /// 2026-08-16 round's hit-target work: 15 sub-44pt regions across dense screens is a small
    /// residue, and several are inside system-drawn controls. Second, the 76 + 19 that are text and
    /// Dynamic Type findings are exactly the **Larger Text** criterion, which is why that App Store
    /// row is undeclared — that run is the first time anyone measured how far away it is. Third,
    /// the two "Label not human" findings are the highest-signal items in the whole set and should
    /// be fixed first: that category means an SF Symbol name or a raw token is being spoken.
    ///
    /// **The identities below are fewer than 119** and that is not a burn-down: they are the
    /// *distinct* identities the raw issues collapse to, which is what a set of frame-free keys
    /// means (see ``identity(_:)``). The raw count is still attached to every run.
    ///
    /// A screen with no entry here has an **empty** baseline and fails on its first finding, so a
    /// newly added probe starts clean by construction. `Tests/FernletTests/AuditRatchetBoundaryTests`
    /// is the staleness half: a key here whose probe was deleted or renamed fails that wall, so a
    /// baseline cannot outlive the screen it describes.
    static let auditBaselines: [String: Set<String>] = auditBaselineEntries

    /// A **stable** identity for one audit issue: category, element label, element identifier and
    /// element type — and deliberately **not** the frame.
    ///
    /// The frame is what made a count-based ratchet flap. Its float digits differ between two runs
    /// of the same unchanged screen (`27.203980099502488`), so a key containing it is a key that
    /// never matches itself twice.
    ///
    /// **The honest cost, stated because it is a real hole.** `issue.element` is optional, and when
    /// it is `nil` this degrades to the bare category — so *all* element-less "Text clipped" issues
    /// on one screen share a single identity, and going from one to six of them does not fail this
    /// wall. That is a deliberate trade: those issues carry nothing that distinguishes them, so a
    /// count over them was measuring the audit's own resolution luck rather than the app. Six
    /// element-less clipped texts and one are equally unactionable; a clipped text that *does*
    /// resolve an element is actionable and is keyed individually. The raw listing is attached to
    /// every run so the multiplicity is never lost, only un-walled.
    static func identity(_ issue: XCUIAccessibilityAuditIssue) -> String {
        guard let element = issue.element else { return issue.compactDescription }
        let label = element.label.isEmpty ? "<no label>" : "“\(normalisedLabel(element.label))”"
        let identifier = element.identifier.isEmpty ? "" : " id=\(element.identifier)"
        return "\(issue.compactDescription) — \(label)\(identifier) (\(element.elementType.rawValue))"
    }

    /// Weekday and month names, whose presence next to a numeral makes a label a DATE.
    ///
    /// **The abbreviations were added 2026-09-20.** A `.month(.abbreviated)` style renders "Aug 28",
    /// which the full-name list alone left keyed as "Aug #" — an identity that rotates to "Sep #"
    /// the first time a seed's relative date crosses a month boundary, with no code change, and one
    /// the staleness wall could not see either (it bans a digit or a full month name, and "Aug #"
    /// carries neither). The full names are still replaced first, and the `<date-word>` placeholder
    /// contains no month abbreviation, so a label the full-name pass has collapsed cannot be
    /// collapsed a second time. "May" needs no abbreviated form — it is its own.
    ///
    /// **Weekday abbreviations are here too, and the reason they could not be before is the reason
    /// matching is now WHOLE-WORD** (corrected 2026-09-20). The earlier note claimed this app
    /// "renders no abbreviated weekday beside a numeral"; that was false when it was written.
    /// `CoachPlanReviewView.swift` renders `weekday(.abbreviated).month(.abbreviated).day()` twice,
    /// which reads "Sat, Sep 20" — an abbreviated weekday next to a numeral, keying as a literal
    /// that rotates WEEKLY. No Coach screen is baselined yet, so it was latent rather than broken,
    /// and a baseline recorded on one without this would have been a seven-day time bomb.
    ///
    /// The objection that kept them out was real and is now answered by the matcher rather than by
    /// the list: "Friends", "Pick a friendlier name" and "Sunscreen" are frozen labels carrying
    /// "Fri" and "Sun" as SUBSTRINGS, and a substring pass would have rewritten every one of them
    /// the moment the label also carried a numeral. ``replacingWholeWord(_:in:)`` only replaces an
    /// occurrence whose neighbours are not letters, so "Fri" inside "Friends" is left alone while
    /// "Sat," and "Sun 3" collapse. Checked mechanically over the file as committed: of the 91
    /// distinct curly-quoted labels the staleness wall scans (82 of them inside the map), **zero**
    /// key differently under whole-word + weekday abbreviations than under the substring pass they
    /// were recorded with, so no frozen identity moves.
    ///
    /// Whole-word matching also retires an over-reach the substring pass had: "3 Decaf coffees" was
    /// keyed "# <date-word>af coffees" and is now left as "# Decaf coffees". Both are stable; the
    /// second is readable. `UXScreenProbeIdentityTests` pins the new shape.
    ///
    /// The full names still come first and "Sept" still precedes "Sep", but note that whole-word
    /// matching is what makes double collapse impossible now, not the order: "Aug" cannot match
    /// inside "August" whichever pass runs first. The order is kept as the cheaper guarantee, and
    /// the fixtures pin the RESULT rather than the order.
    static let volatileDateWords = [
        "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
        "January", "February", "March", "April", "May", "June", "July", "August",
        "September", "October", "November", "December",
        "Jan", "Feb", "Mar", "Apr", "Jun", "Jul", "Aug", "Sept", "Sep", "Oct", "Nov", "Dec",
        "Mon", "Tues", "Tue", "Wed", "Thurs", "Thur", "Thu", "Fri", "Sat", "Sun"
    ]

    /// A label with wall-clock and seed-derived values replaced by placeholders, so an identity
    /// keyed on it survives midnight, the first of the month, and a change to the demo seed.
    ///
    /// **This is a time bomb the frame fix did not defuse.** Three of the frozen identities were
    /// rendered from the clock or the seed: `"SUNDAY, AUGUST 23"` (Home's date eyebrow), `"August
    /// 2026"` (the month calendar's title), and `"2 entries"` / `"2 of 8"` (seeded counts, and the
    /// last two land in the Text-clipped category, which is walled in *both* directions). The day
    /// the date rolls, the frozen literal stops reproducing **and** the new one is an unrecognised
    /// appearance — an unconditional failure. Worse, it would be *intermittent*: whether it fires
    /// depends on whether the under-reporting Dynamic Type pass happened to include that element on
    /// that run, which is the most expensive kind of red to diagnose.
    ///
    /// Two rules, both narrow on purpose:
    /// 1. **Nothing happens unless the label contains a numeral.** Every date this app renders
    ///    carries one, and requiring it keeps the substitution off ordinary copy — a sentence
    ///    mentioning "May" or "March" with no number is left exactly as written.
    /// 2. Then weekday and month names collapse to `<date-word>` and each run of digits to `#`.
    ///
    /// **The one collapse this causes, measured rather than assumed.** Normalising the 136 frozen
    /// identities yields 135: Home's `"1 logged"` and `"3 logged"` both become `"# logged"`. That is
    /// the *only* collision in the whole baseline. It is also the benign kind — the two labels are
    /// the same `QuickLogButton` component rendered twice with different seeded counts, so this
    /// merges two instances of one defect rather than hiding a second defect. Every other identity
    /// stays distinct, including the two `"0g"` chips (different screens) and `"# of #"` versus
    /// `"# entries"`. If a future change makes this map two genuinely different defects together,
    /// the symptom is a baseline that shrinks when it should not, and the fix is to key on the
    /// element identifier rather than to widen the placeholder.
    ///
    /// Known over-reach, accepted: substring matching means `"Marching"` inside a label that also
    /// has a digit becomes `"<date-word>ing"`. It is deterministic and harmless — an identity only
    /// has to be *stable*, not pretty.
    static func normalisedLabel(_ label: String) -> String {
        guard label.contains(where: { $0.isNumber }) else { return label }
        var out = label
        for word in volatileDateWords {
            out = replacingWholeWord(word, in: out)
        }
        var collapsed = ""
        var inNumber = false
        for character in out {
            guard character.isNumber else {
                collapsed.append(character)
                inNumber = false
                continue
            }
            if !inNumber { collapsed.append("#") }
            inNumber = true
        }
        return collapsed
    }

    /// `text` with every WHOLE-WORD, case-insensitive occurrence of `word` replaced by the
    /// `<date-word>` placeholder.
    ///
    /// **Whole-word is what lets the abbreviations exist at all.** Neither neighbour may be a
    /// letter, which is the entire difference between "Sun 3" (a date this app renders) and
    /// "Sunscreen" (a label this map freezes). Digits and punctuation are deliberately NOT letters:
    /// "Sat," and "Aug28" are both dates. The placeholder itself carries no date word, so a second
    /// pass cannot collapse the output of a first.
    ///
    /// Bounded twice over: ``maximumWordReplacements`` occurrences per word, and the loop consumes
    /// the text ahead of each hit so it cannot revisit one.
    static func replacingWholeWord(_ word: String, in text: String) -> String {
        var done = ""
        var rest = Substring(text)
        for _ in 0..<maximumWordReplacements {
            guard let hit = rest.range(of: word, options: [.caseInsensitive]) else { break }
            let beforeIsLetter = hit.lowerBound > rest.startIndex
                ? rest[rest.index(before: hit.lowerBound)].isLetter
                : (done.last?.isLetter ?? false)
            let afterIsLetter = hit.upperBound < rest.endIndex && rest[hit.upperBound].isLetter
            if beforeIsLetter || afterIsLetter {
                done.append(contentsOf: rest[..<hit.upperBound])
            } else {
                done.append(contentsOf: rest[..<hit.lowerBound])
                done += "<date-word>"
            }
            rest = rest[hit.upperBound...]
        }
        return done + rest
    }

    /// How many occurrences of one date word ``replacingWholeWord(_:in:)`` will replace in one
    /// label. Far past anything this app renders; it exists so the scan is bounded, not to limit it.
    static let maximumWordReplacements = 32

    /// An audit issue rendered so someone can act on it without re-running the audit: the element's
    /// label **exactly as rendered** — not normalised — plus its identifier, type and frame.
    ///
    /// Deliberately not built on ``identity(_:)``. The two want opposite things: a report is read by
    /// a person who needs the real date and the real count to find the element on screen, and a key
    /// needs every one of those volatile values gone.
    static func describe(_ issue: XCUIAccessibilityAuditIssue) -> String {
        guard let element = issue.element else { return issue.compactDescription }
        let label = element.label.isEmpty ? "<no label>" : "“\(element.label)”"
        let identifier = element.identifier.isEmpty ? "" : " id=\(element.identifier)"
        return "\(issue.compactDescription) — \(label)\(identifier) "
            + "(\(element.elementType.rawValue), frame \(element.frame))"
    }

    /// The exemption covering `issue` on the probe screen named `screenName`, if any.
    static func exemption(for issue: XCUIAccessibilityAuditIssue, on screenName: String) -> AuditExemption? {
        auditExemptions.first { $0.covers(issue, on: screenName) }
    }

    // MARK: Screenshot gallery

    /// Attaches a labeled, always-kept screenshot of the current screen for visual review, and
    /// runs the accessibility audit on the same screen.
    ///
    /// The audit is chained here rather than added as a separate opt-in step because `capture()`
    /// is already the one call every one of the 37 screen probes makes, and an opt-in audit is one
    /// nobody remembers to opt into on the screen they just added. That is also why this method
    /// now `throws`: see ``audit(file:line:)``.
    @discardableResult
    func capture(_ suffix: String = "", file: StaticString = #file, line: UInt = #line) throws -> Self {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = suffix.isEmpty ? name : "\(name) – \(suffix)"
        attachment.lifetime = .keepAlways
        test.add(attachment)
        return try audit(file: file, line: line)
    }
}

// MARK: - The frozen baselines

extension UXScreenProbe {

    /// The frozen per-screen identity sets behind ``auditBaselines``.
    ///
    /// Kept out of the main type so the map can be read as data. **Recorded, not invented**: every
    /// line below was copied verbatim from a full-suite run's "not in baseline" listing, so each
    /// one is a finding the audit really reported on that screen. Adding a line by hand — rather
    /// than by pasting what a run printed — defeats the whole wall, and reviewing a change to this
    /// map means asking which run produced it.
    ///
    /// Measured 2026-08-23 on the `Fernlet-A11y` simulator (iPhone 17 / iOS 26) with the standard
    /// `FERNLET_UI_TEST_SEED_DEMO` seed, from a full `ScreenAppearanceUITests` suite run — not from
    /// isolated per-test runs, because suite context is the bar this wall has to hold.
    /// THE 2026-08-27 HARVEST GAP. Everything below the `Food · Recipe detail` entry down to
    /// `Studio · Editor` was recorded on 2026-08-27 and is the same *kind* of record as the
    /// 2026-08-23 block: measured, not invented. It exists because the original harvest was taken
    /// "from a full `ScreenAppearanceUITests` suite run" while `capture()` audits EVERY probe in
    /// EVERY suite — so the nine probes that live in other suites (`RecentBitesUITests`,
    /// `ProgressPhotoUITests`, `OnboardingAppearanceUITests`, `NutritionTargetsEditorUITests`,
    /// `ItemCreationFlowUITests`, `RecipeDetailUITests`, `SettingsAppearanceUITests`) started from
    /// an EMPTY baseline and have failed on their first finding ever since. Nothing regressed; they
    /// were never measured. `FernletUITests` is not run by any CI workflow — `.github/workflows/`
    /// only invokes named `FernletTests` boundary suites — which is how that stayed unnoticed, and
    /// it is still true: this whole wall, including the `FernletTests` half, is local-only.
    ///
    /// THREE ENTRIES ARE NEWER THAN THE REST: `Home · Recent bites` was re-recorded on 2026-09-20,
    /// on `Fernlet-A11y` (iPhone18,3) at content size `large`, in dark and confirmed in light, and
    /// gained one line on 2026-09-26; `Move · Progress photos` on 2026-09-24, on a freshly created
    /// iPhone 17 (iPhone18,3) at `large` in light, after its scroll stop and its seed dates were
    /// pinned; and `Settings · Nutrition targets` was created on 2026-09-26. Each carries its own
    /// dated note saying which run produced it and what moved. Every other entry is still the
    /// 2026-08-23/08-27 record.
    ///
    /// THE 2026-10-18 LARGER TEXT BURN-DOWN took this map from 167 identities on 37 screens to 60
    /// on 23 (three of them the new `AX5 · ` screens), in the same commits as the fixes. Walled lines
    /// left only after a run on the pinned simulator reported them gone. Four sets of
    /// UNDER-REPORTING lines, which no run can force out, were deleted on measurement instead:
    /// `Private · Cycle (both halves)`'s 23 and `Home tab`'s 9 non-tile Dynamic Type lines never
    /// reproduced in four full audits on four builds and four Dynamic-Type-only passes; `Home tab`'s
    /// six tile nouns and `Private · Journal`'s five weekday letters reproduced on 3 of 3 passes
    /// before their grids stopped being lazy (`EqualColumnGrid`) and on none after; its two tile
    /// counts reproduced on every run until they scaled with `.caption` instead of `.caption2`, and
    /// on none after, which took `Home tab` out of the map. If one of them comes back it fails as an
    /// appearance, which is the honest direction.
    ///
    /// Every entry here was copied from the "not in baseline" listing of a run on the pinned
    /// simulator and confirmed on a second, independent run. The high-signal findings the original
    /// harvest note says to fix first were FIXED in the same commit rather than frozen: six
    /// `Label not human-readable` (three SF Symbol names announced on the very first onboarding
    /// screen, two on Settings · Health, one on Settings · Signals) and one
    /// `Element has no description` on the full-size progress photo. What is frozen below is the
    /// Larger Text backlog these screens share with the other twenty-two.
    static let auditBaselineEntries: [String: Set<String>] = [
        // THE AX5 PROBES (`LargerTextAX5UITests`, recorded 2026-10-18). These screens are launched AT
        // the largest accessibility size, not audited from `large`, on a freshly created iPhone 17
        // (iPhone18,3), portrait, en_US, light, the runner itself at `large`. Copied from the "not
        // in baseline" listing of the run that added them and confirmed on a second run of a clean
        // build. Every line below was checked against that run's AX5 screenshot, and in each one
        // the text is drawn whole: no ellipsis, no word cut. They are recorded as what the audit
        // says, not as defects anyone has seen, and the owner's AX5 device pass is what decides.
        // The two Settings lines are system-drawn (the navigation bar's Done, `.searchable`'s
        // field). The other AX5 screens audit clean, so they have no key.
        // WORLD LOOK RE-MEASURE (2026-11-14), the AX5 and Settings lines deleted as stale:
        // * `Text clipped — “Search settings” (45)` (here and on `Settings · Hub`): the system search
        //   drawer it named is gone; Settings draws its own `SettingsSearchField` (`settings.search`),
        //   whose clipping reports as a NEW finding and is left failing, not re-keyed.
        // * `AX5 · Sheet · Meal`'s two lines: the same labels stopped clipping on `Sheet · Meal` at
        //   `large` in runs that reported other findings, and the AX5 screenshot shows both whole.
        // * `AX5 · Sheet · Workout suggestion`'s three lines named the configurator; the demo seed's
        //   committed plan now opens the sheet on today's plan, so the configurator is not on screen.
        // * `Settings · Core memory`'s `Text clipped — <no label> (49)` was the old memory search text
        //   field, replaced by `SettingsSearchField` (`settings.memorySearch`, reported as new).
        // * `Settings · Hub`'s `PRIVACY & DATA` Dynamic Type line: `absentFromScreen(_:)` found the
        //   heading no longer on the hub's first screen.
        "AX5 · Settings · Hub": [
            "Dynamic Type font sizes are partially unsupported — “Done” id=settings.done (9)",
        ],
        // 2026-10-20: `Text clipped — “Full gym · # items” (48)` deleted — it stopped reproducing in
        // bundle 3 once the session-length row moved the space row down (see the `HOW LONG?`
        // AuditExemption).
        // "POTENTIALLY INACCESSIBLE TEXT" ADDED (2026-09-26), element-less, 2 raw issues. Copied
        // from the "not in baseline" listing of runs on two independent, freshly created iPhone 17
        // simulators (iPhone18,3, portrait, `large`, en_US, light), clean build, nothing else
        // appearing or disappearing. It is NOT an inaccessible label: every text the auditor's OCR
        // found here is carried by an element. It comes from the audit's own Dynamic Type pass.
        // This probe parks Home at the bottom of its feed, the small text sizes shorten the feed,
        // and the page comes back 85.7pt higher than it started. Element detection then reads a
        // screenshot taken BEFORE that pass against the page AFTER it. Measured on a simulator that
        // reproduced it: element detection alone reported nothing in 82 audits across this screen
        // and the two Settings ones, even straight after a Dynamic-Type-only pass; full audits
        // reported it at 3 of the 4 scroll stops the audit moved, and at none of the 3 it left
        // alone.
        //
        // Whether it appears is decided per SIMULATOR BOOT, not by the app or the clock. Of 6 newly
        // created iPhone 17 simulators, 4 reported it on every run of their first boot and 2 did
        // not; one of those 2 did after a reboot, and erasing one that reported it stopped it.
        // Build, screenshots (pixel-identical), element trees before and after the audit,
        // SpringBoard's tree and the OCR were the same either way; time of day, the app's time
        // zone, the status-bar clock, AppleLanguages and host CPU/GPU load all changed nothing.
        // `Fernlet-A11y` does not report it. The category is in ``underReportingCategoryPrefixes``,
        // so where it is absent this line is excused, not failed.
        //
        // Last re-recorded 2026-09-20. What is PINNED about this entry is the environment, which
        // `isOnBaselineEnvironment(file:line:)` now asserts in four places: the device
        // (iPhone18,3), the window (402x874 portrait), content size `large` and en_US. What is NOT
        // pinned, and cannot be by scrolling, is WHICH CARDS THE VIEWPORT CONTAINS.
        //
        // The 2026-08-27 note claimed it was ("scrolls to the true bottom, so the audited viewport
        // is the same every run"). That is false and this round is the counter-example: with no
        // commit touching `HomeView.swift`, `RecentBites.swift`, `FernletStore+DemoSeed.swift` or
        // `FernletKit/Sources/FernletUI/` since, nine findings' worth of cards left the audited
        // viewport. Scrolling to the bottom pins the bottom EDGE; what sits above it is a function
        // of the feed's content height, and the demo seed is dated relative to the wall clock
        // (`FernletStore+DemoSeed.swift`), so the feed grows and shrinks on its own. Read this
        // entry as "the bottom screenful of Home, whatever that currently holds", and expect the
        // top of it to churn. `ProgressPhotoUITests` used a stop-when-hittable scroll, which was
        // less stable again, and went red for it; it scrolls to the true bottom too since
        // 2026-09-24 (see its entry).
        //
        // PERSONAL-CARE CARDS LEFT THIS VIEWPORT (2026-09-20): nine lines went, not three. The
        // three `Text clipped` lines for "Brush teeth AM", "Brush teeth PM" and "Skincare AM" came
        // back as disappearances on two independent runs (dark and light), and their six
        // `Dynamic Type` siblings were deleted in the same round for the same reason — the cards
        // are not on the audited screen. Measured, not inferred: on all five recorded runs of this
        // screen the audit reported 7 distinct findings from 7 raw issues, every one of them
        // `Text clipped`, ZERO in the Dynamic Type category, and the attached screenshot shows a
        // viewport of macro card / Trends / First aid / Milestones / Recent bites / tab bar with no
        // personal-care card in it. The six were listed as "category went unreported" on every run
        // and were therefore walled in NEITHER direction — the split of deleting three and keeping
        // six was the thing that had to be fixed.
        //
        // Not an accessibility fix and nothing here claims it is: the cards still clip, one screen
        // away. `Sheet · Hygiene` is where they are walled, it has its own viewport by
        // construction, and two of these labels are frozen there — delete from one entry, never by
        // a file-wide search, or that sheet silently loses a wall it never asked to give up.
        //
        // The hole those six sat in is now closed at the mechanism: `absentFromScreen(_:)` takes an
        // under-reporting-category entry back OUT of the excused set when the element it names is
        // not on the audited screen, so a line like these fails as a disappearance instead of
        // sitting unwalled. That is what makes deleting them safe rather than merely tidy: if the
        // cards return to this viewport, the six come back as unconditional appearances.
        "Home · Recent bites": [
            "Potentially inaccessible text",
        ],
        // The onboarding screens. Their `Hit area is too small — “Continue”` / `“Start Fernlet”`
        // entries are GONE as of 2026-08-27, and so are `Sheet · Sleep`'s and `Sheet · Log
        // intimacy`'s `“Save”` and `Sheet · Goals`' `“Craft”` — nine frozen findings on nine
        // screens, all one component. `SheetSaveBar` draws a 52pt pill but `.buttonStyle(.plain)`
        // had left its hit region on the label; `contentShape` hands the drawn shape back. Deleted
        // in the same commit as that fix. `Onboarding · Goal` and `Onboarding · Starter` are gone
        // from this map entirely — the retired line was their only entry, so they are back to an
        // empty baseline and fail on their first new finding, which is where a clean screen
        // belongs. Same for `Sheet · Log intimacy` below.
        // IDENTITY-KEY MIGRATION (2026-10-18): the display-name field gained the spoken name "Your
        // name" for VoiceOver (it read its placeholder), so its unchanged clipped-text finding
        // re-keys from `<no label>` under the SAME identifier — the disappearance and the
        // appearance come in the same run. Not a new finding.
        "Onboarding · Personal details": [
            "Text clipped — “Your name” id=onboarding.displayName (49)",
        ],
        "Settings · Hub": [
            "Dynamic Type font sizes are partially unsupported — “Done” id=settings.done (9)",
            "Dynamic Type font sizes are unsupported",
        ],
        // CREATED 2026-09-26, and the only line is the audit's, not the editor's. With no override
        // pinned there is still no Reset control to be too small (that finding lives in the pinned
        // variant below). "Potentially inaccessible text" was recorded the same way as the line on
        // `Home · Recent bites` and has the same cause: the probe's swipes park the Goal &
        // nutrition page at its bottom, and the audit's Dynamic Type pass brings it back 146pt
        // higher. Full audits reported it at all 4 scroll stops within 146pt of the bottom (the
        // audit pulled every one of them to the same offset) and at none of the 3 it left alone.
        // Boot-dependent in the same way, so it is excused where it is absent. Being this entry's
        // ONLY line, its absence leaves a clean audit of 0 raw issues, which the "returned nothing"
        // guard used to fail; ``walledEntries(of:)`` is why it no longer does.
        //
        // `Settings · Appearance` has no entry, on purpose. It reported the same element-less pair
        // from 2026-09-25, and there the cause was an app bug: its two compact time pickers stayed
        // at their largest-size height (77.3pt instead of 36pt) after the audit's Dynamic Type
        // pass, and after a user's own text-size round trip. Fixed in
        // `CompanionFeelingsSettingsCard`. A/B on one simulator that reported it, six runs per arm:
        // without the fix it was reported on 5 runs, each with the pickers left tall; with it, on
        // none.
        "Settings · Nutrition targets": [
            "Potentially inaccessible text",
        ],
        // "Settings · Nutrition targets (calories pinned)" had one entry, Reset's "Hit area is too
        // small", removed 2026-12-01: Reset got its 44-pt frame and content shape in 8c2f83e4
        // (2026-10-24), and the audit stopped reporting it ("did not reproduce" while the same run
        // reported the screen's other findings). Nobody saw it go stale: the test stopped on the
        // screen before this one until "Bottle" and "Daily target" passed.
        "Settings · Personal care tasks": [
            "Text clipped — <no label> (49)",
            "Text clipped — “PERSONAL CARE TASKS” (48)",
        ],
        // BASELINE CORRECTION (2026-08-23), separate from T1-9: both recipe sheets share the
        // sub-44pt `TextField("Qty")` in FoodView. Its `.hitRegion` finding was proven to flap on
        // pristine ba6d561, so the two non-deterministic entries are not frozen as ratchet truth.
        //
        // IDENTITY-KEY MIGRATION (2026-08-27), and it is deliberately NOT the "paste the new
        // finding in" move this map's failure message forbids. The finding did not change; its KEY
        // did. `525b0c8` gave FoodView's ingredient search field an accessibility identifier
        // (`recipeIngredient.search`, FoodView.swift:2070), and ``identity(_:)`` folds the
        // identifier into the key — so one unchanged clipped text field stopped reporting as
        // `<no label> (49)` and started reporting as `<no label> id=recipeIngredient.search (49)`.
        // Three things establish that it is the same finding rather than a fix plus a regression:
        // the disappearance and the appearance happen in the SAME run, on BOTH recipe sheets, and
        // the new key names the exact field the old one described anonymously. Re-verified
        // deterministic across two independent runs on the pinned simulator. The clipping itself is
        // untouched — it stays part of the Larger Text backlog this round did not take on.
        "Sheet · Edit recipe": [
            "Text clipped — <no label> id=recipeIngredient.search (49)",
        ],
        // “Craft” is this sheet's `SheetSaveBar` label, so its hit-region finding retired with the
        // rest of them — see the note on the onboarding block above.
        "Sheet · Goals": [
            "Text clipped — <no label> (49)",
        ],
        // WORLD LOOK RE-MEASURE (2026-11-14): the framed World sheets were rebuilt, and their walled
        // lines below were deleted because they stopped reproducing: on three separate invocations
        // (the whole ScreenAppearanceUITests suite, six sheets, and one test alone) on the pinned
        // simulator, `Sheet · Hygiene`, `Sheet · Sleep`, `Sheet · Water`, `Sheet · Workout` and
        // `Sheet · Workout suggestion` audited to 0 raw issues and `Sheet · Meal` and `Sheet · Saved
        // recipe notes` reported findings but none of the deleted lines. The attached screenshots
        // show the redesigned sheets with every named label drawn whole. The auditor was not dead in
        // those runs: the same runs' contrast pass nominated the Workout and Meal sheets' Save pill.
        // The under-reporting `Potentially inaccessible text` lines are kept (excused when absent,
        // and element-less, so no run can prove them gone).
        "Sheet · Hygiene": [
            "Potentially inaccessible text",
        ],
        "Sheet · Meal": [
            "Potentially inaccessible text",
        ],
        // Same identity-key migration as `Sheet · Edit recipe` above — the two sheets share the
        // ingredient search field that gained `recipeIngredient.search` in 525b0c8.
        "Sheet · Recipe": [
            "Text clipped — <no label> id=recipeIngredient.search (49)",
        ],
        "Sheet · Recipe book": [
            "Text clipped — <no label> (49)",
        ],
        "Sheet · Saved recipe notes": [
            "Potentially inaccessible text",
        ],
        "Sheet · Sleep": [
            "Potentially inaccessible text",
        ],
        // FIXED, NOT DRIFTED (2026-08-27): `Label not human-readable — “face.smiling”` is gone
        // because `SignalDetailRow` (HomeView.swift) now hides its decorative glyph from
        // accessibility. This sheet and `Settings · Signals` render the same row, which is why one
        // fix retires a finding on two screens; the other was never baselined. Deleted in the same
        // commit as the fix, per this map's rule.
        "Sheet · Trends": [
            "Text clipped",
        ],
        "Sheet · Water": [
            "Potentially inaccessible text",
        ],
        // T1-9 (CHIP 44PT GROWTH, 2026-08-23): `kindField`'s Strength/Cardio chips are the FIRST
        // child of this sheet's ScrollView VStack, directly above `recentExerciseChips` ->
        // `strengthSection` -> `WorkoutExerciseBuilder`'s `id=exercise.search` field. Growing the
        // chip row's layout box from ~34pt to 44pt (`ChipButtonStyle`, FernletUIComponents.swift)
        // shifts every sibling below it down by the same ~10pt within this one scrollable sheet,
        // which is exactly why "Text clipped — <no label> id=exercise.search (49)" (the field's
        // clipping relative to the sheet's visible viewport at audit time) no longer reproduces.
        // Re-verified deterministic across two independent `xcodebuild test` runs before removing.
        "Sheet · Workout": [
            "Potentially inaccessible text",
        ],
        // T1-9 (CHIP 44PT GROWTH, 2026-08-23): `feelingSection`'s Light/Moderate/Hard chips sit
        // directly above `SheetField("Anything else?")` in `configuratorContent`. That content was
        // hand-budgeted to fit the 437pt medium detent before T1-9. Growing the chip row's layout
        // box by ~10pt (`ChipButtonStyle`) breaks that old exact fit and shifts the "ANYTHING ELSE?"
        // caption's position relative to the sheet's visible viewport, which is why
        // "Text clipped — “ANYTHING ELSE?” (48)" no longer reproduces. Re-verified deterministic
        // across two independent `xcodebuild test` runs before removing. NOTE: this is a real
        // layout consequence, not just an audit artifact — see the increment's report for whether
        // the medium-detent budget needs to grow to match (out of this increment's scope).
        //
        // SEED-DETERMINISM CORRECTION (2026-08-27): `Text clipped — “Shed · # items”` became
        // `“Full gym · # items”`. One finding, one element — the sheet's SPACE & EQUIPMENT segment —
        // renamed because the demo seed now pins the active workout location to the shipped default
        // instead of inheriting whatever `WorkoutLocationUITests` last persisted. "Shed" was another
        // suite's leftover, so this line had been pinning test order rather than the app. See the
        // matching note on `Move tab`, where the same rename ADDS a finding: the default name is
        // longer, and the Move header's segment clips at it where "Shed" did not.
        //
        // SESSION-LENGTH ROW (2026-10-20): `Text clipped — “Full gym · # items” (48)` deleted — it
        // stopped reproducing in bundle 3 once the new "How long?" row moved the space row down, and
        // the clip moved to that row's caption (the `HOW LONG?` AuditExemption).
        "Sheet · Workout suggestion": [
            "Potentially inaccessible text",
        ],
        "Studio · Confirmation (flagged name)": [
            "Dynamic Type font sizes are partially unsupported",
            "Dynamic Type font sizes are partially unsupported — “Pick a friendlier name” (48)",
            "Dynamic Type font sizes are partially unsupported — “This name can't be used in your shop. Your item is saved — rename it and try listing again. (Private items can be named anything.)” (48)",
            "Potentially inaccessible text",
        ],
        // `Studio · Editor (name/shop moved off)` HAS NO ENTRY SINCE 2026-09-29: its one line,
        // "Hit area is too small — “Mirror” id=studio.mirror (9)", was FIXED, not lost. The item
        // designer stopped scrolling (owner decision) and its tool row was rebuilt as Undo · Clear
        // canvas · Mirror, each with a 44pt `fernletTapTarget()` — the Mirror label's own ~18pt
        // height was the finding. Measured on a fresh iPhone 17 (iOS 26.5) at `large`, light, with
        // `-only-testing:FernletUITests/ItemCreationFlowUITests`: 0 raw issues on two independent
        // runs, with the element still on screen. A missing key is an empty baseline, so the
        // screen's next finding fails as new.
    ]
}
