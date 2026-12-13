// RecipeApprovedFoods.swift
// AIProviders
//
// The catalog row the owner picked for a recipe's words (approved 2026-12-03, on the Ingredient picks page):
// "courgette" is USDA's zucchini with its skin, "chickpeas" the drained can, "rice" the dry grain. Looked up
// by the exact words before anything is searched (`RecipeFoodWording.entry(for:)`), by recipe imports only:
// the typed search and the editor's typeahead read none of it. This is the first list, as the second
// (`RecipeApprovedFoodsSecondList.swift`) corrected it. Left out on purpose: gochujang, mirin, gochugaru, everything
// bagel seasoning.
//
// FROZEN ENGLISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods`
// pins them, and `RecipeApprovedFoodsTests` that every row is in the shipped catalog.

import Foundation
import FernletDomainModel

/// Words the owner picked one catalog row for.
nonisolated struct RecipeApprovedFood: Sendable, Equatable {
    /// The row's FDC number; nil when the words count nothing (a seasoning blend, a sweetener without calories).
    let fdc: Int?
    /// The words, separated by commas, each in the singular.
    let words: String
    /// The row's catalog id, when no FDC number is it (Canada's, or a brand's).
    var row: String?
    /// When the words mean the row.
    var use = RecipeFoodWording.Use.always
    /// The row stands in for the food (a brand's, another cream): one to check.
    var isStandIn = false

    init(_ fdc: Int?, _ words: String, use: RecipeFoodWording.Use = .always, isStandIn: Bool = false) {
        self.fdc = fdc
        self.words = words
        self.use = use
        self.isStandIn = isStandIn
    }

    init(row: String, _ words: String, isStandIn: Bool = false) {
        self.init(nil, words, isStandIn: isStandIn)
        self.row = row
    }

    /// The row's catalog id.
    var rowID: UUID? { row.flatMap(UUID.init(uuidString:)) ?? fdc.flatMap(Self.rowID(fdc:)) }

    /// The catalog id of an FDC number's row.
    static func rowID(fdc: Int) -> UUID? {
        UUID(uuidString: "00000000-0000-5000-8000-" + String(repeating: "0", count: max(0, 12 - String(fdc).count)) + String(fdc))
    }
}

