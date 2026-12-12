// HouseholdCodeCeremony.swift
// Fernlet
//
// Adding one's own device by code, as one device runs it (household step 2c; plan section 18, "Adding one's own
// device by code"; spec section 15, `c1a` … `c5`). Two devices of one person show each other four codes in turn,
// with the back cameras: the new device shows code 1 and reads code 2, the person says yes on it and it shows
// code 3, then it reads code 4; the device that is in reads code 1, its person says yes, it shows code 2, reads
// code 3, asks for Face ID or the passcode, and shows the moving code 4. Each device goes on by itself when it has
// read what it needs: a device showing a code also reads the next one behind it, so a code shown is never the
// last thing a device does.
//
// The ceremony drives the core's own code types (`HouseholdNewDeviceRun`, `HouseholdDeviceOffer`, the session's
// `ownDeviceCode2`/`ownDeviceCode4`/`ownDeviceCodeAgain`, `HouseholdDeviceCodeAssembler`); what it needs from outside
// (the session, the account's record id, the identity, keeping what code 4 made) comes in as closures
// (`HouseholdCodeNeeds.swift`). It holds nothing secret of its own: the codes it shows are sealed and signed by the
// core, and a photo of a screen opens nothing elsewhere.
//
// Every code is shown as the core's numbered pieces (`HouseholdDeviceCodePieces`), each as base64 text in one QR
// code, so the camera hands back exactly the bytes shown. A code that is one piece stands still; a longer one moves.

import FernletHousehold
import FernletLock
import Foundation
import Observation

/// A code as QR codes carry it: each of the core's pieces as base64 text, which a camera hands back whole.
nonisolated enum HouseholdCodeWire {
    /// The longest text a piece is read from (a piece is at most about 740 bytes, so about 990 characters).
    static let maxPayloadCharacters = 2_048

    /// The QR codes' texts for one code, in order; none for bytes that are not a household code.
    static func payloads(for code: Data) -> [String] {
        HouseholdDeviceCodePieces.split(code).map { $0.base64EncodedString() }
    }

    /// The piece a QR code's text carries, or `nil` for any other text.
    static func piece(from payload: String) -> Data? {
        guard !payload.isEmpty, payload.utf8.count <= maxPayloadCharacters else { return nil }
        return Data(base64Encoded: payload)
    }
}

/// How a run of the codes begins.
nonisolated enum HouseholdCodeBeginning: Equatable, Sendable {
    /// The four codes, from code 1 (Settings, Household, Add another device; Add this device with codes).
    case codes
    /// On the device that is in, from its list of devices ("Show the code"): the keys again to a device of the
    /// person's that is in and has none, after the owner check. No new statement, no new key.
    case showAgain(signingKey: Data, kind: HouseholdDeviceKind)
    /// On a device of the person's that is in and lost its keys ("Scan the code"): reads the keys shown again.
    case readAgain
}

/// A code on screen: its QR codes' texts, and when it was made.
nonisolated struct HouseholdShownCode: Equatable, Sendable {
    /// The texts of its pieces, one QR code each.
    let payloads: [String]
    /// When this device made it: it lives five minutes.
    let madeAt: Date
}

/// A sentence for VoiceOver that no change of screen says: a code coming into view, the pieces read so far. Two
/// are the same sentence said once only when they have the same ``id``.
nonisolated struct HouseholdCodeSpoken: Equatable, Sendable {
    /// Moves with every sentence.
    let id: Int
    /// The sentence.
    let words: LocalizedStringResource

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
}

/// One run of the codes on this device: which screen it is on, what it shows, what it waits to read and why it
/// stopped. Screens read it and call its methods; it never awaits anything a screen draws.
@MainActor
@Observable
final class HouseholdCodeCeremony {
    /// Which side this device is, with what that side needs.
    let side: HouseholdCodeSide
    /// What both sides need.
    let shared: HouseholdCodeShared
    /// How this run begins.
    let beginning: HouseholdCodeBeginning

