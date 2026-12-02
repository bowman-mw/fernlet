import Foundation
import Testing
@testable import Fernlet

/// The Log period sheet's tick boxes (owner, 2026-12-02: "they should be checkboxes instead of
/// toggles"): the row stays a full touch target around the small box, every on/off row on the sheet
/// wears the tick-box style, and the style keeps a system switch standing in for the row, so VoiceOver
/// and the UI tests (`app.switches["Cramps"]`) still find a switch with a value of "1" or "0".
///
/// The last two are source pins: a style swapped back to the framed switch, or a row that lost its
/// stand-in, compiles and looks plausible, so only a scan sees it.
@MainActor
struct LogPeriodTickBoxTests {

    /// The whole row is the control: at least 44 pt, with the box centred in it.
    @Test func aTickBoxRowIsAFullTouchTarget() {
        #expect(CareTickToggleStyle.rowHeight >= 44)
        #expect(CareTickBox.side < CareTickToggleStyle.rowHeight)
        #expect(CareTickToggleStyle.air * 2 + CareTickBox.side == CareTickToggleStyle.rowHeight)
        #expect(CareTickToggleStyle.air > 0)
    }

    /// The sheet states one toggle style, the tick box, in the one helper every on/off row goes through.
    @Test func theSheetsOnOffRowsWearTheTickBoxStyle() throws {
        let sheet = try RepoRoot.source("App/Fernlet/LogPeriodSheet.swift")
        #expect(sheet.contains(".toggleStyle(CareTickToggleStyle())"))
        #expect(sheet.components(separatedBy: ".toggleStyle(").count == 2, "the sheet states a second toggle style")
        #expect(!sheet.contains("FernletFramedToggleStyle"), "a row went back to the framed switch")
        #expect(sheet.contains("periodToggle(\"First day of cycle\", isOn: $isCycleStart)"))
        #expect(sheet.contains("periodToggle(\"Intermenstrual bleeding\", isOn: $hasIntermenstrualBleeding)"))
        #expect(sheet.contains("periodToggle(verbatim: symptom.displayName, isOn: Binding("))
    }

    /// The tick-box row draws the framed square for the toggle's state, and hands VoiceOver the system
    /// switch over the same binding and label.
    @Test func theTickBoxRowStaysASwitchForVoiceOver() throws {
        let chrome = try RepoRoot.source("App/Fernlet/World/Private/LogSheetsChrome.swift")
        let start = try #require(chrome.range(of: "private struct CareTickToggleRow: View {"))
        let rest = chrome[start.lowerBound...]
        let end = try #require(rest.range(of: "\n}\n"))
        let row = String(rest[..<end.lowerBound])
        #expect(row.contains("CareTickBox(isDone: configuration.isOn)"))
        #expect(row.contains("Button { configuration.isOn.toggle() } label: {"))
        #expect(row.contains(".frame(minHeight: CareTickToggleStyle.rowHeight)"))
        #expect(row.contains(".contentShape(Rectangle())"))
        #expect(row.contains(".accessibilityRepresentation {"))
        #expect(row.contains("Toggle(isOn: configuration.$isOn) { configuration.label }"))
        #expect(row.contains(".toggleStyle(.switch)"))
    }
}
