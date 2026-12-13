// RecipeApprovedFoodsFourthList.swift
// AIProviders
//
// The owner's fourth list (Ingredient picks page 4, approved 2026-12-04): other names for foods a recipe import did not
// know, brand names in ingredient lines, and the names a second audit of 1,200 made-up lines found. A stand-in is a close
// food where no row is the food itself; it is always to check. Product rows (in the shipped base or the on-demand file)
// are named where no plain food exists; without the on-demand file those words bind nothing, never another product.
// Left out on purpose (the owner's page): Velveeta by the cup, Knorr rice, Milo, Ribena, Kool-Aid, frozen udon packs,
// fish cake sheets, Bovril. "mms" is what "M&M's" is matched by.
//
// FROZEN ENGLISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods` pins them.

import Foundation
import FernletDomainModel

nonisolated extension RecipeApprovedFoods {
    /// Other names for foods (picks page 4, "Other names for foods in imported recipes" and "More other names").
    static let otherNames4: [RecipeApprovedFood] = [
        .init(174259, "urad dal, urad, black gram, split urad"),
        .init(174258, "glass noodle, cellophane noodle, bean thread, bean thread noodle, mung bean vermicelli"),
        .init(174258, "dangmyeon", isStandIn: true),
        .init(173736, "borlotti, borlotti bean, canned borlotti bean", isStandIn: true),
        .init(175189, "dried borlotti bean"),
        .init(2644287, "haricot blanc"),
        .init(173745, "dried haricot blanc"),
        .init(170288, "cancha, cancha corn, maiz cancha", isStandIn: true),
        .init(169985, "yuca, yucca root, manioc"),
        .init(168883, "sticky rice, glutinous rice"),
        .init(169711, "cooked sticky rice, cooked glutinous rice"),
        .init(168883, "sweet rice", isStandIn: true),
        .init(1104867, "mochiko, glutinous rice flour, sweet rice flour"),
        .init(168877, "poha, flattened rice, beaten rice", isStandIn: true),
        .init(2707429, "papadum, papadam, poppadom, papad, poppadum, pappadum"),
        .init(2709657, "gai lan, kai lan, gailan, kailan, chinese broccoli"),
        .init(172442, "doenjang", isStandIn: true),
        .init(2706366, "belacan, terasi", isStandIn: true),
        .init(2710168, "smen, niter kibbeh", isStandIn: true),
        .init(168894, "maida, maida flour"),
        .init(2710699, "calvados, pisco, grappa"),
        .init(2710703, "cachaca"),
        .init(2710704, "raki, ouzo, arak, aquavit, akvavit", isStandIn: true),
        .init(719244, "nooch", isStandIn: true),
        .init(169393, "vine leaf, vine leaves"),
        .init(172791, "kataifi, kataifi pastry, kataifi dough, kadayif, kadaif, shredded filo, shredded phyllo", isStandIn: true),
        .init(row: "00000000-0000-5000-8002-000000006995", "fromage blanc", isStandIn: true),
        .init(173954, "tart cherry, sour cherry, montmorency cherry"),
        .init(171718, "frozen tart cherry, frozen sour cherry"),
        .init(171562, "maggi cube, maggi stock cube, maggi bouillon cube, maggi chicken cube"),
        .init(2707569, "coconut yogurt, coconut yoghurt, coconut milk yogurt"),
        .init(171169, "au jus, au jus gravy mix, au jus mix"),
        .init(169291, "zucchini noodle, zoodle"),
        .init(170430, "gandule, gandules verdes"),
        // The second audit's names.
        .init(492571, "kecap manis, ketjap manis"),
        .init(170178, "candlenut, kemiri", isStandIn: true),
        .init(169664, "marshmallow creme, marshmallow cream, marshmallow fluff"),
        .init(174973, "vanilla wafer, nilla wafer"),
        .init(1862397, "japanese curry roux, curry roux, japanese curry block", isStandIn: true),
        .init(row: "ED33EF0E-EB56-4EBE-8A2B-F1347BC17D38", "pancit canton, canton noodle", isStandIn: true),
        .init(row: "54a95b67-898e-5e61-90d9-b31dec336ea4", "farofa", isStandIn: true),
        .init(row: "2f9eecc5-a7e2-5cdb-893d-40905ff7481f", "mct oil", isStandIn: true),
        .init(row: "6b01f9dc-93cd-5f72-b283-aef7d5167928", "kodiak cakes mix, kodiak cake mix, kodiak mix", isStandIn: true),
        .init(445318, "bagel thin, whole wheat bagel thin"),
        .init(row: "2e8d6f87-481f-5ec7-8c8c-d8d7dadd6048", "ultra filtered milk, ultra filtered whole milk", isStandIn: true),
        .init(row: "e602e379-2999-511d-859c-5394a776b5f6", "ultra filtered skim milk, ultra filtered nonfat milk, ultra filtered fat free milk", isStandIn: true),
        .init(row: "a510daab-acd8-5e7c-8401-326e133c4602", "lumpia wrapper, spring roll pastry", isStandIn: true),
        .init(1662091, "doubanjiang, chili bean paste, chili bean sauce, toban djan", isStandIn: true),
        .init(172237, "cane vinegar", isStandIn: true),
        .init(169301, "water spinach, kangkong"),
        .init(386631, "ranch seasoning, ranch seasoning mix, ranch dressing mix", isStandIn: true),
        .init(1859326, "crescent roll dough, crescent dough", isStandIn: true),
        .init(167839, "pork schnitzel, pork cutlet", isStandIn: true),
    ]

    /// Brand names in ingredient lines (picks page 4, "Brand names in imported recipes").
    static let brandNames4: [RecipeApprovedFood] = [
        .init(172470, "jif, skippy, jif peanut butter, skippy peanut butter"),
        .init(171403, "miracle whip"),
        .init(169583, "mms"),
        .init(174279, "maggi seasoning, maggi liquid seasoning"),
        .init(2708198, "frito, frito corn chip"),
        .init(169589, "snickers, snickers bar"),
        // A UK or Australian Mars bar is the US Milky Way.
        .init(168756, "mars bar"),
        .init(174117, "hershey syrup, hersheys syrup, hershey chocolate syrup"),
        .init(167587, "kiss, hershey kiss, hersheys kiss, chocolate kiss"),
        .init(171011, "crisco, crisco shortening, butter flavored crisco"),
        .init(2708167, "saltine, saltine cracker"),
        .init(2709422, "lays, lays chip, lays potato chip"),
        .init(2709752, "a1 sauce, a1 steak sauce"),
        .init(168556, "heinz ketchup, heinz tomato ketchup"),
        .init(171289, "kraft single, american cheese single"),
        .init(row: "00000000-0000-5000-8002-000000001267", "special k, special k cereal"),
        .init(171177, "top ramen"),
        .init(2705422, "fage, fage total, fage greek yogurt"),
        .init(2705424, "chobani, chobani yogurt, chobani greek yogurt"),
        .init(2705409, "silk almond milk, silk almondmilk"),
        .init(2705412, "oatly, oatly oat milk"),
        .init(168837, "karo, light karo, karo syrup, light karo syrup"),
        .init(168836, "dark karo, dark karo syrup"),
        .init(172243, "old el paso taco seasoning"),
        .init(2705590, "horlicks"),
        .init(173222, "ovaltine"),
        .init(2705588, "nesquik, nesquik powder"),
        .init(173235, "tang, tang powder, tang drink mix"),
    ]

    /// The fourth list, whole.
    static let fourthList: [RecipeApprovedFood] = otherNames4 + brandNames4
}