    /// The screen this device is on.
    private(set) var screen: HouseholdCodeScreen = .starting
    /// Why the codes stopped, while a prompt says so.
    private(set) var fault: HouseholdCodeFault?
    /// The code this device shows, if any.
    private(set) var shown: HouseholdShownCode?
    /// How far the pieces of a moving code have come, while one is being read (`c4b`).
    private(set) var progress: HouseholdCodeProgress?
    /// What the other device is, once one of its codes said.
    private(set) var otherKind: HouseholdDeviceKind = .unknown
    /// What code 2 asked, on the new device (`c2b`).
    private(set) var question: HouseholdCodeQuestion?
    /// Whether the camera may run: set once it was found able to read codes.
    private(set) var cameraIsReady = false
    /// How many whole codes this device has read: each one is felt once.
    private(set) var codesRead = 0
    /// The latest sentence for VoiceOver beside the screens' own.
    private(set) var spokenNow: HouseholdCodeSpoken?

    /// Puts a moving code back together.
    @ObservationIgnored private var assembler = HouseholdDeviceCodeAssembler()
    /// The new device's run, from code 1 on.
    @ObservationIgnored private var run: HouseholdNewDeviceRun?
    /// What code 1 offered, on the device that is in.
    @ObservationIgnored private var offer: HouseholdDeviceOffer?
    /// The device that is in, between code 2 and code 4.
    @ObservationIgnored private var hostRun: HouseholdOwnDeviceHostRun?
    /// The signing key of the device the keys were handed to, once its `added` is signed: showing a code again
    /// hands it the same keys, with no new statement.
    @ObservationIgnored private var keysHandedTo: Data?
    /// Whether a whole code is being read: pieces that arrive meanwhile are not needed.
    @ObservationIgnored private var isReading = false
    /// Moves on every restart, close and fault, so work begun before it is dropped when it comes back.
    @ObservationIgnored private var epoch = 0
    /// Whether a beginning is under way, so a second call while it awaits begins nothing.
    @ObservationIgnored private var isBeginning = false
    /// When VoiceOver was last told something beside the screens, so it is not told every frame.
    @ObservationIgnored private var lastSpokenAt: Date?

    /// A run of the codes on this device, not yet begun (``start()``).
    init(side: HouseholdCodeSide, shared: HouseholdCodeShared, beginning: HouseholdCodeBeginning = .codes) {
        self.side = side
        self.shared = shared
        self.beginning = beginning
    }

    // MARK: - What the screens read

    /// What this device is.
    var thisKind: HouseholdDeviceKind { shared.thisKind }
    /// What the device being added is.
    var newDeviceKind: HouseholdDeviceKind { side.isNewDevice ? thisKind : otherKind }
    /// What the device that is in is.
    var hostKind: HouseholdDeviceKind { side.isNewDevice ? otherKind : thisKind }

    /// The household's name the questions and the last screen give, or empty when there is none to show.
    var householdName: String {
        switch side {
        case .newDevice: question?.household ?? ""
        case .host(let needs): needs.display().household
        }
    }

    /// Whether iCloud sync is on on this device (the last screen's note).
    var syncIsOn: Bool {
        guard case .newDevice(let needs) = side else { return true }
        return needs.syncIsOn()
    }

    /// The others in the house this device knows yet (the last screen's picture).
    var housePeople: [String] {
        guard case .newDevice(let needs) = side else { return [] }
        return needs.housePeople()
    }

    /// The codes this screen reads, or none.
    var awaited: Set<HouseholdCodeStep> {
        guard fault == nil else { return [] }
        switch screen {
        case .showsOffer: return [.request, .again]
        case .showsConsent, .readsKeys: return run == nil ? [.again] : [.keys, .again]
        case .readsOffer: return [.offer]
        case .showsRequest: return [.consent]
        case .starting, .asksJoin, .joined, .asksAdd, .checksOwner, .showsKeys, .closed: return []
        }
    }

    /// Whether the camera runs now: behind a code shown, or through its window.
    var cameraRuns: Bool { cameraIsReady && !awaited.isEmpty }
    /// Whether the camera's window is on screen (`c1b`, `c4b`); otherwise it runs behind the code shown.
    var cameraIsShown: Bool { screen == .readsOffer || screen == .readsKeys }

    // MARK: - Beginning and ending

    /// Begins as ``beginning`` says: for the four codes the camera and iCloud are asked, then the new device makes
    /// code 1, or the device that is in looks for it. Nothing in a decoy, while paused by age, or while deleting.
    func start() async {
        guard screen == .starting, !isBeginning else { return }
        guard shared.mayRun() else { return close() }
        isBeginning = true
        defer { isBeginning = false }
        switch (beginning, side) {
        case (.showAgain(let signingKey, let kind), .host(let needs)):
            keysHandedTo = signingKey
            otherKind = kind
            await handOverAgain(needs, epoch: epoch)
        case (.readAgain, .newDevice):
            guard await cameraAgrees(epoch: epoch) else { return }
            listen(on: .readsKeys)
        case (_, .newDevice(let needs)):
            guard await cameraAgrees(epoch: epoch) else { return }
            await beginNewDevice(needs, epoch: epoch)
        case (_, .host(let needs)):
            guard await cameraAgrees(epoch: epoch) else { return }
            await beginHost(needs, epoch: epoch)
        }
    }

