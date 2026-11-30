//
//  RecipeStepTagText.swift
//  Fernlet
//
//  Recipe step tags (owner 2026-11-30, "pull temp, time, and cooking method"): the one line a step's
//  method, time and heat are drawn as, "Bake · 50–60 min · 350°F", on the recipe page, in cooking mode,
//  in the recipe editor's summary row and in the data export, plus the same tags as a spoken phrase.
//  The tags are ordinary cooking data; the step's own words are never changed.
//

import Foundation
import FernletDomainModel

/// Formats a recipe step's tags (``RecipeStep/method``, its time and ``RecipeStep/heat``).
///
/// One rule for every surface: method, then time, then heat, joined by " · ", each part left out when
/// the step has none, nil when it has nothing. Time uses the recipe page's `Duration` style (hours,
/// minutes, seconds, abbreviated, two units at most); a range keeps both ends with an en dash and the
/// unit said once when both ends share it ("50–60 min"). An oven temperature shows the person's units
/// when the recipe gave them, else the one it gave (``usesFahrenheit(_:)``).
nonisolated enum RecipeStepTagText {
    /// The joiner between the parts of the written line.
    static let separator = " · "

    /// The written line for `step`, "Bake · 50–60 min · 350°F", or nil when it has no tags.
    static func line(for step: RecipeStep,
                     measurementSystem: Locale.MeasurementSystem = Locale.current.measurementSystem,
                     locale: Locale = .current) -> String? {
        let parts = [
            step.method.map(methodName),
            timeText(step, width: .abbreviated, locale: locale),
            step.heat.flatMap { heatText($0, usesFahrenheit: usesFahrenheit(measurementSystem)) }
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: separator)
    }

    /// The spoken phrase for `step`, "Bake, 50 to 60 minutes, 350 degrees Fahrenheit", or nil.
    static func spoken(for step: RecipeStep,
                       measurementSystem: Locale.MeasurementSystem = Locale.current.measurementSystem,
                       locale: Locale = .current) -> String? {
        let parts = [
            step.method.map(methodName),
            timeText(step, width: .wide, locale: locale),
            step.heat.flatMap { spokenHeat($0, usesFahrenheit: usesFahrenheit(measurementSystem)) }
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// A step's words followed by its spoken tags as one sentence run, with no doubled full stop:
    /// "Bake the bread. Bake, 50 to 60 minutes". `text` alone when there are no tags.
    static func spokenStep(_ step: RecipeStep,
                           measurementSystem: Locale.MeasurementSystem = Locale.current.measurementSystem,
                           locale: Locale = .current) -> String {
        let text = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let tags = spoken(for: step, measurementSystem: measurementSystem, locale: locale) else { return text }
        guard let last = text.last else { return tags }
        let closes = ".!?…:;".contains(last)
        return text + (closes ? " " : ". ") + tags
    }

    /// True when an oven temperature should be shown in °F first: a US-units person.
    static func usesFahrenheit(_ measurementSystem: Locale.MeasurementSystem) -> Bool {
        measurementSystem == .us
    }

    // MARK: - Time

    /// True when the step states a time (the tag line draws the pixel clock before it).
    static func hasTime(_ step: RecipeStep) -> Bool {
        (step.durationSeconds ?? 0) > 0 || (step.durationUpToSeconds ?? 0) > 0
    }

    /// The step's time, "50–60 min" (abbreviated) or "50 to 60 minutes" (wide), or nil when it has none.
    /// A long end with no short end (decoded from another build) is shown on its own.
    static func timeText(_ step: RecipeStep, width: Duration.UnitsFormatStyle.UnitWidth, locale: Locale) -> String? {
        let start = (step.durationSeconds ?? 0) > 0 ? step.durationSeconds : nil
        guard let short = start ?? step.durationUpToSeconds, short > 0 else { return nil }
        let shortText = durationText(short, width: width, locale: locale)
        guard start != nil, let upTo = step.durationUpToSeconds, upTo > short else { return shortText }
        // A range that starts under an hour and ends within two reads in minutes, "50–60 min", "45–90
        // min", rather than "50 min–1 hr".
        let inMinutes = short < 3600 && upTo <= 7200 && short % 60 == 0 && upTo % 60 == 0
        let units: Set<Duration.UnitsFormatStyle.Unit> = inMinutes ? [.minutes] : [.hours, .minutes, .seconds]
        let longText = durationText(upTo, width: width, locale: locale, units: units)
        let shortInUnits = durationText(short, width: width, locale: locale, units: units)
        let lead = sharedUnitLead(short: shortInUnits, long: longText) ?? shortInUnits
        if width == .wide {
            return String(localized: "recipeStep.tags.spokenRange", defaultValue: "\(lead) to \(longText)",
                          comment: "A recipe step's time range, spoken by VoiceOver: '50 to 60 minutes'. Arguments: the short end (just the number when both ends share a unit), then the long end with its unit.")
        }
        return lead + "–" + longText
    }

    /// `seconds` in the recipe page's `Duration` style: "50 min", "1 hr, 30 min", "8 hr".
    /// `units` narrows the units (a range in minutes).
    static func durationText(_ seconds: Int, width: Duration.UnitsFormatStyle.UnitWidth, locale: Locale,
                             units: Set<Duration.UnitsFormatStyle.Unit> = [.hours, .minutes, .seconds]) -> String {
        Duration.seconds(seconds).formatted(
            .units(allowed: units, width: width, maximumUnitCount: 2).locale(locale))
    }

    /// The short end's number alone when both ends are one number followed by the same unit ("50 min"
    /// and "60 min" → "50"), so the range reads "50–60 min"; nil when the units differ.
    static func sharedUnitLead(short: String, long: String) -> String? {
        let shortSplit = splitLeadingNumber(short)
        let longSplit = splitLeadingNumber(long)
        guard !shortSplit.number.isEmpty, !longSplit.number.isEmpty,
              shortSplit.rest == longSplit.rest,
              !shortSplit.rest.contains(where: \.isNumber) else { return nil }
        return shortSplit.number
    }

    /// `text`'s leading digits and the rest after them.
    private static func splitLeadingNumber(_ text: String) -> (number: String, rest: String) {
        let number = String(text.prefix(while: \.isNumber))
        return (number, String(text.dropFirst(number.count)))
    }

    // MARK: - Heat

    /// The written heat: "350°F", "180°C", "Medium-low", "High"; nil when there is none.
    static func heatText(_ heat: RecipeStepHeat, usesFahrenheit: Bool) -> String? {
        if let degrees = ovenDegrees(heat, usesFahrenheit: usesFahrenheit) {
            return degrees.isFahrenheit ? "\(degrees.value)°F" : "\(degrees.value)°C"
        }
        if let hob = heat.hob { return hobName(hob) }
        return heat.appliance.map(applianceName)
    }

    /// The spoken heat: "350 degrees Fahrenheit", "Medium-low"; nil when there is none.
    static func spokenHeat(_ heat: RecipeStepHeat, usesFahrenheit: Bool) -> String? {
        guard let degrees = ovenDegrees(heat, usesFahrenheit: usesFahrenheit) else {
            return heatText(heat, usesFahrenheit: usesFahrenheit)
        }
        if degrees.isFahrenheit {
            return String(localized: "recipeStep.tags.spokenFahrenheit", defaultValue: "\(degrees.value) degrees Fahrenheit",
                          comment: "A recipe step's oven temperature, spoken by VoiceOver. Argument: the degrees.")
        }
        return String(localized: "recipeStep.tags.spokenCelsius", defaultValue: "\(degrees.value) degrees Celsius",
                      comment: "A recipe step's oven temperature, spoken by VoiceOver. Argument: the degrees.")
    }

    /// The oven degrees to show: the person's units when the recipe gave them, else the ones it gave.
    static func ovenDegrees(_ heat: RecipeStepHeat, usesFahrenheit: Bool) -> (value: Int, isFahrenheit: Bool)? {
        let fahrenheit = heat.fahrenheit.map { (value: $0, isFahrenheit: true) }
        let celsius = heat.celsius.map { (value: $0, isFahrenheit: false) }
        return usesFahrenheit ? (fahrenheit ?? celsius) : (celsius ?? fahrenheit)
    }

    // MARK: - Names

    /// A method's name as the tag line and the editor's menu show it.
    static func methodName(_ method: RecipeStepMethod) -> String {
        switch method {
        case .simmer: String(localized: "recipeStep.method.simmer", defaultValue: "Simmer", comment: "Recipe step cooking method: simmer (also reduce, deglaze, poach). Shown in a step's tag line, 'Simmer · 20 min'.")
        case .boil: String(localized: "recipeStep.method.boil", defaultValue: "Boil", comment: "Recipe step cooking method: boil. Shown in a step's tag line.")
        case .bake: String(localized: "recipeStep.method.bake", defaultValue: "Bake", comment: "Recipe step cooking method: bake, roast, anything in the oven. Shown in a step's tag line, 'Bake · 50–60 min · 350°F'.")
        case .fry: String(localized: "recipeStep.method.fry", defaultValue: "Fry", comment: "Recipe step cooking method: fry, sauté, sear, brown. Shown in a step's tag line.")
        case .grill: String(localized: "recipeStep.method.grill", defaultValue: "Grill", comment: "Recipe step cooking method: grill or broil. Shown in a step's tag line.")
        case .steam: String(localized: "recipeStep.method.steam", defaultValue: "Steam", comment: "Recipe step cooking method: steam. Shown in a step's tag line.")
        case .pressureCook: String(localized: "recipeStep.method.pressureCook", defaultValue: "Pressure cook", comment: "Recipe step cooking method: in a pressure cooker. Shown in a step's tag line, 'Pressure cook · 25 min · High'.")
        case .slowCook: String(localized: "recipeStep.method.slowCook", defaultValue: "Slow cook", comment: "Recipe step cooking method: in a slow cooker. Shown in a step's tag line.")
        case .flambe: String(localized: "recipeStep.method.flambe", defaultValue: "Flambé", comment: "Recipe step cooking method: flambé, set alight. Shown in a step's tag line.")
        case .microwave: String(localized: "recipeStep.method.microwave", defaultValue: "Microwave", comment: "Recipe step cooking method: microwave. Shown in a step's tag line.")
        case .chill: String(localized: "recipeStep.method.chill", defaultValue: "Chill", comment: "Recipe step method: chill, refrigerate, cool. Shown in a step's tag line, 'Chill · 8 hr'.")
        case .freeze: String(localized: "recipeStep.method.freeze", defaultValue: "Freeze", comment: "Recipe step method: freeze. Shown in a step's tag line.")
        case .soak: String(localized: "recipeStep.method.soak", defaultValue: "Soak", comment: "Recipe step method: soak, marinate, macerate. Shown in a step's tag line.")
        case .mix: String(localized: "recipeStep.method.mix", defaultValue: "Mix", comment: "Recipe step method: mix, whisk, shake, stir, with no heat. Shown in a step's tag line.")
        }
    }

    /// A hob setting's name: "Low" … "High".
    static func hobName(_ hob: RecipeStepHobHeat) -> String {
        switch hob {
        case .low: String(localized: "recipeStep.hob.low", defaultValue: "Low", comment: "Recipe step heat on the hob (stovetop burner): low. Shown in a step's tag line, 'Simmer · 20 min · Low'.")
        case .mediumLow: String(localized: "recipeStep.hob.mediumLow", defaultValue: "Medium-low", comment: "Recipe step heat on the hob (stovetop burner): medium-low.")
        case .medium: String(localized: "recipeStep.hob.medium", defaultValue: "Medium", comment: "Recipe step heat on the hob (stovetop burner): medium.")
        case .mediumHigh: String(localized: "recipeStep.hob.mediumHigh", defaultValue: "Medium-high", comment: "Recipe step heat on the hob (stovetop burner): medium-high.")
        case .high: String(localized: "recipeStep.hob.high", defaultValue: "High", comment: "Recipe step heat on the hob (stovetop burner): high.")
        }
    }

    /// A pressure cooker's or slow cooker's setting: "High" or "Low".
    static func applianceName(_ setting: RecipeStepApplianceSetting) -> String {
        switch setting {
        case .low: String(localized: "recipeStep.appliance.low", defaultValue: "Low", comment: "A pressure cooker's or slow cooker's setting: low (low pressure, or the slow cooker's low). Shown in a step's tag line, 'Slow cook · 8 hr · Low'.")
        case .high: String(localized: "recipeStep.appliance.high", defaultValue: "High", comment: "A pressure cooker's or slow cooker's setting: high (high pressure, or the slow cooker's high). Shown in a step's tag line, 'Pressure cook · 25 min · High'.")
        }
    }
}
