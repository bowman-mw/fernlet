import Foundation
import Testing
@testable import Fernlet

/// The short Settings explanations the owner approved on 2026-12-19: each stands in the sources right beside
/// its whole text, is shorter than it, and never takes the place of a warning. A line edited on its own, or a
/// short line left without its More, turns this red.
@MainActor
struct SettingsShortLinesTests {

    /// Every approved short line whose whole text is the next literal after it, by file under `App/Fernlet`.
    private static let approved: [String: [String]] = [
        "World/Customize/AppColorsPage.swift": [
            "Choose separate backgrounds for light and dark mode.",
            "Text colours adjust by themselves, so every label stays readable.",
        ],
        "SettingsSheet.swift": [
            "Feeling unwell? Mark “I'm unwell today” on the Today card, on Home.",
            "One gentle nudge a day. Change or turn it off any time.",
            "Now and then Home brings back a good thing from before. Never more than two a day.",
            "Compares Apple Health readings with your own usual range. Estimated and stored on this device only.",
            "Edit or remove the notes Fernlet keeps from journals.",
            "Fernlet protects your data with its own passcode, separate from your device passcode.",
        ],
        "World/Settings/HomeMapSettingsView.swift": [
            "The paths and roads you use most.",
        ],
        "World/Settings/HomeMapCarSection.swift": [
            "Starts the map when you drive.",
        ],
        "CoreMemoryControlsView.swift": [
            "Patterns are what Fernlet works out from your days.",
        ],
        "NearbyCheckView.swift": [
            "What Fernlet's nearby radios are doing on this phone.",
            "While a hangout is held, Home shows no rings for new people.",
            "This is what Fernlet decided the last time the rings could run.",
            "Open this page on both phones: each should list the other within a minute.",
            "Check Local Network and Nearby Interaction in the Settings app, under Fernlet.",
            "These counts cover the rings', recipe and workout radios together and name nobody.",
            "Read this list down on both phones. The first step that is 0 where the one above it is not is the step that's missing.",
            "A wait usually means Wi-Fi is off or Local Network isn't allowed.",
        ],
        "PrivacyDataSettingsView.swift": [
            #"Fernlet remembers the food searches you've corrected on this device (\(rememberedSearchCorrections))."#,
            "Locks your meal, recipe and progress photos to a key that never leaves this device.",
        ],
        "SharingSettingsView.swift": [
            "Copy a training summary for an AI assistant, then paste its plan into Fernlet.",
        ],
        "AIAuditLogView.swift": [
            "Fernlet records metadata only, never your words, your entries, or the model's reply.",
            "This log stays on this device and is never synced to iCloud.",
        ],
        "PeriodSensitiveSettingsView.swift": [
            "When on, gentle cycle-phase trends can soften your daily score.",
        ],
        "SafetyReportingView.swift": [
            "In a friend's shop, tap the ••• on any item and choose “Report item.”",
            "A household's name can be reported from the household page, and a recipe, product or food from its own page.",
            "In Friends & Blocks, swipe a person or open their card to Report or Block them.",
            "If you live together in a household, that holds there too: what they put in stops showing on your devices, and nothing new from you reaches them.",
            "During a hangout, touch and hold a message someone sent and choose “Report…”.",
            "A photo a friend shared is deleted from your phone with the trash button in the photo viewer, and the whole batch can be discarded at the end of a hangout.",
            "Reports are handled on your device — there is no server that sees your data.",
        ],
    ]

    /// The first string literal in `source`, one line or a `"""` block, as it is written in the file.
    private static func firstLiteral(in source: Substring) -> String? {
        guard let open = source.firstIndex(of: "\"") else { return nil }
        let rest = source[open...]
        if rest.hasPrefix("\"\"\"") {
            let text = rest.dropFirst(3)
            return text.range(of: "\"\"\"").map { String(text[..<$0.lowerBound]) }
        }
        var text = ""
        var escaped = false
        for character in rest.dropFirst() {
            if character == "\"", !escaped { return text }
            escaped = character == "\\" && !escaped
            text.append(character)
        }
        return nil
    }

