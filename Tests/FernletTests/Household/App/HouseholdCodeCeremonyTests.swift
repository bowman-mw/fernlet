import FernletLock
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Two sides of the code ceremony, over the core's real code types: Sam's phone in a simulated household, and a new
/// device of Sam's with its own identity, each with a ceremony. A "camera" hands one ceremony the QR texts the other
/// shows.
@MainActor
final class HouseholdCodeRig {
    let house: SimHouse
    let sam: SimPhone
    /// The record id both of Sam's devices are on.
    let account: String
    /// The clock both ceremonies read.
    var now: Date
    /// What the new devices kept.
    var kept: [HouseholdReplica] = []
    /// What the owner check answers.
    var verification: DeviceOwnerVerification = .verified
    /// How many owner checks were asked.
    var ownerChecks = 0
    /// How many `added` statements the phone reported signing.
    var added = 0

    private init(house: SimHouse, sam: SimPhone, now: Date) {
        self.house = house
        self.sam = sam
        self.account = SimHouse.account(of: sam.member)
        self.now = now
    }

    /// Maple Street: Sam and Rae, settled.
    static func make() async throws -> HouseholdCodeRig {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        await house.refresh(["sam", "rae"], rounds: 2)
        return HouseholdCodeRig(house: house, sam: await house.phone("sam"), now: await house.now)
    }

    /// Moves both clocks on.
    func advance(_ seconds: TimeInterval) async {
        now += seconds
        await house.advance(seconds)
    }

    /// What either side shares, on this rig's clock.
    func shared(_ kind: Fernlet.HouseholdDeviceKind, account: String?, camera: HouseholdCameraReadiness = .ready,
                mayRun: Bool = true) -> HouseholdCodeShared {
        HouseholdCodeShared(thisKind: kind, account: { account }, mayRun: { mayRun }, camera: { camera },
                            now: { [unowned self] in self.now })
    }

    /// Sam's phone, the device that is in.
    func phone(account: String?? = nil, session: Bool = true, camera: HouseholdCameraReadiness = .ready,
               mayRun: Bool = true) -> HouseholdCodeCeremony {
        let needs = HouseholdCodeHostNeeds(
            session: { [sam] in session ? sam.session : nil },
            display: { HouseholdCodeDisplay(household: "Maple Street", person: "Sam", kind: .iPhone) },
            deviceNames: { ["iPhone", "iPad", "iPhone added 4 November"] },
            verifyOwner: { [unowned self] in
                self.ownerChecks += 1
                return self.verification
            },
            added: { [unowned self] in self.added += 1 })
        return HouseholdCodeCeremony(side: .host(needs), shared: shared(.iPhone, account: account ?? self.account, camera: camera,
                                                                         mayRun: mayRun))
    }

    /// A new device of Sam's (or someone's), with its own identity.
    func newDevice(_ identity: TestHouseholdIdentity, account: String?? = nil, current: HouseholdReplica? = nil,
                   beginning: HouseholdCodeBeginning = .codes) -> HouseholdCodeCeremony {
        let needs = HouseholdCodeNewDeviceNeeds(
            identity: { identity }, current: { current }, currentName: { "Cedar House" },
            keep: { [unowned self] replica in
                self.kept.append(replica)
                return true
            },
            syncIsOn: { false })
        return HouseholdCodeCeremony(side: .newDevice(needs), shared: shared(.iPad, account: account ?? self.account),
                                     beginning: beginning)
    }

    /// The camera of `reader` sees every piece `shower` shows, twice round, as a moving code is read.
    func show(_ shower: HouseholdCodeCeremony, to reader: HouseholdCodeCeremony) async {
        let payloads = shower.shown?.payloads ?? []
        for payload in payloads + payloads {
            await reader.scanned(payload)
        }
    }

    /// Runs codes 1 to 3 between the two, so the phone shows code 4.
    func runToCode4(_ ipad: HouseholdCodeCeremony, _ phone: HouseholdCodeCeremony) async {
        await ipad.start()
        await phone.start()
        await show(ipad, to: phone)
        await phone.answer(true)
        await show(phone, to: ipad)
        await ipad.answer(true)
        await show(ipad, to: phone)
    }

    /// How many devices of Sam's are in, as the phone sees it.
    func samsDevices() async -> Int {
        let replica = await sam.replica
        return replica.devices(of: replica.me).count
    }
}

/// Adding one's own device by code, as the two ceremonies run it (household step 2c, `c1a` … `c5` and `f_*`).
@MainActor
@Suite struct HouseholdCodeCeremonyTests {
    // MARK: - The four codes

    @Test func anIPadIsAddedByTheFourCodesEndToEnd() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()

