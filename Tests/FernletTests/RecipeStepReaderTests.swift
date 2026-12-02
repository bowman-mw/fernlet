// RecipeStepReaderTests.swift
// FernletTests
//
// Recipe step tags (owner 2026-11-30, "pull temp, time, and cooking method"): `RecipeStepReader`
// reads each step's method, time and heat out of its own words, in English and Spanish, in code. Pinned
// here with short made-up lines modelled on the hard cases of the 27 recipe pages collected for the
// design: ranges, fractions, spelled numbers, a label that repeats its time, a step that bakes then
// cools, alternatives (the shortest wins), a carried "Preheat" temperature, oven figures in °F and °C
// with a fan figure, a doneness temperature, a mixer speed; `filled` never replacing a tag, `reread`
// keeping a tag the person changed, and `mention` for the cooked-alcohol rule.

import Testing
import FernletDomainModel

/// Pins how a recipe step's words become its method, time and heat tags.
struct RecipeStepReaderTests {
    typealias Reading = RecipeStepReader.Reading

    static func read(_ text: String, carried: RecipeStepHeat? = nil) -> Reading {
        RecipeStepReader.read(text, carriedOven: carried)
    }

    // MARK: Methods

    @Test func methodWordsInEnglish() {
        let cases: [(String, RecipeStepMethod?)] = [
            ("Simmer the sauce.", .simmer), ("Deglaze the pan.", .simmer), ("Poach the pears.", .simmer),
            ("Let it bubble away.", .simmer), ("Bring to a boil.", .boil), ("Roast the carrots.", .bake),
            ("Transfer to the oven.", .bake), ("Braise in the oven until tender.", .bake), ("Sear the steaks.", .fry),
            ("Sauté the onion.", .fry), ("Brown the beef.", .fry), ("Broil until bubbly.", .grill),
            ("Steam the greens.", .steam), ("Seal the pressure cooker.", .pressureCook),
            ("Put it all in the slow cooker.", .slowCook), ("Carefully ignite the rum.", .flambe),
            ("Microwave the butter.", .microwave), ("Refrigerate the dough.", .chill), ("Refrigrate it.", .chill),
            ("Freeze the bark.", .freeze), ("Marinate the chicken.", .soak), ("Macerate the berries.", .soak),
            ("Whisk the eggs.", .mix), ("Shake with ice.", .mix), ("Season the chicken.", nil),
        ]
        for (text, method) in cases { #expect(Self.read(text).method == method, "\(text)") }
    }

    @Test func methodWordsInSpanish() {
        let cases: [(String, RecipeStepMethod?)] = [
            ("Cocinar a fuego lento.", .simmer), ("Desglasar la cazuela.", .simmer), ("Dejar evaporar el vino.", .simmer),
            ("Llevar a ebullición.", .boil), ("Hervir las patatas.", .boil), ("Hornear el bizcocho.", .bake),
            ("Asar al horno.", .bake), ("Freír las patatas.", .fry), ("Sofreír la cebolla.", .fry),
            ("Dorar la carne.", .fry), ("Saltear las setas.", .fry), ("Asar a la parrilla.", .grill),
            ("Cocinar al vapor.", .steam), ("Cerrar la olla exprés.", .pressureCook), ("Pasar a la olla lenta.", .slowCook),
            ("Flambear con coñac.", .flambe), ("Calentar en el microondas.", .microwave), ("Guardar en la nevera.", .chill),
            ("Enfriar la crema.", .chill), ("Congelar la masa.", .freeze), ("Marinar el pollo.", .soak),
            ("Dejar reposar.", .soak), ("Batir los huevos.", .mix), ("Mezclar todo.", .mix),
        ]
        for (text, method) in cases { #expect(Self.read(text).method == method, "\(text)") }
    }

    @Test func plainCookNeedsAHeatOrALiquid() {
        #expect(Self.read("Cook the onion over medium heat.").method == .simmer)
        #expect(Self.read("Add the stock and cook 10 minutes.").method == .simmer)
        #expect(Self.read("Añade el vino y cocina 20 minutos.").method == .simmer)
        #expect(Self.read("Cook the onion until soft.").method == nil)
        #expect(Self.read("Bring to a boil, add the pasta and cook 9 minutes.").method == .boil)
    }

    @Test func thingsThatOnlyLookLikeMethods() {
        #expect(Self.read("Heat oil in a Dutch oven.").method == nil)
        #expect(Self.read("Add the brown sugar.").method == nil)
        #expect(Self.read("Remove from the oven.").method == nil)
        #expect(Self.read("Reduce the heat to low.").method == nil)
        #expect(Self.read("Pour over boiling water and soak 20 minutes.") == Reading(method: .soak, durationSeconds: 1200))
        #expect(Self.read("Wash under cool running water.").method == nil)
    }

    /// "Golden brown" is a colour the food reaches, not the fry method: a step that broils until the
    /// top is golden brown was tagged "Fry" (owner's import, 2026-12-01).
    @Test func goldenBrownIsAColourNotTheFryMethod() {
        let broil = Self.read("Scatter the rest of the cheese over the top. Broil on Lo until the crust is golden brown (about 4 minutes, keep an eye on it)")
        #expect(broil.method == .grill)
        #expect(broil.durationSeconds == 240)
        #expect(Self.read("Bake until golden brown, about 20 minutes.") == Reading(method: .bake, durationSeconds: 1200))
        #expect(Self.read("Bake until deep golden-brown, 25 to 30 minutes.").method == .bake)
        #expect(Self.read("Toast the crumbs until light brown.").method == nil)
        // The method itself still reads.
        #expect(Self.read("Brown the butter for 4 minutes.") == Reading(method: .fry, durationSeconds: 240))
        #expect(Self.read("Cook the sausage until golden, then brown the onions 5 minutes.").method == .fry)
    }

    @Test func aHeatedMethodBeatsNoHeatAndMixComesLast() {
        #expect(Self.read("Bake 50 minutes. Cool for 4 hours.") == Reading(method: .bake, durationSeconds: 3000))
        #expect(Self.read("Whisk the cream, then chill 1 hour.") == Reading(method: .chill, durationSeconds: 3600))
        #expect(Self.read("Simmer, stirring often, for 20 minutes.") == Reading(method: .simmer, durationSeconds: 1200))
        #expect(Self.read("Shake for 30 seconds until chilled.") == Reading(method: .mix, durationSeconds: 30))
    }

    @Test func theHeatedMethodWithTheLongestTimeWins() {
        let reading = Self.read("Brown the meat for 5 minutes, then cover and bake for 2 hours.")
        #expect(reading == Reading(method: .bake, durationSeconds: 7500))
    }

    @Test func aLabelNamesNoMethodAndCountsItsTimeOnce() {
        #expect(Self.read("Braise: Season the beef.").method == nil)
        let label = Self.read("SLOW-COOK: Oven 45 minutes: Bring to a simmer, then cover and transfer to oven for 45 minutes.")
        #expect(label == Reading(method: .bake, durationSeconds: 2700))
        #expect(Self.read("Oven 1 hour: Cover and return to the oven.") == Reading(method: .bake, durationSeconds: 3600))
    }

    // MARK: Times

    @Test func rangesKeepBothEnds() {
        #expect(Self.read("Bake for 50-60 minutes") == Reading(method: .bake, durationSeconds: 3000, durationUpToSeconds: 3600))
        #expect(Self.read("Bake 45 to 60 minutes.").durationUpToSeconds == 3600)
        #expect(Self.read("Bake 45 – 60 minutes.").durationSeconds == 2700)
        #expect(Self.read("Bake 45 minutes to 1 hour.").durationUpToSeconds == 3600)
        #expect(Self.read("Hornear 20 o 25 minutos.").durationUpToSeconds == 1500)
        let spelled = Self.read("Cocer a fuego lento entre dos y tres horas.")
        #expect(spelled == Reading(method: .simmer, durationSeconds: 7200, durationUpToSeconds: 10800, heat: RecipeStepHeat(hob: .low)))
    }

    @Test func fractionsAndSpelledNumbers() {
        #expect(Self.read("Bring to a boil, then simmer gently for 1 ½ hours") == Reading(method: .simmer, durationSeconds: 5400))
        #expect(Self.read("Simmer 1½ hours.").durationSeconds == 5400)
        #expect(Self.read("Simmer 1 1/2 hours.").durationSeconds == 5400)
        #expect(Self.read("Simmer 1.5 hours.").durationSeconds == 5400)
        #expect(Self.read("Simmer ½ hour.").durationSeconds == 1800)
        #expect(Self.read("Simmer for twenty minutes.").durationSeconds == 1200)
        #expect(Self.read("Bake for an hour.").durationSeconds == 3600)
        #expect(Self.read("Chill for half an hour.").durationSeconds == 1800)
        #expect(Self.read("Bake for an hour and a half.").durationSeconds == 5400)
        #expect(Self.read("Cook 1 hour 30 minutes.").durationSeconds == 5400)
        #expect(Self.read("Hornear media hora.") == Reading(method: .bake, durationSeconds: 1800))
        #expect(Self.read("Cocer hora y media.").durationSeconds == 5400)
        #expect(Self.read("Hervir cuarenta y cinco minutos.").durationSeconds == 2700)
        #expect(Self.read("Hervir doce minutos.").durationSeconds == 720)
        #expect(Self.read("Steam 30 seconds.").durationSeconds == 30)
        #expect(Self.read("Hervir 2 horas.").durationSeconds == 7200)
    }

    @Test func hedgesAndBounds() {
        #expect(Self.read("Simmer about 10 minutes.").durationSeconds == 600)
        #expect(Self.read("Simmer ~10 minutes.").durationSeconds == 600)
        #expect(Self.read("Hervir unos 10 minutos.").durationSeconds == 600)
        #expect(Self.read("Hervir aproximadamente 10 minutos.").durationSeconds == 600)
        #expect(Self.read("Hervir alrededor de 10 minutos.").durationSeconds == 600)
        #expect(Self.read("Chill at least 4 hours.").durationSeconds == 14400)
        #expect(Self.read("Enfriar al menos 4 horas.").durationSeconds == 14400)
        #expect(Self.read("Enfriar mínimo 4 horas.").durationSeconds == 14400)
        #expect(Self.read("Keep refrigerated up to 3 days, or up to 2 hours.").durationSeconds == nil)
        #expect(Self.read("Guardar en la nevera hasta 2 horas.").durationSeconds == nil)
    }

    @Test func overnightIsEightHoursOfRest() {
        #expect(Self.read("Marinate overnight.") == Reading(method: .soak, durationSeconds: 28800))
        #expect(Self.read("Dejar reposar toda la noche.").durationSeconds == 28800)
        #expect(Self.read("Mejor si se prepara de víspera.").durationSeconds == 28800)
        #expect(Self.read("Marinate overnight (minimum 12 hours, maximum 24 hours).").durationSeconds == 28800)
    }

    @Test func vagueTimesAreNoTime() {
        #expect(Self.read("Cook for a few minutes until golden.").durationSeconds == nil)
        #expect(Self.read("Cocinar unos minutos.").durationSeconds == nil)
        #expect(Self.read("Dejar reposar un rato.").durationSeconds == nil)
        #expect(Self.read("Simmer until reduced by about ¼.") == Reading(method: .simmer))
        #expect(Self.read("Hervir hasta que esté tierno.") == Reading(method: .boil))
    }

    @Test func aTimeOverTwoDaysIsCapped() {
        #expect(Self.read("Freeze for 72 hours.").durationSeconds == RecipeStep.maxDurationSeconds)
    }

    // MARK: Alternatives

    @Test func alternativesKeepTheShortest() {
        #expect(Self.read("Chill at least 4 hours, or overnight.") == Reading(method: .chill, durationSeconds: 14400))
        let ovenOrCooker = Self.read("Cover and bake for 2-3 hours, or cook in a slow cooker on low for 6-7 hours.")
        #expect(ovenOrCooker == Reading(method: .bake, durationSeconds: 7200, durationUpToSeconds: 10800))
        let olla = Self.read("Cocinar en olla exprés 20 minutos o en olla normal 1 hora.")
        #expect(olla == Reading(method: .pressureCook, durationSeconds: 1200))
        #expect(Self.read("Bake for 1 hour (or 50 minutes in a fan oven).").durationSeconds == 3600)
        #expect(Self.read("Bake 25 minutes, or until golden, then cool 10 minutes.").durationSeconds == 1500)
    }

    @Test func labelledWaysToCookKeepTheShortest() {
        let text = "Pressure Cooker: Seal and cook at high pressure for 45 minutes. Let the pressure release naturally "
            + "for 15 minutes. Slow Cooker: Slow cook on low for 6-7 hours. Stovetop: Bring to a boil. Simmer for 2-3 hours."
        let reading = Self.read(text)
        #expect(reading == Reading(method: .pressureCook, durationSeconds: 2700, heat: RecipeStepHeat(appliance: .high)))
        let spanish = "Estofar según tu olla: en olla lenta 6-7 horas en alta; en olla a presión 1 hora; en cazuela 2-3 horas a fuego bajo."
        #expect(Self.read(spanish).method == .pressureCook)
        #expect(Self.read(spanish).durationSeconds == 3600)
        let alternatively = "Bake for 40 minutes. Alternatively, microwave for 12 minutes."
        #expect(Self.read(alternatively) == Reading(method: .microwave, durationSeconds: 720))
    }

    @Test func perBatchAndPerSideCountOnce() {
        #expect(Self.read("Brown the beef in batches, about 3-4 minutes per batch.").durationSeconds == 180)
        #expect(Self.read("Grill over high heat for 4 minutes on each side.") == Reading(
            method: .grill, durationSeconds: 240, heat: RecipeStepHeat(hob: .high)))
    }

