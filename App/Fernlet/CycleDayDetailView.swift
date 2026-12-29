import FernletLook
import HealthKit
import SwiftUI
import FernletDomainModel
import PrivateHealthStore
import FernletUI

/// Read-only detail screen for one day on the merged Cycle calendar (period-data design 2026-09-30,
/// §9.2): the period half — "Your entry" (Fernlet's own sealed records for the day: the clinical
/// fields, the note and the symptoms), "From Apple Health · Fernlet" (Fernlet's copies with no record
/// here, with "Keep in Fernlet" and "Delete from Apple Health" when that is all the day holds), and
/// "From Apple Health · <source>" for other apps' samples, read-only — and the intimacy half (that
/// day's events and sealed notes), each half rendered only when its own derived gate allows.
///
/// Pushed from ``CycleTrackerView``'s calendar. Every mutation is a plain callback, so the parent
/// owns it: Edit re-opens ``LogPeriodSheet`` on the day's newest record (or "Log this day" on a day
/// with no record), Delete routes through `PeriodTrackerStore.deleteDay`, and the two Health-only
/// actions through `keepHealthOnlyDay` / `deleteHealthOnlyCopies`. The intimacy half lists the day's
/// decrypted `IntimacyLog`s, which the parent already read through the gated `IntimacyLogStore`
/// funnel, plus a count row for events that exist only as HealthKit samples. The parent passes
/// `showsIntimacyHalf: false` with empty data while intimacy is hidden, so nothing about the hidden
/// half renders here — and the same for the period half.
struct CycleDayDetailView: View {
    /// The period entry for this day (synthesized empty when nothing was logged).
    var entry: CycleDayEntry
    /// Whether the period half (entry, Apple Health rows, Edit/Delete) renders at all.
    var showsPeriodHalf: Bool = true
    /// Whether the intimacy half renders at all.
    var showsIntimacyHalf: Bool = false
    /// The day's decrypted intimacy logs, in event order. Empty while intimacy is hidden.
    var intimacyLogs: [IntimacyLog] = []
    /// The day's merged intimacy event count (sealed logs max-merged with HealthKit) — can exceed
    /// `intimacyLogs.count` when events were logged in Apple Health only.
    var intimacyEventCount: Int = 0
    var onEdit: () -> Void = { }
    var onDelete: () -> Void = { }
    /// "Keep in Fernlet" on a Health-only Fernlet day (§7.3).
    var onKeepInFernlet: () -> Void = { }
    /// "Delete from Apple Health" on a Health-only Fernlet day, after its confirmation (§7.3).
    var onDeleteFromHealth: () -> Void = { }
    /// The pending destructive action, held until the user confirms it — never on one tap.
    @State private var pendingDelete: DestructiveConfirmation?