        await ipad.start()
        #expect(ipad.screen == .showsOffer && ipad.shown?.payloads.count == 1)
        #expect(ipad.cameraRuns && !ipad.cameraIsShown, "it reads code 2 behind code 1")
        await phone.start()
        #expect(phone.screen == .readsOffer && phone.cameraIsShown && phone.shown == nil)

        await rig.show(ipad, to: phone)
        #expect(phone.screen == .asksAdd && phone.newDeviceKind == .iPad, "the yes names what is added")
        await phone.answer(true)
        #expect(phone.screen == .showsRequest && phone.cameraRuns && !phone.cameraIsShown, "it reads code 3 behind code 2")

        await rig.show(phone, to: ipad)
        #expect(ipad.screen == .asksJoin)
        #expect(ipad.question == HouseholdCodeQuestion(household: "Maple Street", person: "Sam"))
        #expect(ipad.hostKind == .iPhone)
        await ipad.answer(true)
        #expect(ipad.screen == .showsConsent && ipad.cameraRuns)

        await rig.show(ipad, to: phone)
        #expect(phone.screen == .showsKeys && rig.ownerChecks == 1 && rig.added == 1)
        let pieces = try #require(phone.shown?.payloads)
        #expect(pieces.count > 1, "code 4 is a moving code")

        await ipad.scanned(pieces[pieces.count - 1])
        #expect(ipad.screen == .readsKeys && ipad.cameraIsShown, "the first piece brings up the camera and the meter")
        #expect(ipad.progress == HouseholdCodeProgress(received: 1, count: pieces.count))
        for piece in pieces.dropLast() {
            await ipad.scanned(piece)
        }
        #expect(ipad.screen == .joined)
        let replica = try #require(rig.kept.first)
        #expect(replica.household == (await rig.sam.replica).household && replica.me == rig.sam.member)
        #expect(ipad.codesRead == 2 && phone.codesRead == 2, "each code read is marked once")
        #expect(await rig.samsDevices() == 2)

