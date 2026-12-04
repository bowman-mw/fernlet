import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold
@testable import FernletSocial
import FernletUI

/// The joining screens' words and the choices they make from who is there (household step 2c, spec section 15):
/// the approved English verbatim with the drawings' samples, the sentences that change with one person or
/// several, the serious prompts and which refusal raises which, the ask's card from the exchange's ask, and
/// that every DEBUG test scene has a screen.
@Suite struct HouseholdJoinScreensTests {
    private let rae = HouseholdJoinCandidate(id: "rae", face: HouseholdJoinFace(name: "Rae"), relation: .friend)
    private let mia = HouseholdJoinCandidate(id: "mia", face: HouseholdJoinFace(name: "Mia"), relation: .friend)
    private let samNew = HouseholdJoinCandidate(id: "sam", face: HouseholdJoinFace(name: "Sam"), relation: .newToThisDevice)

    private func plain(_ resource: LocalizedStringResource) -> String { String(localized: resource) }

    // MARK: - The approved English, screen by screen

    @Test func theStartAndShareSheetsSayTheApprovedWords() {
        #expect(plain(HouseholdJoinCopy.startRow) == "Start a household")
        #expect(plain(HouseholdJoinCopy.startRowDetail) == "For people who live together")
        #expect(plain(HouseholdJoinCopy.addTo("Maple Street")) == "Add to Maple Street")
        #expect(plain(HouseholdJoinCopy.startLine) == "People you live with. Everyone joins in person and says yes on their own device.")
        #expect(plain(HouseholdJoinCopy.keptInSyncDetail) == "Recipes, products, groceries, home gym, the house")
        #expect(plain(HouseholdJoinCopy.onlyTogether) == "Only when you're together")
        #expect(plain(HouseholdJoinCopy.neverDetail) == "What you ate, goals, workouts, Private")
        #expect(plain(HouseholdJoinCopy.syncedNote) == "Synced through iCloud. Only the household can read it.")
        #expect(plain(HouseholdJoinWording.askButton(["Rae", "Sam"])) == "Ask Rae and Sam")
        #expect(plain(HouseholdJoinWording.askButton([])) == "Ask", "nobody ticked: the dimmed Ask")
        #expect(plain(HouseholdJoinWording.shareTitle("Maple Street")) == "How does Maple Street share food?")
        #expect(plain(HouseholdJoinWording.shareTitle("  ")) == "How you share food", "no name yet: the section's own words")
        #expect(plain(HouseholdJoinCopy.basicsDetail) == "Roommates: milk and oil for everyone, dinners your own")
        #expect(plain(HouseholdJoinCopy.shareNote) == "Anyone can change it later, and everyone sees the change.")
    }