    @Test func everyShortLineStandsBesideItsLongerWholeText() throws {
        #expect(Self.approved.values.map(\.count).reduce(0, +) == 32)
        for (file, lines) in Self.approved {
            let source = try RepoRoot.source("App/Fernlet/\(file)")
            for short in lines {
                let place = try #require(source.range(of: "short: \"\(short)\"") ?? source.range(of: "shortHousehold: \"\(short)\""),
                                         "\(file) lost the approved line: \(short)")
                let full = try #require(Self.firstLiteral(in: source[place.upperBound...]), "no whole text after: \(short)")
                #expect(full.count > short.count, "More would show no more than: \(short)")
            }
        }
    }

    /// Safety & reporting shows each paragraph's first sentence word for word.
    @Test func safetyAndReportingOpensEachParagraphOnItsOwnFirstSentence() throws {
        let file = "SafetyReportingView.swift"
        let source = try RepoRoot.source("App/Fernlet/\(file)")
        for short in try #require(Self.approved[file]) {
            let place = try #require(source.range(of: "\"\(short)\""))
            let full = try #require(Self.firstLiteral(in: source[place.upperBound...]))
            #expect(full.hasPrefix(short), "not the paragraph's own first sentence: \(short)")
        }
    }

    /// The two lines kept in the catalog under a key of their own.
    @Test func theKeyedShortLinesAreShorterThanTheirWholeText() throws {
        let duo = try RepoRoot.source("App/Fernlet/World/Duo/DuoBarSettingsSection.swift")
        #expect(duo.contains("SettingsMoreText(short: Text(Self.shortExplanation), full: Text(Self.explanation)"))
        #expect(String(localized: DuoBarSettingsSection.shortExplanation).count < String(localized: DuoBarSettingsSection.explanation).count)
        let homes = try RepoRoot.source("App/Fernlet/World/Settings/HomesAndHotelsSection.swift")
        #expect(homes.contains("short: Text(WorldHomeSettingsCopy.shortFootnote), full: Text(WorldHomeSettingsCopy.footnote)"))
        #expect(String(localized: WorldHomeSettingsCopy.shortFootnote).count < String(localized: WorldHomeSettingsCopy.footnote).count)
    }

    /// The nutrition card's two lines share one whole text, worded with and without calories.
    @Test func theNutritionLinesOpenTheirWholeText() throws {
        let card = try RepoRoot.source("App/Fernlet/NutritionTargetsEditor.swift")
        #expect(card.contains("short: \"Clear a field to let Fernlet set it again.\", full: derivationText"))
        #expect(card.contains("short: \"These come from your goal and profile. Type a number to set your own.\", full: derivationText"))
        #expect(card.components(separatedBy: "Clear a field to let Fernlet set it from your goal and profile again.\"").count == 3)
        #expect(card.components(separatedBy: "\"These come from your goal, profile, activity and eating pattern.").count == 3)
    }

    /// A warning, a consequence and an Off notice are drawn whole, never behind More.
    @Test func warningsAndOffNoticesStayWhole() throws {
        let period = try RepoRoot.source("App/Fernlet/PeriodSensitiveSettingsView.swift")
        #expect(period.contains("settingsFootnote(Text(\"Turning off Period tracking hides every cycle surface"))
        #expect(period.contains("settingsFootnote(Text(\"Cycle surfaces are hidden and Fernlet isn't reading your cycle data."))
        let card = try RepoRoot.source("App/Fernlet/NutritionTargetsEditor.swift")
        #expect(card.contains("Text(caution)"))
        let privacy = try RepoRoot.source("App/Fernlet/PrivacyDataSettingsView.swift")
        let warning = try #require(privacy.range(of: "copy of your device backup can't open them. Because the encrypted photo backup"))
        let opening = try #require(privacy.range(of: "\"\"\"", options: .backwards, range: privacy.startIndex..<warning.lowerBound))
        #expect(privacy[..<opening.lowerBound].hasSuffix("Text("), "the photo lock's warning is no longer drawn whole")
    }

    /// A tap on More must never flip the switch beside it, so the line is outside the switch's label.
    @Test func moreIsNotPartOfTheSwitchsLabel() throws {
        let rows = try RepoRoot.source("App/Fernlet/World/Settings/SettingsMoreRows.swift")
        let toggle = try #require(rows.range(of: "Toggle(isOn: isOn) {"))
        let end = try #require(rows.range(of: "\n            }\n", range: toggle.upperBound..<rows.endIndex))
        #expect(!rows[toggle.upperBound..<end.lowerBound].contains("SettingsMoreText"))
        #expect(rows[end.upperBound...].contains("SettingsMoreText(short: short, full: full"))
    }
}