/// The owner's picks. See the file header.
nonisolated enum RecipeApprovedFoods {
    /// Vegetables (owner-approved 2026-12-03).
    static let vegetables: [RecipeApprovedFood] = [
        .init(170457, "tomato, vine tomato, beefsteak tomato"),
        .init(170457, "cherry tomato"),
        .init(170026, "potato, yukon gold potato, yukon potato, russet potato, red potato, new potato, baby potato, maris piper potato"),
        .init(168482, "sweet potato, kumara"),
        .init(169251, "mushroom, white mushroom, button mushroom"),
        .init(168434, "cremini mushroom, crimini mushroom, baby bella mushroom, chestnut mushroom, brown mushroom"),
        .init(169291, "zucchini, courgette, baby marrow"),
        .init(169228, "eggplant, aubergine, brinjal"),
        .init(169975, "cabbage, green cabbage, white cabbage, coleslaw mix, slaw mix"),
        .init(170005, "green onion, scallion, spring onion, salad onion"),
        .init(169230, "garlic, garlic clove"),
        .init(170427, "bell pepper, green pepper, green bell pepper, capsicum, green capsicum, sweet pepper"),
        .init(170108, "red bell pepper, red capsicum"),
        .init(170108, "red pepper", use: .notBySpoon),
        .init(170106, "chilli, red chilli, red chili, fresh chilli, chili pepper, thai chili, bird eye chilli"),
        .init(170497, "green chilli"),
        .init(2709792, "mixed green, spring mix, salad green, mixed leaf, salad leaf, mesclun"),
        .init(169387, "rocket"),
        .init(169961, "green bean, french bean, haricot vert, fine bean, runner bean"),
        .init(169998, "sweetcorn, corn kernel"),
        .init(170377, "broad bean, fava bean"),
        .init(168454, "swede, rutabaga"),
        .init(168450, "pumpkin puree, canned pumpkin, tinned pumpkin"),
        .init(169330, "broccoli floret"),
        .init(169986, "cauliflower rice, riced cauliflower, cauliflower floret")
    ]

    /// Herbs & spices (owner-approved 2026-12-03).
    static let herbsAndSpices: [RecipeApprovedFood] = [
        .init(169997, "fresh coriander, coriander leaf, green coriander, dhania, cilantro"),
        .init(169997, "coriander", use: .notByTeaspoon),
        .init(170922, "ground coriander, coriander powder"),
        .init(172233, "fresh dill"),
        .init(171322, "dill weed", use: .spoonOnly),
        .init(172233, "dill weed", use: .notBySpoon),
        .init(172233, "dill", use: .checkByTeaspoon),
        .init(173475, "mint, fresh mint, mint leaf, mint leaves"),
        .init(173468, "kosher salt, sea salt, flaky salt, pink salt, himalayan salt, rock salt, coarse salt, garlic salt, celery salt, seasoned salt"),
        .init(170931, "black pepper, ground pepper, ground black pepper, cracked black pepper, freshly ground black pepper, peppercorn"),
        .init(170931, "pepper", use: .spoonOnly),
        .init(170932, "red pepper flake, chili flake, chilli flake, crushed red pepper, crushed chilli, aleppo pepper"),
        .init(171319, "chilli powder, red chilli powder, kashmiri chilli powder, kashmiri chili powder, ancho chili powder, chipotle powder"),
        .init(170919, "ground cardamom, cardamom powder, cardamom pod, green cardamom, black cardamom"),
        .init(172243, "taco seasoning, fajita seasoning, taco mix"),
        .init(nil, RecipeCountsNothing.blends.joined(separator: ", ")),
        .init(173471, "vanilla, vanilla essence, pure vanilla extract"),
        // A paste is another product; the extract weighs its spoon (owner, 2026-12-04: Check).
        .init(173471, "vanilla bean paste", isStandIn: true),
        .init(171562, "chicken bouillon, bouillon cube, stock cube, chicken stock cube, bouillon powder, chicken bouillon powder, "
            + "stock powder, better than bouillon")
    ]

    /// Meat, fish & eggs (owner-approved 2026-12-03).
    static let meatFishAndEggs: [RecipeApprovedFood] = [
        .init(171052, "chicken, chicken piece, diced chicken"),
        .init(171054, "cooked chicken, shredded chicken, leftover chicken, chicken cooked"),
        .init(171077, "chicken breast, boneless skinless chicken breast, skinless chicken breast, chicken breast fillet, chicken fillet, "
            + "chicken cutlet, chicken tender, chicken tenderloin"),
        .init(2646171, "chicken thigh, boneless skinless chicken thigh, skinless chicken thigh, chicken thigh fillet"),
        .init(172373, "chicken drumstick, drumstick"),
        .init(172378, "chicken leg, chicken leg quarter, leg quarter"),
        .init(171116, "chicken mince, minced chicken, chicken breast mince"),
        .init(174036, "ground beef, beef mince, minced beef, mince, hamburger meat, burger mince"),
        .init(174030, "lean ground beef, lean beef mince, lean mince, lean minced beef"),
        .init(171790, "extra lean ground beef, extra lean beef mince, extra lean mince, 5% beef mince"),
        .init(171505, "ground turkey, turkey mince, minced turkey"),
        .init(172850, "lean ground turkey, lean turkey mince"),
        .init(2514745, "pork mince, minced pork, mince pork"),
        .init(2727570, "lamb mince, minced lamb"),
        .init(168277, "bacon, streaky bacon, bacon rasher, bacon strip, bacon lardon, lardon, smoked bacon"),
        .init(168295, "gammon, gammon joint, gammon steak"),
        .init(173864, "ham, cooked ham, deli ham, sliced ham"),
        .init(172934, "sausage, pork sausage, breakfast sausage, ground sausage, sausage meat, sausagemeat"),
        .init(171631, "italian sausage, hot italian sausage, sweet italian sausage, mild italian sausage, spicy italian sausage"),
        .init(173859, "chorizo, mexican chorizo, cooking chorizo"),
        .init(323121, "hot dog, frankfurter, hot dog sausage"),
        .init(171206, "stew beef, beef stew meat, stewing beef, braising steak, diced beef, stewing steak"),
        .init(168664, "brisket, beef brisket"),
        .init(167843, "pork shoulder, pork butt, boston butt"),
        .init(168286, "pork chop, pork loin chop, boneless pork chop"),
        .init(175167, "salmon, salmon fillet, salmon filet, fresh salmon"),
        .init(171955, "cod, cod fillet, cod loin, white fish, white fish fillet"),
        .init(334194, "tuna, canned tuna, tinned tuna, tuna in water, tuna in brine, tuna in spring water"),
        .init(174210, "shrimp, prawn, king prawn, tiger prawn, jumbo shrimp, raw prawn"),
        .init(171510, "duck breast", isStandIn: true),
        .init(172448, "tofu, firm tofu"),
        .init(2707451, "tvp, textured vegetable protein, soya mince, soy mince")
    ]

    /// Dairy (owner-approved 2026-12-03).
    static let dairy: [RecipeApprovedFood] = [
        .init(2705704, "cheese, shredded cheese, grated cheese, sliced cheese, cheese slice"),
        .init(171244, "italian blend cheese, italian cheese blend, pizza cheese, low moisture mozzarella, part skim mozzarella"),
        .init(171247, "parm, parmesan, parmesan cheese, grated parmesan"),
        .init(170848, "parmigiano, parmigiano reggiano, grana padano, parmesan block, parmesan rind"),
        .init(171249, "pecorino, pecorino romano, romano"),
        .init(173435, "goat cheese, goats cheese, chevre"),
        .init(170845, "mozz, shredded mozz, fresh mozzarella, bocconcini, buffalo mozzarella, mozzarella ball, mozzarella pearl"),
        .init(173418, "philadelphia, philly, soft cheese, philadelphia cream cheese", isStandIn: true),
        .init(169079, "light cream cheese, low fat cream cheese, reduced fat cream cheese, light philadelphia"),
        .init(1726641, "mascarpone", isStandIn: true),
        .init(2705748, "cottage cheese, full fat cottage cheese, 4% cottage cheese"),
        .init(2705422, "greek yogurt, plain greek yogurt, full fat greek yogurt, whole milk greek yogurt, greek style yogurt, greek yoghurt, "
            + "5% greek yogurt"),
        .init(2705424, "nonfat greek yogurt, fat free greek yogurt, 0% greek yogurt, skyr, icelandic yogurt"),
        .init(2705423, "2% greek yogurt, low fat greek yogurt, reduced fat greek yogurt"),
        .init(171284, "curd, dahi, plain yogurt, natural yogurt, yoghurt, plain yoghurt, natural yoghurt"),
        .init(172346, "margarine, vegan butter, plant butter, dairy free butter, baking spread"),
        .init(170859, "double cream, thickened cream, creme fraiche", isStandIn: true),
        .init(170857, "single cream, light cream, table cream, cooking cream, pouring cream, coffee cream"),
        .init(171255, "half and half, half & half"),
        .init(171257, "soured cream"),
        .init(171269, "skimmed milk, skim milk, fat free milk, nonfat milk"),
        .init(171267, "semi skimmed milk, semi-skimmed milk, reduced fat milk, half fat milk, 2% milk"),
        .init(171276, "evaporated milk"),
        .init(171272, "milk powder, powdered milk, dry milk, skimmed milk powder"),
        .init(2705412, "oat milk"),
        .init(2705405, "soy milk, soya milk"),
        .init(170173, "coconut milk, canned coconut milk, tinned coconut milk, full fat coconut milk, unsweetened coconut milk"),
        .init(170580, "coconut cream")
    ]

    /// Grains, bread, pasta & baking (owner-approved 2026-12-03).
    static let grainsAndBaking: [RecipeApprovedFood] = [
        .init(168894, "all purpose flour, plain flour, ap flour, white flour, plain white flour"),
        .init(168895, "self raising flour, self rising flour, sr flour"),
        .init(168893, "wholemeal flour, whole wheat flour, wholewheat flour, atta"),
        .init(169698, "cornflour, corn starch"),
        .init(174288, "gram flour, besan"),
        .init(168867, "cornmeal, polenta, yellow cornmeal"),
        .init(174928, "breadcrumb, dried breadcrumb, golden breadcrumb"),
        .init(175040, "bicarb, bicarbonate of soda, bicarb soda, bicarbonate soda"),
        .init(169655, "caster sugar, castor sugar, superfine sugar, white sugar, golden caster sugar"),
        .init(169656, "icing sugar, confectioner sugar, confectioners sugar"),
        .init(168877, "rice, white rice, jasmine rice, basmati rice, long grain rice, basmati, jasmine"),
        .init(168931, "arborio rice, risotto rice, sushi rice, carnaroli rice, short grain rice, calrose rice"),
        .init(168878, "cooked rice, cooked white rice, cooked jasmine rice, cooked basmati rice, day old rice, leftover rice, steamed rice"),
        .init(168874, "quinoa, dry quinoa"),
        .init(169699, "couscous"),
        .init(170688, "bulgur, bulgur wheat"),
        .init(173904, "oat, rolled oat, old fashioned oat, porridge oat, jumbo oat, oatmeal"),
        .init(169736, "spaghetti, penne, fusilli, rigatoni, farfalle, bow tie pasta, linguine, fettuccine, angel hair, macaroni, "
            + "elbow macaroni, cavatappi, orzo, shell pasta, pasta shell, rotini, ziti, tagliatelle, bucatini, ditalini, "
            + "lasagna noodle, lasagne sheet, dry pasta"),
        .init(169738, "whole wheat pasta, wholewheat pasta, wholemeal pasta, whole wheat spaghetti"),
        .init(168899, "gluten free pasta"),
        .init(169742, "rice noodle, rice vermicelli, pad thai noodle, rice stick noodle"),
        // Most "vermicelli noodles" are rice; Lebanese and Turkish ones are wheat (owner, 2026-12-04: Check).
        .init(169742, "vermicelli noodle", isStandIn: true),
        .init(172802, "wonton wrapper, dumpling wrapper, gyoza wrapper"),
        .init(2707598, "bread, white bread, sandwich bread, toast bread"),
        .init(2707682, "brioche, brioche bread"),
        .init(2707657, "burger bun, hamburger bun, bun, burger roll"),
        .init(174915, "pita, pita bread, pitta, pitta bread, flatbread"),
        .init(171845, "naan, naan bread, garlic naan"),
        .init(167535, "tortilla, flour tortilla, tortilla wrap, wrap, soft taco shell, flour wrap"),
        .init(175036, "corn tortilla"),
        .init(174987, "croissant"),
        .init(174947, "cake mix, yellow cake mix, vanilla cake mix"),
        .init(168146, "sugar free pudding mix, sugar free vanilla pudding mix, sugar free cheesecake pudding mix"),
        .init(167587, "milk chocolate, milk chocolate bar"),
        .init(172420, "green lentil, brown lentil, puy lentil, black lentil")
    ]

    /// Oils, sauces & cans (owner-approved 2026-12-03).
    static let oilsSaucesAndCans: [RecipeApprovedFood] = [
        .init(171413, "evoo, extra virgin olive oil, ev olive oil, light olive oil"),
        .init(2710180, "vegetable oil"),
        .init(172336, "rapeseed oil"),
        .init(171016, "toasted sesame oil"),
        .init(171430, "cooking spray, oil spray, olive oil spray, nonstick spray, non stick spray, spray oil"),
        .init(171186, "sriracha"),
        .init(174527, "hot sauce, frank hot sauce, frank red hot, louisiana hot sauce, cholula"),
        .init(170189, "tahini, tahini paste"),
        .init(172470, "pb, natural peanut butter, smooth peanut butter, crunchy peanut butter"),
        .init(1896109, "powdered peanut butter, peanut butter powder, pb2", isStandIn: true),
        .init(1900948, "red curry paste, thai curry paste, panang curry paste, massaman curry paste", isStandIn: true),
        // Green and yellow have believable rows of their own (owner, 2026-12-04).
        .init(1883660, "green curry paste", isStandIn: true),
        .init(743200, "yellow curry paste", isStandIn: true),
        .init(2710204, "mayo, kewpie mayo, japanese mayo, kewpie, real mayo"),
        .init(2710220, "light mayo, light mayonnaise, lighter mayo, reduced fat mayo"),
        .init(174523, "bbq sauce, bbq, barbeque sauce"),
        .init(171579, "pesto, basil pesto, green pesto"),
        .init(2705809, "alfredo sauce, alfredo"),
        .init(2709745, "marinara, marinara sauce, pasta sauce, tomato pasta sauce, spaghetti sauce, rao marinara"),
        .init(170460, "passata, tomato passata, sieved tomato"),
        .init(170459, "tomato puree", use: .spoonOrTube),
        .init(170460, "tomato puree"),
        .init(333281, "canned tomato, tinned tomato, canned diced tomato, fire roasted tomato, petite diced tomato"),
        .init(170457, "chopped tomato, diced tomato", use: .loose),
        .init(333281, "chopped tomato, diced tomato"),
        .init(173469, "apple cider vinegar, acv"),
        .init(174536, "chicken broth, chicken stock, low sodium chicken broth"),
        .init(171538, "beef broth, beef stock"),
        .init(171583, "vegetable broth, vegetable stock, veggie broth, veggie stock, veg stock"),
        .init(170277, "agave, agave syrup, agave nectar"),
        .init(169641, "jam, strawberry jam, raspberry jam, strawberry preserve, fruit preserve"),
        .init(173801, "chickpea, canned chickpea, tinned chickpea, garbanzo bean, canned garbanzo bean"),
        .init(2644285, "black bean, canned black bean, tinned black bean"),
        .init(175243, "kidney bean, red kidney bean, canned kidney bean"),
        .init(2644287, "cannellini bean, white bean, haricot bean, navy bean, canned white bean")
    ]

    /// Fruit, drinks & fitness (owner-approved 2026-12-03).
    static let fruitDrinksAndFitness: [RecipeApprovedFood] = [
        .init(171688, "apple, red apple, green apple, fuji apple, granny smith apple"),
        .init(2709242, "mango"),
        .init(173946, "blackberry"),
        .init(2709272, "berry, mixed berry, frozen berry, frozen mixed berry"),
        .init(171723, "craisin, dried cranberry"),
        .init(167749, "lemon zest, lime zest, zest of lemon, lemon rind"),
        .init(167772, "applesauce, unsweetened applesauce, apple sauce"),
        .init(170170, "desiccated coconut, unsweetened shredded coconut, coconut flake, unsweetened coconut"),
        .init(168586, "shredded coconut, sweetened shredded coconut, sweetened coconut"),
        .init(2710707, "water, hot water, warm water, cold water, boiling water, ice water, pasta water, reserved pasta water, tap water, "
            + "ice, ice cube"),
        .init(171890, "coffee, brewed coffee, black coffee"),
        .init(168746, "beer, lager, ale, stout, guinness"),
        .init(173180, "protein powder, whey protein, whey, vanilla protein powder, chocolate protein powder, vanilla whey protein, "
            + "whey protein powder, casein protein"),
        .init(2710743, "vegan protein powder, plant protein powder, pea protein"),
        .init(169599, "collagen, collagen peptide, collagen powder", isStandIn: true),
        .init(nil, RecipeCountsNothing.sweeteners.joined(separator: ", "))
    ]

    /// Every pick.
    static let all: [RecipeApprovedFood] = vegetables + herbsAndSpices + meatFishAndEggs + dairy + grainsAndBaking + oilsSaucesAndCans + fruitDrinksAndFitness + secondList + spiceList + ownWords + fourthList + fifthList
}