    @Test func theAskedSheetSaysJoinedOrNotYetAndNeverANo() {
        #expect(plain(HouseholdJoinCopy.askedTitle(HouseholdJoinCopy.names(["Rae", "Sam"]))) == "Asked Rae and Sam")
        // Lists of three are joined by the locale's own list format, as the road trip's names are: "Rae, you and Sam",
        // or "Rae, you, and Sam" where the locale writes the serial comma.
        let three = HouseholdJoinCopy.names(["Rae", "you", "Sam"])
        #expect(HouseholdJoinWording.inFrontLabel(others: ["Rae", "Sam"]) == "\(three) in front of the house")
        #expect(HouseholdJoinWording.inFrontLabel(others: ["Mia"]) == "Mia and you in front of the house")
        #expect(plain(HouseholdJoinCopy.askedNoteStarting("Maple Street"))
                == "Each says yes on their own device. Maple Street starts with the first yes. You can ask again any time you're together.")
        #expect(plain(HouseholdJoinCopy.joined) == "Joined" && plain(HouseholdJoinCopy.notYet) == "Not yet")
        #expect(HouseholdJoinWording.withYou(["Rae", "Sam"], you: "you") == ["Rae", "you", "Sam"])
        #expect(HouseholdJoinWording.withYou([String](), you: "you") == ["you"])
    }

    @Test func theAskSaysWhoAskedAndWhoLivesThere() {
        let card = HouseholdAskCard(householdName: "Maple Street", host: HouseholdJoinFace(name: "Mike"),
                                    residents: [HouseholdJoinFace(name: "Mike")], alsoAsked: ["Sam"], sharing: .mostMeals)
        #expect(plain(HouseholdJoinCopy.askTitle("Maple Street")) == "Join Maple Street?")
        #expect(HouseholdJoinWording.askLine(card) == "Mike asked you and Sam, here in person. So far, Mike lives there.")
        #expect(HouseholdJoinWording.insideLabel(residents: ["Mike"]) == "Mike in the house")
        #expect(plain(HouseholdJoinWording.sharingLine(.mostMeals)) == "They share most meals.")
        #expect(plain(HouseholdJoinCopy.recipesStayYours) == "Your recipes stay yours. You choose which ones to put in.")
        #expect(plain(HouseholdJoinCopy.leaveAnyTime) == "You can leave any time, and nobody is told.")
        let two = HouseholdAskCard(householdName: "Maple Street", host: HouseholdJoinFace(name: "Mike"),
                                   residents: [HouseholdJoinFace(name: "Mike"), HouseholdJoinFace(name: "Rae")], alsoAsked: [],
                                   sharing: .basics)
        #expect(HouseholdJoinWording.askLine(two) == "Mike asked you, here in person. So far, Mike and Rae live there.")
        #expect(plain(HouseholdJoinWording.sharingLine(.basics)) == "They share the basics.")
    }

    @Test func theJoinedDialogOpensTheHouseholdUntilStepTwoD() {
        #expect(HouseholdJoinWording.insideLabel(youAnd: ["Mike"]) == "You and Mike in the house")
        let three = HouseholdJoinCopy.names(["You", "Rae", "Sam"])
        #expect(HouseholdJoinWording.insideLabel(youAnd: ["Rae", "Sam"]) == "\(three) in the house")
        #expect(plain(HouseholdJoinCopy.joinedTitle("Maple Street")) == "You're in Maple Street")
        #expect(plain(HouseholdJoinCopy.nothingSharedYet) == "Nothing of yours has been shared yet.")
        #expect(plain(HouseholdJoinCopy.open("Maple Street")) == "Open Maple Street", "the owner's pick until 2d")
    }

    @Test func addingOneMoreAsksWhoTheyAre() {
        #expect(plain(HouseholdJoinCopy.addLine) == "Anyone who lives here can add someone, in person. Up to 8 people.")
        #expect(HouseholdBounds.maxMembers == 8, "the words say 8")
        #expect(plain(HouseholdJoinWording.whoIs(mia)) == "Who is Mia?")
        #expect(plain(HouseholdJoinWording.whoIs(samNew)) == "Who is this?")
        #expect(plain(HouseholdJoinWording.getsAPlace(mia)) == "Mia gets a place in the household")
        #expect(plain(HouseholdJoinWording.getsAPlace(samNew)) == "They get a place in the household")
        #expect(HouseholdJoinWording.askedFirst(["Mia"]).map(plain) == "Mia is asked first, and sees who lives here.")
        #expect(HouseholdJoinWording.askedFirst([]) == nil)
        #expect(plain(HouseholdJoinCopy.aNewDevice) == "A person who lives here, on a new device")
        #expect(plain(HouseholdJoinCopy.keepsTheirName) == "Keeps their name, tag and recipes")
        let livesHere = HouseholdJoinCandidate(id: "rae", face: HouseholdJoinFace(name: "Rae"), relation: .livesHere)
        #expect(!livesHere.canBeAsked && rae.canBeAsked && samNew.canBeAsked)
    }

    @Test func aNewDeviceSaysWhatTheOneActionDoes() {
        #expect(plain(HouseholdJoinCopy.newDeviceTitle("Sam")) == "A new device for Sam")
        #expect(plain(HouseholdJoinCopy.keepsTheSame("Sam")) == "Sam keeps the same name, tag and recipes.")
        #expect(plain(HouseholdJoinCopy.otherDevicesLeave("Sam", household: "Maple Street"))
                == "Sam's other devices leave Maple Street, lost ones too.")
        #expect(plain(HouseholdJoinCopy.everyoneSeesAdded("Rae", for: "Sam")) == "Everyone sees: “Rae added a new device for Sam”.")
        #expect(plain(HouseholdJoinCopy.stillHasOne("Sam")) == "Does Sam still have one that's in?")
        #expect(plain(HouseholdJoinCopy.addFromIt("Sam"))
                == "Then Sam can add this one from it, and both stay in. On it: Settings, Household, Add another device.")
        #expect(plain(HouseholdJoinCopy.onlyWithThemHere("Sam")) == "Only do this with Sam here.")
        #expect(plain(HouseholdJoinCopy.backTo("Maple Street")) == "Back to Maple Street?")
        #expect(plain(HouseholdJoinCopy.addingAs("Rae", person: "Sam")) == "Rae is adding this device as Sam's.")
        #expect(plain(HouseholdJoinCopy.everyoneSeesThat("Rae")) == "Everyone sees that Rae added it.")
        #expect(plain(HouseholdJoinCopy.joinAs("Sam")) == "Join as Sam")
    }

    // MARK: - The prompts

    @Test func eachPromptSaysTheApprovedWordsWithItsButtons() {
        let inAnother = HouseholdJoinProblem.inAnotherHousehold(own: "Cedar House", asker: "Mike", asked: "Maple Street")
        #expect(plain(inAnother.title) == "You're in Cedar House")
        #expect(plain(inAnother.message)
                == "Mike asked you to join Maple Street. You can be in one household at a time, so leave Cedar House first.")
        #expect(plain(HouseholdJoinProblem.full(household: "Maple Street").title) == "Maple Street is full")
        #expect(plain(HouseholdJoinProblem.full(household: "Maple Street").message)
                == "A household holds 8 people. Someone has to leave before you can add another.")
        #expect(HouseholdJoinProblem.sameAccount.answers == [.addMyOwnDevice, .ok])
        #expect(HouseholdJoinProblem.mayAlreadyBeInOne.answers == [.addThisDeviceToIt, .goOnAnyway, .cancel])
        #expect(plain(HouseholdJoinProblem.mayAlreadyBeInOne.message)
                == "Your iCloud has one from another device, or from one you left in the last 30 days.")
        #expect(plain(HouseholdJoinProblem.cannotAddMore.title) == "This device can't add anyone else")
        #expect(plain(HouseholdJoinProblem.iPadCannotMeet.message) == "Use your iPhone to add someone. Anyone else here can add them too.")
        #expect(HouseholdJoinProblem.iPadCannotMeet.answers == [.ok])
        #expect(HouseholdJoinAnswer.cancel.role == .cancel && HouseholdJoinAnswer.addThisDeviceToIt.role == .main)
    }

    @Test func onlyTheAskersOwnRefusalsRaiseAPrompt() {
        #expect(HouseholdJoinProblem.asker(.householdFull, household: "Maple Street") == .full(household: "Maple Street"))
        #expect(HouseholdJoinProblem.asker(.sameAccount, household: "Maple Street") == .sameAccount)
        #expect(HouseholdJoinProblem.asker(.rosterFull, household: "Maple Street") == .cannotAddMore)
        for quiet in [HouseholdJoinRefusal.tooManyDevices, .alreadyIn, .notIn, .tooLarge, .unavailable] {
            #expect(HouseholdJoinProblem.asker(quiet, household: "Maple Street") == nil, "\(quiet): the row stays Not yet")
        }
    }

    // MARK: - Keys, the card, the scenes

    @Test func everyKeyIsAHouseholdJoinKey() {
        let resources: [LocalizedStringResource] = [HouseholdJoinCopy.ok, HouseholdJoinCopy.cancel,
            HouseholdJoinCopy.done, HouseholdJoinCopy.notNow, HouseholdJoinCopy.join, HouseholdJoinCopy.later,
            HouseholdJoinCopy.next, HouseholdJoinCopy.you, HouseholdJoinCopy.startRow, HouseholdJoinCopy.startTitle,
            HouseholdJoinCopy.nameLabel, HouseholdJoinCopy.hereWithYouNow, HouseholdJoinCopy.howYouShareFood,
            HouseholdJoinCopy.whatItShares, HouseholdJoinCopy.askNobody, HouseholdJoinCopy.friend,
            HouseholdJoinCopy.livesHere, HouseholdJoinCopy.newToThisDevice, HouseholdJoinCopy.mostMeals,
            HouseholdJoinCopy.basics, HouseholdJoinCopy.joined, HouseholdJoinCopy.notYet,
            HouseholdJoinCopy.askedNoteAdding, HouseholdJoinCopy.theyShareMostMeals,
            HouseholdJoinCopy.theyShareTheBasics, HouseholdJoinCopy.everyoneSeesYou,
            HouseholdJoinCopy.nothingSharedYet, HouseholdJoinCopy.addLine, HouseholdJoinCopy.whoIsThis,
            HouseholdJoinCopy.someoneNew, HouseholdJoinCopy.yoursToChangeAgain, HouseholdJoinCopy.otherDeviceLeaves,
            HouseholdJoinCopy.fullMessage, HouseholdJoinCopy.sameAccountTitle,
            HouseholdJoinCopy.mayAlreadyBeInOneTitle, HouseholdJoinCopy.cannotAddMoreTitle,
            HouseholdJoinCopy.iPadCannotMeetTitle, HouseholdJoinCopy.ask("Rae"), HouseholdJoinCopy.whoIs("Mia"),
            HouseholdJoinCopy.youreIn("Cedar House"), HouseholdJoinCopy.inTheHouse("Mike")]
        let keys = resources.map(\.key)
        #expect(keys.allSatisfy { $0.hasPrefix("household.join.") })
        #expect(Set(keys).count == keys.count, "one key per sentence")
    }

    @Test func anAskFromTheExchangeBecomesTheCardItDraws() throws {
        var look = CompanionAppearance.standard
        look.bodyCustomColorHex = "#D98A9A"
        let bytes = try JSONEncoder().encode(look)
        let mike = HouseholdJoinPerson(name: "Mike", look: bytes)
        let ask = HouseholdJoinAsk(householdName: "Maple Street", host: mike, residents: [mike], alsoAsked: ["Sam"],
                                   sharing: .basics, asMember: nil)
        let card = HouseholdAskCard(ask)
        #expect(card.householdName == "Maple Street" && card.host.look == look && card.sharing == .basics)
        #expect(card.joinsAs == nil && card.alsoAsked == ["Sam"])
        let member = HouseholdMemberID(unchecked: Data(repeating: 3, count: HouseholdMemberID.byteCount))
        let rejoin = HouseholdJoinAsk(householdName: "Maple Street", host: HouseholdJoinPerson(name: "Rae", look: Data([1, 2])),
                                      residents: [mike], alsoAsked: [], sharing: .mostMeals,
                                      asMember: HouseholdJoinMember(member: member, name: "Sam"))
        #expect(HouseholdAskCard(rejoin).joinsAs == "Sam")
        #expect(HouseholdAskCard(rejoin).host.look == nil, "a look that doesn't decode draws Sprout's own")
    }

    @Test func everyTestSceneHasAScreenAndOnlyThose() {
        for name in HouseholdJoinTestScenes.names {
            #expect(HouseholdJoinTestScenes.presentation(of: name) != nil, "scene \(name) has no screen")
        }
        #expect(HouseholdJoinTestScenes.presentation(of: "no such scene") == nil)
        #expect(HouseholdJoinTestScenes.presentation(of: "e_in") == .prompt(.inAnotherHousehold(
            own: "Cedar House", asker: "Mike", asked: "Maple Street")))
        #expect(HouseholdJoinTestScenes.card("new3").joinsAs == "Sam")
        #expect(Set(HouseholdJoinTestScenes.names).count == HouseholdJoinTestScenes.names.count)
    }

    @Test func aHouseholdNameIsTrimmedToWhatAnAskCarries() {
        #expect(HouseholdJoinWording.householdName("  Maple Street ") == "Maple Street")
        #expect(HouseholdJoinWording.householdName(String(repeating: "a", count: 90)).count == HouseholdJoinAsk.maxNameLength)
        #expect(HouseholdTitle.named("Maple Street").sentenceName == "Maple Street")
        #expect(HouseholdTitle.household.sentenceName == "Household")
    }
}
