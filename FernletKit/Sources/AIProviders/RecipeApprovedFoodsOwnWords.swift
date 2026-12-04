// RecipeApprovedFoodsOwnWords.swift
// AIProviders
//
// Foods the owner named in their own words (2026-12-03): gold, blonde and caramelized chocolate is white chocolate, browned
// butter is butter, barley miso is miso, and every dried shape of pasta is the dry pasta rigatoni and penne are. Toasted white
// chocolate and the shapes are the food itself; the others stand in, to check.
//
// FROZEN ENGLISH MATCHING INPUTS, singular, never shown: `LocalizationBoundaryTests.frozenRecipeApprovedFoods` pins them.

import Foundation
import FernletDomainModel

nonisolated extension RecipeApprovedFoods {
    /// The owner's own words for a row, beside the three lists.
    static let ownWords: [RecipeApprovedFood] = [
        .init(167571, "toasted white chocolate, roasted white chocolate"),
        .init(167571, "gold chocolate, blond chocolate, blonde chocolate, caramelized white chocolate, caramelised white chocolate", isStandIn: true),
        .init(173410, "brown butter, browned butter", isStandIn: true),
        .init(172442, "barley miso, barley miso paste", isStandIn: true),
        .init(169736, "radiatori, radiatore, orecchiette, campanelle, casarecce, caserecce, mafaldine, mafalda, reginette, paccheri, pappardelle, conchiglie, conchigliette, conchiglioni, "
            + "trottole, capellini, gigli, strozzapreti, trofie, acini di pepe, cascatelle, cascatelli, lumache, lumaconi, malloreddus, gnocchetti sardi, stelline, stelle, fregola, fregula, "
            + "cavatelli, garganelli, calamarata, mezze maniche, mezze rigatoni, mezzi rigatoni, mezze penne, tortiglioni, rotelle, ruote, anelletti, anelli, ditali, tubetti, tubettini, "
            + "risoni, pastina, sedani, sedanini, pipe rigate, pipette, chifferi, gomiti, gramigna, maltagliati, quadrucci, creste di gallo, croxetti, perciatelli, pici, bigoli, "
            + "spaghetti alla chitarra, scialatielli, spaghettini, thin spaghetti, linguettine, lasagnette, fusilli lunghi, fusilli bucati, busiate, penne rigate, penne lisce, pennette, "
            + "mostaccioli, ziti rigati, rigatoncini, riccioli, trenne, torchietti, torchio, festoni, fideo, elbow, elbow pasta, pasta elbow, small shell, medium shell, large shell, jumbo shell, "
            + "small pasta shell, medium pasta shell, large pasta shell, jumbo pasta shell, bow tie, bowtie, bowtie pasta, pasta bow, pasta bow tie, wagon wheel, wagon wheel pasta, pasta wheel, "
            + "spiral pasta, pasta spiral, star pasta, pasta star, alphabet pasta, manicotti shell, manicotti pasta, cannelloni tube, cannelloni pasta"),
        .init(169736, "vermicelli, vermicelli pasta", isStandIn: true)
    ]
}
