import Foundation

// The word tables `RecipeStepReader` reads with (owner 2026-11-30, English and Spanish). Every entry is
// lowercased and folded the way `RecipeStepLexer.normalized(_:)` folds a step ("ebullición" →
// "ebullicion", "180 ºC" → "180 °c"). A phrase is space-separated words; a word ending in "*" matches
// any word that starts with it ("simmer*" reads "simmering").

/// The frozen English and Spanish word tables of ``RecipeStepReader``.
nonisolated enum RecipeStepLexicon {
    /// Seconds in one of each time unit a step may write.
    static let unitSeconds: [String: Int] = [
        "sec": 1, "secs": 1, "second": 1, "seconds": 1, "seg": 1, "segundo": 1, "segundos": 1,
        "min": 60, "mins": 60, "minute": 60, "minutes": 60, "minuto": 60, "minutos": 60,
        "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600, "hora": 3600, "horas": 3600,
    ]

    /// Spelled numbers. "a", "an", "un", "una" and "another" count as one only before a unit.
    static let numberWords: [String: Double] = [
        "a": 1, "an": 1, "another": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
        "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15,
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "ninety": 90,
        "un": 1, "uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "seis": 6, "siete": 7,
        "ocho": 8, "nueve": 9, "diez": 10, "once": 11, "doce": 12, "quince": 15, "veinte": 20,
        "treinta": 30, "cuarenta": 40, "cincuenta": 50, "sesenta": 60, "noventa": 90,
    ]

    /// Words that join the two ends of a range ("50 to 60", "50-60", "2 a 3", "2 o 3", "3 or 4").
    static let rangeJoins: Set<String> = ["to", "-", "a", "or", "o"]

    /// Hedges a time may carry before its number; they are read past.
    static let hedges: Set<String> = [
        "about", "around", "approximately", "approx", "roughly", "~", "unos", "unas", "aproximadamente",
        "alrededor", "de", "some", "another", "least", "al", "menos", "minimo", "minimum",
    ]

    /// Words before a number that make it a bound or an interval, not a cooking time.
    static let boundWords: Set<String> = [
        "hasta", "max", "maximum", "maximo", "every", "cada", "preferably", "ideally", "preferiblemente", "idealmente",
    ]

    /// Words that end an "or" before the alternative's time ("or until golden, then cool 10 minutes").
    static let alternativeBlockers: Set<String> = ["until", "hasta", "then", "luego", "despues", "after"]

    /// Liquids that make a plain "cook" a simmer.
    static let liquids: Set<String> = [
        "stock", "broth", "water", "wine", "beer", "liquid", "sauce", "cream", "milk", "juice", "cider",
        "caldo", "agua", "vino", "cerveza", "salsa", "leche", "liquido", "zumo", "jugo", "nata", "sidra",
    ]

    /// Words that name the hob's heat ("off the heat", "fuera del fuego").
    static let heatNouns: Set<String> = ["heat", "flame", "fire", "stove", "burner", "hob", "fuego", "fogon"]

    /// Words that take a pan off the heat when they sit just before a heat noun.
    static let offHeatWords: Set<String> = [
        "off", "from", "del", "fuera", "apaga", "apagar", "apagamos", "apague", "apagado", "retira", "retirar",
    ]

    /// Words that mark a stated temperature as the food's doneness, not the heat.
    static let donenessBefore: Set<String> = [
        "internal", "interna", "interno", "thermometer", "termometro", "registers", "reads", "reaches",
        "alcance", "alcanza", "llegue",
    ]

    /// Words right after a temperature that mark it as the food's doneness.
    static let donenessAfter: Set<String> = ["inside", "internally", "internal", "interna", "interno", "interior", "dentro"]

    /// Words after a temperature that end the look for a doneness word ("350°F until internal …").
    static let donenessStops: Set<String> = ["until", "hasta", "for", "durante", "and", "y", "then", "luego", ",", "or", "o"]

    /// Words beside a temperature that mark the fan-oven figure, which is not kept.
    static let fanWords: Set<String> = ["fan", "ventilador", "conveccion", "convection"]

    /// Gas mark → degrees Celsius, the standard table.
    static let gasMarkCelsius: [Int: Int] = [1: 140, 2: 150, 3: 170, 4: 180, 5: 190, 6: 200, 7: 220, 8: 230, 9: 240]

    /// Label words that make labelled sentences alternative ways to cook ("Slow Cooker: …").
    static let branchLabelWords: Set<String> = [
        "cooker", "stovetop", "stove", "oven", "pot", "instant", "crockpot", "olla", "horno", "fuego",
        "option", "opcion", "method", "metodo", "version", "microwave", "microondas", "grill", "parrilla",
    ]
}

/// The hob words of ``RecipeStepReader``: English levels and the Spanish words after "fuego".
nonisolated enum RecipeStepHobLexicon {
    /// English hob levels, longest first.
    static let english: [([String], RecipeStepHobHeat)] = [
        (["medium", "low"], .mediumLow), (["medium", "high"], .mediumHigh), (["med", "low"], .mediumLow),
        (["med", "high"], .mediumHigh), (["medium"], .medium), (["med"], .medium), (["moderate"], .medium),
        (["low"], .low), (["high"], .high),
    ]

    /// Spanish hob levels after "fuego", "llama" or "calor", longest first.
    static let spanish: [([String], RecipeStepHobHeat)] = [
        (["medio", "bajo"], .mediumLow), (["medio", "alto"], .mediumHigh), (["medio"], .medium),
        (["media"], .medium), (["moderado"], .medium), (["bajo"], .low), (["baja"], .low), (["suave"], .low),
        (["lento"], .low), (["minimo"], .low), (["fuerte"], .high), (["alto"], .high), (["alta"], .high),
        (["vivo"], .high), (["maximo"], .high),
    ]

    /// Spanish words a hob level follows.
    static let spanishNouns: Set<String> = ["fuego", "llama", "calor"]

    /// Words after an English level that make it something else ("medium speed", "high pressure").
    static let notHob: Set<String> = ["speed", "pressure", "power", "setting", "fat", "quality", "sided"]

    /// Words after an English level that make it a hob setting ("medium heat").
    static let hobNouns: Set<String> = ["heat", "flame", "fire", "stove", "burner", "hob"]

    /// Appliance settings, read in any step ("high pressure", "alta presión").
    static let appliancePhrases: [([String], RecipeStepApplianceSetting)] = [
        (["high", "pressure"], .high), (["low", "pressure"], .low),
        (["alta", "presion"], .high), (["baja", "presion"], .low),
    ]

    /// Appliance settings read only when the step names a pressure cooker or slow cooker.
    static let applianceContextPhrases: [([String], RecipeStepApplianceSetting)] = [
        (["on", "low"], .low), (["on", "high"], .high), (["en", "baja"], .low), (["en", "alta"], .high),
        (["low", "setting"], .low), (["high", "setting"], .high), (["baja", "temperatura"], .low),
        (["alta", "temperatura"], .high), (["temperatura", "baja"], .low), (["temperatura", "alta"], .high),
    ]
}
