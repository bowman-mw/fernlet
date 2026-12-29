import FernletConnections
import FernletDomainModel
import FernletLook
import FernletProximityUI
import FernletSocial
import FernletUI
import ProximityKit
import SwiftUI

/// Friends nearby: where a hangout with a friend starts and an open hangout is joined (World Review Batch
/// 4, `b4-mem-blue-friend`, `b4-mem-blue-join`, approved 2026-10-24). The Album page is only the album now
/// (`b4-mem-root`), so the rows that lived under its header — "Looking for nearby friends…", each nearby
/// phone with its connect ceremony, the discovery failure and "Change name" — live here, each nearby phone
/// drawn as the approved blue-button card for who they are. Someone new is met by tapping phones (World
/// Friends spec §1.1), here as on Home since 2026-12-11 (owner): ``TapToConnectLayer`` draws the rings, the plate
/// and the question, and there is no someone-new card ("Make a friend", `b4-mem-blue-new`, is retired).
///
/// It is a page of the Album panel's own stack (`FriendsRoute.nearby`), opened from Home's blue button
/// ("Start a hangout with Sam", or "Friends nearby"). The page starts no radio of its own: discovery runs
/// only where `ProximityRunPolicy` lets it, in the foreground, and strangers are never drawn on the map.
/// Starting works as today: tap the phones together (or Connect / the code exchange on phones without
/// ranging), and the hangout's celebration plays; the Album panel then closes back to Home, where the
/// hangout's button now sits.
///
/// Activities (planned hangouts others can join) are one link down, since they left the Album page.
struct FriendsNearbyPage: View {
    var store: FernletStore
    /// The page's side of the tap; the Album panel holds it, since its celebration waits for the question to go.
    var tapCue = TapToConnectHomeCue()
    /// Whether the page is on top of the Album panel with nothing of the panel's over it.
    var isOnTop = false

    @Environment(\.scenePhase) private var scenePhase
    /// Whether a nearby phone's card has a sheet of its own up (a code shown or scanned).
    @State private var cardSheetIsUp = false