    /// Whether this day holds a cycle entry saved in Fernlet. A day with none gets "Log this day" and
    /// no Delete; Apple Health's samples alone are not a Fernlet entry (§9.2).
    private var hasCycleLog: Bool { !entry.records.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Both halves go through `Text(verbatim:)`: each is already resolved. `Date.formatted`
                // localizes itself, and the phase is the app-target ``CyclePhase/displayName`` fork
                // (Spanish round, 2026-10-20) — the sealed `title` is `rawValue.capitalized`, a
                // storage token wearing paint, and read "Follicular" in every language.
                // World (b2-cycle-day): the plate reads "Cycle day", so the date is the page's own
                // big title here rather than a ScreenHeader (whose title defers to the plate).
                PrivateDayTitle(
                    title: Text(verbatim: entry.date.formatted(.dateTime.month(.wide).day())),
                    subtitle: Text(verbatim: showsPeriodHalf
                                   ? entry.phase.displayName
                                   : entry.date.formatted(.dateTime.weekday(.wide)))
                )

                if showsPeriodHalf {
                    periodHalf
                }

                if showsIntimacyHalf {
                    intimacyCard
                }

                if showsPeriodHalf {
                    HStack(spacing: 12) { periodActions }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .fernletPageBackground()
        .fernletPushedPage(plateTitle)
        .destructiveConfirmation($pendingDelete)
    }

    /// The plate's title: "Cycle day", or "Intimacy" when only that half shows.
    private var plateTitle: LocalizedStringResource {
        guard showsPeriodHalf || !showsIntimacyHalf else { return LocalizedStringResource("Intimacy") }
        return LocalizedStringResource("cycle.day.plateTitle", defaultValue: "Cycle day",
                                       comment: "World: the title on the plate over a day of the Cycle calendar (its date is the page's own heading)")
    }

    // MARK: - Period half

    /// Your entry, then Fernlet's Apple Health copies, then other apps' samples by source.
    @ViewBuilder
    private var periodHalf: some View {
        yourEntryCard
        if !entry.fernletHealthSamples.isEmpty {
            fernletHealthCard
        }
        ForEach(otherSourceGroups, id: \.name) { group in
            healthSourceCard(title: Text("From Apple Health · \(group.name)"), samples: group.samples)
        }
    }

    /// "Your entry": every record Fernlet holds for the day (newest first).
    private var yourEntryCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your entry")
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(Color.bark)
                    .accessibilityAddTraits(.isHeader)
                if entry.records.isEmpty {
                    EmptyState(text: "Nothing saved in Fernlet for this day.")
                } else {
                    ForEach(Array(entry.records.enumerated()), id: \.element.id) { index, record in
                        recordRows(record)
                        if index < entry.records.count - 1 { FernletRowDivider() }
                    }
                }
            }
        }
    }

    /// One record's clinical fields, note and symptoms.
    @ViewBuilder
    private func recordRows(_ record: CycleRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(clinicalLines(record.clinical).enumerated()), id: \.offset) { _, line in
                line
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let note = record.narrative?.note {
                Text(note)
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.bark)
                    .fernletWrappingText()
            }
            if let narrative = record.narrative, !narrative.symptomFlags.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(narrative.symptomFlags) { symptom in
                        // World (b2-cycle-day): each symptom as a framed tag ("Cramps · 6").
                        FernletTag(text: Text(symptomLabel(symptom, scales: narrative.customSymptomScales)),
                                   fill: WorldPalette.gameCream)
                    }
                }
            }
        }
    }

    /// The rows a clinical block draws, one whole sentence each (nothing for an unknown or empty block).
    private func clinicalLines(_ clinical: CycleClinicalFields?) -> [Text] {
        guard let clinical else { return [] }
        var lines: [Text] = []
        if let flow = clinical.flowLevel { lines.append(Text("Flow: \(flow.displayName)")) }
        if clinical.isCycleStart { lines.append(Text("First day of cycle")) }
        if clinical.hasIntermenstrualBleeding { lines.append(Text("Intermenstrual bleeding")) }
        if let mucus = clinical.cervicalMucusQuality { lines.append(Text("Cervical mucus: \(mucus.displayName)")) }
        if let result = clinical.ovulationTestResult { lines.append(Text("Ovulation test: \(result.displayName)")) }
        if let fahrenheit = clinical.basalBodyTemperatureFahrenheit {
            lines.append(temperatureLine(fahrenheit: fahrenheit))
        }
        return lines
    }

    /// "From Apple Health · Fernlet": Fernlet's copies with no record here. When they are all the day
    /// holds, the two §7.3 actions follow.
    private var fernletHealthCard: some View {
        healthSourceCard(title: Text("From Apple Health · Fernlet"), samples: entry.fernletHealthSamples) {
            if entry.isHealthOnlyFernletDay {
                VStack(alignment: .leading, spacing: 4) {
                    Button("Keep in Fernlet", action: onKeepInFernlet)
                        .font(.fernlet(.label))
                        .foregroundStyle(Color.moss)
                        .fernletTapTarget()
                        .accessibilityIdentifier("cycle.day.keepInFernlet")
                    Button("Delete from Apple Health", role: .destructive) {
                        pendingDelete = DestructiveConfirmation(
                            title: "Delete Fernlet's copy from Apple Health?",
                            message: "This removes Fernlet's copy of this day from Apple Health on all your devices.",
                            confirmLabel: "Delete",
                            auditEvent: "cycle.healthOnlyDayDeleteConfirmed",
                            perform: { onDeleteFromHealth() }
                        )
                    }
                    .font(.fernlet(.label))
                    .fernletTapTarget()
                    .accessibilityIdentifier("cycle.day.deleteFromHealth")
                }
            }
        }
    }

    /// Other apps' samples, grouped by the source that wrote them.
    private var otherSourceGroups: [(name: String, samples: [HKSample])] {
        let grouped = Dictionary(grouping: entry.otherHealthSamples) { $0.sourceRevision.source.name }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }

    /// One read-only card of Apple Health samples under `title`, with an optional footer.
    private func healthSourceCard<Footer: View>(
        title: Text,
        samples: [HKSample],
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) -> some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                title
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(Color.bark)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                    sampleLabel(for: sample)
                        .font(.fernlet(.body))
                        .foregroundStyle(Color.bark)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                footer()
            }
        }
    }

    /// Edit / Log this day, and Delete when the day holds a Fernlet entry.
    @ViewBuilder
    private var periodActions: some View {
        // World (b2-cycle-day): Edit is a framed secondary with the pixel pen; Delete the framed rust
        // button beside it. Both fill half the row and stay at least 44 pt tall (review T2-18).
        Button(action: onEdit) {
            HStack(spacing: 8) {
                WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
                    .accessibilityHidden(true)
                Text(hasCycleLog ? "Edit" : "Log this day")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .fernletTapTarget()
        if hasCycleLog {
            Button(role: .destructive) {
                pendingDelete = DestructiveConfirmation(
                    title: "Delete this day's cycle log?",
                    message: "This removes the entries Fernlet saved for \(entry.date.formatted(.dateTime.month(.wide).day())) and Fernlet's copies of them in Apple Health. Entries from other apps stay in Apple Health. It can't be undone.",
                    confirmLabel: "Delete",
                    auditEvent: "cycle.dayDeleteConfirmed",
                    perform: { onDelete() }
                )
            } label: {
                Text("Delete")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.destructive))
        }
    }

    // MARK: - Intimacy half

    /// The day's intimacy events and sealed notes. Health-only events (a sexual-activity sample
    /// with no local note) surface as a count row so a marked calendar day never opens to a blank
    /// card.
    private var intimacyCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Intimacy")
                    .font(FernletFramedFont.cardTitle)
                    .foregroundStyle(Color.bark)
                if intimacyLogs.isEmpty && intimacyEventCount == 0 {
                    EmptyState(text: "No intimacy events for this day.")
                } else {
                    ForEach(Array(intimacyLogs.enumerated()), id: \.element.id) { index, log in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(log.eventDate.formatted(.dateTime.hour().minute()))
                                .font(.fernlet(.labelSmall))
                                .foregroundStyle(Color.slate)
                            if !log.note.isEmpty {
                                Text(log.note)
                                    .font(.fernlet(.body))
                                    .foregroundStyle(Color.bark)
                                    .fernletWrappingText()
                            }
                            if log.healthKitExternalUUID != nil {
                                Label("Saved to Apple Health", systemImage: "heart.text.square")
                                    .font(.fernlet(.labelSmall))
                                    .foregroundStyle(Color.moss)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // One utterance per event instead of three (review T2-18): the time, the
                        // note, and the "Saved to Apple Health" footnote are one row's worth of
                        // meaning, and swiping through them separately made a two-event day a
                        // six-stop journey. No `.accessibilityLabel` on top — the combined
                        // fragments already say everything the row draws, and a label would
                        // silently replace them.
                        .accessibilityElement(children: .combine)
                        if index < intimacyLogs.count - 1 || intimacyEventCount > intimacyLogs.count {
                            FernletRowDivider()
                        }
                    }
                    if intimacyEventCount > intimacyLogs.count {
                        let healthOnly = intimacyEventCount - intimacyLogs.count
                        // Automatic grammar agreement, not a count == 1 branch between two English
                        // sentences (which offered a translator two forms for a language with more).
                        Label {
                            Text("^[\(healthOnly) event](inflect: true) logged in Apple Health",
                                 comment: "Cycle day detail: intimacy events Apple Health holds for the day with no note in Fernlet, e.g. '2 events logged in Apple Health'")
                        } icon: {
                            Image(systemName: "heart.text.square")
                        }
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.moss)
                    }
                }
            }
        }
    }

    // MARK: - Sample labels

    /// A symptom chip: the app-target ``PeriodSymptom/displayName`` fork, with the 1–10 intensity the
    /// user gave it as a whole phrase a translator can reorder. `scales` is keyed by the FROZEN raw
    /// value (the sealed record's custom-scale keys), never by the drawn name.
    private func symptomLabel(_ symptom: PeriodSymptom, scales: [String: Int]) -> String {
        guard let rating = scales[symptom.rawValue] else { return symptom.displayName }
        return String(localized: "cycle.symptom.withIntensity", defaultValue: "\(symptom.displayName) · \(rating)",
                      comment: "Cycle day detail: a symptom chip with the 1–10 intensity the user gave it, e.g. 'Cramps · 6'")
    }

    /// The drawn and spoken row for one HealthKit cycle sample.
    ///
    /// Returns `Text`, not `String`: a `String` reaches SwiftUI through the non-localizing
    /// `StringProtocol` initializer, so every row on this screen rendered English forever even in a
    /// translated build (localization wall). Each branch is one whole sentence with the runtime
    /// value interpolated, so a translator gets a complete format string per row instead of clauses
    /// glued together in English word order.
    private func sampleLabel(for sample: HKSample) -> Text {
        let kind = CycleSampleKind(identifier: sample.sampleType.identifier)
        guard let category = sample as? HKCategorySample else {
            // Basal temperature is the one quantity sample this screen shows. Anything else —
            // including a basal identifier on a class that cannot carry a temperature — is
            // malformed input, not a reason to trap.
            if let quantity = sample as? HKQuantitySample, case .basalBodyTemperature = kind {
                return basalTemperatureLabel(quantity)
            }
            return Text("Other cycle sample")
        }
        switch kind {
        case .menstrualFlow:
            // THIS sample's own level (the app-target `displayName` fork), not the day's derived one:
            // the rows list every sample, including other apps' and ones a record outranks.
            return Text("Flow: \(CycleHealthSamples.flowLevel(of: category).displayName)")
        case .cervicalMucus:
            return Text("Cervical mucus: \(mucusDisplayName(category.value))")
        case .ovulationTest:
            return Text("Ovulation test: \(ovulationDisplayName(category.value))")
        case .intermenstrualBleeding:
            return Text("Intermenstrual bleeding")
        case .basalBodyTemperature, .other:
            return Text("Other cycle sample")
        }
    }

    /// The basal-temperature row, in the unit this device's region actually reads.
    ///
    /// Localization Phase 0 shipped metric body entry and this one row stayed hardcoded to
    /// Fahrenheit, so a metric user's own basal chart came back in a scale they do not use, on
    /// numbers whose entire value is small day-to-day movement. The first fix reached for
    /// ``BodyMeasurementEntry/usesImperial`` — the WEIGHT and HEIGHT preference — while the log
    /// sheet's picker asked a different question of the same locale, and the two disagreed about
    /// `.uk`: the picker offered Fahrenheit and this row answered in Celsius. It now resolves
    /// ``PeriodTemperatureUnit/regionDefault``, the single derivation `LogPeriodSheet` seeds its
    /// picker from, so the unit a reading is entered in is the unit it is read back in, and a
    /// Region change in iOS Settings moves both without a relaunch.
    ///
    /// The degree symbol sits inside each format string rather than being appended, because where
    /// the unit goes relative to the number is a translator's decision.
    ///
    /// - Note: what the user actually SELECTED in that picker is `@State` on the sheet and is
    ///   persisted nowhere, so a reading a US user deliberately typed in °C still reads back in
    ///   °F. Honouring it needs a durable preference, which is a separate change.
    private func basalTemperatureLabel(_ quantity: HKQuantitySample) -> Text {
        // R5: the caller's precondition, restated at the entry point it protects.
        // `doubleValue(for:)` raises an uncatchable Objective-C exception when the quantity is not
        // a temperature, so a non-basal quantity arriving here would take the app down rather than
        // render one odd row.
        guard case .basalBodyTemperature = CycleSampleKind(identifier: quantity.quantityType.identifier) else {
            return Text("Other cycle sample")
        }
        return temperatureLine(fahrenheit: quantity.quantity.doubleValue(for: .degreeFahrenheit()))
    }

    /// The basal-temperature row for a Fahrenheit reading, in the unit this device's region reads
    /// (``PeriodTemperatureUnit/regionDefault``) — the one rendering for a record's reading and an
    /// Apple Health sample's.
    private func temperatureLine(fahrenheit: Double) -> Text {
        let unit = PeriodTemperatureUnit.regionDefault
        let value = unit == .fahrenheit ? fahrenheit : (fahrenheit - 32) * 5 / 9
        let reading = value.formatted(.number.precision(.fractionLength(1)))
        return unit == .fahrenheit
            ? Text("Basal body temperature: \(reading) °F")
            : Text("Basal body temperature: \(reading) °C")
    }

    /// The localized cervical-mucus word for HealthKit's raw category value.
    ///
    /// The `Int` is the frozen token (HealthKit's own storage value, matched never shown); this is
    /// the display half. Both halves of the mapping now come from ONE place each. Which case a raw
    /// value is, is decided by ``CervicalMucusQuality/hkValue`` — the sealed store's own token
    /// table, the same one `CycleDayEntry.cervicalMucusQuality` matches on — and the word by the
    /// app-target ``CervicalMucusQuality/displayName`` fork the log sheet's picker also renders.
    /// The `HKCategoryValueCervicalMucusQuality` switch this replaces was a second, independent
    /// copy of both, and it had already drifted: it said "Egg white" while the picker said
    /// "Egg White".
    ///
    /// Matched per SAMPLE rather than through `CycleDayEntry.cervicalMucusQuality`, which reports
    /// only the day's FIRST mucus sample — this screen lists every one, including other apps'.
    /// A value no case claims (a quality HealthKit gained after this build) reads "Unknown" rather
    /// than a number.
    private func mucusDisplayName(_ value: Int) -> String {
        guard let quality = CervicalMucusQuality.allCases.first(where: { $0.hkValue == value }) else {
            return unknownSampleValueName
        }
        return quality.displayName
    }

    /// The localized ovulation-test word for HealthKit's raw category value. Token source, display
    /// source, per-sample matching and unknown handling exactly as in ``mucusDisplayName(_:)``.
    private func ovulationDisplayName(_ value: Int) -> String {
        guard let result = OvulationTestResult.allCases.first(where: { $0.hkValue == value }) else {
            return unknownSampleValueName
        }
        return result.displayName
    }

    /// The shared fallback word for a sample value neither display fork recognises.
    private var unknownSampleValueName: String {
        String(localized: "cycle.sample.unknownValue", defaultValue: "Unknown",
               comment: "Shown in place of a cycle sample's value when the recorded value is one Fernlet has no wording for.")
    }
}

