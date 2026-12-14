// IntimacyAgeEntryPointTests.swift
// FernletTests
//
// The 16+ intimacy gate at every place outside the feature itself. The pure age rules are in
// `AgeAssuranceTests`, the onboarding page in `OnboardingIntimacyChoiceTests`; these hold the rest:
// for every age answer that keeps the gate shut, nothing lists, draws, names, requests or watches
// intimacy — and two source walls keep the routes into the feature, and the calls that can open the
// gate, to the ones audited here.
//
// Filter at SUITE level (`-only-testing:FernletTests/IntimacyAgeEntryPointTests`).

import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletPersistence
import FernletFoundation
import FernletLock
import Foundation
import HealthKitGateway
import Testing
@testable import Fernlet

@MainActor
struct IntimacyAgeEntryPointTests {

    /// Every way the gate can be shut, with the visibility setting left on, as it is by default.
    private func closedStore(_ gate: ClosedIntimacyGate) -> FernletStore {
        let store = makeTestStore()
        store.settings.intimacyTrackingVisible = true
        store.lockState = .openedWithoutPasscode(scope: .privateHub)
        gate.apply(to: store)
        return store
    }

    private func openStore() -> FernletStore {
        let store = makeTestStore()
        store.settings.intimacyTrackingVisible = true
        store.lockState = .openedWithoutPasscode(scope: .privateHub)
        store.ageAssurance.applyDetermination(lowerBound: 16, upperBound: 17, provenance: .selfDeclared)
        return store
    }

    // MARK: - Settings search

    private static let intimacyTitles: Set<String> = ["Intimate logging access", "Intimacy tracking"]

    private func intimacyResults(_ store: FernletStore, languages: InputLanguages = .englishOnly) -> Set<String> {
        let words = ["intim", "intimacy", "intimate", "intimate logging", "sexual", "íntimo", "intimidad", "actividad sexual",
                     "age", "health", "private", "sensitive", "salud", "edad"]
        let titles = words.flatMap {
            SettingsSearchIndex.results(for: $0, languages: languages, met: store.settingsSearchRequirementsMet).map(\.title)
        }
        return Set(titles).intersection(Self.intimacyTitles)
    }