    private var manager: MeshNetworkManager { store.meshNetworkManager }
    /// How near the friends on the page are, for the plate and the question.
    private var friendTap: FriendsNearbyTap { FriendsNearbyTap(slots: manager.slots) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(FriendsNearbyTapCopy.intro)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                // A friend that close has their own card saying how far and what to do.
                if !friendTap.isFriendClose { TapToConnectPlate() }
                tapLine
                people
                    .animation(.easeInOut(duration: 0.3), value: manager.isSearching)
                    .animation(.easeInOut(duration: 0.3), value: manager.slots.count)
                displayNameHint
                NavigationLink(value: FriendsRoute.activities) {
                    FriendsLinkCard(title: Text("Activities"),
                                    detail: Text(FriendsNearbyTapCopy.activities),
                                    sprite: FriendsSprites.flag, spriteScale: 3)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("friends.nearby.activities")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 24)
        }
        .fernletPageBackground()
        .accessibilityIdentifier("friends.nearby")
        .onPreferenceChange(FriendsNearbyCardSheetKey.self) { cardSheetIsUp = $0 }
        .modifier(TapToConnectLayer(store: store, cue: tapCue, page: .friendsNearby,
                                    isFrontmost: isOnTop && scenePhase == .active && !cardSheetIsUp,
                                    isFriendTapping: friendTap.isFriendTapping))
    }

    /// What became of a tap, once: the other person said Not now, or the phones didn't link. The plate says the
    /// rest, so "Ooh! Who's that?" stays Sprout's on Home.
    @ViewBuilder
    private var tapLine: some View {
        if let line = tapCue.line, line != .someoneClose {
            FriendsNearbyNote(sprite: WorldSprites.face, text: Text(line.text))
                .accessibilityIdentifier("friends.nearby.tapLine")
        }
    }

    /// The people: in a session, who's here; otherwise what discovery is doing — a failure, a card per
    /// nearby phone, or the looking row.
    @ViewBuilder
    private var people: some View {
        if showsDemoCards {
            FriendsNearbyDemoCards()
        } else if manager.isInSession {
            FriendsNearbyNote(sprite: FriendsSprites.people, text: Text(sessionLine))
        } else if manager.isSearching, let discoveryError = manager.discoveryError,
                  FriendsDiscoveryFailure.isRadioFailure(discoveryError) {
            // Only the radio itself failing replaces the cards: a tunnel one phone refused (a stranger's
            // Fernlet, or a friend on an older build) says nothing about Local Network or other friends.
            FriendsDiscoveryFailureCard(message: discoveryError, showsDetail: store.proximityDebugToolsEnabled)
        } else if manager.isSearching, !manager.slots.isEmpty {
            VStack(spacing: 12) {
                ForEach(manager.slots) { slot in personCard(slot) }
            }
        } else if store.sessionPhotoReviewCoordinator.blocksDiscovery {
            // State map `discovery-radio#0`: the photo review keeps the search down, so the page says why.
            FriendsNearbyNoteWithAction(
                sprite: WorldSprites.face, text: Text(FriendsNearbyIdleCopy.photosFirst),
                action: Text(PendingPhotoReviewCard.button), identifier: "friends.nearby.choosePhotos"
            ) { store.sessionPhotoReviewCoordinator.reopen() }
        } else if store.nearbySearchGaveUp {
            // The five-minute search found nobody and stopped; "Look again" starts another.
            FriendsNearbyNoteWithAction(
                sprite: WorldSprites.face, text: Text(FriendsNearbyIdleCopy.stoppedLooking),
                action: Text(FriendsNearbyIdleCopy.lookAgain), identifier: "friends.nearby.lookAgain"
            ) { store.lookForNearbyFriendsAgain() }
        } else {
            // Not `person.2`: the face says who, the line says the radio is listening.
            FriendsNearbyNote(sprite: WorldSprites.face, text: Text("Looking for nearby friends…"))
        }
    }

    /// Whether the page draws its three stand-in cards: for the screenshot hook, and in the App
    /// Review demo while no real phone is nearby (a reviewer has no second iPhone in the room).
    private var showsDemoCards: Bool {
        // R8: the App Review demo build only (`ReviewDemo`).
        #if FERNLET_DEMO
        if ReviewDemo.isActive, !manager.isInSession, manager.slots.isEmpty { return true }
        #endif
        return FriendsUITestHooks.nearbyDemo
    }

    /// "You're in a hangout with Sam and Rae." (owner's form answer 33: a hangout, not a session) — first
    /// names only, never an identifier.
    private var sessionLine: LocalizedStringKey {
        let names = manager.sessionParticipants.filter { !$0.isLocal }.map {
            PeerNameDisplay.firstName($0.displayName, fingerprint: $0.fingerprint, placeholder: .met, in: .fernlet)
        }
        guard !names.isEmpty else { return "You're in a hangout. It lives on Home's hangout button." }
        return "You're in a hangout with \(FriendsSessionNames.sentence(names)). It lives on Home's hangout button."
    }

    /// One nearby phone as the card for who they are.
    private func personCard(_ slot: PeerSlot) -> some View {
        NearbyPersonCard(
            slot: slot,
            kind: kind(of: slot),
            showDebugOverride: store.proximityDebugToolsEnabled,
            onForceConnect: { manager.commitManualProximity(slotID: slot.id) },
            // The QR is minted FOR THIS CARD: only a challenge arriving on this slot may answer it,
            // so the manager binds the nonce to slot.id.
            onMakeVerifyQR: { manager.makeLocalVerifyQRURL(slotID: slot.id) },
            onDismissVerifyQR: { manager.clearActiveVerifyQR() },
            // Bound to THIS card, exactly like the QR above: a valid code belonging to a different
            // nearby person is refused, not searched for.
            onScanVerified: { url in manager.beginQRVerification(with: url, slotID: slot.id) }
        )
    }

    /// Who this phone is: a kept friend by first name (blocked and removed people are not friends), in
    /// an open hangout, or not a friend's ("Someone nearby").
    private func kind(of slot: PeerSlot) -> FriendsNearbyKind {
        let identity = NearbyPersonCard.identity(in: slot.coordinator.state)
        let friend = identity.flatMap { peer in
            store.trustedProximityPeers.first { $0.fingerprint == peer.fingerprint && $0.blockedAt == nil && $0.revokedAt == nil }
        }
        let name = friend.map { PeerNameDisplay.firstName($0.displayName, fingerprint: $0.fingerprint, placeholder: .met, in: .fernlet) }
        return FriendsNearbyKind.classify(friendName: name, discoveryInfo: slot.peer.discoveryInfo)
    }

    /// "You appear as iPhone · Change" while no name is set: the person on the other phone sees this
    /// device's name once the phones say who they are (it travels in the connection, never in the
    /// discovery broadcast, whose name is random), so it is said where the connecting happens, and links
    /// to the field.
    @ViewBuilder
    private var displayNameHint: some View {
        if store.settings.proximityDisplayName.trimmingCharacters(in: .whitespaces).isEmpty {
            NavigationLink(value: FriendsRoute.friendList) {
                FriendsSlimRow {
                    Text("You appear as \(store.resolvedProximityDisplayName)")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                } trailing: {
                    Text("Change")
                        .font(FernletFramedFont.buttonSmall)
                        .foregroundStyle(WorldPalette.mossInk)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("friends.changeDisplayName")
            .accessibilityLabel("You appear as \(store.resolvedProximityDisplayName). Change the name friends see.")
            // Voice Control: the row's drawn action word, not the two-sentence label.
            .accessibilityInputLabels([Text("Change"), Text("Change name")])
        }
    }
}

/// How near the friends Friends nearby already lists are, so the tap's own words step back for them: two kept
/// friends are linked by the hangout search as their phones meet, with nothing to ask, while the tap rendezvous
/// (which can't know who it hears) sees the same two phones.
struct FriendsNearbyTap: Equatable {
    /// Within this the rings show (ProximityKit's 3 m), and the friend's card gives the distance.
    static let closeMeters = 3.0
    /// Within this the phones are being tapped, or have just been (the approach cue's re-arm distance).
    static let tappingMeters = ProximityApproachCue.rearmMeters

    /// Whether a listed friend is within ``closeMeters``.
    let isFriendClose: Bool
    /// Whether a listed friend's phone is being tapped now, or has just linked.
    let isFriendTapping: Bool

    /// Reads the distances of the phones waiting to be tapped, and whether one has linked.
    init(slots: [PeerSlot]) {
        var distances: [Double] = []
        var hasLinked = false
        // R2: bounded by the mesh's slot cap.
        for slot in slots {
            switch slot.coordinator.state {
            case .awaitingProximityCommit:
                if case .meters(let meters, _) = slot.coordinator.lastKnownDistance { distances.append(meters) }
            case .connected, .transferring: hasLinked = true
            default: break
            }
        }
        self.init(distances: distances, hasLinked: hasLinked)
    }

    init(distances: [Double], hasLinked: Bool) {
        isFriendClose = hasLinked || distances.contains { $0 <= Self.closeMeters }
        isFriendTapping = hasLinked || distances.contains { $0 <= Self.tappingMeters }
    }
}

/// Whether any card on Friends nearby has a sheet up: the question must not be asked over one.
struct FriendsNearbyCardSheetKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Friends nearby's words since phones tapped there meet too (owner, 2026-12-11; words approved the same day).
nonisolated enum FriendsNearbyTapCopy {
    /// The page's first line.
    static let intro = LocalizedStringResource(
        "friends.nearby.intro",
        defaultValue: "Bring your phones together to start. They'll see your name and companion. Nothing else is shared until you both say yes.",
        comment: "Friends nearby, the page's first line. Tapping two phones shows each person the other's name and companion (their little creature), then asks both whether to start a hangout")
    /// Under "Activities".
    static let activities = LocalizedStringResource(
        "friends.nearby.activitiesDetail", defaultValue: "A walk, coffee or meal for the people in your hangout",
        comment: "Friends nearby, under the Activities link: an activity you plan is offered to the people in the hangout you're in, and to nobody else")
}

/// The words Friends nearby says when it is not looking (state map `discovery-radio#0`, owner 2026-12-01).
nonisolated enum FriendsNearbyIdleCopy {
    /// The search found nobody for five minutes and stopped.
    static let stoppedLooking = LocalizedStringResource(
        "friends.nearby.stoppedLooking", defaultValue: "Stopped looking. Nobody turned up nearby.",
        comment: "Friends nearby, after five minutes of looking for nearby friends found nobody and the search stopped. A Look again button follows")
    /// The button that looks for another five minutes.
    static let lookAgain = LocalizedStringResource(
        "friends.nearby.lookAgain", defaultValue: "Look again",
        comment: "Friends nearby button after the search stopped: looks for nearby friends for another five minutes")
    /// Photos from the last hangout wait for a choice, so no new hangout can start yet.
    static let photosFirst = LocalizedStringResource(
        "friends.nearby.photosFirst", defaultValue: "Choose what to keep from your last hangout first.",
        comment: "Friends nearby, while photos from the last in-person hangout still wait to be kept or deleted; no new hangout starts until then. A Choose photos button follows")
}

/// One slim line on Friends nearby with a button under it: the search stopped (Look again), or the last
/// hangout's photos wait (Choose photos).
struct FriendsNearbyNoteWithAction: View {
    let sprite: WorldSprite
    let text: Text
    let action: Text
    let identifier: String
    let perform: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FriendsNearbyNote(sprite: sprite, text: text)
            Button(action: perform) { action }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityIdentifier(identifier)
        }
    }
}

