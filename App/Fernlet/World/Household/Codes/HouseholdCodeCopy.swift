// HouseholdCodeCopy.swift
// Fernlet
//
// The words of adding one's own device by code (household spec section 15, approved 2026-12-03: `c1a` … `c5` and
// the prompts `f_*`), keyed in the app's catalog as the road trip's are (`RoadTripCopy`). The drawings name the
// owner's sample, an iPhone adding an iPad; here the device words are filled in from what each device is, and a
// device whose kind is not known yet is "other device" ("your other device", the words `o_keys` uses). In Spanish
// all three nouns (iPhone, iPad, dispositivo) are masculine, so one sentence holds each of them. The catalog
// entries, in es, es-MX and es-419, are added with every key at the end of step 2c.

import FernletDomainModel
import FernletHousehold
import Foundation

/// The words of the code screens.
nonisolated enum HouseholdCodeCopy {
    // MARK: - Device words

    /// "iPhone".
    static let iPhone = LocalizedStringResource(
        "household.code.noun.iPhone", defaultValue: "iPhone",
        comment: "Household codes: the device word for an iPhone, after 'this', 'your' or 'the' ('Add this iPhone'). Spanish nouns here are masculine.")
    /// "iPad".
    static let iPad = LocalizedStringResource(
        "household.code.noun.iPad", defaultValue: "iPad",
        comment: "Household codes: the device word for an iPad, after 'this', 'your' or 'the' ('Add this iPad')")
    /// "device", for this device when it can't tell what it is.
    static let device = LocalizedStringResource(
        "household.code.noun.device", defaultValue: "device",
        comment: "Household codes: this device when it can't tell whether it is an iPhone or an iPad, after 'this' ('Add this device')")
    /// "other device", for the person's other device before it has said what it is.
    static let otherDevice = LocalizedStringResource(
        "household.code.noun.otherDevice", defaultValue: "other device",
        comment: "Household codes: the person's other device before it has said whether it is an iPhone or an iPad, after 'your' or 'the' ('Show this code to your other device')")

    /// The word for this device ("iPad" in "Add this iPad").
    static func this(_ kind: HouseholdDeviceKind) -> String {
        switch kind {
        case .iPhone: AddressedCopy.plain(iPhone)
        case .iPad: AddressedCopy.plain(iPad)
        case .unknown: AddressedCopy.plain(device)
        }
    }

    /// The word for the person's other device ("iPhone" in "Show this code to your iPhone").
    static func other(_ kind: HouseholdDeviceKind) -> String {
        switch kind {
        case .iPhone: AddressedCopy.plain(iPhone)
        case .iPad: AddressedCopy.plain(iPad)
        case .unknown: AddressedCopy.plain(otherDevice)
        }
    }

    // MARK: - Every step

    /// "Add this iPad": the new device's title (`c1a`, `c3`, `c4b`).
    static func addThis(_ this: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.addThis", defaultValue: "Add this \(this)",
                                comment: "Household codes, on the device being added: the sheet's title; the word is iPhone, iPad or device")
    }
    /// "Add another device": the title on the device that is in (`c1b`, `c2a`, `c4a`).
    static let addAnother = LocalizedStringResource(
        "household.code.addAnother", defaultValue: "Add another device",
        comment: "Household codes, on the person's device that is in: the sheet's title")
    /// "Step 2 of 4": the stepping stones, as VoiceOver reads the picture.
    static func step(_ number: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.code.step", defaultValue: "Step \(number) of 4",
                                comment: "Household codes, VoiceOver: the picture of Sprout on four stepping stones between two devices; which of the four codes this is")
    }
    /// "All four steps done".
    static let allSteps = LocalizedStringResource(
        "household.code.step.done", defaultValue: "All four steps done",
        comment: "Household codes, VoiceOver: the stepping stones picture once Sprout has crossed with the key")
    /// "The code": a code shown, as VoiceOver reads it.
    static let theCode = LocalizedStringResource(
        "household.code.picture.code", defaultValue: "The code",
        comment: "Household codes, VoiceOver: the QR code on screen for the other device's camera")
    /// "Camera": the camera's window, as VoiceOver reads it.
    static let camera = LocalizedStringResource(
        "household.code.picture.camera", defaultValue: "Camera",
        comment: "Household codes, VoiceOver: the live camera window that reads the other device's code")
    /// "A code is in view." VoiceOver, when the camera sees a code.
    static let codeInView = LocalizedStringResource(
        "household.code.inView", defaultValue: "A code is in view.",
        comment: "Household codes, VoiceOver announcement: the camera sees a code on the other device's screen")
    /// "Cancel".
    static let cancel = LocalizedStringResource(
        "household.code.cancel", defaultValue: "Cancel",
        comment: "Household codes: ends the codes on this device; nothing is added")

    // MARK: - c1a, c3: the new device shows a code

    /// "Show this code to your iPhone".
    static func showToYour(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.showToYour", defaultValue: "Show this code to your \(other)",
                                comment: "Household codes, on the device being added: which device to show the code to; the word is iPhone, iPad or other device")
    }
    /// "On your iPhone, open Settings, Household, Add another device. The code works for 5 minutes."
    static func onYourOther(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.code.c1a.note",
            defaultValue: "On your \(other), open Settings, Household, Add another device. The code works for 5 minutes.",
            comment: "Household codes, step 1 on the device being added: where to start on the person's other device; Settings, Household and Add another device are Fernlet's own names")
    }
    /// "Your iPhone asks for Face ID next."
    static func faceIDNext(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c3.note", defaultValue: "Your \(other) asks for Face ID next.",
                                comment: "Household codes, step 3 on the device being added: the other device checks it is the person before handing over the keys")
    }

    // MARK: - c1b, c4b: a device reads through the camera

    /// "Point this iPhone at the iPad".
    static func point(_ this: String, at other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.point", defaultValue: "Point this \(this) at the \(other)",
                                comment: "Household codes: aim this device's back camera at the other device's screen; the first word is iPhone, iPad or device, the second iPhone, iPad or other device")
    }
    /// "Have both devices in front of you, on the same iCloud account. Nobody else needs to be here."
    static let bothInFront = LocalizedStringResource(
        "household.code.c1b.note",
        defaultValue: "Have both devices in front of you, on the same iCloud account. Nobody else needs to be here.",
        comment: "Household codes, step 1 on the person's device that is in")
    /// "2 of 3 pieces": the meter while a moving code is read.
    static func pieces(_ received: Int, of count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.code.pieces", defaultValue: "\(received) of \(count) pieces",
                                comment: "Household codes, step 4 on the device being added: how many of the moving code's pieces the camera has read")
    }
    /// "2 of 3 pieces. Hold still."
    static func piecesHoldStill(_ received: Int, of count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.code.pieces.holdStill", defaultValue: "\(received) of \(count) pieces. Hold still.",
                                comment: "Household codes, step 4 on the device being added: the line under the meter; keep the camera on the other device")
    }

    // MARK: - c2a, c4a: the device that is in shows a code

    /// "Now show this to the iPad".
    static func nowShow(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c2a.turn", defaultValue: "Now show this to the \(other)",
                                comment: "Household codes, step 2 on the person's device that is in; the word is iPhone, iPad or other device")
    }
    /// "Keep the code in the iPad's view. The next step comes by itself."
    static func keepInView(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c2a.note",
                                defaultValue: "Keep the code in the \(other)'s view. The next step comes by itself.",
                                comment: "Household codes, step 2: the other device reads the code with its camera, and moves on by itself")
    }
    /// "Hold this code up to the iPad".
    static func holdUp(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c4a.turn", defaultValue: "Hold this code up to the \(other)",
                                comment: "Household codes, step 4 on the person's device that is in, after Face ID")
    }
    /// "The code moves. It holds the household's keys, sealed for your iPad alone."
    static func codeMoves(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c4a.note",
                                defaultValue: "The code moves. It holds the household's keys, sealed for your \(other) alone.",
                                comment: "Household codes, step 4: the moving code; only the device being added can open it")
    }
    /// "The iPad says it's done".
    static func saysDone(_ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c4a.done", defaultValue: "The \(other) says it's done",
                                comment: "Household codes, step 4: button on the device that is in, once the other device shows it is in; closes the codes")
    }
    /// The reason iOS shows with the Face ID or passcode check before code 4.
    static let ownerCheckReason = LocalizedStringResource(
        "household.code.ownerCheck.reason", defaultValue: "Hand over the household's keys to your other device.",
        comment: "Shown by iOS in the Face ID or passcode prompt before Fernlet shows the code that holds the household's keys")

    // MARK: - c2q: the device that is in asks

    /// "Add this iPad as yours?"
    static func addAsYours(_ kind: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c2q.title", defaultValue: "Add this \(kind) as yours?",
                                comment: "Household codes, after step 1 on the person's device that is in: the device it just read; the word is iPhone, iPad or device")
    }
    /// "It's on your iCloud account. It joins Maple Street as you, and takes nobody's place."
    static func joinsAsYou(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c2q.line",
                                defaultValue: "It's on your iCloud account. It joins \(household) as you, and takes nobody's place.",
                                comment: "Household codes, after step 1: the household's name as written")
    }
    /// "Only say yes to a device you're holding."
    static let onlyHolding = LocalizedStringResource(
        "household.code.c2q.holding", defaultValue: "Only say yes to a device you're holding.",
        comment: "Household codes, after step 1: the first line of the question")
    /// "Everyone sees that you added a device."
    static let everyoneSees = LocalizedStringResource(
        "household.code.c2q.everyone", defaultValue: "Everyone sees that you added a device.",
        comment: "Household codes, after step 1: the others in the household see one line, 'Mike added a new device'")
    /// "Not now".
    static let notNow = LocalizedStringResource(
        "household.code.notNow", defaultValue: "Not now",
        comment: "Household codes: the no of either question; nothing is added and the codes end")
    /// "Yes, it's mine".
    static let yesMine = LocalizedStringResource(
        "household.code.c2q.yes", defaultValue: "Yes, it's mine",
        comment: "Household codes, after step 1: the person says the device read is theirs")

    // MARK: - c2b: the new device asks

    /// "Join Maple Street on this iPad?"
    static func joinOnThis(_ household: String, _ this: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c2b.title", defaultValue: "Join \(household) on this \(this)?",
                                comment: "Household codes, after step 2 on the device being added: the household's name, then iPhone, iPad or device")
    }
    /// "You'll be here as Mike, the same as on your iPhone."
    static func hereAs(_ name: String, _ other: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c2b.line", defaultValue: "You'll be here as \(name), the same as on your \(other).",
                                comment: "Household codes, after step 2: the person's name in the household, then the device it is already in on (iPhone, iPad or other device)")
    }
    /// "Recipes, lists and the house arrive by themselves."
    static let arriveByThemselves = LocalizedStringResource(
        "household.code.c2b.arrive", defaultValue: "Recipes, lists and the house arrive by themselves.",
        comment: "Household codes, after step 2: what joining brings, from iCloud")
    /// "What you log stays yours, as before."
    static let logStaysYours = LocalizedStringResource(
        "household.code.c2b.log", defaultValue: "What you log stays yours, as before.",
        comment: "Household codes, after step 2: meals, workouts and the like are not shared by joining")
    /// "Yes".
    static let yes = LocalizedStringResource(
        "household.code.c2b.yes", defaultValue: "Yes",
        comment: "Household codes, after step 2: joins the household on this device")

    // MARK: - c5: done

    /// "You, Rae and Sam in the house": the picture, as VoiceOver reads it.
    static func inTheHouse(_ names: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c5.picture", defaultValue: "\(names) in the house",
                                comment: "Household codes, VoiceOver: the picture on the last screen; the names start with 'You', e.g. 'You, Rae and Sam'")
    }
    /// "You", first in the picture's names.
    static let you = LocalizedStringResource(
        "household.code.c5.you", defaultValue: "You",
        comment: "Household codes, VoiceOver: the person themself, first of the names in the last screen's picture ('You, Rae and Sam in the house')")
    /// "This iPad is in".
    static func thisIsIn(_ this: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c5.title", defaultValue: "This \(this) is in",
                                comment: "Household codes, the last screen on the device added: it is in the household; the word is iPhone, iPad or device")
    }
    /// "Your things arrive from iCloud in a moment."
    static let arriveSoon = LocalizedStringResource(
        "household.code.c5.line", defaultValue: "Your things arrive from iCloud in a moment.",
        comment: "Household codes, the last screen: the household's recipes, lists and house come from iCloud next")
    /// "iCloud sync is off on this iPad".
    static func syncOff(_ this: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c5.syncOff", defaultValue: "iCloud sync is off on this \(this)",
                                comment: "Household codes, the last screen: a note's title, shown only while Fernlet's iCloud sync is off on this device; no button")
    }
    /// "Your Just you list and your Mine leftovers stay on each device until it's on."
    static let syncOffDetail = LocalizedStringResource(
        "household.code.c5.syncOff.detail",
        defaultValue: "Your Just you list and your Mine leftovers stay on each device until it's on.",
        comment: "Household codes, the last screen: the note's line; 'Just you' and 'Mine' are the household's own names for one's private groceries and leftovers")
    /// "Open Maple Street".
    static func open(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.c5.open", defaultValue: "Open \(household)",
                                comment: "Household codes, the last screen: opens the household page; the household's name as written")
    }
}