    /// Starts this side over after a code ran out or a wrong one was read ("Show a new code", "Start again"). Once
    /// the keys are signed for a device, the device that is in shows them again rather than adding it twice.
    func restart() async {
        epoch += 1
        fault = nil
        shown = nil
        progress = nil
        question = nil
        isReading = false
        assembler = HouseholdDeviceCodeAssembler()
        if case .host(let needs) = side, keysHandedTo != nil {
            await handOverAgain(needs, epoch: epoch)
            return
        }
        run = nil
        offer = nil
        hostRun = nil
        isBeginning = false
        screen = .starting
        await start()
    }

    /// Ends the codes here: Cancel, Not now, a prompt's OK, Fernlet leaving the front, or done.
    func close() {
        epoch += 1
        fault = nil
        shown = nil
        progress = nil
        screen = .closed
    }

    /// The prompt was answered: its button says what comes next.
    func dismissFault() {
        fault = nil
    }

    /// Once a second while the sheet is up: a code older than five minutes ran out, and the codes end when the
    /// household may not show anything (a decoy, an age pause).
    func tick() {
        guard screen != .closed else { return }
        guard shared.mayRun() else { return close() }
        guard fault == nil, isExpired(at: shared.now()) else { return }
        fail(.ranOut)
    }

    /// The camera saw a code come into view, or lost sight of every code: VoiceOver hears that a code is in view
    /// while one is awaited, at most every few seconds.
    func noteCodeInView(_ inView: Bool) {
        guard inView, fault == nil, !awaited.isEmpty else { return }
        say(HouseholdCodeCopy.codeInView, unlessWithin: 3)
    }

    /// The camera stopped while it was needed: asked again, it carries on, or says why it can't.
    func cameraWentAway() async {
        guard cameraIsReady else { return }
        cameraIsReady = false
        _ = await cameraAgrees(epoch: epoch)
    }

    // MARK: - Reading

    /// One QR code's text, as the camera read it. A piece of the code this screen waits for is kept; once the code
    /// is whole, it is read. Anything else changes nothing.
    func scanned(_ payload: String) async {
        let awaited = self.awaited
        guard !awaited.isEmpty, !isReading, let piece = HouseholdCodeWire.piece(from: payload),
              let whole = take(piece) else { return }
        assembler = HouseholdDeviceCodeAssembler()
        guard let raw = HouseholdDeviceCode.step(of: whole), let step = HouseholdCodeStep(rawValue: raw),
              awaited.contains(step) else { return }
        codesRead += 1
        isReading = true
        defer { isReading = false }
        await read(whole, step: step, epoch: epoch)
    }

    /// The person's answer to `c2q` or `c2b`. No ends the codes. A second tap while the yes is being worked on does
    /// nothing, so one yes makes one request.
    func answer(_ yes: Bool) async {
        guard fault == nil, !isReading, screen == .asksJoin || screen == .asksAdd else { return }
        guard yes else { return close() }
        isReading = true
        defer { isReading = false }
        switch side {
        case .newDevice(let needs): await consent(needs)
        case .host(let needs): await request(needs)
        }
    }

    // MARK: - Steps shared by both sides

    /// Asks whether the camera can read codes, and stops with the reason when it can't.
    private func cameraAgrees(epoch: Int) async -> Bool {
        let readiness = await shared.camera()
        guard isCurrent(epoch) else { return false }
        switch readiness {
        case .ready:
            cameraIsReady = true
            return true
        case .denied:
            fail(.noCamera)
        case .cannotScan:
            fail(.cannotScan)
        }
        return false
    }

    /// Adds one piece to the code being put together, and returns the code once it is whole. A piece of another
    /// run starts over with that piece (the latest code in view is the one read); a text that is no household
    /// piece changes nothing.
    private func take(_ piece: Data) -> Data? {
        do {
            let whole = try assembler.add(piece)
            noteProgress()
            return whole
        } catch {
            guard Self.isAnotherRun(error) else { return nil }
            assembler = HouseholdDeviceCodeAssembler()
            let whole = try? assembler.add(piece)
            noteProgress()
            return whole
        }
    }

