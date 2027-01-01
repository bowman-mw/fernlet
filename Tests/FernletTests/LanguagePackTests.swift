import Foundation
import Testing
import FernletDomainModel

/// Every language beyond English has a well-formed matching pack (localization plan §5.2).
///
/// The packs are the modular half of Phase 3: a new language is a `LanguagePack+<Language>.swift`
/// and one line in `LanguagePack.pack(for:)`, and no engine changes. These checks are what make that
/// safe: a key the engines' fold would never produce can never match, so a pack written with an
/// accent or a capital letter in a key would silently do nothing.
struct LanguagePackTests {

    @Test func everyLanguageButEnglishHasAPack() {
        #expect(LanguagePack.pack(for: .english) == nil)
        for language in FernletLanguage.allCases where language != .english {
            #expect(LanguagePack.pack(for: language)?.language == language, "\(language) has no pack")
        }
        #expect(LanguagePack.all.map(\.language) == FernletLanguage.allCases.filter { $0 != .english })
    }

    @Test func everyPackFillsItsFoodTextTables() {
        for pack in LanguagePack.all {
            #expect(!pack.unitSpellings.isEmpty, "\(pack.language): no unit words")
            #expect(!pack.mealJoiners.isEmpty, "\(pack.language): no word for \"and\"")
            #expect(!pack.mealCompanions.isEmpty, "\(pack.language): no word for \"with\"")
            // A Vietnamese noun has one form, so that pack has no plural rule to give.
            #expect(!pack.pluralRules.isEmpty || pack.language == .vietnamese, "\(pack.language): no plural rule")
        }
    }

    @Test func everyKeyIsAlreadyInTheFoldedFormTheEnginesLookUp() {
        for pack in LanguagePack.all {
            let words = Array(pack.unitSpellings.keys) + Array(pack.countWords) + pack.quantityConnectors
                + pack.mealJoiners + pack.mealCompanions + pack.companionModifiers + pack.joinedDishNames
            for word in words {
                #expect(word == LanguagePack.folded(word) && !word.isEmpty, "\(pack.language): \"\(word)\" is not folded")
            }
            for rule in pack.pluralRules {
                #expect(rule.suffix == LanguagePack.folded(rule.suffix) && !rule.suffix.isEmpty)
            }
        }
    }

    /// The food words every engine rule rests on (`FoodWordTable`): folded keys of a few words, and English
    /// values that are never themselves keys, so reading a text twice changes nothing.
    @Test func everyPacksFoodWordsAreWellFormed() {
        for pack in LanguagePack.all {
            let table = pack.foodWords
            #expect(!table.common.isEmpty, "\(pack.language): no food words")
            #expect(table.regional[table.defaultRegion] != nil || table.regional.isEmpty)
            for region in table.regional.keys {
                let words = table.words(inRegion: region)
                for (key, value) in words {
                    #expect(key == LanguagePack.folded(key) && !key.isEmpty, "\(pack.language): \"\(key)\" is not folded")
                    #expect(key.split(separator: " ").count <= FoodWordTable.maximumPhraseWords, "\(key)")
                    #expect(value == LanguagePack.folded(value), "\(pack.language): \"\(value)\" is not folded")
                    let again = FoodQueryTranslation.english(
                        for: value, languages: InputLanguages([pack.language], localization: "\(pack.language.rawValue)-\(region)"))
                    #expect(again == value, "\(pack.language): \"\(key)\" reads \"\(value)\", which reads \"\(again)\"")
                }
            }
            // A word countries read differently is each country's, never also the common one.
            for (region, words) in table.regional {
                let shared = Set(words.keys).intersection(table.common.keys)
                #expect(shared.isEmpty, "\(pack.language) \(region): \(shared.sorted())")
            }
        }
    }

    @Test func everyPackFillsItsScreenTermsInTheFormTheScreensNormalizeTo() {
        for pack in LanguagePack.all {
            #expect(!pack.clinicalStems.isEmpty, "\(pack.language): no clinical-language terms")
            #expect(!pack.blockedNameStems.isEmpty, "\(pack.language): no blocked name terms")
            let terms = pack.clinicalStems + pack.clinicalWholeWords + pack.blockedNameStems + pack.blockedNameWholeWords
            for term in terms {
                // Both screens strip every separator and fold accents, so a term must be lowercase letters and
                // digits: plain ASCII ones, or Chinese characters, which neither screen changes.
                #expect(!term.isEmpty && term.allSatisfy { ($0.isLetter || $0.isNumber) && ($0.isASCII || ChineseTextSpacing.holdsHan(String($0))) && !$0.isUppercase },
                        "\(pack.language): \"\(term)\" cannot match normalized text")
            }
            // A whole word that is also a stem would be read twice; one list says how a term matches.
            #expect(Set(pack.clinicalStems).isDisjoint(with: pack.clinicalWholeWords))
            #expect(Set(pack.blockedNameStems).isDisjoint(with: pack.blockedNameWholeWords))
        }
    }

    @Test func noPackShadowsAnEnglishUnitOrReadsAConnectorAsAUnit() {
        for pack in LanguagePack.all {
            #expect(Set(pack.unitSpellings.keys).isDisjoint(with: RecipeUnit.englishSpellings.keys), "\(pack.language)")
            let connectors = Set(pack.mealJoiners + pack.mealCompanions + pack.quantityConnectors)
            #expect(connectors.isDisjoint(with: pack.unitSpellings.keys), "\(pack.language)")
            #expect(connectors.isDisjoint(with: pack.countWords), "\(pack.language)")
        }
    }

    @Test func everyProtectedDishNameCarriesOneOfThePacksConnectors() {
        for pack in LanguagePack.all {
            let connectors = Set(pack.mealJoiners + pack.mealCompanions)
            for name in pack.joinedDishNames {
                #expect(name.split(separator: " ").contains { connectors.contains(String($0)) },
                        "\(pack.language): \"\(name)\" protects nothing")
            }
        }
    }

    @Test func foldingIsLocaleIndependentAndCollapsesWhitespace() {
        #expect(LanguagePack.folded("  Cucharadíta\t SOPERA ") == "cucharadita sopera")
        #expect(LanguagePack.folded("Porción") == "porcion")
        #expect(LanguagePack.folded("İ") == LanguagePack.folded("i"))
    }
}