/// App-target display fork over the raw HealthKit sample identifiers ``CycleDayDetailView`` renders
/// (review T2-18).
///
/// The identifier — `HKCategoryTypeIdentifierMenstrualFlow` and its siblings — is a **frozen
/// token**: Apple owns its spelling, it is what a sample lookup matches on, and it neither
/// localizes nor changes. The bug was that it doubled as *display copy*. The old `label(for:)` had
/// two `default` branches that returned `sampleType.identifier` verbatim, so any sample this screen
/// does not map was drawn — and, once VoiceOver reached a screen that carried no accessibility
/// modifiers at all, **spoken aloud** — as "HKCategoryTypeIdentifierSleepAnalysis".
///
/// This enum is the fork. ``init(identifier:)`` matches the token and nothing else; the view's
/// `sampleLabel(for:)` switches on the resulting *case* to build localized copy, with ``other`` as
/// the deliberate catch-all the unmapped identifiers now land in. Switching on a case rather than
/// on the raw string at the call site is the shape batch A4 used for `PeriodFlowLevel`: a kind
/// added here without copy is a compiler error, not a silently raw row.
private enum CycleSampleKind {
    /// `HKCategoryTypeIdentifierMenstrualFlow`.
    case menstrualFlow
    /// `HKCategoryTypeIdentifierCervicalMucusQuality`.
    case cervicalMucus
    /// `HKCategoryTypeIdentifierOvulationTestResult`.
    case ovulationTest
    /// `HKCategoryTypeIdentifierIntermenstrualBleeding`.
    case intermenstrualBleeding
    /// `HKQuantityTypeIdentifierBasalBodyTemperature` — the one quantity type this screen shows.
    case basalBodyTemperature
    /// Every identifier this screen has no copy for. Its label is generic on purpose: someone
    /// reading their own cycle day learns nothing from Apple's type name, and hearing it read out
    /// character by character is worse than learning nothing.
    case other

    /// Resolves a frozen HealthKit type identifier to a typed case.
    ///
    /// Matching only — the identifier is compared here and never escapes into anything a user
    /// reads or hears.
    init(identifier: String) {
        switch identifier {
        case HKCategoryTypeIdentifier.menstrualFlow.rawValue: self = .menstrualFlow
        case HKCategoryTypeIdentifier.cervicalMucusQuality.rawValue: self = .cervicalMucus
        case HKCategoryTypeIdentifier.ovulationTestResult.rawValue: self = .ovulationTest
        case HKCategoryTypeIdentifier.intermenstrualBleeding.rawValue: self = .intermenstrualBleeding
        case HKQuantityTypeIdentifier.basalBodyTemperature.rawValue: self = .basalBodyTemperature
        default: self = .other
        }
    }
}