    /// Nothing that leads to the feature is listed while the gate is shut, in either language. The one
    /// row that may stay, for someone Apple never ruled on, is the one leading to the age check.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func settingsSearchListsNoIntimacyBelowTheLine(gate: ClosedIntimacyGate) {
        let store = closedStore(gate)
        let expected: Set<String> = gate.isBelow ? [] : ["Intimacy tracking"]
        for languages in [InputLanguages.englishOnly, InputLanguages([.spanish])] {
            #expect(intimacyResults(store, languages: languages) == expected, "\(gate.rawValue)")
        }
    }

    @Test func settingsSearchListsIntimacyWhileTheGateIsOpen() {
        #expect(intimacyResults(openStore()) == Self.intimacyTitles)
        // A caller that says nothing gets neither row: the parameter fails closed.
        let silent = SettingsSearchIndex.results(for: "intimacy").map(\.title)
        #expect(Set(silent).isDisjoint(with: Self.intimacyTitles))
    }

    /// Every entry that carries an intimacy word states a requirement, so a new row cannot join bare.
    @Test func everyIntimacyEntryInTheCatalogStatesARequirement() {
        let named = SettingsSearchIndex.entries.filter { entry in
            ([entry.title] + entry.keywords).joined(separator: " ").lowercased().contains("intim")
        }
        #expect(named.count >= 2)
        for entry in named {
            #expect(entry.requirement != nil, "\"\(entry.title)\" is listed for everyone")
        }
    }

    // MARK: - Quick log

    /// A layout saved while the gate was open, or synced from a device where it is, draws no Intimacy
    /// tile anywhere, the editor included, and keeps the stored choice.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func aStoredIntimacyTileIsDrawnNowhere(gate: ClosedIntimacyGate) {
        let store = closedStore(gate)
        store.setQuickLogItems([.intimacyTracking, .meal, .water, .move, .sleep, .journal])
        #expect(!store.visibleQuickLogItems.contains(.intimacyTracking))
        #expect(!store.editableQuickLogItems.contains(.intimacyTracking), "the editor drew it")
        #expect(store.editableQuickLogItems.count == 6)
        #expect(!FernletShortcut.selectableQuickLogItems(visibility: store.sensitiveSurfaceVisibility).contains(.intimacyTracking))
        #expect(store.settings.quickLogItems.contains(.intimacyTracking), "the gate rewrote the stored layout")
    }

    /// Someone old enough who merely hid the feature keeps their slot in the editor, as before.
    @Test func hidingByChoiceKeepsTheEditorsSlot() {
        let store = openStore()
        store.setQuickLogItems([.intimacyTracking, .meal, .water, .move, .sleep, .journal])
        store.settings.intimacyTrackingVisible = false
        #expect(store.editableQuickLogItems.contains(.intimacyTracking))
        #expect(!store.visibleQuickLogItems.contains(.intimacyTracking))
    }

    // MARK: - Apple Health

    /// No Health row, read, request or change observer for sexual activity while the gate is shut.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func healthNeverSeesIntimacyWhileTheGateIsShut(gate: ClosedIntimacyGate) {
        let store = closedStore(gate)
        #expect(!store.visibleHealthCapabilities.contains(.intimateLogging), "a Health row was offered")
        #expect(!store.allowedHealthCapabilities(from: Set(HealthCapability.allCases)).contains(.intimateLogging))
        #expect(!store.observableHealthCapabilities.contains(.intimateLogging), "a change observer was registered")
        #expect(store.observableHealthCapabilities.contains(.activityContext))
    }

    @Test func healthSeesIntimacyWhileTheGateIsOpen() {
        let store = openStore()
        #expect(store.visibleHealthCapabilities.contains(.intimateLogging))
        #expect(store.observableHealthCapabilities.contains(.intimateLogging))
    }

    // MARK: - Privacy & Data, the Private hub, Settings

    /// Privacy & Data names no found intimate-log backup, shows no row for one, and the Private tab has
    /// no intimacy half.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func backupsAndTheHubSayNothingWhileTheGateIsShut(gate: ClosedIntimacyGate) {
        let store = closedStore(gate)
        let found = SealedBackupPresence(payloads: Set(SealedBackupPayloadType.allCases))
        let named = PrivacyDataSettingsView.foundPayloadsToName(
            found, preferences: StoragePreferences(), isDecoy: false, intimacyAgeOpen: store.isIntimateLoggingAllowed
        )
        #expect(!named.contains(.intimacyLogs))
        #expect(named.contains(.journalNarratives), "the filter took more than intimacy")
        #expect(store.intimacyBackupRowState == .none)
        #expect(!store.isIntimacyTrackingVisible)
        store.settings.periodTrackingVisible = false
        #expect(!PrivateHubSection.visibleSections(visibility: store.sensitiveSurfaceVisibility).contains(.cycle))
    }

    @Test func aFoundIntimateBackupIsNamedWhileTheGateIsOpenAndNeverInADecoy() {
        let found = SealedBackupPresence(payloads: [.intimacyLogs])
        let open = PrivacyDataSettingsView.foundPayloadsToName(
            found, preferences: StoragePreferences(), isDecoy: false, intimacyAgeOpen: true)
        #expect(open == [.intimacyLogs])
        let decoy = PrivacyDataSettingsView.foundPayloadsToName(
            found, preferences: StoragePreferences(), isDecoy: true, intimacyAgeOpen: true)
        #expect(decoy.isEmpty)
    }

    /// The Settings notice may name the feature to someone Apple never ruled on, and to nobody Apple
    /// placed under the line; only the former may be offered the manual confirmation.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func onlyAnUnknownAgeIsToldTheFeatureExists(gate: ClosedIntimacyGate) {
        let store = closedStore(gate)
        #expect(store.mayNameIntimacyTracking == !gate.isBelow)
        let offersTheTap = store.showsIntimacySettingsCard && store.ageAssurance.mayOfferSelfAttestation(for: .intimacy)
        #expect(offersTheTap == !gate.isBelow)
        #expect(!store.isIntimateLoggingAllowed)
    }

    /// A person turning the visibility switch on, or another device syncing it on, opens nothing.
    @Test(arguments: ClosedIntimacyGate.allCases)
    func theVisibilitySwitchOpensNothing(gate: ClosedIntimacyGate) {
        let store = closedStore(gate)
        store.setIntimacyTrackingVisible(false)
        store.setIntimacyTrackingVisible(true)
        #expect(!store.isIntimacyTrackingVisible)
        #expect(!store.sensitiveSurfaceVisibility.intimacy)
    }

    // MARK: - The person's own age

    /// An age Apple Health gave this device closes the gate as a typed one does, whatever was typed.
    @Test func anAgeFromAppleHealthUnderSixteenClosesTheGate() {
        let store = openStore()
        #expect(store.isIntimateLoggingAllowed)
        // The import applies for this session whether or not a cache took it.
        _ = store.diary.recordHealthImportedBodyProfile(DeviceHealthBodyProfile(age: 15))
        #expect(!store.isIntimateLoggingAllowed)
        #expect(!store.mayNameIntimacyTracking)
        #expect(!store.showsIntimacySettingsCard)
    }

    @Test(arguments: [(5, true), (13, true), (15, true), (16, false), (30, false), (120, false)])
    func theLineIsSixteen(age: Int, under: Bool) {
        #expect(FernletStore.isUnderIntimacyAge(age) == under)
    }

    /// Settings draws no intimacy card at all while the person's own age is under 16.
    @Test func settingsDrawsTheIntimacyCardOnlyBehindTheTypedAge() throws {
        let page = try RepoRoot.source("App/Fernlet/PeriodSensitiveSettingsView.swift")
        #expect(page.contains("if store.showsIntimacySettingsCard { intimacyCard }"))
        #expect(page.components(separatedBy: "intimacyCard").count - 1 == 2, "the card is drawn somewhere else too")
    }

    /// The decrypt seam's closure reads the combined gate, not Apple's answer alone.
    @Test func theAdultVerificationClosureReadsTheCombinedGate() throws {
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("attachAdultVerification { [weak self] in self?.intimacyAgeGateIsOpen ?? false }"))
    }

    // MARK: - Source walls

    /// Code lines of the app target containing `needle`, as "File.swift: line".
    private func appLines(containing needle: String) throws -> [String] {
        let root = RepoRoot.url.appendingPathComponent("App/Fernlet")
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var scanned = 0
        var lines: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            scanned += 1
            for line in source.split(separator: "\n") {
                let code = line.trimmingCharacters(in: .whitespaces)
                if !code.hasPrefix("//"), code.contains(needle) { lines.append("\(url.lastPathComponent): \(code)") }
            }
        }
        #expect(scanned > 50, "app-target scan collapsed to \(scanned) files")
        return lines.sorted()
    }

    /// The Log intimacy sheet is opened only by the Cycle page's two buttons, both drawn behind
    /// `isIntimacyTrackingVisible` (and by the DEBUG-only UI-test hook).
    @Test func theLogIntimacySheetHasOnlyItsTwoGatedDoors() throws {
        let doors = try appLines(containing: "= .logIntimacy")
        #expect(doors.allSatisfy { $0.hasPrefix("CycleTrackerView.swift:") || $0.hasPrefix("UITestSupport.swift:") }, "\(doors)")
        let source = try RepoRoot.source("App/Fernlet/CycleTrackerView.swift")
        var remaining = source[...]
        var checked = 0
        while let door = remaining.range(of: "activeSheet = .logIntimacy"), checked < 10 {
            let before = source[..<door.lowerBound].suffix(420)
            #expect(before.contains("store.isIntimacyTrackingVisible {"), "a Log intimacy door lost its gate")
            remaining = source[door.upperBound...]
            checked += 1
        }
        #expect(checked == 2, "expected the menu item and the pill, found \(checked)")
    }

    /// The only calls that can move the age record: the request seam, the notice's confirmed tap, the
    /// wipe, the DEBUG seed and the Demo configuration's persona.
    @Test func onlyTheAuditedCallsMoveTheAgeRecord() throws {
        for needle in [".applyDetermination(", ".applyUndetermined(", ".selfAttest("] {
            let files = Set(try appLines(containing: needle).map { $0.prefix { $0 != ":" } })
            #expect(files.isSubset(of: [
                "AgeAssuranceRequest.swift", "AgeGateNotice.swift",
                "FernletStore+DemoSeed.swift", "FernletStore+ReviewDemoSeed.swift"
            ]), "\(needle) is called from \(files)")
        }
    }

    /// The sexual-activity type enters Health only through the one capability, never by another path.
    @Test func theAppTargetNamesNoSexualActivityTypeItself() throws {
        #expect(try appLines(containing: ".sexualActivity").isEmpty)
    }
}