    /// Whether a refusal was a piece of another run.
    private static func isAnotherRun(_ error: any Error) -> Bool {
        (error as? HouseholdDeviceCodeError) == .anotherRun
    }

    /// The meter, while the new device reads a code of several pieces after showing code 3; the camera's window
    /// comes up with the first of them (`c4b`).
    private func noteProgress() {
        guard screen == .showsConsent || screen == .readsKeys, assembler.count > 1 else { return }
        let reached = HouseholdCodeProgress(received: assembler.received, count: assembler.count)
        guard reached != progress else { return }
        progress = reached
        if screen == .showsConsent { screen = .readsKeys }
        if reached.received < reached.count {
            say(HouseholdCodeCopy.piecesHoldStill(reached.received, of: reached.count), unlessWithin: 2)
        }
    }

    /// Tells VoiceOver `words`, unless it was told something less than `seconds` ago.
    private func say(_ words: LocalizedStringResource, unlessWithin seconds: TimeInterval) {
        let now = shared.now()
        if let lastSpokenAt, now.timeIntervalSince(lastSpokenAt) < seconds { return }
        lastSpokenAt = now
        spokenNow = HouseholdCodeSpoken(id: (spokenNow?.id ?? 0) + 1, words: words)
    }

    /// Reads a whole code of a step this screen waits for.
    private func read(_ code: Data, step: HouseholdCodeStep, epoch: Int) async {
        switch (side, step) {
        case (.newDevice(let needs), .request): await readRequest(code, needs, epoch: epoch)
        case (.newDevice(let needs), .keys): await readKeys(code, needs, epoch: epoch)
        case (.newDevice(let needs), .again): await readAgain(code, needs, epoch: epoch)
        case (.host(let needs), .offer): await readOffer(code, needs, epoch: epoch)
        case (.host(let needs), .consent): await readConsent(code, needs, epoch: epoch)
        case (.newDevice, .offer), (.newDevice, .consent), (.host, .request), (.host, .keys), (.host, .again): break
        }
    }

    /// Shows a code and reads the next one behind it.
    private func show(_ code: Data, on next: HouseholdCodeScreen) {
        let payloads = HouseholdCodeWire.payloads(for: code)
        guard !payloads.isEmpty else { return fail(.wrongCode) }
        shown = HouseholdShownCode(payloads: payloads, madeAt: shared.now())
        progress = nil
        assembler = HouseholdDeviceCodeAssembler()
        screen = next
    }

    /// Reads through the camera's window, nothing shown.
    private func listen(on next: HouseholdCodeScreen) {
        shown = nil
        progress = nil
        assembler = HouseholdDeviceCodeAssembler()
        screen = next
    }

    /// Stops with a prompt; work begun before it is dropped.
    private func fail(_ reason: HouseholdCodeFault) {
        guard screen != .closed else { return }
        epoch += 1
        fault = reason
    }

    /// Whether work begun at `epoch` still counts.
    private func isCurrent(_ epoch: Int) -> Bool {
        epoch == self.epoch && screen != .closed
    }

    /// Whether the code or the run on this screen is more than five minutes old.
    private func isExpired(at now: Date) -> Bool {
        switch screen {
        case .showsOffer, .asksJoin, .showsConsent, .readsKeys:
            return run?.hasExpired(now: now) ?? false
        case .asksAdd, .showsRequest:
            return offer?.hasExpired(now: now) ?? false
        case .showsKeys:
            guard let shown else { return false }
            return now.timeIntervalSince(shown.madeAt) > HouseholdDeviceCode.lifeSeconds
        case .starting, .joined, .readsOffer, .checksOwner, .closed:
            return false
        }
    }

    // MARK: - The new device

    /// Makes code 1, refused while this device is in a household (`f_other`).
    private func beginNewDevice(_ needs: HouseholdCodeNewDeviceNeeds, epoch: Int) async {
        guard let identity = needs.identity() else { return fail(.notReady) }
        let account = await shared.account()
        guard isCurrent(epoch) else { return }
        guard let account else { return fail(.noICloud) }
        let current = await needs.current()
        guard isCurrent(epoch) else { return }
        do {
            let (begun, code) = try await HouseholdNewDeviceRun.begin(identity: identity, kind: thisKind.coreKind, account: account,
                                                                      current: current, now: shared.now())
            guard isCurrent(epoch) else { return }
            run = begun
            show(code, on: .showsOffer)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(HouseholdCodeFault(error, household: needs.currentName()))
        }
    }