        phone.close()
        #expect(phone.screen == .closed && phone.shown == nil)
    }

    @Test func aCodeOfAnotherStepOrNoCodeAtAllChangesNothing() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()
        await ipad.start()
        await phone.start()
        await rig.show(ipad, to: phone)
        await phone.answer(true)

        await rig.show(ipad, to: phone)
        await phone.scanned("https://example.com/not-a-household-code")
        await phone.scanned("bm90IGEgcGllY2U=")
        #expect(phone.screen == .showsRequest && phone.fault == nil && phone.codesRead == 1, "code 1 seen again is not read")
    }

    @Test func noIsTheEndOnEitherDevice() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()
        await ipad.start()
        await phone.start()
        await rig.show(ipad, to: phone)
        await phone.answer(false)
        #expect(phone.screen == .closed)
        #expect(await rig.samsDevices() == 1)
    }

    // MARK: - When the codes don't work

    @Test func twoAccountsAreTold() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity(), account: "_acc-somebody-else")
        let phone = rig.phone()
        await ipad.start()
        await phone.start()
        await rig.show(ipad, to: phone)
        #expect(phone.fault == .twoAccounts)
        #expect(!phone.cameraRuns, "nothing is read while a prompt is up")
    }

    @Test func noICloudIsToldOnEitherDevice() async throws {
        let rig = try await HouseholdCodeRig.make()
        let phone = rig.phone(account: .some(nil))
        await phone.start()
        #expect(phone.fault == .noICloud)
        let ipad = rig.newDevice(TestHouseholdIdentity(), account: .some(nil))
        await ipad.start()
        #expect(ipad.fault == .noICloud && ipad.shown == nil)
    }

    @Test func noPasscodeIsRefusedAndNothingIsSigned() async throws {
        let rig = try await HouseholdCodeRig.make()
        rig.verification = .passcodeNotSet
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()
        await rig.runToCode4(ipad, phone)
        #expect(phone.fault == .noPasscode && phone.screen == .checksOwner, "code 4 is never made")
        #expect(rig.added == 0)
        #expect(await rig.samsDevices() == 1)
    }

    @Test func aFailedOwnerCheckEndsTheCodes() async throws {
        let rig = try await HouseholdCodeRig.make()
        rig.verification = .failed
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()
        await rig.runToCode4(ipad, phone)
        #expect(phone.screen == .closed && rig.added == 0)
        #expect(await rig.samsDevices() == 1)
    }

    @Test(arguments: [HouseholdCameraReadiness.denied, .cannotScan])
    func aCameraThatCannotReadIsTold(_ readiness: HouseholdCameraReadiness) async throws {
        let rig = try await HouseholdCodeRig.make()
        let phone = rig.phone(camera: readiness)
        await phone.start()
        #expect(phone.fault == (readiness == .denied ? .noCamera : .cannotScan))
        #expect(!phone.cameraRuns)
    }

    @Test func aCodeRunsOutAndANewOneIsShown() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity())
        await ipad.start()
        let first = ipad.shown?.payloads
        await rig.advance(299)
        ipad.tick()
        #expect(ipad.fault == nil)
        await rig.advance(2)
        ipad.tick()
        #expect(ipad.fault == .ranOut)
        await ipad.restart()
        #expect(ipad.fault == nil && ipad.screen == .showsOffer && ipad.shown?.payloads != first)

        let phone = rig.phone()
        await phone.start()
        await rig.show(ipad, to: phone)
        #expect(phone.screen == .asksAdd)
        await rig.advance(301)
        phone.tick()
        #expect(phone.fault == .ranOut)
    }

    @Test func aCodeOfAnotherRunIsTheWrongCode() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let otherIPad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()
        await ipad.start()
        await otherIPad.start()
        await phone.start()
        await rig.show(otherIPad, to: phone)
        await phone.answer(true)
        await rig.show(phone, to: ipad)
        #expect(ipad.fault == .wrongCode)
        await ipad.restart()
        #expect(ipad.fault == nil && ipad.screen == .showsOffer)
    }

    /// The phone's code 2 was missed and the sheet opened again over the same code 1 (second 2c review, finding 4):
    /// the run was answered once, so the phone says the code ran out, and the iPad shows a new one.
    @Test func aCode1AnsweredAlreadySaysItRanOut() async throws {
        let rig = try await HouseholdCodeRig.make()
        let ipad = rig.newDevice(TestHouseholdIdentity())
        let phone = rig.phone()
        await ipad.start()
        await phone.start()
        await rig.show(ipad, to: phone)
        await phone.answer(true)
        #expect(phone.screen == .showsRequest)
        let again = rig.phone()
        await again.start()
        await rig.show(ipad, to: again)
        await again.answer(true)
        #expect(again.fault == .alreadyAnswered)
        #expect(again.fault?.title(this: "iPhone").key == HouseholdCodeCopy.ranOutTitle.key, "in f_old's words")
    }

    @Test func threeDevicesInAreListed() async throws {
        let rig = try await HouseholdCodeRig.make()
        try await rig.house.addByCodes("ipad", host: "sam")
        await rig.house.refresh(["sam"])
        try await rig.house.addByCodes("ipad2", host: "sam")
        let phone = rig.phone()
        await phone.start()
        #expect(phone.fault == .threeDevices(["iPhone", "iPad", "iPhone added 4 November"]))
    }

    @Test func noSessionIsNotReady() async throws {
        let rig = try await HouseholdCodeRig.make()
        let phone = rig.phone(session: false)
        await phone.start()
        #expect(phone.fault == .notReady)
    }

    @Test func aDeviceInAnotherHouseholdIsTold() async throws {
        let rig = try await HouseholdCodeRig.make()
        let rae = await rig.house.phone("rae")
        let ipad = rig.newDevice(rae.identity, current: await rae.replica)
        await ipad.start()
        #expect(ipad.fault == .alreadyInOne("Cedar House"))
    }

    @Test func nothingBeginsWhereTheHouseholdMayNotShow() async throws {
        let rig = try await HouseholdCodeRig.make()
        let phone = rig.phone(mayRun: false)
        await phone.start()
        #expect(phone.screen == .closed && phone.fault == nil)
    }

    @Test func coreRefusalsMapToTheApprovedPrompts() {
        let cases: [(HouseholdDeviceCodeError, HouseholdCodeFault)] = [
            (.malformed, .wrongCode), (.notThisStep, .wrongCode), (.anotherRun, .wrongCode), (.notForThisDevice, .wrongCode),
            (.notGenuine, .wrongCode), (.anotherAccount, .twoAccounts), (.expired, .ranOut), (.notReady, .notReady),
            (.alreadyInAHousehold, .alreadyInOne("Cedar House")), (.refused(.tooManyDevices), .threeDevices([])),
            (.refused(.rosterFull), .tooManyChanges), (.refused(.notIn), .notReady)
        ]
        for (error, fault) in cases {
            #expect(HouseholdCodeFault(error, household: "Cedar House") == fault, "\(error)")
        }
        #expect(HouseholdCodeFault(HouseholdCryptoError.invalidKey) == .wrongCode)
    }

    // MARK: - Code 4 missed, and shown again

    @Test func code4RunsOutAndTheSameKeysAreShownAgain() async throws {
        let rig = try await HouseholdCodeRig.make()
        let identity = TestHouseholdIdentity()
        let ipad = rig.newDevice(identity)
        let phone = rig.phone()
        await rig.runToCode4(ipad, phone)
        #expect(phone.screen == .showsKeys && rig.added == 1)

        await rig.advance(301)
        phone.tick()
        ipad.tick()
        #expect(phone.fault == .ranOut && ipad.fault == .ranOut)
        await rig.house.refresh(["sam"])
        await phone.restart()
        #expect(phone.screen == .showsKeys && rig.ownerChecks == 2 && rig.added == 1, "no second statement")
        await ipad.restart()
        #expect(ipad.screen == .showsOffer, "a new code 1, read again code behind it")
        await rig.show(phone, to: ipad)
        #expect(ipad.screen == .joined && rig.kept.first?.me == rig.sam.member)
        #expect(await rig.samsDevices() == 2)
    }

    @Test func aDeviceThatLostItsKeysReadsThemAgain() async throws {
        let rig = try await HouseholdCodeRig.make()
        let identity = TestHouseholdIdentity()
        try await rig.house.addByCodes("ipad", host: "sam", identity: identity)
        await rig.house.refresh(["sam"])
        let phone = HouseholdCodeCeremony(side: rig.phone().side, shared: rig.shared(.iPhone, account: rig.account),
                                          beginning: .showAgain(signingKey: identity.keys.signing, kind: .iPad))
        let ipad = rig.newDevice(identity, beginning: .readAgain)
        await phone.start()
        await ipad.start()
        #expect(phone.screen == .showsKeys && ipad.screen == .readsKeys && ipad.cameraIsShown)
        await rig.show(phone, to: ipad)
        #expect(ipad.screen == .joined && rig.kept.count == 1)
    }

    // MARK: - VoiceOver

    @Test func aCodeInViewIsSaidAtMostEveryFewSeconds() async throws {
        let rig = try await HouseholdCodeRig.make()
        let phone = rig.phone()
        await phone.start()
        phone.noteCodeInView(true)
        let first = phone.spokenNow
        #expect(first != nil)
        phone.noteCodeInView(true)
        #expect(phone.spokenNow == first)
        await rig.advance(4)
        phone.noteCodeInView(true)
        #expect(phone.spokenNow != first)
    }

    // MARK: - Pieces, display, scenes

    @Test func aCodeTravelsAsBase64PiecesAndBackWhole() throws {
        var code = Data([1, 4])
        code.append(Data((0 ..< 2_000).map { UInt8(truncatingIfNeeded: $0 &* 13) }))
        let payloads = HouseholdCodeWire.payloads(for: code)
        #expect(payloads.count == 3)
        var assembler = HouseholdDeviceCodeAssembler()
        var whole: Data?
        for payload in payloads.reversed() {
            let piece = try #require(HouseholdCodeWire.piece(from: payload))
            whole = try assembler.add(piece)
        }
        #expect(whole == code)
        #expect(HouseholdCodeWire.piece(from: "") == nil)
        #expect(HouseholdCodeWire.piece(from: String(repeating: "A", count: 4_096)) == nil)
        #expect(HouseholdCodeWire.payloads(for: Data([9, 9, 9])).isEmpty)
    }

    @Test func theDisplayStaysWithinTheCoresBound() {
        let long = String(repeating: "Ñ", count: 900)
        let display = HouseholdCodeDisplay(household: long, person: long, kind: .iPad)
        #expect(!display.encoded.isEmpty && display.encoded.count <= HouseholdDeviceCode.maxDisplayBytes)
        #expect(HouseholdCodeDisplay(decoding: display.encoded).deviceKind == .iPad)
        let garbage = HouseholdCodeDisplay(decoding: Data("not json".utf8))
        #expect(garbage == HouseholdCodeDisplay(household: "", person: "", kind: .unknown))
    }

    @Test func everyTestSceneStagesItsScreenAndOnlyThose() throws {
        for name in HouseholdCodeTestScenes.names {
            #expect(HouseholdCodeTestScenes.ceremony(named: name) != nil, "scene \(name)")
        }
        #expect(HouseholdCodeTestScenes.ceremony(named: "nohh") == nil)
        let c4b = try #require(HouseholdCodeTestScenes.ceremony(named: "c4b"))
        #expect(c4b.screen == .readsKeys && c4b.progress == HouseholdCodeProgress(received: 2, count: 3) && !c4b.cameraRuns)
        #expect(HouseholdCodeTestScenes.ceremony(named: "c4a")?.shown?.payloads.count == 3)
        #expect(HouseholdCodeTestScenes.ceremony(named: "f_other")?.fault == .alreadyInOne("Cedar House"))
        let c5 = try #require(HouseholdCodeTestScenes.ceremony(named: "c5"))
        #expect(c5.screen == .joined && !c5.syncIsOn && c5.householdName == "Maple Street")
    }
}
