// RecipeApprovedFoodsSecondList.swift
// AIProviders
//
// The owner's second list of recipe words (approved 2026-12-03 on Ingredient picks page 2), as data like the first
// (`RecipeApprovedFoods`): recipe imports only. Left out on purpose: everything bagel seasoning, ranch seasoning and
// low carb tortillas.
//
// FROZEN ENGLISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods`
// pins them and `RecipeApprovedFoodsTests` that every row is in the shipped catalog.

import Foundation

nonisolated extension RecipeApprovedFoods {
    /// Vegetables (owner-approved 2026-12-03, second list).
    static let vegetables2: [RecipeApprovedFood] = [
        .init(168442, "frozen fry, frozen french fry, french fry, frozen chip, oven chip, frozen oven chip, oven fry"),
        .init(170026, "salad potato, floury potato, baking potato, king edward potato, king edward, jersey royal, spud, aloo"),
        .init(168398, "frozen corn"),
        .init(169214, "tinned sweetcorn, canned sweetcorn"),
        .init(170000, "red onion, spanish onion, white onion"),
        .init(168409, "english cucumber, continental cucumber, seedless cucumber"),
        .init(170390, "pak choi, pak choy, bok choi, baby pak choi, baby bok choy"),
        .init(169998, "corn on the cob, cob of corn, sweetcorn cob"),
        .init(170047, "tater tot, frozen tater tot, potato puff"),
        .init(169255, "portobello, portabello mushroom, portobello cap"),
        .init(170010, "mangetout, mange tout, sugar snap pea, snap pea, sugar snap"),
        .init(168573, "lemongrass, lemongrass stalk, lemon grass"),
        .init(169396, "ancho chile, ancho chili, dried ancho chile, dried ancho chili"),
        .init(170106, "scotch bonnet, scotch bonnet pepper, habanero, habanero pepper, fresno chile, fresno pepper, red chile, red chile pepper"),
        .init(169145, "beetroot, raw beetroot"),
        .init(168421, "cavolo nero, black kale, tuscan kale, dinosaur kale"),
        .init(170402, "christophene, cho cho, christophine"),
        .init(170471, "mixed vegetable, mixed veg, frozen mixed veg, frozen veg, frozen vegetable mix"),
        .init(169986, "gobi, phool gobi"),
        .init(169260, "bhindi"),
        .init(169247, "little gem, baby gem, gem lettuce, baby gem lettuce"),
        .init(168451, "daikon, mooli"),
        .init(170381, "rapini, broccoli rabe, cime di rapa, friarielli"),
        .init(1567889, "guajillo, guajillo chile, dried guajillo chile, guajillo chili, dried guajillo, dried guajillo chili, guajillo pepper", isStandIn: true),
        .init(452133, "dried porcini, porcini, dried porcini mushroom, porcini mushroom, dried cep", isStandIn: true)
    ]

    /// Herbs & spices (owner-approved 2026-12-03, second list).
    static let herbsAndSpices2: [RecipeApprovedFood] = [
        .init(171325, "granulated garlic, garlic granule"),
        .init(168570, "dried chilli, dried red chilli, dried chili, dried red chili, dried red chile, arbol chile, chile de arbol"),
        .init(172239, "dried mint"),
        .init(170416, "flat leaf parsley, italian parsley"),
        .init(170923, "jeera, jeera powder, zeera"),
        .init(171327, "granulated onion, onion granule"),
        .init(172231, "haldi, haldi powder"),
        .init(170922, "dhania powder, dhania seed, dhaniya powder"),
        .init(171324, "methi seed, methi dana")
    ]

    /// Meat, fish & eggs (owner-approved 2026-12-03, second list).
    static let meatFishAndEggs2: [RecipeApprovedFood] = [
        .init(174220, "scallop, sea scallop, king scallop, bay scallop, diver scallop, jumbo scallop"),
        .init(2727574, "sirloin, beef sirloin, rump steak, rump, steak, beef steak"),
        .init(171447, "whole chicken, whole roasting chicken, roasting chicken"),
        .init(172385, "bone in chicken thigh, bone in skin on chicken thigh, chicken thigh bone in, chicken thigh skin on"),
        .init(172847, "99% lean ground turkey, 99/1 ground turkey, 99 lean ground turkey, extra lean ground turkey, "
            + "turkey breast mince, 2% turkey mince"),
        .init(171206, "stew meat, stewing meat, casserole steak, beef stew chunk, stewing beef chunk"),
        .init(168220, "diced pork, stewing pork, pork cube"),
        .init(168249, "pork fillet, pork tenderloin fillet"),
        .init(169190, "lean ground pork, lean pork mince, lean minced pork, 5% pork mince, extra lean pork mince"),
        .init(2727573, "fillet steak, beef fillet, filet mignon, beef filet, beef tenderloin, beef tenderloin steak"),
        .init(row: "00000000-0000-5000-8002-000000001893", "baby back rib, back rib"),
        .init(174190, "saltfish, salt fish, salt cod, bacalao, dried salt cod, bacalhau"),
        .init(171110, "canned chicken breast, tinned chicken breast, chunk chicken breast"),
        .init(174287, "veggie burger, vegan burger, vegetarian burger, plant based burger, beyond burger, impossible burger, "
            + "plant based burger patty"),
        .init(row: "53A00790-1CB9-4918-82F3-C4190C9B3652", "beyond beef, beyond meat, beyond mince, beyond ground beef", isStandIn: true),
        .init(175180, "cooked prawn, cooked king prawn, cooked tiger prawn, cooked peeled prawn"),
        .init(2705879, "prosciutto, parma ham, prosciutto di parma, prosciutto crudo"),
        .init(174183, "anchovy, anchovy fillet"),
        .init(2646173, "topside, beef topside, topside joint, beef topside joint, london broil"),
        .init(172934, "chipolata, pork chipolata, dinner sausage"),
        .init(174269, "vegan sausage, veggie sausage, vegetarian sausage, beyond sausage"),
        .init(175159, "sushi grade tuna, sashimi grade tuna")
    ]

    /// Dairy (owner-approved 2026-12-03, second list).
    static let dairy2: [RecipeApprovedFood] = [
        .init(2705723, "string cheese, cheese stick, cheese string"),
        .init(170847, "light mozzarella, low fat mozzarella, reduced fat mozzarella, lite mozzarella"),
        .init(2705424, "non fat greek yoghurt, non-fat greek yoghurt"),
        .init(171246, "1/3 less fat cream cheese, one third less fat cream cheese"),
        .init(170868, "cool whip, whipped topping, frozen whipped topping, dream topping"),
        .init(172182, "light cottage cheese, reduced fat cottage cheese, lowfat cottage cheese"),
        .init(170580, "canned coconut cream, tinned coconut cream"),
        .init(171288, "fiesta blend, four cheese mexican blend, taco cheese, taco blend cheese"),
        .init(172175, "stilton, bleu cheese, bleu cheese crumble, dolcelatte"),
        .init(167687, "cool whip lite, lite cool whip, light whipped topping, sugar free cool whip, fat free cool whip, light cool whip"),
        .init(328637, "tasty cheese, aussie tasty cheese"),
        .init(2705746, "cotija, cotija cheese")
    ]

    /// Grains, bread, pasta & baking (owner-approved 2026-12-03, second list).
    static let grainsAndBaking2: [RecipeApprovedFood] = [
        .init(167976, "chocolate chip, mini chocolate chip, semisweet chip, plain chocolate chip"),
        .init(170250, "rice cake, plain rice cake, brown rice cake, lightly salted rice cake"),
        .init(173734, "dried black bean, dry black bean"),
        .init(173744, "dried kidney bean, dry kidney bean, dried red kidney bean, rajma"),
        .init(175199, "dried pinto bean, dry pinto bean"),
        .init(173745, "dried white bean, dried navy bean, dry navy bean, dried haricot bean, dry white bean"),
        .init(173758, "dried black eyed pea, dry black eyed pea, dried black eyed bean"),
        .init(172428, "split pea, dried split pea"),
        // The Canadian row names no colour (owner, 2026-12-04: Check; same energy as the green row).
        .init(row: "00000000-0000-5000-8002-000000003394", "yellow split pea", isStandIn: true),
        .init(172436, "toor dal, tur dal, arhar dal, toovar dal, toor daal"),
        .init(167932, "shortcrust pastry, shortcrust, pie crust, refrigerated pie crust, shortcrust pastry sheet, "
            + "sweet shortcrust pastry, ready rolled shortcrust pastry, premade pie crust"),
        .init(172791, "filo pastry, filo, filo dough, phyllo, phyllo pastry, filo sheet, filo pastry sheet"),
        .init(2261420, "ground almond, almond meal"),
        .init(169694, "masa harina, masa, maseca, corn masa, instant masa"),
        .init(2707646, "sourdough, sourdough bread, sourdough toast, sourdough slice"),
        .init(2707610, "french bread, crusty bread, baguette, french baguette, french stick, french loaf, crusty white bread, crusty loaf"),
        .init(172688, "wholemeal bread, brown bread, wholemeal toast"),
        .init(169593, "cacao powder, raw cacao powder, cacao, raw cacao, unsweetened cacao powder"),
        .init(169731, "noodle, egg noodle nest"),
        .init(169727, "fresh pasta, fresh egg pasta, fresh tagliatelle, fresh fettuccine, fresh linguine, fresh pappardelle, fresh spaghetti"),
        .init(169737, "cooked spaghetti, cooked macaroni, cooked penne, cooked elbow macaroni, cooked orzo, leftover pasta"),
        .init(169736, "pasta noodle, rigatoni noodle, penne noodle, short pasta, lasagna sheet, oven ready lasagna noodle, "
            + "oven ready lasagna sheet, no boil lasagna noodle, lasagna noodle oven ready, gemelli, elbow noodle"),
        .init(169738, "whole grain pasta, wholegrain pasta"),
        .init(168878, "microwave rice, ready rice, pouch rice, microwavable rice, 90 second rice, precooked rice, "
            + "uncle ben ready rice, pouch microwave rice, minute rice cup"),
        .init(171177, "ramen, ramen noodle, instant ramen, instant ramen noodle, ramen noodle block, packet ramen"),
        .init(2708455, "rice krispies, rice krispie, crisped rice cereal, puffed rice cereal, rice crispy"),
        .init(167959, "popcorn, plain popcorn"),
        .init(168784, "pudding mix, instant pudding mix, instant vanilla pudding mix, vanilla instant pudding mix, vanilla pudding"),
        .init(172437, "pigeon pea, gungo pea, canned pigeon pea"),
        .init(170684, "arrowroot, arrowroot powder, arrowroot starch"),
        .init(172718, "oreo, oreo cookie, oreo biscuit"),
        .init(2708166, "rice paper wrapper, rice paper sheet, spring roll rice paper, rice paper spring roll wrapper, summer roll wrapper"),
        .init(169709, "minute rice"),
        .init(172790, "ready rolled puff pastry, puff pastry sheet, all butter puff pastry, ready made puff pastry"),
        .init(174284, "masoor dal, red dal, masoor daal"),
        .init(2709957, "black eyed bean, black eye bean, blackeye bean, tinned black eyed bean"),
        .init(169773, "potsticker, gyoza, frozen dumpling, frozen gyoza, frozen potsticker, asian dumpling, pork dumpling"),
        .init(174957, "graham cracker crumb, graham crumb"),
        .init(174924, "fresh breadcrumb, soft breadcrumb, white breadcrumb, fresh white breadcrumb, stale bread, day old bread, "
            + "fresh bread crumb"),
        .init(168775, "jello, jello mix, jello powder, flavored gelatin, jell-o, gelatin dessert mix"),
        .init(169693, "sugar free jello, sugar free jello mix, sugar free gelatin, sugar free jell-o, sugar free jelly crystal"),
        .init(172704, "pound cake, madeira cake"),
        .init(row: "00000000-0000-5000-8002-000000004397", "glace cherry, candied cherry"),
        .init(169715, "suji, sooji, rava, rawa, semolina flour, durum wheat semolina, semola, semola rimacinata"),
        .init(172821, "ladyfinger, lady finger, sponge finger, savoiardi, boudoir biscuit"),
        .init(171844, "chapati, roti, chapatti, rotli, phulka"),
        .init(167535, "street taco tortilla, mini flour tortilla, mini tortilla"),
        .init(row: "B63C0093-57B9-4FF4-A498-3165BDDB95FA", "bisquick, all purpose baking mix, baking mix, bisquick mix", isStandIn: true),
        .init(2710289, "nutella"),
        // Lotus's own spread, which ships with the app (owner, 2026-12-04: picks page 4 choice 2).
        .init(1884413, "biscoff spread, cookie butter, lotus biscoff spread, speculoos spread, biscoff cookie butter", isStandIn: true),
        .init(173756, "chana dal, channa dal, chana daal, kala chana, split chickpea"),
        .init(174256, "moong dal, mung dal, yellow moong dal, moong daal, split moong dal"),
        .init(2708453, "corn flake, cornflake, crushed cornflake, kellogg corn flake"),
        .init(2708461, "granola"),
        .init(174081, "whole wheat wrap, wholemeal wrap, wholewheat wrap, wholemeal tortilla, whole wheat flour tortilla"),
        .init(172806, "italian breadcrumb, seasoned breadcrumb, italian style breadcrumb, italian bread crumb, italian seasoned breadcrumb")
    ]

    /// Oils, sauces & cans (owner-approved 2026-12-03, second list).
    static let oilsSaucesAndCans2: [RecipeApprovedFood] = [
        .init(170054, "canned tomato sauce, tinned tomato sauce"),
        .init(171560, "beef stock cube, beef oxo cube, oxo cube, beef bouillon, beef bouillon powder, beef stock powder, "
            + "beef stock pot, beef better than bouillon, beef bouillon granule"),
        .init(171562, "chicken stock powder, chicken powder, chicken bouillon granule, chicken stock pot, chicken oxo cube, "
            + "chicken seasoning powder"),
        .init(171613, "vegetable stock cube, veggie stock cube, vegetable bouillon, vegetable bouillon cube, veg stock cube, "
            + "vegetable stock powder, vegetable bouillon powder, vegetable stock pot, vegetable oxo cube"),
        .init(174277, "light soy, dark soy, soy, light soy sauce, dark soy sauce, soya sauce"),
        .init(172442, "miso paste, white miso, white miso paste, red miso, red miso paste, yellow miso paste"),
        .init(row: "E3408596-0B7F-4AB9-8FA0-52D75D37BAC0", "golden syrup, lyle golden syrup", isStandIn: true),
        .init(168820, "treacle, black treacle, dark treacle"),
        .init(468051, "dijon, dijon mustard, smooth dijon mustard, french mustard", isStandIn: true),
        .init(170053, "rotel, ro tel"),
        .init(171146, "cream of chicken"),
        .init(171155, "cream of mushroom"),
        .init(174527, "redhot, frank redhot sauce, frank's red hot sauce, red hot sauce"),
        .init(row: "3D5248E2-E140-4F23-9D62-AB8838A309E3", "chipotle in adobo, chipotle pepper in adobo, chipotle pepper in adobo sauce, chipotle chile in adobo, "
            + "chipotle in adobo sauce, chipotle pepper, canned chipotle", isStandIn: true),
        .init(169641, "apricot jam, apricot preserve, blueberry jam, blackberry jam, fig jam, seedless raspberry jam, "
            + "mixed berry jam, forest fruit jam, fruit of the forest jam, cherry jam, peach preserve, plum jam, "
            + "jam of choice"),
        .init(171430, "fry light, frylight, avocado oil spray, coconut oil spray, 1 cal spray, low calorie cooking spray, cooking oil spray"),
        .init(1896109, "pb2 powder, pb fit, pbfit, powdered pb, pb powder, peanut powder, powdered peanutbutter", isStandIn: true),
        .init(167717, "marmite, vegemite, yeast extract, promite"),
        .init(171565, "gravy granule, bisto, bisto gravy granule, brown gravy mix, gravy mix, gravy powder, instant gravy, "
            + "beef gravy granule, onion gravy granule, brown gravy packet"),
        .init(171410, "groundnut oil"),
        .init(170459, "tomato puree concentrate, concentrated tomato puree, double concentrate tomato puree, tomato concentrate, "
            + "double concentrated tomato paste, double concentrated tomato puree"),
        .init(174279, "liquid aminos, bragg liquid aminos, soy aminos"),
        .init(170189, "sesame paste, chinese sesame paste, toasted sesame paste")
    ]

    /// Fruit, drinks & fitness (owner-approved 2026-12-03, second list).
    static let fruitDrinksAndFitness2: [RecipeApprovedFood] = [
        .init(173180, "chocolate protein, vanilla protein, chocolate whey, vanilla whey, chocolate whey protein, whey isolate, "
            + "whey protein isolate, casein, casein powder, unflavored protein powder, unflavoured protein powder, "
            + "strawberry protein powder, cookies and cream protein powder, whey powder, peanut butter protein powder, "
            + "salted caramel protein powder"),
        .init(170562, "sunflower seed, hulled sunflower seed, raw sunflower seed, shelled sunflower seed"),
        .init(173185, "wine"),
        .init(171893, "instant coffee, instant espresso, espresso powder, instant espresso powder, coffee granule, "
            + "instant coffee granule, coffee powder, instant coffee powder"),
        .init(171891, "espresso, shot of espresso, espresso shot, double espresso, brewed espresso"),
        .init(171724, "currant"),
        .init(170556, "pumpkin seed, pepita, raw pumpkin seed, hulled pumpkin seed, shelled pumpkin seed, green pumpkin seed"),
        .init(169414, "ground flaxseed, flaxseed meal, ground flax, flax meal, flaxseed, linseed, milled flaxseed, "
            + "golden flaxseed, ground flax seed, milled linseed"),
        .init(170148, "hemp heart"),
        .init(174683, "red grape, green grape, seedless grape, red seedless grape, green seedless grape, black grape, white grape"),
        .init(169103, "orange zest, orange rind, grated orange zest, zest of orange"),
        .init(174852, "coke, coca cola, cola, pepsi"),
        .init(174122, "hot chocolate mix, hot chocolate powder, drinking chocolate, hot cocoa mix, cocoa mix"),
        .init(171688, "cooking apple, bramley, tart apple, baking apple"),
        .init(170150, "white sesame seed, black sesame seed, toasted white sesame seed"),
        .init(170567, "flaked almond, almond flake, toasted flaked almond, toasted almond flake"),
        .init(169910, "mango puree"),
        .init(168746, "red beer, amber ale, ipa, pilsner, wheat beer, craft beer, porter"),
        .init(169134, "pomegranate seed, pomegranate aril")
    ]

    /// The second list.
    static let secondList: [RecipeApprovedFood] = vegetables2 + herbsAndSpices2 + meatFishAndEggs2 + dairy2 + grainsAndBaking2 + oilsSaucesAndCans2 + fruitDrinksAndFitness2
}
