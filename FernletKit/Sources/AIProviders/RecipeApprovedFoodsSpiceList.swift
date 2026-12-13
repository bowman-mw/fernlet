// RecipeApprovedFoodsSpiceList.swift
// AIProviders
//
// The spices, herbs and flavourings the owner picked a catalog row for (Spice picks, approved 2026-12-03), as data like the
// first two lists (`RecipeApprovedFoods`): recipe imports only. A bare herb ("thyme") is the dried row by the spoon and is
// searched as before by the cup, chopped or by the sprig.
//
// FROZEN ENGLISH AND SPANISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods`
// pins them and `RecipeSpiceListTests` that every word binds its row.

import Foundation

nonisolated extension RecipeApprovedFoods {
    /// Paprika, chiles and peppers (owner-approved 2026-12-03).
    static let peppersRows: [RecipeApprovedFood] = [
        .init(171319, """
            red chili powder, hot chili powder, hot chilli powder, mild chili powder, mild chilli powder, dark chili powder, \
            mexican chili powder, ground chili, kashmiri red chili powder, kashmiri red chilli powder, kashmiri mirch, \
            lal mirch powder, degi mirch, deggi mirch, chile en polvo
            """),
        .init(170932, """
            red chili flake, red chilli flake, red chili pepper flake, crushed red pepper flake, crushed red chili, pepper flake, \
            hot pepper flake, chipotle flake, cayenne, cayenne pepper, cayenne powder, ground cayenne, cayena, \
            pimienta de cayena, hojuela de chile, aji molido, crushed chipotle pepper, crushed red, reaper powder, \
            scorpion powder, scorpion pepper powder, habanero en polvo, ichimi togarashi, ichimi, japanese chili flake, \
            japanese chilli flake, japanese red pepper flake
            """),
        .init(168570, """
            kashmiri chilli, kashmiri chili, kashmiri red chilli, kashmiri red chili, dry red chilli, dry red chili, dry chilli, \
            dried red chili pepper, dried chili pepper, dried chilli pepper, whole dried red chili, byadgi chilli
            """),
        .init(170497, "hari mirch, green chilly, green mirchi, finger chilli, green finger chilli, indian green chilli, indian green chili"),
        .init(170106, "ghost pepper, ghost chilli, ghost chili, bhut jolokia, naga chilli, naga chili"),
        .init(170931, """
            black pepper powder, black peppercorn, whole black peppercorn, whole peppercorn, black pepper corn, \
            crushed black pepper, coarse black pepper, cracked pepper, fresh cracked pepper, fresh cracked black pepper, \
            freshly cracked black pepper, fresh ground pepper, fresh ground black pepper, kali mirch, pimienta, pimienta negra, \
            pimienta negra molida, pimienta molida, pimienta en grano, pimienta entera, pimienta al gusto, \
            vietnamese black pepper, vietnamese pepper, sarawak pepper, penja pepper, voatsiperifery pepper, crack pepper, \
            seasoned pepper
            """),
        .init(170933, """
            ground white pepper, white pepper powder, freshly ground white pepper, white peppercorn, whole white peppercorn, \
            pimienta blanca, pimienta blanca molida
            """),
        .init(170932, """
            aleppo pepper flake, aleppo chili flake, aleppo chilli flake, aleppo chili, ground aleppo pepper, pul biber, \
            urfa biber, urfa chilli flake, marash pepper, turkish chili flake, turkish red pepper flake, silk chili, \
            piment d'espelette, espelette pepper, merquen, pul biber flake, urfa pepper flake, urfa chili flake, urfa chilli, \
            marash pepper flake, piment despelette, piment d espelette
            """),
        .init(171329, "turkish paprika, moroccan paprika"),
        .init(170932, """
            cameroon pepper, habanero chili powder, habanero chile powder, ground habanero, habanero flake, ghost chili powder, \
            bird's eye chili powder, chile habanero en polvo
            """),
        .init(170106, """
            bird's eye chili, bird eye chili, birdseye chili, birdseye chilli, bird chili, thai bird chili, \
            thai bird's eye chili, thai chilli, thai chili pepper, thai red chili, thai pepper, piri piri chili, \
            piri piri chilli, siling labuyo
            """),
        .init(170932, """
            sichuan chili powder, sichuan chilli flake, szechuan chilli flake, chinese chili flake, chinese chilli flake, \
            chinese chili powder, thai chili powder, thai chilli powder, thai chilli flake, roasted chili flake, \
            roasted chilli flake, roasted chili powder
            """),
        .init(168570, """
            facing heaven chili, facing heaven pepper, erjingtiao, tien tsin chili, tien tsin pepper, sichuan chili, \
            szechuan chili, sichuan chilli, dried sichuan chili, dried sichuan chilli, dried szechuan chili, dried chinese chili, \
            chinese dried chili, dried chinese red chili
            """),
        .init(168570, "dried thai chili, dried thai chilli, dried bird eye chili, dried bird eye chilli, japones chili, japanese dried chili"),
        .init(170497, """
            cheongyang pepper, cheongyang chili, korean green chili, korean green chili pepper, siling haba, siling green, \
            long green chili, green finger chili, thai green chili, thai green chilli, green bird eye chili
            """),
        .init(171329, """
            smoked paprika, smoke paprika, smoky paprika, smokey paprika, smoked paprika powder, spanish smoked paprika, \
            sweet smoked paprika, hot smoked paprika, sweet paprika, hot paprika, paprika powder, ground paprika, \
            hungarian paprika, paprica, hot paprika powder, hungarian paprika powder, kashmiri paprika, smoked paprika seasoning, \
            colorau, aji de color, aji color
            """),
        .init(171329, "pimenton", use: .spoonOrWeight),
        .init(171329, """
            pimenton ahumado, pimenton dulce, pimenton picante, pimenton agridulce, pimenton de la vera, pimenton molido, \
            pimenton en polvo, paprika ahumada, paprika dulce, paprika en polvo, paprika molida
            """),
        .init(171319, """
            ancho powder, ancho chilli powder, ancho pepper powder, ground ancho, ground ancho chile, ground ancho chili, \
            ground ancho pepper, ancho molido, chile ancho molido, chile ancho en polvo
            """),
        .init(171319, """
            chipotle chili powder, chipotle chile powder, chipotle chilli powder, chipotle pepper powder, ground chipotle, \
            ground chipotle chile, ground chipotle chili, ground chipotle pepper, chipotle molido, chipotle en polvo, \
            chile chipotle en polvo, smoked chili powder
            """),
        .init(171319, """
            guajillo powder, guajillo chile powder, guajillo chili powder, guajillo chilli powder, ground guajillo, \
            ground guajillo chile, guajillo molido, chile guajillo molido, chile guajillo en polvo
            """),
        .init(171319, """
            pasilla powder, pasilla chile powder, pasilla chili powder, ground pasilla, ground pasilla chile, \
            chile pasilla molido, chile pasilla en polvo, poblano powder
            """),
        .init(170932, """
            chile de arbol powder, arbol chile powder, arbol chili powder, ground arbol, ground arbol chile, \
            ground chile de arbol, chile de arbol en polvo, chile de arbol molido, chile de arbol flake
            """),
        .init(170932, "jalapeno powder, dried jalapeno flake, jalapeno en polvo"),
        .init(171329, "aji amarillo powder, aji panca powder, aji amarillo en polvo, aji panca en polvo"),
        .init(170932, "aji en polvo, aji picante en polvo, aji picante molido"),
        .init(170932, """
            chile piquin, chile pequin, piquin chile, piquin pepper, pequin pepper, chile piquin molido, chile piquin en polvo, \
            chiltepin, chiltepin pepper
            """),
        .init(171319, """
            ancho, dried ancho, ancho pepper, dried ancho pepper, ancho chilli, dried ancho chilli, ancho chile pepper, \
            ancho chili pepper, dried ancho chile pepper, ancho chile pod, chile ancho, chile ancho seco, mulato chile, \
            mulato chili, mulato pepper, dried mulato chile, chile mulato
            """, use: .spoonOnly),
        .init(169396, """
            ancho, dried ancho, ancho pepper, dried ancho pepper, ancho chilli, dried ancho chilli, ancho chile pepper, \
            ancho chili pepper, dried ancho chile pepper, ancho chile pod, chile ancho, chile ancho seco, mulato chile, \
            mulato chili, mulato pepper, dried mulato chile, chile mulato
            """, use: .notBySpoon),
        .init(1567889, """
            chile guajillo, chile guajillo seco, guajillo chilli, dried guajillo chilli, dried guajillo pepper, \
            guajillo chile pepper, guajillo chili pepper, dried guajillo chile pepper, guajillo chile pod, guajillo chili pod
            """, isStandIn: true),
        .init(168579, """
            pasilla chile, pasilla chili, pasilla chilli, dried pasilla, dried pasilla chile, dried pasilla chili, \
            dried pasilla pepper, chile pasilla, chile negro, nora, nora pepper, pimiento choricero seco
            """),
        .init(1661724, """
            new mexico chile, new mexico chili, dried new mexico chile, dried new mexico chili, dried new mexico red chile, \
            new mexico chile pod, new mexico chili pod, california chile, california chili, dried california chile, \
            california chile pod, chile california, red chile pod
            """, isStandIn: true),
        .init(168570, """
            chile arbol, chilli de arbol, arbol pepper, arbol chile pepper, dried arbol, dried arbol chile, dried arbol chili, \
            dried arbol pepper, dried chile de arbol, chile de arbol seco, chile japones
            """),
        .init(168570, """
            cascabel chile, cascabel chili, cascabel pepper, dried cascabel chile, chile cascabel, puya chile, puya pepper, \
            chile puya
            """),
        .init(168570, """
            dried chipotle, dried chipotle chile, dried chipotle chili, dried chipotle pepper, chipotle meco, chipotle morita, \
            chile chipotle seco, morita chile, morita chili, morita pepper, dried morita chile, chile morita
            """),
        .init(168570, "dried aji panca, aji panca seco, dried aji amarillo, dried aji mirasol, aji cacho de cabra"),
        .init(170931, """
            mixed peppercorn, rainbow peppercorn, peppercorn medley, peppercorn blend, pink peppercorn, crushed pink peppercorn, \
            green peppercorn, red peppercorn, tri color peppercorn, pink pepper corn, pimienta rosa, pimienta de colores, \
            mezcla de pimientas
            """),
        .init(170932, """
            new mexico chile powder, new mexico chili powder, new mexico red chile powder, ground new mexico chile, \
            hatch chile powder, hatch chili powder, hatch green chile powder, green chile powder, green chili powder, \
            california chile powder, california chili powder, chile colorado en polvo
            """),
        .init(170106, "finger chili, red finger chili, red finger chilli, finger hot pepper, long red chili, long red chilli, spur chili"),
        .init(1661724, "dried red chile pod, dried chile pod, chile pod", isStandIn: true)
    ]

    /// Indian and South Asian (owner-approved 2026-12-03).
    static let southAsianRows: [RecipeApprovedFood] = [
        .init(171324, "fenugreek powder, ground fenugreek, ground fenugreek seed, fenugreek seed powder, methi powder, methidana"),
        .init(170923, """
            ground cumin, cumin powder, powdered cumin, roasted cumin powder, roasted cumin, roasted cumin seed, whole cumin, \
            whole cumin seed, cummin, ground cummin, jeera seed, roasted jeera powder, geera, ground geera, comino, \
            comino molido, comino en polvo, comino entero, semilla de comino, ground comino
            """),
        .init(170922, """
            ground coriander seed, whole coriander seed, coriander seed powder, ground corriander, corriander powder, \
            sabut dhania, ground dhania, cilantro seed, semilla de cilantro, semilla de coriandro, coriandro molido, \
            cilantro molido, coriandro en polvo, coriandro en grano, semilla de culantro
            """),
        .init(169997, """
            hara dhania, dhaniya, dhania patta, kothmir, coriander stem, coriander stalk, cilantro stem, micro coriander, \
            cilanto, cilantro fresco, hoja de cilantro, rama de cilantro, ramita de cilantro, cilantro picado, dania, fresh dania
            """),
        .init(172231, """
            turmeric powder, tumeric, tumeric powder, ground tumeric, curcuma, curcuma molida, curcuma en polvo, curcuma powder, \
            palillo en polvo
            """),
        .init(170924, "sambar powder, sambar masala, sambar masala powder, sambhar powder, sambhar masala, sambar podi"),
        .init(170924, """
            madras curry powder, hot curry powder, mild curry powder, yellow curry powder, indian curry powder, \
            jamaican curry powder, japanese curry powder, malaysian curry powder, vietnamese curry powder, \
            sri lankan curry powder, meat curry powder, fish curry powder, curry spice, curry seasoning, curry en polvo, \
            masala curry powder, curry spice blend, indian curry seasoning, trini curry powder, madras powder, \
            katsu curry powder, red curry powder, jamaican curry
            """),
        .init(169231, "adrak, ginger julienne"),
        .init(169230, "lehsun, lahsun, lasun"),
        .init(171323, """
            saunf, sonf, sounf, saunf powder, roasted saunf, sombu, fennel powder, fennel seed powder, ground fennel, \
            ground fennel seed, semilla de hinojo, hinojo en grano, hinojo molido
            """),
        .init(172233, "shepu, shepu leaf"),
        .init(170929, """
            rai, black mustard seed, brown mustard seed, yellow mustard seed, mustard powder, dry mustard, dried mustard, \
            dry mustard powder, mustard seed powder, ground mustard seed, english mustard powder, yellow mustard powder, \
            mostaza en polvo, mostaza molida, semilla de mostaza
            """),
        .init(171330, """
            poppyseed, khus khus, khas khas, khuskhus, posto, white poppy seed, blue poppy seed, black poppy seed, \
            ground poppy seed, semilla de amapola
            """),
        .init(170150, "til, til seed, safed til, white til, black til, roasted til"),
        .init(172232, "tulsi, tulsi leaf"),
        .init(173475, "pudina, pudina leaf, pudina leave, fresh pudina, pudhina"),
        .init(170170, "dry coconut, dry coconut powder, dessicated coconut, copra, kopra, khopra, sukha nariyal")
    ]

    /// Middle Eastern and African (owner-approved 2026-12-03).
    static let middleEasternAndAfricanRows: [RecipeApprovedFood] = [
        .init(170934, """
            saffron thread, saffron strand, saffron powder, ground saffron, safron, kesar, kesar strand, spanish saffron, \
            azafran, hebra de azafran, azafran en hebras, azafran molido, azafran en hebra
            """),
        .init(171319, "harissa powder, harissa spice, harissa seasoning, harissa spice mix, harissa spice blend, dry harissa, dried harissa"),
        .init(171319, "berbere, berbere spice, berbere seasoning, berbere powder, berbere spice mix, berbere spice blend, ethiopian berbere"),
        .init(170932, "mitmita, mitmita spice"),
        .init(170919, "korarima, korerima, ethiopian cardamom, ground korarima"),
        .init(172232, "scent leaf, dried scent leaf, nchanwu, efirin, african basil"),
        .init(170924, """
            nigerian curry powder, african curry powder, cape malay curry powder, cape malay masala, durban curry powder, \
            durban masala, south african curry powder, mother in law masala, mother in law curry powder, leaf masala
            """)
    ]

    /// East and Southeast Asian (owner-approved 2026-12-03).
    static let eastAsianRows: [RecipeApprovedFood] = [
        .init(169231, """
            root ginger, young ginger, baby ginger, old ginger, ginger knob, ginger piece, jengibre, jengibre fresco, \
            raiz de jengibre, kion
            """),
        .init(168573, """
            lemongrass stem, lemon grass stem, frozen lemongrass, frozen chopped lemongrass, serai, tanglad, takrai, citronela, \
            zacate limon, hierba limon
            """),
        .init(172232, "kaprao, gaprao, grapao, bai krapow"),
        .init(169988, "chinese celery, leaf celery, kinchay"),
        .init(171831, "prepared wasabi, prepared wasabi paste"),
        .init(170929, "karashi powder, japanese mustard powder, korean mustard powder"),
        .init(169994, """
            garlic chive, chinese chive, chinese garlic chive, korean chive, buchu, nira, yellow chive, flowering chive, \
            snipped chive, snipped fresh chive, cebollino fresco, cebollino picado, cebollin, cebollino, cebollin picado, \
            ciboulette
            """)
    ]

    /// Mexican, Latin and Caribbean (owner-approved 2026-12-03).
    static let latinRows: [RecipeApprovedFood] = [
        .init(171315, """
            allspice berry, whole allspice, whole allspice berry, allspice powder, jamaican allspice, pimento berry, \
            pimento seed, ground pimento, jamaican pimento, pimienta de jamaica, pimienta gorda, pimienta dulce, \
            pimienta de olor, pimienta gorda molida, pimienta jamaica, pimienta de tabasco
            """),
        .init(171328, "mexican oregano, dried mexican oregano, oregano mexicano, dominican oregano, oregano dominicano"),
        .init(169398, "dried epazote, epazote leaf, epazote seco, epazote fresco, hoja de epazote, rama de epazote, ramita de epazote"),
        .init(170921, """
            dried cilantro, dry cilantro, dried cilantro leaf, dried cilantro flake, cilantro flake, freeze dried cilantro, \
            cilantro seco, cilantro deshidratado, cilantro en polvo
            """),
        .init(173475, "hierbabuena, hierba buena, yerbabuena, yerba buena, hoja de hierbabuena, rama de hierbabuena"),
        .init(172243, """
            taco seasoning packet, homemade taco seasoning, low sodium taco seasoning, mild taco seasoning, fajita seasoning mix, \
            fajita seasoning packet, burrito seasoning, enchilada seasoning, sazonador para tacos, sazonador de tacos, \
            condimento para tacos, sazonador para fajitas
            """),
        .init(173476, """
            chili seasoning, chilli seasoning, chili seasoning packet, homemade chili seasoning, white chili seasoning, \
            chili con carne seasoning, chilli con carne seasoning, chilli con carne mix
            """)
    ]

    /// European and American herbs (owner-approved 2026-12-03).
    static let herbsRows: [RecipeApprovedFood] = [
        .init(170917, """
            bay leaf, bay leave, dried bay leaf, dry bay leaf, fresh bay leaf, ground bay leaf, indian bay leaf, \
            turkish bay leaf, tej patta, tejpatta, laurel leaf, hoja de laurel, laurel, dried bay, ground bay, dried laurel leaf, \
            dahon ng laurel, laurel en polvo, mexican bay leaf
            """),
        .init(172239, """
            dry mint, dry mint leaf, mint powder, dried mint powder, dried peppermint, pudina powder, dried pudina, dry pudina, \
            menta seca, hierbabuena seca
            """),
        .init(170938, "wild thyme, dried wild thyme, lebanese thyme"),
        .init(171328, "turkish oregano, mediterranean oregano"),
        .init(170936, """
            summer savory, winter savory, dried summer savory, summer savoury, winter savoury, dried savory, dried savoury, \
            savory leaf, ajedrea, ajedrea seca
            """),
        .init(173475, "moroccan mint, nana mint"),
        .init(172232, """
            basil leaf, fresh basil, thai basil, thai basil leaf, thai sweet basil, holy basil, thai holy basil, sweet basil, \
            purple basil, lemon basil, genovese basil, albahaca, albahaca fresca, hoja de albahaca
            """),
        .init(171328, """
            oregano, dried oregano, dry oregano, ground oregano, oregano powder, oregano flake, dried oregano leaf, \
            greek oregano, oregano seco, oregano molido, oregano en polvo, oregeno
            """),
        .init(170918, "caraway, ground caraway, caraway powder, whole caraway seed, carraway, carraway seed, alcaravea, semilla de alcaravea"),
        .init(170937, "tarragon, french tarragon, taragon, terragon, estragon", use: .drySpoon),
        .init(170937, "dried tarragon, dried tarragon leaf, dry tarragon, ground tarragon, estragon seco"),
        .init(170938, "thyme, tyme, tomillo", use: .drySpoon),
        .init(170938, "dried thyme, dried thyme leaf, dry thyme, ground thyme, tomillo seco, tomillo molido, tomillo en polvo"),
        .init(173470, """
            lemon thyme, fresh lemon thyme, french thyme, english thyme, thyme stem, spring of thyme, hoja de tomillo, \
            tomillo fresco, rama de tomillo, ramita de tomillo
            """),
        .init(171333, "rosemary, romero", use: .drySpoon),
        .init(171333, "dry rosemary, ground rosemary, crushed rosemary, rosemary powder, romero seco, romero molido, romero en polvo"),
        .init(173473, """
            rosemary needle, fresh rosemary needle, rosemary stalk, rosemary stem, hoja de romero, romero fresco, rama de romero, \
            ramita de romero
            """),
        .init(170935, """
            dried sage, rubbed sage, dried rubbed sage, dried sage leaf, dried ground sage, dry sage, sage powder, powdered sage, \
            salvia, salvia seca, salvia molida
            """),
        .init(171317, "basil", use: .drySpoon),
        .init(171317, """
            dried basil, dried basil leaf, dry basil, dried sweet basil, ground basil, basil flake, basil powder, albahaca seca, \
            albahaca en polvo, tulsi powder, dried tulsi, dried thai basil, dried holy basil
            """),
        .init(170416, """
            curly parsley, curly leaf parsley, flat parsley, continental parsley, parsley stem, parsely, hoja de perejil, \
            ramita de perejil, perejil, perejil fresco, perejil picado, perejil liso, perejil rizado, rama de perejil
            """),
        .init(170930, """
            parsley flake, dried parsley flake, dry parsley, dry parsley flake, dried parsely, perejil seco, \
            perejil deshidratado, perejil en polvo
            """),
        .init(172233, """
            dill frond, fresh dill frond, dill sprig, dill stem, dill head, hoja de eneldo, eneldo, eneldo fresco, \
            rama de eneldo, ramita de eneldo
            """),
        .init(171322, "dried dill, dry dill, dry dill weed, dill tip, eneldo seco"),
        .init(170075, "dried chive, freeze dried chive, dry chive, cebollino seco"),
        .init(173475, "spearmint, garden mint, ramita de menta, ramita de hierbabuena, menta, menta fresca, hoja de menta"),
        .init(170928, "ground marjoram, dry marjoram, sweet marjoram, majoram, marjarom, mejorana, mejorana seca, mejorana molida"),
        .init(170920, "ground celery seed, whole celery seed, semilla de apio"),
        .init(173472, """
            horseradish, horse radish, horseradish root, fresh horseradish root, grated horseradish root, jarred horseradish, \
            hot horseradish, extra hot horseradish, rabano picante
            """),
        .init(170925, "semilla de eneldo"),
        .init(171318, "dry chervil, perifollo, perifollo seco")
    ]

    /// Blends and rubs (owner-approved 2026-12-03).
    static let blendsAndRubsRows: [RecipeApprovedFood] = [
        .init(170924, "vadouvan, vadouvan spice, vadouvan powder, vadouvan curry powder, french curry powder"),
        .init(171331, "poultry spice, poultry seasoning blend, bell's seasoning, bell's poultry seasoning")
    ]

    /// Dried onion, garlic, vegetables (owner-approved 2026-12-03).
    static let driedVegetablesRows: [RecipeApprovedFood] = [
        .init(171325, """
            dry garlic powder, dehydrated garlic powder, ajo en polvo, polvo de ajo, ajo granulado, ajo deshidratado, \
            garlic flake, dried garlic, dried garlic flake, dried minced garlic, minced dried garlic, dehydrated garlic, \
            dehydrated minced garlic, powdered garlic, granulated garlic powder, roasted garlic powder, garlic power, \
            garlic and onion powder, ajo en escamas
            """),
        .init(170002, """
            dried onion, dried onion flake, onion flake, dried minced onion, minced dried onion, dried chopped onion, \
            instant minced onion, dehydrated onion, dehydrated minced onion, dry minced onion, cebolla deshidratada, \
            cebolla en escamas, cebolla en hojuelas
            """),
        .init(171327, """
            powdered onion, granulated onion powder, roasted onion powder, shallot powder, onion power, cebolla en polvo, \
            polvo de cebolla, cebolla granulada
            """),
        .init(170082, "dried shallot, freeze dried shallot, dried minced shallot, dehydrated shallot"),
        .init(170485, "dried leek, freeze dried leek, dehydrated leek"),
        .init(170461, """
            tomato powder, sun dried tomato powder, sundried tomato powder, dehydrated tomato powder, freeze dried tomato powder, \
            tomate en polvo
            """),
        .init(168436, "shiitake powder, shiitake mushroom powder, ground shiitake"),
        .init(169373, """
            freeze dried bell pepper, freeze dried red pepper, dried bell pepper, dried red bell pepper, dehydrated bell pepper, \
            bell pepper flake
            """)
    ]

    /// Salts (owner-approved 2026-12-03).
    static let saltsRows: [RecipeApprovedFood] = [
        .init(173468, """
            kala namak, black salt, sendha namak, himalayan black salt, maldon salt, celtic salt, fleur de sel, pickling salt, \
            smoked salt, truffle salt, mushroom salt, chili salt, herb salt, herbamare, onion salt, sal, sal de mar, sal marina, \
            sal gruesa, sal kosher, sal rosa, sal fina
            """)
    ]

    /// Baking spices and flavourings (owner-approved 2026-12-03).
    static let bakingSpicesRows: [RecipeApprovedFood] = [
        .init(170926, """
            ginger powder, dried ginger, dried ginger powder, dry ginger powder, powdered ginger, ground dried ginger, sonth, \
            saunth, sonth powder, jengibre molido, jengibre en polvo, jengibre seco
            """),
        .init(171320, """
            cinnamon powder, cinnamon bark, cinnamon quill, cassia bark, ceylon cinnamon, saigon cinnamon, cinamon, dalchini, \
            dalchini stick, mexican cinnamon stick, canela, canela molida, canela en polvo, canela en rama, raja de canela, \
            rama de canela
            """),
        .init(171321, """
            whole clove, clove powder, dried clove, laung, lavang, clavo, clavo de olor, clavo molido, clavo entero, \
            clavo de especia, clavito de olor, clavo de olor molido, clavo en polvo
            """),
        .init(170919, """
            cardamom seed, whole cardamom, green cardamom powder, cardamon, ground cardamon, cardamon pod, elaichi, elachi, \
            elaichi powder, green elaichi, elaichi pod, cardamomo, cardamomo molido, vaina de cardamomo, cardamomo en polvo
            """),
        .init(170919, "badi elaichi, bari elaichi, black elaichi, brown cardamom, black cardamon, whole black cardamom"),
        .init(171326, """
            nutmeg powder, whole nutmeg, grated nutmeg, freshly grated nutmeg, fresh nutmeg, jaiphal, nuez moscada, \
            nuez moscada molida, nuez moscada rallada, nuez moscada en polvo
            """),
        .init(170927, "javitri, mace powder, mace blade, blade mace, blade of mace, whole mace, macis"),
        .init(171316, """
            aniseed, ground aniseed, aniseed powder, ground anise, ground anise seed, anis seed, anis en grano, anis verde, \
            anis molido, semilla de anis, matalahuga, matalahuva
            """),
        .init(167749, """
            lime peel, zest of lime, zest of a lime, zest of 1 lime, zest of one lemon, key lime zest, citrus zest, \
            grapefruit zest, yuzu zest, makrut lime zest, zest, ralladura de limon, ralladura de lima, cascara de limon, \
            piel de limon, corteza de limon
            """),
        .init(173471, """
            pure vanilla, mexican vanilla, madagascar vanilla extract, bourbon vanilla extract, vanila, \
            vanila extract, vainilla, vainilla liquida, extracto de vainilla, esencia de vainilla
            """),
        // A paste is another product (owner, 2026-12-04: Check).
        .init(173471, "vanilla paste, pasta de vainilla", isStandIn: true),
        .init(171332, """
            pumpkin spice, pumpkin pie seasoning, pumpkin pie spice mix, pumpkin pie spice blend, pumpkin spice mix, \
            pumpkin spice blend, ground pumpkin pie spice, especias para pay de calabaza, especias de calabaza
            """),
        .init(172236, """
            imitation vanilla, imitation vanilla extract, artificial vanilla, clear vanilla, clear vanilla extract, \
            vanilla flavoring, vanilla flavouring, vanilla flavor, vanilla flavour, vanilla emulsion, saborizante de vainilla, \
            aroma de vainilla
            """),
        .init(175041, "cream of tarter, creme of tartar, cream of tartare, creme tartar, cremor tartaro"),
        .init(172803, """
            baking powder, double acting baking powder, aluminum free baking powder, aluminium free baking powder, \
            baking powder aluminum free, gluten free baking powder, polvo de hornear, polvo para hornear, polvos de hornear, \
            levadura quimica, impulsor, polvo royal, levadura royal
            """),
        .init(169103, """
            orange twist, blood orange zest, tangerine zest, clementine zest, mandarin zest, satsuma zest, ralladura de naranja, \
            cascara de naranja, piel de naranja, corteza de naranja, ralladura de mandarina
            """),
        .init(175040, "bicarbonate, bicarbonato, bicarbonato de sodio, meetha soda, soda bicarb")
    ]

    /// The spice list.
    static let spiceList: [RecipeApprovedFood] = peppersRows + southAsianRows + middleEasternAndAfricanRows + eastAsianRows + latinRows
        + herbsRows + blendsAndRubsRows + driedVegetablesRows + saltsRows + bakingSpicesRows

    /// The rows of the list.
    static let spiceRows: Set<UUID> = Set(spiceList.compactMap(\.rowID))
}
