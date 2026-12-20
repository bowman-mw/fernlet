//
//  GuidedOutdoorCards.swift
//  Fernlet
//
//  What the guided runner shows about a run, walk or ride outdoors (watch plan step 6, A to C): "Going outside?" on the
//  Ready screen, with the location question under it; the distance so far while it records; and the distance and climb on
//  the finish screen. The store measures (`FernletStore+GuidedOutdoor.swift`); nothing here starts location by itself.
//

import SwiftUI
import UIKit
import FernletDomainModel
import FernletFoundation
import FernletUI

// MARK: - Before you start

/// An answer to "Going outside?". The raw values are frozen: they name the chips for tests.
nonisolated enum GuidedOutdoorPick: String, CaseIterable, Identifiable, Sendable {
    case inside, run, walk, ride

    var id: String { rawValue }

    /// What the run is started with; nil inside, as when the question isn't answered.
    var activity: GuidedOutdoorActivity? {
        switch self {
        case .inside: nil
        case .run: .run
        case .walk: .walk
        case .ride: .ride
        }
    }

    /// The chip's word.
    var label: LocalizedStringResource {
        switch self {
        case .inside:
            LocalizedStringResource("guidedOutdoor.pick.inside", defaultValue: "Inside",
                                    comment: "Guided workout start screen, 'Going outside?': not outdoors, so nothing is measured")
        case .run:
            LocalizedStringResource("guidedOutdoor.pick.run", defaultValue: "Run",
                                    comment: "Guided workout start screen, 'Going outside?': a run outdoors")
        case .walk:
            LocalizedStringResource("guidedOutdoor.pick.walk", defaultValue: "Walk",
                                    comment: "Guided workout start screen, 'Going outside?': a walk outdoors")
        case .ride:
            LocalizedStringResource("guidedOutdoor.pick.ride", defaultValue: "Ride",
                                    comment: "Guided workout start screen, 'Going outside?': a bike ride outdoors")
        }
    }
}

/// The line under "Going outside?", and which button goes with it.
nonisolated enum GuidedOutdoorNote: Equatable, Sendable {
    /// Location is on and the route will be kept.
    case measuresAndKeepsRoute
    /// Location is on, but "Save new routes" is off.
    case measuresOnly
    /// iOS hasn't asked yet: "Turn on location" does.
    case needsLocation
    /// Refused: only the Settings app can change it.
    case locationOff
    /// Only approximate location is allowed, which measures nothing; the Settings app can change it.
    case notPrecise

    /// The note for `pick`; nil when nothing outdoors is picked, or before iOS has said what it allows.
    ///
    /// In a decoy nothing asks for location, so an unasked permission reads as off; whether routes are kept there is
    /// not said differently, since that would give the decoy away.
    static func note(for pick: GuidedOutdoorPick?, permission: WorldLocationPermission, hasAnswer: Bool,
                     isPrecise: Bool, savesRoutes: Bool, isDecoy: Bool) -> GuidedOutdoorNote? {
        guard pick?.activity != nil, hasAnswer else { return nil }
        switch permission {
        case .notAsked: return isDecoy ? .locationOff : .needsLocation
        case .denied: return .locationOff
        case .whileUsing, .always:
            guard isPrecise else { return .notPrecise }
            return savesRoutes ? .measuresAndKeepsRoute : .measuresOnly
        }
    }

    /// The note's words.
    var text: LocalizedStringResource {
        switch self {
        case .measuresAndKeepsRoute:
            LocalizedStringResource("guidedOutdoor.note.measuresAndKeepsRoute",
                                    defaultValue: "Fernlet measures your distance and climb, and keeps your route on this iPhone.",
                                    comment: "Guided workout start screen, under 'Going outside?' once Run, Walk or Ride is picked")
        case .measuresOnly:
            LocalizedStringResource("guidedOutdoor.note.measuresOnly",
                                    defaultValue: "Fernlet measures your distance and climb. Your route isn't kept, because “Save new routes” is off.",
                                    comment: "Guided workout start screen, under 'Going outside?'. 'Save new routes' is the switch in Settings, Home map, and is named as it is there.")
        case .needsLocation:
            LocalizedStringResource("guidedOutdoor.note.needsLocation", defaultValue: "Fernlet needs your location to measure this.",
                                    comment: "Guided workout start screen, over the 'Turn on location' button")
        case .locationOff:
            LocalizedStringResource("guidedOutdoor.note.locationOff",
                                    defaultValue: "Location is off for Fernlet, so this workout won't have a distance.",
                                    comment: "Guided workout start screen, over the 'Open Settings' button, when the person refused location")
        case .notPrecise:
            LocalizedStringResource("guidedOutdoor.progress.notPrecise", defaultValue: "Precise location is off, so there's no distance.",
                                    comment: "Guided workout outdoors, when only approximate location is allowed")
        }
    }
}