    /// Reads code 2 (the account asked again now) and asks the person (`c2b`).
    private func readRequest(_ code: Data, _ needs: HouseholdCodeNewDeviceNeeds, epoch: Int) async {
        guard var current = run, let identity = needs.identity() else { return fail(.notReady) }
        let account = await shared.account()
        guard isCurrent(epoch) else { return }
        guard let account else { return fail(.noICloud) }
        do {
            let ask = try await current.read(code2: code, identity: identity, account: account, now: shared.now())
            guard isCurrent(epoch) else { return }
            run = current
            let display = HouseholdCodeDisplay(decoding: ask.display)
            otherKind = display.deviceKind
            question = HouseholdCodeQuestion(household: display.household, person: display.person)
            shown = nil
            screen = .asksJoin
        } catch {
            guard isCurrent(epoch) else { return }
            fail(HouseholdCodeFault(error))
        }
    }

    /// After the person's yes: code 3, the consent to exactly the request code 2 carried.
    private func consent(_ needs: HouseholdCodeNewDeviceNeeds) async {
        guard let current = run, let identity = needs.identity() else { return fail(.notReady) }
        let epoch = self.epoch
        do {
            let code = try await current.consent(identity: identity, now: shared.now())
            guard isCurrent(epoch) else { return }
            show(code, on: .showsConsent)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(HouseholdCodeFault(error))
        }
    }

    /// Reads code 4 and keeps the household it hands over.
    private func readKeys(_ code: Data, _ needs: HouseholdCodeNewDeviceNeeds, epoch: Int) async {
        guard let current = run, let identity = needs.identity() else { return fail(.notReady) }
        do {
            let replica = try await current.read(code4: code, identity: identity, now: shared.now())
            await keep(replica, needs, epoch: epoch)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(HouseholdCodeFault(error))
        }
    }

    /// Reads the keys shown again, for a device of the person's that is in and has none.
    private func readAgain(_ code: Data, _ needs: HouseholdCodeNewDeviceNeeds, epoch: Int) async {
        guard let identity = needs.identity() else { return fail(.notReady) }
        do {
            let replica = try await HouseholdNewDeviceRun.read(againCode: code, identity: identity, now: shared.now())
            await keep(replica, needs, epoch: epoch)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(HouseholdCodeFault(error))
        }
    }

    /// Hands what code 4 made to the store; the last screen comes once it is kept.
    private func keep(_ replica: HouseholdReplica, _ needs: HouseholdCodeNewDeviceNeeds, epoch: Int) async {
        guard isCurrent(epoch) else { return }
        let kept = await needs.keep(replica)
        guard isCurrent(epoch) else { return }
        guard kept else { return fail(.notReady) }
        run = nil
        shown = nil
        progress = nil
        screen = .joined
    }

    // MARK: - The device that is in

    /// Looks for code 1, once this device can add one: refused with three devices in (`f_three`), and until it has
    /// read the household whole (`f_wait`).
    private func beginHost(_ needs: HouseholdCodeHostNeeds, epoch: Int) async {
        guard let session = needs.session() else { return fail(.notReady) }
        await needs.readWhole()
        guard isCurrent(epoch) else { return }
        let account = await shared.account()
        guard isCurrent(epoch) else { return }
        guard account != nil else { return fail(.noICloud) }
        let replica = await session.replica
        guard isCurrent(epoch) else { return }
        guard replica.devices(of: replica.me).count < HouseholdBounds.maxDevicesPerMember else {
            return fail(.threeDevices(needs.deviceNames()))
        }
        guard replica.isReadyToAddOwnDevice else { return fail(.notReady) }
        listen(on: .readsOffer)
    }

    /// Reads code 1 and asks the person whether the device is theirs (`c2q`).
    private func readOffer(_ code: Data, _ needs: HouseholdCodeHostNeeds, epoch: Int) async {
        let account = await shared.account()
        guard isCurrent(epoch) else { return }
        guard let account else { return fail(.noICloud) }
        do {
            let read = try HouseholdDeviceOffer.read(code1: code, account: account, now: shared.now())
            offer = read
            otherKind = HouseholdDeviceKind(coreKind: read.kind)
            screen = .asksAdd
        } catch {
            fail(hostFault(error, needs))
        }
    }

