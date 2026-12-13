// RecipeAgreedSizesSecondList.swift
// FernletDomainModel
//
// The owner's second list of agreed weights (approved 2026-12-03 on Ingredient picks page 2), as data like the first
// (`RecipeAgreedSize`). They are weights only: a figure a catalog row states names it (`cited`), and the line keeps the
// row it is bound to; `fdc` only where that row is the food itself. `isOwners` marks the ones picked knowing that row's own portion is another.
//
// FROZEN ENGLISH MATCHING INPUTS, compared with a line's singular words and never shown:
// `LocalizationBoundaryTests.frozenRecipeApprovedFoods` pins them by a digest.

import Foundation

nonisolated extension RecipeAgreedSize {
    /// What a vegetable, herb or fruit is counted by (second list, owner-approved 2026-12-03).
    static let grown3: [RecipeAgreedSize] = [
        .init("bunch", "broccoli rabe, rapini, broccoli raab", 437, isOwners: true, cited: 170382),
        .init("each", "baby bok choy, baby pak choi, pak choi, pak choy, bok choi", 100, isOwners: true),
        .init("head", "baby bok choy, baby pak choi", 100, isOwners: true),
        .init("each", "poblano, poblano pepper", 80, isOwners: true),
        .init("each", "guajillo, guajillo chile, guajillo chili, guajillo pepper", 6, isOwners: true),
        .init("each", "scotch bonnet, scotch bonnet pepper, habanero, habanero pepper", 10, isOwners: true),
        .init("each", "mini sweet pepper, mini pepper, mini bell pepper", 28, isOwners: true),
        .init("each", "mini cucumber", 90, isOwners: true),
        .init("each", "avocado", 136, isOwners: true, cited: 171706),
        .init("each", "beefsteak tomato", 182, isOwners: true, cited: 170457),
        .init("each", "corn cob", 102, isOwners: true, cited: 169998),
        .init("slice", "tomato", 20, isOwners: true, cited: 170457),
        .init("each", "large sweet potato", 235, isOwners: true, cited: 2709697),
        .init("each", "medium sweet potato", 150, isOwners: true, cited: 2709697),
        .init("each", "small sweet potato", 80, isOwners: true, cited: 2709697),
        .init("each", "lemon zest, lemon rind, zest lemon", 6, isOwners: true),
        .init("each", "lime zest, zest lime", 4, isOwners: true),
        .init("each", "orange zest, orange rind, zest orange", 12, isOwners: true)
    ]

    /// What a food is sold in (second list, owner-approved 2026-12-03).
    static let cans3: [RecipeAgreedSize] = [
        .init("can", "lentil", 254, isOwners: true, net: 425),
        .init("can", "sweetcorn", 260, isOwners: true, net: 325),
        .init("can", "hominy", 265, isOwners: true, net: 439),
        .init("can", "corned beef", 340, isOwners: true),
        .init("can", "spam", 340, isOwners: true),
        .init("can", "water chestnut", 142, isOwners: true, net: 227),
        .init("can", "heart palm", 220, isOwners: true, net: 397),
        .init("can", "jackfruit, young jackfruit, green jackfruit", 280, isOwners: true, net: 567),
        .init("can", "mandarin orange, mandarin", 175, isOwners: true, net: 312),
        .init("can", "pineapple, pineapple chunk, pineapple ring, crushed pineapple", 567, isOwners: true),
        .init("can", "peach, pear", 425, isOwners: true),
        .init("can", "ackee", 280, isOwners: true, net: 540),
        .init("can", "table cream, media crema", 225, isOwners: true),
        .init("can tube", "crescent roll", 227, isOwners: true),
        .init("can", "grand biscuit", 462, isOwners: true),
        .init("can", "cinnamon roll", 352, isOwners: true),
        .init("can", "tuna oil", 171, isOwners: true, cited: 173708),
        .init("can", "coke, coca cola, cola, pepsi", 370, isOwners: true, cited: 174852),
        .init("tube", "tomato paste", 128, isOwners: true),
        .init("tube", "tomato puree", 200, isOwners: true),
        .init("jar", "curry paste", 200, isOwners: true),
        .init("bottle", "beer, lager, ale, stout, guinness", 356, cited: 168746)
    ]

    /// What a food is sold in (second list, owner-approved 2026-12-03).
    static let packs3: [RecipeAgreedSize] = [
        .init("package", "smoked salmon", 113, isOwners: true),
        .init("package", "turkey bacon", 340, isOwners: true),
        .init("package", "hot dog, frankfurter", 397, isOwners: true),
        .init("container", "ricotta, cottage cheese, sour cream", 425, isOwners: true),
        .init("container tub", "hummus", 283, isOwners: true),
        .init("tub", "cream cheese, mascarpone", 227, isOwners: true),
        .init("tub", "creme fraiche", 200, isOwners: true),
        .init("each package", "boursin", 150, isOwners: true),
        .init("each", "burrata", 125, isOwners: true),
        .init("each", "camembert", 250, isOwners: true),
        .init("wheel", "brie", 227, isOwners: true),
        .init("package", "halloumi", 225, isOwners: true),
        .init("package", "feta", 200, isOwners: true),
        .init("package", "paneer", 226, isOwners: true),
        .init("package", "tofu", 397, isOwners: true),
        .init("package", "silken tofu", 349, isOwners: true),
        .init("package", "cherry tomato", 250, isOwners: true),
        .init("package", "mushroom", 250, isOwners: true),
        .init("package", "strawberry", 400, isOwners: true),
        .init("package", "raspberry, blueberry", 150, isOwners: true),
        .init("bag", "frozen fry, french fry, frozen french fry, tater tot, hash brown", 907, isOwners: true),
        .init("bag", "stir fry vegetable, pepper onion", 397, isOwners: true),
        .init("bag", "shredded lettuce", 227, isOwners: true),
        .init("bag", "arugula, rocket, watercress", 142, isOwners: true),
        .init("package", "gnocchi", 500, isOwners: true),
        .init("package", "tortellini, ravioli", 255, isOwners: true),
        .init("package", "filo, filo pastry, phyllo, phyllo dough, filo dough, phyllo pastry", 454, isOwners: true),
        .init("carton", "egg", 604, isOwners: true, cited: 748967),
        .init("nest", "egg noodle, noodle", 60, isOwners: true),
        .init("nest", "rice noodle, vermicelli, rice vermicelli, vermicelli noodle", 50, isOwners: true),
        .init("loaf", "sourdough, sourdough bread, french bread, crusty bread", 454, isOwners: true),
        .init("bar", "dark chocolate", 100, isOwners: true)
    ]

    /// What meat, fish, bread and dough are cut or portioned as (second list, owner-approved 2026-12-03).
    static let cuts3: [RecipeAgreedSize] = [
        .init("fillet", "cod, haddock, white fish, pollock, halibut, hake, red snapper, snapper", 170, isOwners: true),
        .init("fillet", "sole, plaice, flounder", 163, isOwners: true, fdc: 174196),
        .init("fillet", "smoked mackerel", 75, isOwners: true),
        .init("fillet", "chicken breast", 272, isOwners: true),
        .init("slice rasher strip", "thick cut bacon", 38, isOwners: true),
        .init("slice rasher strip", "streaky bacon", 18, isOwners: true),
        .init("slice rasher strip", "center cut bacon, centre cut bacon", 21, isOwners: true),
        .init("sheet each", "ready rolled puff pastry", 320, isOwners: true),
        .init("sheet each", "oven ready lasagna noodle, oven ready lasagna sheet, no boil lasagna noodle", 16, isOwners: true),
        .init("leaf sheet", "gelatine, gelatin", 2, isOwners: true),
        .init("cube each", "oxo cube", 5.9, isOwners: true),
        .init("each", "stock pot", 28, isOwners: true),
        .init("scoop", "ice cream, vanilla ice cream", 66, isOwners: true, cited: 167575),
        .init("scoop", "whey isolate, whey protein isolate, whey powder, chocolate whey, vanilla whey, casein, casein powder", 31, isOwners: true),
        .init("shot each", "espresso", 30, isOwners: true, cited: 171891),
        .init("shot", "vodka, tequila, rum, gin, whiskey, whisky, bourbon", 42, isOwners: true, cited: 2710700)
    ]

    /// One piece of meat or fish (second list, owner-approved 2026-12-03).
    static let pieces3: [RecipeAgreedSize] = [
        .init("each", "cod loin", 140, isOwners: true),
        .init("each", "shrimp, prawn", 12, isOwners: true),
        .init("each", "large shrimp, large prawn", 14, isOwners: true),
        .init("each", "extra large shrimp, extra large prawn", 16, isOwners: true),
        .init("each", "jumbo shrimp, jumbo prawn", 20, isOwners: true),
        .init("each", "colossal shrimp, colossal prawn", 25, isOwners: true),
        .init("each", "31 40 shrimp, 31 40 prawn", 13, isOwners: true),
        .init("each", "26 30 shrimp, 26 30 prawn", 16, isOwners: true),
        .init("each", "21 25 shrimp, 21 25 prawn", 20, isOwners: true),
        .init("each", "16 20 shrimp, 16 20 prawn", 25, isOwners: true),
        .init("each", "king prawn", 10, isOwners: true),
        .init("each", "tiger prawn, tiger shrimp", 15, isOwners: true),
        .init("each", "steak, beef steak, sirloin steak, rump steak", 227, isOwners: true),
        .init("each", "ribeye, ribeye steak, rib eye steak, rib eye, ny strip steak, new york strip steak", 283, isOwners: true),
        .init("each", "filet mignon, fillet steak, tenderloin steak, beef tenderloin steak", 170, isOwners: true, cited: 171767),
        .init("each", "lamb chop, lamb loin chop", 79, isOwners: true, cited: 172551),
        .init("each", "lamb shank", 240, isOwners: true),
        .init("each", "duck leg", 150, isOwners: true),
        .init("each", "duck breast", 180, isOwners: true),
        .init("each", "bone chicken thigh, skin chicken thigh", 140, isOwners: true),
        .init("each", "rotisserie chicken", 500, isOwners: true),
        .init("each", "chipolata, chipolata sausage", 30, isOwners: true),
        .init("each", "veggie burger, vegetarian burger, vegan burger, beyond burger, impossible burger, plant based burger, beyond burger patty, plant based burger patty", 113, isOwners: true),
        .init("link each", "vegan sausage, veggie sausage, vegetarian sausage, beyond sausage", 76, isOwners: true),
        .init("each", "lobster tail", 100, isOwners: true, cited: 2706349),
        .init("each", "scallop, sea scallop, king scallop", 15, isOwners: true, cited: 174220)
    ]

    /// One of a bread, dough or biscuit (second list, owner-approved 2026-12-03).
    static let pieces4: [RecipeAgreedSize] = [
        .init("each", "hot cross bun", 65, isOwners: true),
        .init("each", "bread roll, crusty roll", 60, isOwners: true),
        .init("each", "hawaiian roll", 28, isOwners: true),
        .init("each", "pizza dough", 454, isOwners: true),
        .init("each", "pizza base, pizza crust", 283, isOwners: true),
        .init("each", "rice cake", 9, isOwners: true, cited: 170250),
        .init("each", "crumpet", 48, isOwners: true),
        .init("each", "scone", 70, isOwners: true, cited: 2707808),
        .init("each", "poppadom, papad", 9, isOwners: true, fdc: 2707429),
        .init("each", "black cardamom, black cardamom pod", 1, isOwners: true)
    ]

    /// Cups and spoons (second list, owner-approved 2026-12-03).
    static let cups3: [RecipeAgreedSize] = [
        .init("cup", "labneh", 240, isOwners: true),
        .init("cup", "diced tomato, chopped tomato", 180, isOwners: true, cited: 170457),
        .init("cup", "frozen mixed vegetable, mixed vegetable, mixed veg, frozen vegetable", 135, isOwners: true),
        .init("cup", "orzo", 168, isOwners: true),
        .init("cup", "macaroni, elbow macaroni, elbow noodle, elbow", 122, isOwners: true, cited: 169736),
        .init("cup", "fusilli, rotini", 96, isOwners: true, cited: 169736),
        .init("cup", "bisquick, baking mix", 120, isOwners: true),
        .init("cup", "pancake mix, kodiak", 120, isOwners: true),
        .init("cup", "ham, diced ham, cubed ham", 140, isOwners: true, cited: 167875),
        .init("cup", "light mozzarella, low fat mozzarella, reduced fat mozzarella", 113, isOwners: true, cited: 171244),
        .init("cup", "fat free cottage cheese", 226, isOwners: true, cited: 172182),
        .init("cup", "vanilla greek yogurt, flavored greek yogurt, flavoured greek yogurt", 245, isOwners: true, cited: 2705422),
        // Loose frozen shreds weigh what their bags say; cooked hash browns keep USDA's cup (owner, 2026-12-04).
        .init("cup", "frozen hash brown, shredded hash brown, frozen shredded hash brown", 85, isOwners: true),
        .init("cup", "hash brown", 210, isOwners: true, cited: 170043),
        .init("cup", "kalamata olive", 135, isOwners: true, cited: 2710090),
        .init("cup", "pickled jalapeno", 136, isOwners: true, cited: 169766),
        .init("cup", "pico de gallo, pico gallo", 256, isOwners: true, cited: 2709736),
        .init("cup", "chocolate chip", 168, isOwners: true, cited: 167976),
        .init("cup", "snap pea, sugar snap pea, snow pea, mangetout", 63, isOwners: true, cited: 170010),
        .init("cup", "cooked pasta", 140, isOwners: true, cited: 2708357),
        .init("cup", "graham cracker crumb, graham crumb", 84, isOwners: true, cited: 174957),
        .init("cup", "protein powder, whey, whey protein", 97, isOwners: true, cited: 173180),
        .init("cup", "vegan protein powder, plant protein powder, pea protein", 97, isOwners: true),
        .init("cup", "apple cider", 248, isOwners: true, cited: 2709319)
    ]

    /// Spoons (second list, owner-approved 2026-12-03).
    static let spoons3: [RecipeAgreedSize] = [
        .init("tbsp", "golden syrup", 20, isOwners: true),
        .init("tbsp", "pb2 powder, pb fit, pbfit, powdered pb, pb powder, peanut powder, powdered peanutbutter", 6.5, isOwners: true),
        .init("tbsp", "coconut sugar", 12, isOwners: true),
        .init("tbsp", "chili oil, chilli oil, chili crisp, chilli crisp", 14, isOwners: true),
        .init("tbsp", "gochujang", 20, isOwners: true),
        .init("tsp", "sambal oelek", 5, isOwners: true),
        .init("tbsp", "harissa, chipotle paste, chili garlic sauce, chilli garlic sauce", 15, isOwners: true),
        .init("tbsp", "tamarind paste", 18, isOwners: true),
        .init("tbsp", "ginger garlic paste, garlic paste, ginger paste", 15, isOwners: true),
        .init("tbsp", "anchovy paste", 16, isOwners: true),
        .init("tbsp", "balsamic glaze", 18, isOwners: true),
        .init("tbsp", "furikake", 7, isOwners: true),
        .init("tbsp", "lemon curd, mango chutney", 20, isOwners: true),
        .init("tbsp", "dijon, dijon mustard, wholegrain mustard, whole grain mustard, english mustard", 15, isOwners: true),
        .init("tbsp", "mustard seed", 10.5, isOwners: true),
        .init("tbsp", "psyllium husk", 5, isOwners: true),
        .init("tsp", "matcha powder, matcha", 2, isOwners: true),
        .init("tsp", "better than bouillon", 6, isOwners: true),
        .init("tbsp", "whipped cream cheese", 10, isOwners: true, cited: 173418),
        .init("tbsp", "agave, agave syrup, agave nectar", 20, isOwners: true, cited: 2710282),
        // The owner's picks page 4 (2026-12-04).
        .init("cup", "freeze dried strawberry", 25, isOwners: true),
        .init("tbsp", "crispy garlic, crispy fried garlic", 5, isOwners: true),
        .init("tub can container", "frosting, vanilla frosting, chocolate frosting", 462, isOwners: true, cited: 169620),
        .init("packet", "au jus, au jus gravy mix, au jus mix", 28, isOwners: true),
        .init("packet", "ranch seasoning, ranch seasoning mix, ranch dressing mix", 28, isOwners: true),
        .init("cup", "vital wheat gluten", 120, isOwners: true),
        .init("cup", "cacao nib", 120, isOwners: true),
        .init("jar", "maraschino cherry", 140, isOwners: true, net: 283),
        .init("each", "jumbo scallop, jumbo sea scallop", 30, isOwners: true, cited: 174220),
        .init("cup", "zucchini noodle, zoodle", 113, isOwners: true, cited: 169291),
        .init("each", "kiss, hershey kiss, hersheys kiss, chocolate kiss", 4.6, isOwners: true),
        .init("each", "injera", 127, fdc: 2707796),
        .init("each", "mars bar", 58, isOwners: true, cited: 168756),
        .init("each", "bagel thin", 50, isOwners: true, cited: 445318),
        .init("each", "lumpia wrapper", 25, isOwners: true),
        .init("each", "pork schnitzel, pork cutlet", 185, fdc: 167839),
        .init("block cube", "curry roux, japanese curry roux, japanese curry block", 20, isOwners: true, cited: 1862397),
        .init("can", "gandule", 257, isOwners: true, fdc: 170430),
        .init("slice", "thick sourdough, thick sourdough bread", 43, isOwners: true, cited: 2707646),
        .init("handful", "nut, mixed nut, almond, walnut, pecan, cashew, pistachio, hazelnut, peanut, macadamia nut, pine nut", 30, isOwners: true),
        .init("handful", "berry, mixed berry, blueberry, strawberry, raspberry, blackberry", 80, isOwners: true)
    ]

    /// The owner's nine picks of 2026-12-13.
    static let picks5: [RecipeAgreedSize] = [
        .init("head", "pak choi, pak choy, bok choi", 200, isOwners: true),
        // Whole leaves: USDA's peppermint, 1.6 g a tablespoon. Chopped mint keeps its row's cup.
        .init("cup", "mint, spearmint, peppermint", 25, isOwners: true),
        .init("glass", "milk", 244, isOwners: true, cited: 171265),
        .init("can", "gandules verde", 257, isOwners: true, fdc: 170430)
    ]

    /// The second list.
    static let secondList: [RecipeAgreedSize] = grown3 + cans3 + packs3 + cuts3 + pieces3 + pieces4 + cups3 + spoons3 + picks5
}