/// "Going outside?" on the Ready screen, for cardio that isn't on a machine: Inside, Run, Walk or Ride. Nothing is picked
/// for the person and Start works without an answer; the same chip again clears it. Only a tap on "Turn on location"
/// asks iOS.
struct GuidedOutdoorQuestion: View {
    /// nil until answered.
    @Binding var pick: GuidedOutdoorPick?
    var store: FernletStore
    @Environment(\.openURL) private var openURL
    @Environment(\.fernletFramedLook) private var look

    private var note: GuidedOutdoorNote? {
        .note(for: pick, permission: store.worldLocation.permission, hasAnswer: store.worldLocation.hasAnswer,
              isPrecise: store.worldLocation.isPrecise, savesRoutes: WorldMapPreferences.saveNewRoutes(), isDecoy: store.duressSessionActive)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(LocalizedStringResource("guidedOutdoor.question", defaultValue: "Going outside?",
                                         comment: "Guided workout start screen, over the chips Inside, Run, Walk and Ride. Optional."))
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 8) {
                ForEach(GuidedOutdoorPick.allCases) { chip($0) }
            }
            if let note {
                Text(note.text)
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
                button(for: note)
            }
        }
        .modifier(GuidedFinishCardFrame())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workout.guided.outdoor")
    }

    private func chip(_ value: GuidedOutdoorPick) -> some View {
        Button {
            FernletFeedback.system.select(pick == value ? nil : value, in: &pick)
        } label: {
            Text(value.label)
        }
        .buttonStyle(ChipButtonStyle(selected: pick == value))
        .accessibilityIdentifier("workout.guided.outdoor.\(value.rawValue)")
    }

    /// iOS's own question, or Fernlet's page in the Settings app; nothing once location is on.
    @ViewBuilder private func button(for note: GuidedOutdoorNote) -> some View {
        switch note {
        case .needsLocation:
            Button { store.worldLocation.requestWhileUsing() } label: {
                Text(WorldLocationIntroCopy.turnOn).frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("workout.guided.outdoor.turnOnLocation")
        case .locationOff, .notPrecise:
            Button(action: openSettings) { Text("Open Settings").frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("workout.guided.outdoor.openSettings")
        case .measuresAndKeepsRoute, .measuresOnly:
            EmptyView()
        }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

// MARK: - While you run

/// The distance so far, under the timer: one number, no pace or speed. It stands still while the run is paused and draws
/// nothing on a part that isn't measured.
///
/// A view of its own, so a new reading redraws this card and not the runner. It is plain text for VoiceOver, with no
/// `.updatesFrequently` and no announcement: it is read when someone moves to it, never as it changes.
struct GuidedOutdoorDistanceCard: View {
    var store: FernletStore
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let progress = store.guidedOutdoorProgress {
            VStack(spacing: 2) {
                if let distance = Self.distance(progress) {
                    Text(verbatim: distance)
                        .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                        .foregroundStyle(look?.text ?? Color.bark)
                }
                Text(Self.caption(progress))
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(14)
            .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? 16 : 14))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workout.guided.outdoor.distance")
        }
    }

    /// The number, once there is one.
    static func distance(_ progress: GuidedOutdoorProgress, imperial: Bool? = nil, locale: Locale = .current) -> String? {
        guard case .metres(let metres) = progress else { return nil }
        return OutdoorWords.distance(metres: metres, imperial: imperial, locale: locale)
    }

    /// The line under the number, or in its place.
    static func caption(_ progress: GuidedOutdoorProgress) -> LocalizedStringResource {
        switch progress {
        case .finding:
            LocalizedStringResource("guidedOutdoor.progress.finding", defaultValue: "Finding where you are…",
                                    comment: "Guided workout outdoors, before the first good location reading")
        case .notPrecise:
            GuidedOutdoorNote.notPrecise.text
        case .metres:
            LocalizedStringResource("guidedOutdoor.progress.soFar", defaultValue: "so far",
                                    comment: "Guided workout outdoors: under the distance covered, as in '1.1 mi so far'")
        }
    }
}

// MARK: - At the end

/// The finish screen's "2.4 mi" over "up 84 ft · down 80 ft", for a run that measured a distance.
struct GuidedOutdoorFinishCard: View {
    let workout: Workout
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let metres = OutdoorWords.metres(of: workout) {
            VStack(spacing: 2) {
                Text(verbatim: OutdoorWords.distance(metres: metres))
                    .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                if let climb = OutdoorWords.climb(up: workout.elevationGainMeters, down: workout.elevationLossMeters) {
                    Text(verbatim: climb)
                        .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(14)
            .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? 16 : 14))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("workout.guided.outdoor.finish")
        }
    }

    /// Whether the finish screen shows the card: an outdoor run whose row carries something only measuring gives it (a
    /// climb, a part's distance, a saved line). A planned workout's distance is copied from its plan when nothing was
    /// measured, and that is never shown here as distance covered.
    static func isShown(for workout: Workout, outdoorRaw: String?, hasRoute: Bool) -> Bool {
        guard outdoorRaw != nil, OutdoorWords.metres(of: workout) != nil else { return false }
        return hasRoute || workout.elevationGainMeters != nil
            || (workout.cardioPartResults ?? []).contains { ($0.distanceMeters ?? 0) > 0 }
    }
}

