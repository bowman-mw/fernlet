import XCTest

// MARK: - VoiceOver dry run: the common tasks and Apple's fundamentals, end to end
//
// One test per task the VoiceOver row of `Docs/Accessibility-Nutrition-Labels.md` (§3) names —
// log a meal, log water, log a mood, complete a workout — plus the three fundamentals Apple's
// criterion also covers: onboarding, changing a setting, and finding help. Each one is walked with
// `VoiceOverWalk`: every control is found by what VoiceOver would announce (a label or an
// identifier), must be the kind of element VoiceOver can operate, and is activated through the
// element; every screen on the way is audited and its reading order attached.
//
// A green run here is the PRECONDITION for the owner's device pass, not a substitute for it. What
// it cannot hear — announcements, where the cursor lands after a sheet closes, the escape gesture,
// custom actions — is listed in `Docs/Handoff/a11y-2026-10-18/voiceover-device-pass.md`, step by
// step against these same paths.

final class VoiceOverTaskUITests: XCTestCase {
    override func setUpWithError() throws {
        // A task walk stops at its first broken step: later steps assume the earlier ones landed,
        // so continuing would bury the real failure under consequences of it.
        continueAfterFailure = false
    }

    // MARK: - Log water

    /// Both water paths: the Log panel's one-tap add, then the water sheet's adjustable count.
    @MainActor
    func testLogWaterWithVoiceOverOnly() throws {
        let app = UXTestApp.launch()
        let walk = VoiceOverWalk(app, task: "Log water", in: self)
        try walk.audit("Home")
        // The quick-log tiles live in the item bar's Log panel (World look), not on the map.
        walk.openLogPanel()
        try walk.audit("Log panel")

        // One tap from the Log panel. The count it changes is drawn on the tile, so the button must carry
        // that count as its own value — the only thing VoiceOver can re-read after the double-tap.
        let quickAdd = walk.button("home.water.quickAdd")
        let before = try XCTUnwrap(quickAdd.value as? String, "the quick add carries no value — the add is silent")
        walk.activate(quickAdd)
        XCTAssertTrue(
            walk.waitForValue(of: quickAdd, toChangeFrom: before),
            "the quick add's value did not change after adding a bottle (still \(before))"
        )

        // The sheet: the count is one adjustable element whose value moves with each bottle.
        walk.activate(walk.button(labelStartingWith: "Water,"))
        walk.element("sheet.water")
        try walk.audit("Water sheet")
        let count = walk.element("water.count")
        XCTAssertEqual(count.label, "Water today")
        let sheetBefore = try XCTUnwrap(count.value as? String)
        walk.press("Add a bottle")
        XCTAssertTrue(
            walk.waitForValue(of: count, toChangeFrom: sheetBefore),
            "the water count's value did not move after Add a bottle"
        )
        let added = try XCTUnwrap(count.value as? String)
        XCTAssertEqual(walk.button("Add a bottle").value as? String, added,
                       "Add a bottle should carry the count it produced as its value")

        walk.press("sheet.done")
        XCTAssertTrue(app.descendants(matching: .any)["sheet.water"].waitForNonExistence(timeout: 6))
        XCTAssertTrue(walk.button(labelStartingWith: "Water,").label.hasSuffix(added),
                      "the Water tile does not read the count the sheet saved (\(added))")
    }

    // MARK: - Log a mood

