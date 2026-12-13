// HouseholdGroceryLexicon.swift
// FernletHousehold
//
// The words `HouseholdGroceryNames` matches a basic with, in English and Spanish (household step 3c): which words only say the
// sort of a thing, how the catalog turns a name round, and what amounts are written in. MATCHING INPUTS: nothing here is shown
// or saved, every word is folded, and a wrong guess puts a thing on the other list, where the arrows fix it.

import FernletDomainModel
import Foundation

nonisolated extension HouseholdGroceryLexicon {
    /// What makes it another thing though the catalog says it after the comma: "Milk, chocolate", "Egg, white". By thing, all in
    /// the singular, for both languages: a name is read by the words of each.
    static let others: [String: Set<String>] = [
        "milk": ["chocolate", "buttermilk", "canned", "dry", "dried", "powdered", "evaporated", "condensed", "almond", "coconut", "soy", "rice", "oat",
                 "human", "goat", "sheep", "imitation", "substitute"],
        "egg": ["white", "yolk", "substitute", "duck", "goose", "quail"],
        "flour": ["almond", "coconut", "rice", "corn", "chickpea", "rye", "barley", "buckwheat", "potato", "tapioca", "cassava", "spelt", "soy", "oat"],
        "sugar": ["brown", "powdered", "maple"], "bread": ["crumb", "stuffing"], "garlic": ["powder"], "onion": ["powder", "ring"],
        "coffee": ["creamer", "substitute"], "rice": ["flour", "cake", "noodle"],
        "pepper": ["sweet", "bell", "hot", "banana", "jalapeno", "serrano", "ancho", "cayenne"],
        "leche": ["chocolate", "polvo", "condensada", "evaporada", "coco", "almendra", "soja", "soya", "avena", "arroz", "cabra", "oveja"],
        "huevo": ["clara", "yema", "pato", "codorniz"],
        "harina": ["almendra", "coco", "arroz", "maiz", "garbanzo", "centeno", "avena", "soja", "yuca"],
        "azucar": ["moreno", "morena", "glas"], "pan": ["rallado", "molido"], "ajo": ["polvo"], "cebolla": ["polvo"], "arroz": ["harina"]
    ]

    /// English.
    static let english = HouseholdGroceryLexicon(
        id: "en",
        leading: ["extra", "virgin", "whole", "skim", "skimmed", "semi", "fat", "low", "reduced", "free", "lowfat", "nonfat", "unsalted", "salted", "fresh",
                  "freshly", "organic", "large", "medium", "small", "jumbo", "all", "purpose", "plain", "white", "black", "wheat", "granulated", "table",
                  "kosher", "sea", "fine", "range", "cold", "pressed", "melted", "softened", "minced", "chopped", "sliced", "diced"],
        trailing: ["unsalted", "salted", "extra", "virgin", "fresh", "organic", "clove", "cloves", "to", "taste", "optional"],
        leadingOf: ["pepper": ["ground", "cracked"], "peppercorns": ["ground", "cracked"], "coffee": ["ground"], "sugar": ["caster"], "salt": ["flaky"]],
        aisles: ["spices", "leavening agents", "beverages", "seasonings"],
        turned: ["oil": "", "flour": "", "milk": ""], kindComesFirst: true,
        measures: ["clove", "cloves", "pinch", "dash", "can", "cans", "jar", "jars", "bunch", "bunches", "stick", "sticks", "bag", "bags", "box", "boxes", "package",
                   "packages", "packet", "packets", "bottle", "bottles", "carton", "cartons", "head", "heads", "handful", "loaf", "loaves", "dozen", "splash",
                   "drizzle", "knob", "roll", "rolls"],
        small: ["of", "a", "an", "about", "to", "the", "few", "some", "heaping", "level"],
        // Pepper is ground and peppers are vegetables.
        singular: { $0 == "peppers" ? $0 : FoodWordStem.of($0) })

    /// Spanish.
    static let spanish = HouseholdGroceryLexicon(
        id: "es",
        leading: ["grandes", "grande", "frescos", "frescas", "fresco", "fresca"],
        trailing: ["virgen", "extra", "entera", "entero", "desnatada", "semidesnatada", "descremada", "semidescremada", "sin", "con", "sal", "fresco", "fresca",
                   "frescos", "frescas", "grande", "grandes", "mediano", "mediana", "medianos", "medianas", "pequeno", "pequena", "pequenos", "pequenas",
                   "chico", "chica", "chicos", "chicas", "organico", "organica", "organicos", "organicas", "ecologico", "ecologica", "ecologicos", "ecologicas",
                   "blanco", "blanca", "blancos", "blancas", "negra", "molida", "fina", "comun", "corriente", "de", "trigo", "picado", "picada", "picados", "picadas",
                   "al", "gusto", "opcional"],
        leadingOf: [:],
        aisles: ["especias", "bebidas", "condimentos"],
        turned: ["aceite": "de", "harina": "de"], kindComesFirst: false,
        measures: ["diente", "dientes", "pizca", "pizcas", "chorrito", "chorro", "lata", "latas", "bote", "botes", "frasco", "frascos", "manojo", "manojos", "bolsa",
                   "bolsas", "caja", "cajas", "paquete", "paquetes", "botella", "botellas", "cabeza", "cabezas", "punado", "punados", "barra", "barras", "rollo",
                   "rollos", "docena", "docenas"],
        small: ["de", "del", "un", "una", "unos", "unas", "el", "la", "los", "las", "poco"],
        singular: { word in LanguagePack.pack(for: .spanish)?.singularForms(of: word).first ?? word })
}
