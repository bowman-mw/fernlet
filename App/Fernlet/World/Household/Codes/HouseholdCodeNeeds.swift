// HouseholdCodeNeeds.swift
// Fernlet
//
// The values the code ceremony works with (household step 2c; spec section 15, "Adding your own iPad or second
// phone"; plan section 18, "Adding one's own device by code"): which screen a device is on, which prompt it shows
// when the codes don't work, and what it needs from outside, each given as a closure so the ceremony runs over the
// core's real code types with no store behind it (the integration connects them).

import FernletHousehold
import FernletLock
import Foundation

/// One screen of the codes, by the approved drawings' ids.
nonisolated enum HouseholdCodeScreen: Hashable, Sendable {
    /// Checking the camera and iCloud, and making code 1.
    case starting
    /// `c1a`: the new device shows code 1, and reads code 2 behind it.
    case showsOffer
    /// `c2b`: the new device asks its person to join.
    case asksJoin
    /// `c3`: the new device shows code 3, and reads code 4 behind it.
    case showsConsent
    /// `c4b`: the new device reads code 4's pieces through the camera.
    case readsKeys
    /// `c5`: the new device is in.
    case joined
    /// `c1b`: the device that is in reads code 1 through the camera.
    case readsOffer
    /// `c2q`: the device that is in asks whether the device is its person's.
    case asksAdd
    /// `c2a`: the device that is in shows code 2, and reads code 3 behind it.
    case showsRequest
    /// The owner check (Face ID or the passcode) before code 4.
    case checksOwner
    /// `c4a`: the device that is in shows the moving code 4 until the person says it is done.
    case showsKeys
    /// Over: the sheet closes.
    case closed

    /// The step the stepping stones stand at: 1 to 4, and 5 when all four are done.
    var stone: Int {
        switch self {
        case .starting, .showsOffer, .readsOffer, .asksAdd: 1
        case .asksJoin, .showsRequest: 2
        case .showsConsent, .checksOwner: 3
        case .readsKeys, .showsKeys: 4
        case .joined, .closed: 5
        }
    }
}

/// The steps a code can be, as its second byte says (the core's layout, `HouseholdDeviceCode`): read here only to
/// tell which code the camera caught.
nonisolated enum HouseholdCodeStep: UInt8, Sendable {
    /// Code 1, the new device's offer.
    case offer = 1
    /// Code 2, the add request.
    case request = 2
    /// Code 3, the new device's consent.
    case consent = 3
    /// Code 4, the household's keys.
    case keys = 4
    /// The same keys again, for a device of the person's that is in and has none.
    case again = 5
}

/// Why the codes stopped, as the approved prompts say it (spec section 15, "When the codes don't work").
nonisolated enum HouseholdCodeFault: Equatable, Sendable {
    /// `f_acct`: the two devices are on different Apple Accounts.
    case twoAccounts
    /// `f_ic`: this device has no iCloud account.
    case noICloud
    /// `f_pass`: this device has no passcode, so it can't hand over the keys.
    case noPasscode
    /// `f_cam`: Fernlet may not use the camera.
    case noCamera
    /// `f_scan`: this device can't read codes.
    case cannotScan
    /// `f_old`: the code, or its run, is more than five minutes old.
    case ranOut
    /// `f_old`'s words, on the device that is in: a code 1 it has answered already (its code 2 was missed, and the
    /// same code 1 read again). The new device shows a new code; each run is answered once.
    case alreadyAnswered
    /// `f_mix`: a code of another run, or one that doesn't open here.
    case wrongCode
    /// `f_three`: the person has three devices in; the words list them.
    case threeDevices([String])
    /// `f_wait`: the device that is in hasn't read the household whole yet, or this device couldn't keep it.
    case notReady
    /// `f_other`: this device is in a household already; its name, when it has one.
    case alreadyInOne(String?)
    /// `f_many`: this device has signed as many changes to who lives here as one may.
    case tooManyChanges

    /// The prompt a core refusal is shown as. `alreadyInOne` names this device's household, when it has one.
    init(_ error: any Error, household: String? = nil) {
        guard let error = error as? HouseholdDeviceCodeError else {
            self = .wrongCode
            return
        }
        switch error {
        case .malformed, .notThisStep, .anotherRun, .notForThisDevice, .notGenuine: self = .wrongCode
        case .anotherAccount: self = .twoAccounts
        case .expired: self = .ranOut
        case .alreadyInAHousehold: self = .alreadyInOne(household)
        case .notReady: self = .notReady
        case .refused(let refusal): self = Self(refusal)
        }
    }

    /// The prompt a refusal of the household's own is shown as.
    private init(_ refusal: HouseholdEditError) {
        switch refusal {
        case .tooManyDevices: self = .threeDevices([])
        case .rosterFull: self = .tooManyChanges
        case .notIn, .notAllowed, .tooLarge, .householdFull, .notFound, .invalid, .newerFormat: self = .notReady
        }
    }
}