    /// The one-tap check-in in the Log panel, then a journal entry with a feeling.
    @MainActor
    func testLogAMoodWithVoiceOverOnly() throws {
        let app = UXTestApp.launch()
        let walk = VoiceOverWalk(app, task: "Log a mood", in: self)
        // The mood card sits under the quick-log tiles in the item bar's Log panel (World look).
        walk.openLogPanel()

        // Pick a mood that is not today's current one, so the double-tap is a real write.
        let tags = ["good", "quiet", "bright", "neutral", "tired", "hard"]
        let chip = try XCTUnwrap(
            tags.lazy.map { app.buttons["quickMood.\($0)"].firstMatch }.first { $0.exists && !$0.isSelected },
            "no unselected mood chip is reachable in the Log panel"
        )
        walk.assertSpeaksWords(chip, describe: "mood chip")
        XCTAssertTrue(chip.label.hasPrefix("Mood: "), "a mood chip reads '\(chip.label)'")
        walk.activate(chip)
        XCTAssertTrue(chip.wait(for: \.isSelected, toEqual: true, timeout: 4),
                      "the chosen mood chip is not marked selected after the double-tap")
        try walk.audit("Log panel · mood logged")

        // A written entry with a feeling, through the Journal tile and its sheet.
        walk.activate(walk.button(labelStartingWith: "Journal,"))
        walk.element("sheet.journal")
        try walk.audit("Journal sheet")
        let feeling = walk.button("Bright")
        walk.activate(feeling)
        XCTAssertTrue(feeling.wait(for: \.isSelected, toEqual: true, timeout: 4))
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 4), "the journal editor is not reachable")
        walk.assertSpeaksWords(editor, describe: "journal editor")
        walk.type("A short walk after lunch.", into: editor)
        walk.press("Save")
        XCTAssertTrue(app.descendants(matching: .any)["sheet.journal"].waitForNonExistence(timeout: 6),
                      "the journal sheet did not close after Save")
    }

    // MARK: - Log a meal

    /// The catalog path, the meal-logged toast, and its Undo.
    @MainActor
    func testLogAMealWithVoiceOverOnly() throws {
        let app = UXTestApp.launch()
        let walk = VoiceOverWalk(app, task: "Log a meal", in: self)
        // Where a VoiceOver user starts — and, measured on the first run, the settle the first
        // double-tap needs: activated straight after the launch hand-over on a loaded Mac, the
        // tile's tap landed and no sheet came up.
        try walk.audit("Home")
        // The Meals tile is one of the quick-log tiles in the item bar's Log panel (World look).
        walk.openLogPanel()

        let tile = walk.button(labelStartingWith: "Meals,")
        let tileBefore = tile.label
        walk.activate(tile)
        walk.element("sheet.meal")
        try walk.audit("Meal sheet")

        let field = walk.element("mealComposer.search")
        XCTAssertEqual(field.label, "What did you eat?", "the meal field is named by its placeholder")
        walk.type("apple", into: field)
        // The results stack's identifier reaches each suggestion row (it is not an accessibility
        // container), so the first row is the first BUTTON carrying it.
        let suggestion = app.buttons["mealComposer.catalogResults"].firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 8), "no catalog suggestion is a button")
        walk.assertSpeaksWords(suggestion, describe: "catalog suggestion")
        walk.activate(suggestion)
        let chosen = walk.element("mealComposer.selectedCatalogFood")
        XCTAssertTrue(chosen.isSelected, "the chosen food does not read as selected")
        try walk.audit("Meal sheet · food chosen")

        walk.press("Save")
        XCTAssertTrue(app.descendants(matching: .any)["sheet.meal"].waitForNonExistence(timeout: 8),
                      "the meal sheet did not close after Save")
        let undo = walk.button("mealToast.undo")
        try walk.audit("Meal logged toast")
        XCTAssertNotEqual(walk.button(labelStartingWith: "Meals,").label, tileBefore,
                          "the Meals tile did not change after logging")

        walk.activate(undo)
        XCTAssertTrue(undo.waitForNonExistence(timeout: 4), "the toast stayed after Undo")
        // The tile re-reads the day after the undo lands, so its label is waited on, not sampled.
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", tileBefore),
                                                 object: walk.button(labelStartingWith: "Meals,"))
        XCTAssertEqual(XCTWaiter().wait(for: [restored], timeout: 6), .completed,
                       "Undo did not take the meal back off the Meals tile (still '\(walk.button(labelStartingWith: "Meals,").label)', was '\(tileBefore)')")
    }

    // MARK: - Complete a workout

    /// A logged activity through the workout sheet.
    @MainActor
    func testLogAWorkoutWithVoiceOverOnly() throws {
        let app = UXTestApp.launch()
        let walk = VoiceOverWalk(app, task: "Log a workout", in: self)

        walk.press("Move")
        walk.element("screen.move")
        try walk.audit("Move panel")
        walk.press("Log")
        walk.element("sheet.workout")
        try walk.audit("Workout sheet")
        walk.press("Cardio & activity")
        walk.press("activity.common.running")
        try walk.audit("Workout sheet · running chosen")
        walk.press("Save")
        XCTAssertTrue(app.descendants(matching: .any)["sheet.workout"].waitForNonExistence(timeout: 8),
                      "the workout sheet did not close after Save")
        walk.dismissHealthAccessIfShown()
    }

    /// The guided workout from the Move panel to "Nicely done", through every set and rest.
    ///
    /// What gets suggested depends on the goal and the day: the seeded Wellness program offers a
    /// cardio descriptor on some days ("Easy cardio · 20 min"), which has no guided runner and so no
    /// Start now. The walk sets the Strength goal first — through Settings' own preset cards, the
    /// way a VoiceOver user would — and skips, saying so, on a day that still has nothing to guide.
    @MainActor
    func testCompleteAGuidedWorkoutWithVoiceOverOnly() throws {
        let app = UXTestApp.launch(openSheet: "settings")
        let walk = VoiceOverWalk(app, task: "Complete a workout", in: self)

        walk.press("settings.row.goalNutrition")
        let strength = walk.button("goalPreset.strength")
        walk.activate(strength)
        XCTAssertTrue(strength.wait(for: \.isSelected, toEqual: true, timeout: 4))
        walk.backToSettingsHub()
        walk.closeSettings()

        walk.press("Move")
        // A run an earlier launch left live persists by design (the app-group run state), and the
        // card then offers Resume instead of Suggest — measured on the final run, after an earlier
        // walk had stopped mid-run. Resuming is itself part of this task, so it is walked, not reset.
        let resume = app.buttons["workout.resume"].firstMatch
        if resume.waitForExistence(timeout: 2) {
            try walk.audit("Move panel · workout in progress")
            walk.activate(resume)
        } else {
            try startSuggestedRun(walk, app: app)
        }

        try finishRun(walk, app: app)
        walk.press("workout.guided.close")
        XCTAssertTrue(app.buttons["workout.guided.close"].waitForNonExistence(timeout: 6),
                      "the runner did not close after Done")
    }

    /// How to do an exercise, from the suggested plan's first exercise row: the info button is a
    /// named control, the how-to sheet passes the audit and carries its safety line, and Done closes
    /// it. Same Strength-goal setup as the guided walk, so the plan has catalog lifts with how-tos.
    @MainActor
    func testExerciseHowToWithVoiceOverOnly() throws {
        let app = UXTestApp.launch(openSheet: "settings")
        let walk = VoiceOverWalk(app, task: "Read how to do an exercise", in: self)

        walk.press("settings.row.goalNutrition")
        let strength = walk.button("goalPreset.strength")
        walk.activate(strength)
        XCTAssertTrue(strength.wait(for: \.isSelected, toEqual: true, timeout: 4))
        walk.backToSettingsHub()
        walk.closeSettings()

        walk.press("Move")
        if app.buttons["workout.suggestToday"].firstMatch.waitForExistence(timeout: 4) {
            walk.press("workout.suggestToday")
        } else {
            // The Strength goal leaves today's card on a ready plan, which offers Start rather than
            // Suggest; today's plan sheet offers the same Suggest flow.
            walk.activate(walk.button(labelStartingWith: "Today, day "))
            walk.press("move.day.plan")
            walk.press("plan.suggest")
        }
        // With today's plan already committed the suggestion sheet opens on that plan, its rows'
        // info buttons and all; only an uncommitted day shows the configurator and its Suggest.
        if app.buttons["workout.suggest"].firstMatch.waitForExistence(timeout: 4) {
            walk.press("workout.suggest")
        }
        let info = app.buttons["workout.howTo.open"].firstMatch
        guard info.waitForExistence(timeout: 10) else {
            throw XCTSkip("today's suggested plan has no catalog exercise with a how-to")
        }
        walk.assertSpeaksWords(info, describe: "the how-to button")
        XCTAssertTrue(info.label.hasPrefix("How to do "), "the how-to button reads '\(info.label)'")
        walk.activate(info)

        walk.element("sheet.exerciseHowTo")
        try walk.audit("Exercise how-to")
        XCTAssertTrue(app.staticTexts["Stop if you feel sharp pain."].waitForExistence(timeout: 4),
                      "the how-to sheet lost its safety line")
        // N6: opened from the plan, the sheet ends with "Don't suggest this", a named control, and
        // its Undo is one too. A plan just suggested never holds a hidden exercise, so the button is
        // there; the round trip leaves the preference as it found it.
        let hide = walk.button("workout.howTo.hide")
        XCTAssertTrue(hide.label.hasPrefix("Don't suggest"), "the how-to sheet's Don't suggest button reads '\(hide.label)'")
        walk.activate(hide)
        let undo = walk.button("workout.howTo.undoHide")
        XCTAssertTrue(undo.label.hasPrefix("Keep suggesting "), "the Undo under Don't suggest reads '\(undo.label)'")
        try walk.audit("Exercise how-to · hidden")
        walk.activate(undo)
        XCTAssertTrue(app.buttons["workout.howTo.hide"].firstMatch.waitForExistence(timeout: 4),
                      "Undo did not bring Don't suggest this back")
        walk.press("sheet.done")
        XCTAssertTrue(app.descendants(matching: .any)["sheet.exerciseHowTo"].waitForNonExistence(timeout: 6),
                      "the how-to sheet did not close after Done")
    }

    /// Suggest → plan → Start now → Start: the way into a fresh guided run.
    ///
    /// Robust to the state an earlier test (or an earlier launch the same day) left today's plan in,
    /// the way the how-to walk is: on a day with no plan the card offers Suggest; on a ready plan it
    /// offers Start instead, and today's plan sheet offers the same Suggest flow. With today's plan
    /// already committed the suggestion sheet opens on that plan, Start now and all; only an
    /// uncommitted day shows the configurator and its Suggest.
    @MainActor
    private func startSuggestedRun(_ walk: VoiceOverWalk, app: XCUIApplication) throws {
        if app.buttons["workout.suggestToday"].firstMatch.waitForExistence(timeout: 4) {
            walk.press("workout.suggestToday")
        } else {
            walk.activate(walk.button(labelStartingWith: "Today, day "))
            walk.press("move.day.plan")
            walk.press("plan.suggest")
        }
        let startNow = app.buttons["workout.startGuided"].firstMatch
        if app.buttons["workout.suggest"].firstMatch.waitForExistence(timeout: 4) {
            // The Suggest sheet carries no `sheet.*` anchor; its primary is the landmark.
            walk.button("workout.suggest")
            try walk.audit("Suggest sheet")
            walk.press("workout.suggest")
        }
        guard startNow.waitForExistence(timeout: 10) else {
            throw XCTSkip("today's suggested plan has nothing the guided runner can walk (no Start now)")
        }
        try walk.audit("Suggested plan")
        walk.press("workout.startGuided")
        walk.button("workout.guided.start")
        try walk.audit("Runner · ready")
        walk.press("workout.guided.start")
        walk.dismissHealthAccessIfShown()
    }

    /// Walks a live run to its finish: skip to the last exercise, then work its sets, skipping
    /// every rest. Bounded — a run that never finishes fails rather than spinning.
    @MainActor
    private func finishRun(_ walk: VoiceOverWalk, app: XCUIApplication) throws {
        var auditedWorking = false
        var auditedResting = false
        for _ in 0..<Self.maximumRunnerSteps {
            if app.buttons["workout.guided.close"].exists { return }
            let skipExercise = app.buttons["workout.guided.skipExercise"].firstMatch
            let skipRest = app.buttons["workout.guided.skipRest"].firstMatch
            // The warm-up and cool-down are twenty-odd timed stretches; their quiet secondary skips
            // the whole block (the cool-down skip finishes and logs), so the walk stays short.
            let skipWarmUp = app.buttons["workout.guided.skipWarmUp"].firstMatch
            let skipCoolDown = app.buttons["workout.guided.skipCoolDown"].firstMatch
            // A heavy lift's warm-up sets (idea 12) replace the skip-to-next secondary with "Skip
            // warm-up sets", which lands on the lift's first working set.
            let skipWarmUpSets = app.buttons["workout.guided.skipWarmUpSets"].firstMatch
            if skipRest.exists {
                if !auditedResting { try walk.audit("Runner · resting"); auditedResting = true }
                walk.activate(skipRest)
            } else if skipWarmUp.exists {
                walk.activate(skipWarmUp)
            } else if skipWarmUpSets.exists {
                walk.activate(skipWarmUpSets)
            } else if skipCoolDown.exists {
                walk.activate(skipCoolDown)
            } else if skipExercise.exists && skipExercise.isEnabled {
                if !auditedWorking { try walk.audit("Runner · working"); auditedWorking = true }
                walk.activate(skipExercise)
            } else {
                walk.press("workout.guided.doneSet")
            }
        }
        XCTFail("the guided run did not finish within \(Self.maximumRunnerSteps) steps")
    }

    /// Far past any seeded plan's sets and rests; it exists so ``finishRun(_:app:)`` is finite.
    static let maximumRunnerSteps = 80

    // MARK: - Fundamentals: onboarding

    /// First run, every step, to Home — choosing an option on each step that offers one.
    @MainActor
    func testOnboardingWithVoiceOverOnly() throws {
        UXTestApp.forcePortrait()
        let app = XCUIApplication()
        app.launchArguments = ["-resetOnboarding"]
        app.launchEnvironment["FERNLET_UI_TEST_DISABLE_CLOUD_DETECTION"] = "1"
        app.launch()
        let walk = VoiceOverWalk(app, task: "Onboarding", in: self)

        // The walk's order since 2026-12-02: Sprout says hello first, then is made the person's own. Each
        // step's heading is one element with its name tag ("Sprout says: …"), the first thing VoiceOver reads.
        hearHeading(of: .welcome, walk)
        try walk.audit("Welcome")
        walk.press("Continue")
        hearHeading(of: .starter, walk)
        try walk.audit("onboarding.starter")
        walk.press("Continue")
        hearHeading(of: .lock, walk)
        try walk.audit("Lock setup")
        walk.press("onboarding.lock.skip")
        hearHeading(of: .storage, walk)
        let local = walk.button("onboarding.storage.local")
        walk.activate(local)
        XCTAssertTrue(local.wait(for: \.isSelected, toEqual: true, timeout: 4))
        try walk.audit("Storage choice")
        walk.press("Continue")
        hearHeading(of: .goal, walk)
        try walk.audit(OnboardingUIStep.goal.screenIdentifier)
        walk.press("Continue")
        // The goal step's second page: its heading is heard, then Continue.
        XCTAssertTrue(OnboardingUIStep.goalDetailsHeading(in: app).waitForExistence(timeout: 6),
                      "the goal step's second page has no heading VoiceOver can read")
        try walk.audit(OnboardingUIStep.goalDetailsIdentifier)
        walk.press("Continue")
        hearHeading(of: .personal, walk)
        try walk.audit(OnboardingUIStep.personal.screenIdentifier)
        walk.press("Continue")
        hearHeading(of: .diet, walk)
        let diet = walk.button("onboarding.diet.higherProtein")
        walk.activate(diet)
        XCTAssertTrue(diet.wait(for: \.isSelected, toEqual: true, timeout: 4),
                      "the chosen eating pattern does not read as selected")
        try walk.audit("Dietary pattern")
        walk.press("Continue")
        // The step's second page: "Download better maps?", then either answer.
        let standardMaps = walk.button("onboarding.maps.standard")
        try walk.audit("Maps choice")
        walk.activate(standardMaps)
        hearHeading(of: .permissions, walk)
        try walk.audit("Permissions")
        walk.press("Start Fernlet")
        // Home is the World map; its status plate (which opens Today) is the first control it hands over.
        walk.button("world.statusPlate", timeout: 10)
    }

    /// An onboarding step is showing and its heading reads as VoiceOver hears it: the step's
    /// container is in the tree, and the heading speaks the step's words (`OnboardingUIStep`).
    @MainActor
    private func hearHeading(of step: OnboardingUIStep, _ walk: VoiceOverWalk,
                             file: StaticString = #file, line: UInt = #line) {
        walk.element(step.screenIdentifier, file: file, line: line)
        let heading = step.heading(in: walk.app)
        guard !heading.waitForExistence(timeout: 4) else { return }
        let shown = walk.app.staticTexts[OnboardingUIStep.headingIdentifier].firstMatch
        XCTFail("[Onboarding] step \(step.rawValue + 1)'s heading reads '\(shown.exists ? shown.label : "nothing")', "
                + "not '\(step.headingLabel)'", file: file, line: line)
    }

    // MARK: - Fundamentals: changing a setting

    /// Settings from the item bar, Appearance, a choice, and back out to the map.
    @MainActor
    func testChangeASettingWithVoiceOverOnly() throws {
        let app = UXTestApp.launch()
        let walk = VoiceOverWalk(app, task: "Change a setting", in: self)

        walk.openSettingsPanel()
        try walk.audit("Settings")
        walk.press("settings.row.appearance")
        let dark = walk.button("Dark")
        try walk.audit("Appearance")
        walk.activate(dark)
        XCTAssertTrue(dark.wait(for: \.isSelected, toEqual: true, timeout: 4),
                      "the chosen appearance does not read as selected")
        // Back to System so the walk leaves the simulator as it found it.
        let system = walk.button("System")
        walk.activate(system)
        XCTAssertTrue(system.wait(for: \.isSelected, toEqual: true, timeout: 4))
        // Close lives on the hub's plate; the pushed page's back button returns to it.
        walk.backToSettingsHub()
        walk.closeSettings()
        XCTAssertTrue(app.buttons["settings.row.appearance"].firstMatch.waitForNonExistence(timeout: 6),
                      "Settings did not close")
        walk.button("world.item.settings", timeout: 6)
    }

    // MARK: - Fundamentals: finding help

    /// Searching Settings for help lands on Safety & reporting: crisis lines and the developer.
    @MainActor
    func testFindHelpWithVoiceOverOnly() throws {
        let app = UXTestApp.launch()
        let walk = VoiceOverWalk(app, task: "Find help", in: self)

        walk.openSettingsPanel()
        // The Settings panel's framed search field (`settings.search`), which carries the search-field
        // trait; under the classic look the system search drawer.
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 6), "Settings has no search field")
        walk.assertFieldSpeaksWords(search, describe: "settings search")
        walk.type("help", into: search)
        walk.activate(walk.button(labelStartingWith: "Safety & reporting"))
        let contact = walk.element("safety.contactEmail")
        walk.assertSpeaksWords(contact, describe: "developer contact link")
        XCTAssertTrue(contact.label.hasPrefix("Email the developer"), "the contact link reads '\(contact.label)'")
        try walk.audit("Safety & reporting")
    }
}