/// One slim line on Friends nearby: a small pixel sprite and the sentence (looking for nearby friends,
/// or the session you're in).
struct FriendsNearbyNote: View {
    let sprite: WorldSprite
    let text: Text

    var body: some View {
        FriendsSlimRow {
            WorldSpriteView(sprite: sprite, scale: 2)
            text
                .font(FernletFramedFont.notice)
                .foregroundStyle(WorldPalette.dim)
                .fixedSize(horizontal: false, vertical: true)
        } trailing: {
            EmptyView()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Which of the mesh radio's `discoveryError` lines mean discovery itself is down.
///
/// ProximityKit 0.2.0 hands every transport failure to one `String?` (`MeshNetworkManager.discoveryError`,
/// fed by `NetworkMeshSession.report(_:)`), whether the Bonjour browser failed (a declined Local Network
/// prompt) or one phone's tunnel was refused. A refusal is per phone: a stranger with Fernlet nearby is
/// refused `noDialProof`, and a build-460 phone (protocol 1) fails the introduction with a decode or
/// stream-closed error. ProximityKit exposes nothing that tells a version mismatch from a stranger, so
/// neither earns a card; only the radio's own start/run failures do. Matched on ProximityKit's frozen
/// English prefixes (developer text, never localized); a refusal line names none of them.
enum FriendsDiscoveryFailure {
    /// The opening words of every radio-level failure `NetworkMeshSession` and the transport selection
    /// report in 0.2.0: the listener, the browser, and the radio not starting at all.
    static let radioFailurePrefixes = [
        "The Bonjour browser ",
        "The QUIC listener ",
        "The QUIC mesh radio could not start"
    ]

    /// Whether `message` says the radio could not look at all (the Local Network card's case), rather
    /// than that one phone's tunnel was refused or gave up.
    static func isRadioFailure(_ message: String) -> Bool {
        radioFailurePrefixes.contains { message.hasPrefix($0) }
    }
}

/// Shown in place of the looking line when the radios failed to start.
///
/// Only for ``FriendsDiscoveryFailure/isRadioFailure(_:)`` lines: a refused tunnel leaves the cards.
///
/// The transport detects this (`NetworkMeshSession`'s `onTransportError`) and routes it to
/// `manager.discoveryError`. A discovery failure happens before any session, so without this card the
/// message was set and never seen. On a device the likely cause is a declined Local Network prompt, so
/// it leads with that; the transport's own words are developer text, shown only with the proximity
/// debug tools on.
struct FriendsDiscoveryFailureCard: View {
    let message: String
    let showsDetail: Bool

    var body: some View {
        FriendsNoticeCard(tone: .warn, symbolName: "wifi.exclamationmark") {
            Text("Can't look for nearby friends")
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
            Text("Fernlet needs Local Network access to find friends in person. Check Settings › Fernlet › Local Network, then come back to this screen.")
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fixedSize(horizontal: false, vertical: true)
            // Frozen English that can name a tunnel, an error and its identifiers (2026-09-29).
            if showsDetail {
                Text(verbatim: message)
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("friends.discoveryFailure")
        .accessibilityElement(children: .combine)
    }
}

/// DEBUG screenshots only (`FERNLET_UI_TEST_NEARBY_DEMO`; the hook is false in Release): Friends
/// nearby's cards over stand-in people, as a phone without ranging draws them — Sam nearby, and Sam in a
/// picnic with one other — since a simulator has no nearby phones. With a tap staged as well
/// (`FERNLET_UI_TEST_TAP=close`) they draw as phones that range, waiting to be tapped. Display only.
struct FriendsNearbyDemoCards: View {
    var body: some View {
        let someone = PeerNameDisplay.text(for: .nearby)
        let confirm = String(localized: "friends.nearby.tapToConfirm", defaultValue: "Tap to confirm connection",
                             comment: "A nearby-friend row's status when a tap on this phone completes the connection")
        let tapPhones = String(localized: "friends.nearby.tapPhones", defaultValue: "Tap phones together to connect",
                               comment: "A nearby-friend row's status before the phones are close: bring them together to connect")
        let isRanging = TapToConnectStage.current != nil
        VStack(spacing: 12) {
            ForEach(Self.kinds.indices, id: \.self) { index in
                let kind = Self.kinds[index]
                NearbyPersonCardChrome(kind: kind, someoneNearby: someone) {
                    NearbyPersonChoice(kind: kind, someoneNearby: someone, stateLabel: isRanging ? tapPhones : confirm,
                                       holdHint: isRanging ? Text(TapToConnectCopy.holdSideBySide) : nil)
                } extra: {
                    if !isRanging {
                        Text("Verify")
                            .frame(minWidth: 88)
                            .modifier(FriendsNearbyDemoPill())
                    }
                }
            }
        }
    }

    /// The stand-in people: a friend, and a friend in an open hangout.
    private static let kinds: [FriendsNearbyKind] = [
        .friend(name: "Sam"),
        .hangout(friend: "Sam", hangoutName: "Picnic", others: 1)
    ]
}

/// The demo's secondary button face: the framed small pill, drawn without a button (nothing to do).
struct FriendsNearbyDemoPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(FernletFramedFont.buttonSmall)
            .foregroundStyle(WorldPalette.bark)
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
    }
}