/// Whether the camera can read codes on this device.
nonisolated enum HouseholdCameraReadiness: Equatable, Sendable {
    /// It can.
    case ready
    /// The person has not let Fernlet use the camera (`f_cam`).
    case denied
    /// This device has no camera that reads codes (`f_scan`).
    case cannotScan
}

/// What the new device asks after code 2 (`c2b`): the household's and the person's names as the device that is in
/// wrote them, and what that device is.
nonisolated struct HouseholdCodeQuestion: Equatable, Sendable {
    /// The household's name, or empty when it has none to show.
    var household: String
    /// The person's name, or empty.
    var person: String
}

/// How far the pieces of the code being read have come (`c4b`'s meter: "2 of 3 pieces").
nonisolated struct HouseholdCodeProgress: Equatable, Sendable {
    /// Different pieces read.
    var received: Int
    /// Pieces the code has.
    var count: Int
}

/// What the device that is in writes into code 2 for the new device's question: the household's name, the person's
/// name and what it is itself. The core carries it as bytes it never reads (`display`, at most
/// ``HouseholdDeviceCode/maxDisplayBytes``); it is signed and sealed with the rest of code 2.
nonisolated struct HouseholdCodeDisplay: Codable, Equatable, Sendable {
    /// The household's name as the device that is in shows it, or empty.
    var household: String
    /// The person's name as it shows it, or empty.
    var person: String
    /// What the device that is in is (the core's ``FernletHousehold/HouseholdDeviceKind`` byte).
    var kind: UInt8

    /// The most characters of a name carried. Names are cut shorter still when their JSON would pass the core's
    /// bound (a name of escaped characters), down to none.
    static let maxNameCharacters = 120
    /// The lengths names are cut to in turn until the whole fits.
    private static let cuts = [maxNameCharacters, 60, 30, 0]

    /// One letter a field, so the names have the room.
    private enum CodingKeys: String, CodingKey {
        case household = "h", person = "p", kind = "k"
    }

    /// The display for these names and this device's kind.
    init(household: String, person: String, kind: HouseholdDeviceKind) {
        self.household = String(household.prefix(Self.maxNameCharacters))
        self.person = String(person.prefix(Self.maxNameCharacters))
        self.kind = kind.coreKind.rawValue
    }

    /// Reads what a code 2 carried; anything unreadable is a display with no names and no kind.
    init(decoding data: Data) {
        guard data.count <= HouseholdDeviceCode.maxDisplayBytes,
              let read = try? JSONDecoder().decode(Self.self, from: data) else {
            self.init(household: "", person: "", kind: .unknown)
            return
        }
        self.init(household: read.household, person: read.person, kind: Self.kind(of: read.kind))
    }

    /// The device that is in, as this display says.
    var deviceKind: HouseholdDeviceKind { Self.kind(of: kind) }

    /// The kind a byte names; a byte this build doesn't know is unknown.
    private static func kind(of byte: UInt8) -> HouseholdDeviceKind {
        HouseholdDeviceKind(coreKind: FernletHousehold.HouseholdDeviceKind(rawValue: byte) ?? .unknown)
    }

    /// The bytes code 2 carries: within the core's bound, the names cut shorter until they fit.
    var encoded: Data {
        // R2: bounded by the four cuts.
        for cut in Self.cuts {
            var shorter = self
            shorter.household = String(household.prefix(cut))
            shorter.person = String(person.prefix(cut))
            if let data = try? JSONEncoder().encode(shorter), data.count <= HouseholdDeviceCode.maxDisplayBytes {
                return data
            }
        }
        return Data()
    }
}