    // MARK: Heat

    @Test func ovenTemperatures() {
        #expect(Self.read("Bake at 350°F.").heat == RecipeStepHeat(fahrenheit: 350))
        #expect(Self.read("Bake at 350 °F.").heat == RecipeStepHeat(fahrenheit: 350))
        #expect(Self.read("Bake at 350 F.").heat == RecipeStepHeat(fahrenheit: 350))
        #expect(Self.read("Bake at 350 degrees.").heat == RecipeStepHeat(fahrenheit: 350))
        #expect(Self.read("Hornear a 180°C.").heat == RecipeStepHeat(celsius: 180))
        #expect(Self.read("Hornear a 180 ºC.").heat == RecipeStepHeat(celsius: 180))
        #expect(Self.read("Hornear a 180 grados 40 minutos.") == Reading(method: .bake, durationSeconds: 2400, heat: RecipeStepHeat(celsius: 180)))
        #expect(Self.read("Bake at 325 in oven for 1 hour.") == Reading(method: .bake, durationSeconds: 3600, heat: RecipeStepHeat(fahrenheit: 325)))
        #expect(Self.read("Bake at gas mark 4 for 30 minutes.").heat == RecipeStepHeat(celsius: 180))
        #expect(Self.read("Preheat oven to 180°C / 350°F (160°C fan).") == Reading(heat: RecipeStepHeat(fahrenheit: 350, celsius: 180)))
    }