    /// After the person's yes: code 2, with this device's own digest of the account it is signed in to, asked again
    /// now. A device already added that never opened the household gets its keys again.
    private func request(_ needs: HouseholdCodeHostNeeds) async {
        guard let offer, let session = needs.session() else { return fail(.notReady) }
        let epoch = self.epoch
        let replica = await session.replica
        guard isCurrent(epoch) else { return }
        if replica.devices(of: replica.me).contains(where: { $0.keys == offer.keys }) {
            keysHandedTo = offer.keys.signing
            return await handOverAgain(needs, epoch: epoch)
        }
        let account = await shared.account()
        guard isCurrent(epoch) else { return }
        guard let account else { return fail(.noICloud) }
        do {
            let (made, code) = try await session.ownDeviceCode2(for: offer, display: needs.display().encoded, account: account,
                                                               now: shared.now())
            guard isCurrent(epoch) else { return }
            hostRun = made
            show(code, on: .showsRequest)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(hostFault(error, needs))
        }
    }

    /// Reads code 3, asks for Face ID or the passcode, then signs the `added` and shows the moving code 4.
    private func readConsent(_ code: Data, _ needs: HouseholdCodeHostNeeds, epoch: Int) async {
        guard let made = hostRun, let session = needs.session() else { return fail(.notReady) }
        screen = .checksOwner
        guard await ownerAgrees(needs, epoch: epoch) else { return }
        do {
            let keys = try await session.ownDeviceCode4(made, code3: code, now: shared.now())
            keysHandedTo = made.offer.keys.signing
            needs.added()
            guard isCurrent(epoch) else { return }
            show(keys, on: .showsKeys)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(hostFault(error, needs))
        }
    }

    /// The keys again to the device they were signed for, after the owner check.
    private func handOverAgain(_ needs: HouseholdCodeHostNeeds, epoch: Int) async {
        guard let signing = keysHandedTo, let session = needs.session() else { return fail(.notReady) }
        screen = .checksOwner
        await needs.readWhole()
        guard isCurrent(epoch) else { return }
        guard await ownerAgrees(needs, epoch: epoch) else { return }
        do {
            let code = try await session.ownDeviceCodeAgain(for: signing, now: shared.now())
            guard isCurrent(epoch) else { return }
            show(code, on: .showsKeys)
        } catch {
            guard isCurrent(epoch) else { return }
            fail(hostFault(error, needs))
        }
    }

    /// The owner check before a code that hands over the keys. No passcode is refused (`f_pass`): nothing could
    /// tell the person from whoever holds the device. A check that failed or was cancelled ends the codes.
    private func ownerAgrees(_ needs: HouseholdCodeHostNeeds, epoch: Int) async -> Bool {
        let answer = await needs.verifyOwner()
        guard isCurrent(epoch) else { return false }
        switch answer {
        case .verified:
            return true
        case .passcodeNotSet:
            fail(.noPasscode)
        case .failed:
            close()
        }
        return false
    }

    /// A refusal on the device that is in, with its devices named when there are three. A code 1 this device has
    /// answered already says it ran out (`f_old`'s words): the new device shows a new one.
    private func hostFault(_ error: any Error, _ needs: HouseholdCodeHostNeeds) -> HouseholdCodeFault {
        if (error as? HouseholdDeviceCodeError) == .anotherRun { return .alreadyAnswered }
        let fault = HouseholdCodeFault(error)
        guard case .threeDevices = fault else { return fault }
        return .threeDevices(needs.deviceNames())
    }
}

#if DEBUG
extension HouseholdCodeCeremony {
    /// DEBUG test scenes: draws a screen with sample values and nothing behind it (`HouseholdCodeTestScenes`). A
    /// staged code never runs out.
    func stage(_ screen: HouseholdCodeScreen, fault: HouseholdCodeFault? = nil, payloads: [String]? = nil,
               progress: HouseholdCodeProgress? = nil, otherKind: HouseholdDeviceKind = .unknown,
               question: HouseholdCodeQuestion? = nil) {
        epoch += 1
        self.screen = screen
        self.fault = fault
        self.shown = payloads.map { HouseholdShownCode(payloads: $0, madeAt: .distantFuture) }
        self.progress = progress
        self.otherKind = otherKind
        self.question = question
    }
}
#endif