/// What either side needs from outside.
struct HouseholdCodeShared {
    /// What this device is ("This iPhone", "on this iPad").
    var thisKind: HouseholdDeviceKind
    /// The record id Apple made for the person in this app, asked now; `nil` with no iCloud account.
    var account: @MainActor () async -> String?
    /// Whether the household may show anything now: false in a decoy, while paused by age, while deleting.
    var mayRun: @MainActor () -> Bool
    /// Whether the camera can read codes (asks for camera access the first time).
    var camera: @MainActor () async -> HouseholdCameraReadiness = { await HouseholdCodeCamera.readiness() }
    /// The time now.
    var now: @MainActor () -> Date = { Date() }
}

/// What the new device needs from outside.
struct HouseholdCodeNewDeviceNeeds {
    /// This device's identity: its keys, its signing and its key agreement.
    var identity: @MainActor () -> (any HouseholdDeviceIdentity)?
    /// What this device holds of a household, if anything (read from its session, so asked with `await`).
    var current: @MainActor () async -> HouseholdReplica?
    /// The name of the household this device is in, for `f_other`.
    var currentName: @MainActor () -> String?
    /// Keeps the replica code 4 made (opens it as this device's household). Returns whether it is kept.
    var keep: @MainActor (HouseholdReplica) async -> Bool
    /// Whether iCloud sync is on on this device (`c5` says what it means when it is off).
    var syncIsOn: @MainActor () -> Bool
    /// The first names of the others in the house this device knows yet, for `c5`'s picture.
    var housePeople: @MainActor () -> [String] = { [] }
}

/// What the device that is in needs from outside.
struct HouseholdCodeHostNeeds {
    /// The household's session on this device, or `nil` when none is open.
    var session: @MainActor () -> HouseholdSession?
    /// Reads every shelf for everything before a code that adds or hands over (the core adds only once this device
    /// has read the household whole: `isReadyToAddOwnDevice`). Nothing by default.
    var readWhole: @MainActor () async -> Void = {}
    /// What code 2 carries for the new device's question.
    var display: @MainActor () -> HouseholdCodeDisplay
    /// The person's devices in, as the words list them ("iPhone", "iPad", "iPhone added 4 November"), for `f_three`.
    var deviceNames: @MainActor () -> [String]
    /// The owner check before code 4 (`LocalAuthenticationDeviceOwnerVerifier`, asked with
    /// ``HouseholdCodeCopy/ownerCheckReason``).
    var verifyOwner: @MainActor () async -> DeviceOwnerVerification
    /// The `added` statement is signed: the household changed on this device.
    var added: @MainActor () -> Void
}

/// Which side of the codes this device is on, with what that side needs.
enum HouseholdCodeSide {
    /// The device being added: it shows codes 1 and 3 and reads 2 and 4.
    case newDevice(HouseholdCodeNewDeviceNeeds)
    /// The person's device that is in: it reads codes 1 and 3 and shows 2 and 4.
    case host(HouseholdCodeHostNeeds)

    /// Whether this is the new device.
    var isNewDevice: Bool {
        if case .newDevice = self { return true }
        return false
    }
}