    @Test func donenessIsNotAHeat() {
        #expect(Self.read("Roast until it reaches 100° F internally.") == Reading(method: .bake))
        #expect(Self.read("Bake at 375°F until a thermometer reads 165°F.").heat == RecipeStepHeat(fahrenheit: 375))
        #expect(Self.read("Asar hasta 70 °C de temperatura interna.").heat == nil)
    }

    @Test func hobHeatsInEnglish() {
        let cases: [(String, RecipeStepHobHeat)] = [
            ("Fry over low heat.", .low), ("Fry over medium-low heat.", .mediumLow), ("Fry over medium heat.", .medium),
            ("Fry over medium-high heat.", .mediumHigh), ("Fry over medium high heat.", .mediumHigh),
            ("Fry over high heat.", .high), ("Fry over a medium flame.", .medium),
            ("Reduce the heat to low and simmer.", .low),
        ]
        for (text, hob) in cases { #expect(Self.read(text).heat == RecipeStepHeat(hob: hob), "\(text)") }
    }

    @Test func hobHeatsInSpanish() {
        let cases: [(String, RecipeStepHobHeat)] = [
            ("Sofreír a fuego bajo.", .low), ("Sofreír a fuego suave.", .low), ("Cocinar a fuego lento.", .low),
            ("Sofreír a fuego medio-bajo.", .mediumLow), ("Sofreír a fuego medio.", .medium),
            ("Sofreír a fuego medio-alto.", .mediumHigh), ("Dorar a fuego fuerte.", .high), ("Dorar a fuego vivo.", .high),
        ]
        for (text, hob) in cases { #expect(Self.read(text).heat == RecipeStepHeat(hob: hob), "\(text)") }
        let reduce = Self.read("Añadir el vino y reduce durante 2-3 minutos a fuego fuerte.")
        #expect(reduce == Reading(method: .simmer, durationSeconds: 120, durationUpToSeconds: 180, heat: RecipeStepHeat(hob: .high)))
    }

    @Test func gentleWordsAndMixerSpeedsAreNoHob() {
        #expect(Self.read("Bring to a gentle simmer.").heat == nil)
        #expect(Self.read("Keep at a lively simmer.").heat == nil)
        #expect(Self.read("Whip the cream on medium speed for 2 minutes.") == Reading(method: .mix, durationSeconds: 120))
    }

    @Test func applianceSettings() {
        #expect(Self.read("Cook at high pressure for 25 minutes.") == Reading(
            method: .pressureCook, durationSeconds: 1500, heat: RecipeStepHeat(appliance: .high)))
        #expect(Self.read("Cocinar en la olla exprés a alta presión 20 minutos.").heat == RecipeStepHeat(appliance: .high))
        #expect(Self.read("Slow cook on low for 8 hours.") == Reading(
            method: .slowCook, durationSeconds: 28800, heat: RecipeStepHeat(appliance: .low)))
        #expect(Self.read("Cook in the slow cooker on high for 4 hours.").heat == RecipeStepHeat(appliance: .high))
        #expect(Self.read("Programar la olla de cocción lenta 8 horas a baja temperatura.").heat == RecipeStepHeat(appliance: .low))
        #expect(Self.read("Programar la olla lenta en alta 4 horas.").heat == RecipeStepHeat(appliance: .high))
    }

    @Test func spanishStepsWithSeveralTimes() {
        let calamares = Self.read("Añadimos el vino y cocinamos tapada durante 30 minutos. Dejamos cocer destapado otros 20 minutos.")
        #expect(calamares == Reading(method: .simmer, durationSeconds: 3000))
        #expect(Self.read("Añadimos el vino y cocinamos en la cacerola tapada durante 30 minutos.").durationSeconds == 1800)
    }

    // MARK: filled

    @Test func filledCarriesAPreheatToALaterBake() {
        let steps = [RecipeStep(text: "Preheat the oven to 350°F."), RecipeStep(text: "Mix the batter."),
                     RecipeStep(text: "Bake for 25 minutes."), RecipeStep(text: "Simmer the glaze 5 minutes.")]
        let filled = RecipeStepReader.filled(steps)
        #expect(filled[0].heat == RecipeStepHeat(fahrenheit: 350))
        #expect(filled[2].method == .bake)
        #expect(filled[2].durationSeconds == 1500)
        #expect(filled[2].heat == RecipeStepHeat(fahrenheit: 350))
        #expect(filled[3].heat == nil)
        #expect(filled.map(\.text) == steps.map(\.text))
        #expect(filled.map(\.id) == steps.map(\.id))
        let spanish = RecipeStepReader.filled([RecipeStep(text: "Precalienta el horno a 180 ºC."), RecipeStep(text: "Hornea 40 minutos.")])
        #expect(spanish[1].heat == RecipeStepHeat(celsius: 180))
    }

    @Test func filledNeverReplacesATag() {
        let own = RecipeStep(text: "Bake for 50-60 minutes at 350°F.", durationSeconds: 300, method: .grill,
                             heat: RecipeStepHeat(celsius: 200))
        let filled = RecipeStepReader.filled([own])[0]
        #expect(filled == own)
        let timerOnly = RecipeStepReader.filled([RecipeStep(text: "Bake for 50-60 minutes.", durationSeconds: 300)])[0]
        #expect(timerOnly.method == .bake)
        #expect(timerOnly.durationSeconds == 300)
        #expect(timerOnly.durationUpToSeconds == nil)
        let blank = RecipeStepReader.filled([RecipeStep(text: "Bake for 50-60 minutes.")])[0]
        #expect(blank.durationSeconds == 3000)
        #expect(blank.durationUpToSeconds == 3600)
    }

    // MARK: reread

    @Test func rereadReplacesOnlyTagsThePersonDidNotChange() {
        let before = "Simmer for 10 minutes over medium heat."
        var step = RecipeStepReader.filled([RecipeStep(text: before)])[0]
        step.method = .boil
        step.text = "Simmer for 20 minutes over low heat."
        let reread = RecipeStepReader.reread(step, previousText: before, preceding: [])
        #expect(reread.method == .boil)
        #expect(reread.durationSeconds == 1200)
        #expect(reread.heat == RecipeStepHeat(hob: .low))
    }

    @Test func rereadKeepsAChangedTimerAndCarriesThePreheat() {
        let filled = RecipeStepReader.filled([RecipeStep(text: "Preheat oven to 200°C."), RecipeStep(text: "Roast 20 minutes.")])
        #expect(filled[1].heat == RecipeStepHeat(celsius: 200))
        var step = filled[1]
        step.durationSeconds = 900
        step.text = "Bake 30 minutes at 220°C."
        let reread = RecipeStepReader.reread(step, previousText: "Roast 20 minutes.", preceding: [filled[0]])
        #expect(reread.durationSeconds == 900)
        #expect(reread.method == .bake)
        #expect(reread.heat == RecipeStepHeat(celsius: 220))
        var cleared = filled[1]
        cleared.method = nil
        #expect(RecipeStepReader.reread(cleared, previousText: "Roast 20 minutes.", preceding: [filled[0]]).method == nil)
    }

    // MARK: mention

    @Test func mentionOffTheHeat() {
        let english = RecipeStepReader.mention(of: ["rum"], in: "Remove from heat and stir in the rum.")
        #expect(english == RecipeStepReader.Mention(offHeat: true))
        let spanish = RecipeStepReader.mention(of: ["ron"], in: "Retira del fuego y añade el ron.")
        #expect(spanish?.offHeat == true)
        let later = RecipeStepReader.mention(of: ["rum"], in: "Boil 5 minutes. Remove from heat. Stir in the rum.")
        #expect(later == RecipeStepReader.Mention(offHeat: true))
    }

    @Test func mentionFlamed() {
        let mention = RecipeStepReader.mention(of: ["cognac"], in: "Add the Cognac and carefully ignite.")
        #expect(mention?.flamed == true)
        #expect(mention?.heated == true)
        #expect(mention?.heatedSeconds == nil)
    }

    @Test func mentionHeatedTime() {
        let spanish = RecipeStepReader.mention(of: ["wine", "vino"], in: "Añade el vino y cocina 20 minutos.")
        #expect(spanish == RecipeStepReader.Mention(heatedSeconds: 1200, heated: true))
        let after = RecipeStepReader.mention(of: ["wine"], in: "Brown the beef 10 minutes. Add the wine and simmer 1 hour.")
        #expect(after?.heatedSeconds == 3600)
        let range = RecipeStepReader.mention(of: ["wine"], in: "Add the wine and simmer 20-30 minutes.")
        #expect(range?.heatedSeconds == 1200)
        let cold = RecipeStepReader.mention(of: ["rum"], in: "Stir together the eggs and rum.")
        #expect(cold == RecipeStepReader.Mention())
    }

    @Test func mentionSealed() {
        let mention = RecipeStepReader.mention(of: ["cerveza"], in: "Agregamos la cerveza y tapamos la olla express durante 25 minutos.")
        #expect(mention == RecipeStepReader.Mention(sealed: true, heatedSeconds: 1500, heated: true))
    }

    @Test func mentionMatchesWholeWordsOnly() {
        #expect(RecipeStepReader.mention(of: ["wine"], in: "Season the chicken.") == nil)
        #expect(RecipeStepReader.mention(of: ["rum"], in: "Crumble the biscuits.") == nil)
        #expect(RecipeStepReader.mention(of: ["vino"], in: "Añade el VÍNO.") != nil)
        #expect(RecipeStepReader.mention(of: ["red wine"], in: "Add the red wine and boil 3 minutes.")?.heatedSeconds == 180)
    }
}
