// LiftTempoWords.swift
// FernletDomainModel
//
// Every word a lift's tempo is shown or read with, on the iPhone and the Apple Watch alike, as the owner approved them
// in English and both Spanish versions (2026-12-22).

import Foundation

extension LiftTempoWord {
    /// "Down", as the watch's large word.
    public nonisolated var text: String {
        switch self {
        case .down: String(localized: "liftTempo.word.down", defaultValue: "Down", bundle: .module, comment: "A lift's tempo: the large word on Apple Watch while the weight is lowered.")
        case .up: String(localized: "liftTempo.word.up", defaultValue: "Up", bundle: .module, comment: "A lift's tempo: the large word on Apple Watch while the weight goes up.")
        case .pull: String(localized: "liftTempo.word.pull", defaultValue: "Pull", bundle: .module, comment: "A lift's tempo: the large word on Apple Watch while the weight is pulled sideways, as on a cable row.")
        case .push: String(localized: "liftTempo.word.push", defaultValue: "Push", bundle: .module, comment: "A lift's tempo: the large word on Apple Watch while the weight is pushed sideways, as on a chest press machine.")
        case .back: String(localized: "liftTempo.word.back", defaultValue: "Back", bundle: .module, comment: "A lift's tempo: the large word on Apple Watch while the weight goes back after a pull or a push. An instruction, not 'go back'.")
        case .hold: String(localized: "liftTempo.word.hold", defaultValue: "Hold", bundle: .module, comment: "A lift's tempo: the large word on Apple Watch while the weight is held still.")
        }
    }
}

nonisolated extension LiftTempo {
    /// "Tempo 3-1-1-0".
    public var lineText: String { Self.lineText(text) }

    /// "Tempo 3-1-1-0" for a tempo kept as ``text``.
    public static func lineText(_ numbers: String) -> String {
        String(localized: "liftTempo.line", defaultValue: "Tempo \(numbers)", bundle: .module, comment: "A lift's tempo as an imported plan gives it, e.g. 'Tempo 3-1-1-0': seconds lowering, pause, lifting, pause.")
    }

    /// The line as VoiceOver reads it, in the order the lift goes: "Tempo: down 3 seconds, hold 1, up 1".
    public func spokenText(style: LiftTempoStyle) -> String {
        // "X" lasts a second and is said without one, as it is shown without one.
        let clock = LiftTempoClock(tempo: self, style: style, plannedReps: nil)
        var saidSeconds = false
        let parts = clock.phases.map { phase -> String in
            let word = phase.word.text.lowercased()
            guard !isFast(phase.kind) else { return word }
            guard !saidSeconds else { return "\(word) \(phase.seconds)" }
            saidSeconds = true
            return "\(word) \(Self.secondsText(phase.seconds))"
        }
        return String(localized: "liftTempo.spoken", defaultValue: "Tempo: \(parts.joined(separator: ", "))", bundle: .module, comment: "VoiceOver, a lift's tempo in words, e.g. 'Tempo: down 3 seconds, hold 1, up 1'. The part after the colon arrives translated.")
    }

    private func isFast(_ kind: LiftTempoClock.Phase.Kind) -> Bool {
        switch kind {
        case .lowering: lowering == .fast
        case .lifting: lifting == .fast
        case .hold: false
        }
    }

    private static func secondsText(_ count: Int) -> String {
        String(localized: "liftTempo.spoken.seconds", defaultValue: "\(count) seconds", bundle: .module, comment: "VoiceOver, inside a lift's tempo: a number of seconds, e.g. '3 seconds'. Needs a plural variation.")
    }
}

nonisolated extension LiftTempoClock {
    /// "Rep 4 of 10"; "Rep 11" past the planned reps, or when the plan gives no number.
    public func repText(_ rep: Int) -> String {
        guard let plannedReps, rep <= plannedReps else {
            return String(localized: "liftTempo.rep", defaultValue: "Rep \(rep)", bundle: .module, comment: "Apple Watch, a lift's tempo: the rep the count is in, past the last planned one, e.g. 'Rep 11'.")
        }
        return String(localized: "liftTempo.repOf", defaultValue: "Rep \(rep) of \(plannedReps)", bundle: .module, comment: "Apple Watch, a lift's tempo: the rep the count is in and how many are planned, e.g. 'Rep 4 of 10'.")
    }
}