// MARK: - Words

/// Distances and heights outdoors as a person reads them: miles and feet where the device reads miles
/// (``WorkoutMeasurementEntry/readsImperial(_:)``), kilometres and metres elsewhere.
nonisolated enum OutdoorWords {
    /// Metres in a mile, as `Workout.distanceMiles` is stored.
    static let metresPerMile = WorkoutMeasurementEntry.kilometersPerMile * 1_000

    /// The metres `workout` covered; nil when it has no distance.
    static func metres(of workout: Workout) -> Double? {
        guard let miles = workout.distanceMiles, miles.isFinite, miles > 0 else { return nil }
        return miles * metresPerMile
    }

    /// `metres` in miles or kilometres.
    static func shown(metres: Double, imperial: Bool) -> Double {
        imperial ? metres / metresPerMile : metres / 1_000
    }

    /// One decimal, so the live number keeps its shape; two under a tenth, so a short way never reads as none.
    static func number(_ shown: Double) -> FloatingPointFormatStyle<Double> {
        .number.precision(.fractionLength(shown > 0 && shown < 0.095 ? 2 : 1))
    }

    /// "2.4 mi", or "3.9 km".
    static func distance(metres: Double, imperial: Bool? = nil, locale: Locale = .current) -> String {
        let imperial = imperial ?? WorkoutMeasurementEntry.usesImperial
        let value = shown(metres: max(metres, 0), imperial: imperial)
        return Measurement(value: value, unit: imperial ? UnitLength.miles : UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: number(value)).locale(locale))
    }

    /// A height as "84 ft" or "26 m"; nil when it isn't known or rounds to none.
    static func height(metres: Double?, imperial: Bool, locale: Locale) -> String? {
        guard let metres, metres.isFinite else { return nil }
        let stored = Measurement(value: metres, unit: UnitLength.meters)
        let shown = imperial ? stored.converted(to: .feet) : stored
        guard shown.value.rounded() >= 1 else { return nil }
        return shown.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                            numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }

    /// "up 84 ft", or nil with no climb to speak of.
    static func climbed(_ up: Double?, imperial: Bool? = nil, locale: Locale = .current) -> String? {
        let imperial = imperial ?? WorkoutMeasurementEntry.usesImperial
        guard let higher = height(metres: up, imperial: imperial, locale: locale) else { return nil }
        return String(localized: "outdoor.climb.up", defaultValue: "up \(higher)",
                      comment: "How far a run, walk or ride climbed, as in 'up 84 ft'. The argument is the height with its unit.")
    }

    /// "up 84 ft · down 80 ft", or the one that is known and more than nothing; nil with neither.
    static func climb(up: Double?, down: Double?, imperial: Bool? = nil, locale: Locale = .current) -> String? {
        let imperial = imperial ?? WorkoutMeasurementEntry.usesImperial
        guard let lower = height(metres: down, imperial: imperial, locale: locale) else {
            return climbed(up, imperial: imperial, locale: locale)
        }
        guard let higher = height(metres: up, imperial: imperial, locale: locale) else {
            return String(localized: "outdoor.climb.down", defaultValue: "down \(lower)",
                          comment: "How far a run, walk or ride went downhill, when it didn't climb, as in 'down 80 ft'. The argument is the height with its unit.")
        }
        return String(localized: "outdoor.climb.upAndDown", defaultValue: "up \(higher) · down \(lower)",
                      comment: "How far a run, walk or ride climbed, then went downhill, as in 'up 84 ft · down 80 ft'. The arguments are heights with their unit.")
    }
}
