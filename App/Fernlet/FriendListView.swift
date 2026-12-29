import FernletLook
import ProximityKit
import FernletConnections
import FernletSocial
import SwiftUI
import FernletDomainModel
import FernletUI
import FernletProximityUI

/// The segment filter for the trusted-peer list: everyone, active friends, or blocked peers.
///
/// Backing model for the `HubSectionPicker` at the top of ``FriendListView``. Nothing stores or sends
/// a filter, so the segment title is plain display copy (``title``); the raw value is only the
/// segment's identity.
private enum FriendListFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case friends = "Friends"
    case blocked = "Blocked"
    var id: String { rawValue }

    /// The segment's title. Resolved here because `HubSectionPicker` draws a `String` verbatim.
    var title: String {
        switch self {
        case .all:
            String(localized: "friends.filter.all", defaultValue: "All",
                   comment: "Friends & Blocks segment: show everyone you have met")
        case .friends:
            String(localized: "friends.filter.friends", defaultValue: "Friends",
                   comment: "Friends & Blocks segment: show only current friends")
        case .blocked:
            String(localized: "friends.filter.blocked", defaultValue: "Blocked",
                   comment: "Friends & Blocks segment: show only people you have blocked")
        }
    }
}

/// The "Friends & Blocks" management screen: every trusted proximity peer, searchable and
/// filterable, with block/unblock, remove, report, and heart-sending per peer.
///
/// Pushed from Settings' Friends group (`b4-mem-settings-friends`; the Friends tab header before), and from Friends nearby's "Change" while no name is set. Rows expand in place into a detail card (accepted/seen
/// dates, status timestamps, and the collapsed "Safety code": the one place the app still shows a
/// fingerprint) whose actions mirror the swipe actions; all
/// mutations go through ``FernletStore`` (`blockProximityPeer`, `revokeTrustedProximityPeer`,
/// `reportProximityPeer`, …). Report runs the app's one people-report flow (`peerReportFlow`, shared
/// since 2026-10-15 with Report… on a session message or photo): the reason sheet, then a note
/// offering the developer contact route. The screen also owns the user's mesh display name — committed only
/// on Return / focus loss / disappear, never per keystroke, because the name rides the discovery
/// broadcast and a half-typed value must never persist — and the "Send good vibes" heart flow:
/// live presence sends via `PresenceManager`, plus the consent-gated away-hearts dead-drop path
/// (`HeartDropService.queueHeart`) with nothing-silent status copy from ``AwayHeartsCopy``.
struct FriendListView: View {
    var store: FernletStore
    @Binding var isTabBarCompact: Bool
    @Binding var tabResetToken: Int

    @State private var searchText = ""
    @State private var displayName = ""
    @State private var filter: FriendListFilter = .all
    @State private var selected: ProximityTrustedPeerRecord?
    @State private var peerToBlock: ProximityTrustedPeerRecord?
    @State private var blockConfirmShown = false
    /// The friend a "Remove …?" confirmation is about. Removing revokes trust and forgets their
    /// cached state — you have to meet in person again — so it asks first, exactly as Block does.
    @State private var peerToRemove: ProximityTrustedPeerRecord?
    /// The person the report flow is open for, if any.
    @State private var reportSubject: PeerReportSubject?
    /// Someone you live with whom Block is asking about (household spec section 15, `bl1`): the household's
    /// Block prompt, with Block and leave, in place of today's.
    @State private var housemateToBlock: HouseholdBlockAsk<ProximityTrustedPeerRecord>?
    /// Who lives with you, for the household's Block and Report words (nobody until the host says).
    @Environment(\.householdSafety) private var householdSafety
    // Away hearts (bitchat adoptions Increment 3): the first-use consent target + the local
    // status line for queue outcomes (separate from the live-send heartSendState pipeline).
    @State private var awayConsentPeer: ProximityTrustedPeerRecord?
    @State private var awayStatus: String?
    /// The friend whose safety code is revealed in their open detail card, if any. Collapsed by
    /// default, and again whenever a row is tapped open or shut.
    @State private var revealedSafetyCode: UUID?
    @FocusState private var nameFieldFocused: Bool

    var body: some View {
        List {
            displayNameRow
            searchRow
            filterPicker
            // Compute the sorted/filtered list ONCE per render. It was previously re-derived on
            // every access — `.isEmpty` here, the `ForEach`, and `filteredPeers.last?.id` inside
            // each row — re-sorting and re-filtering the whole peer list O(n) times per render.
            let peers = filteredPeers
            peerList(peers, lastPeerID: peers.last?.id)
            safetyFooterRow
        }
        .listStyle(.plain)
        .fernletTabBarCompaction($isTabBarCompact, resetToken: $tabResetToken)
        .scrollContentBackground(.hidden)
        // The title is on the panel's plate (`fernletPushedPage` at the push); the dots show here.
        .fernletPageBackground()
        .peerReportFlow($reportSubject, onReport: { subject, reason in fileReport(subject, reason: reason) },
                        onLeaveHousehold: householdSafety.leave)
        .onAppear {
            displayName = store.settings.proximityDisplayName
            store.recomputeCloseFriendsIfNeeded()
        }
        // Catch a name edited right up to a navigation/tab change that never resigned focus.
        .onDisappear { commitDisplayName() }
        .fernletPrompt("Block peer?", isPresented: $blockConfirmShown, tone: .serious) {
            blockAlertActions
        } message: {
            blockAlertMessage
        }
        .householdBlockPrompt($housemateToBlock, block: { block($0) }, blockAndLeave: { peer in
            block(peer)
            householdSafety.leave()
        })
        .fernletPrompt(
            peerToRemove.map { "Remove \(shownName($0))?" } ?? "Remove friend?",
            isPresented: $peerToRemove.isPresent(),
            presenting: peerToRemove, tone: .serious
        ) { peer in
            removeAlertActions(peer)
        } message: { _ in
            Text("You'll need to meet in person to add them again.")
        }
        // A block or report of someone in a hangout of three or more says they stay until someone
        // else agrees, with Leave (state-map finding friend-record#1).
        .modifier(HangoutBlockNoticeAlert(store: store,
                                          isActive: !blockConfirmShown && reportSubject == nil && housemateToBlock == nil))
    }

    /// The mesh display-name field — what nearby peers see, committed only when the edit finishes.
    private var displayNameRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            displayNameField
            Text("Friends nearby see this name.")
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .padding(.horizontal, 4)
        }
        .listRowInsets(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var displayNameField: some View {
        HStack(spacing: 10) {
            Text("You appear as")
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.dim)
            Spacer()
            // The placeholder is the name that is ACTUALLY broadcast when the field is empty (the
            // device name), not an invented "Your name" — otherwise friends see "iPhone" and nothing
            // here ever said so.
            TextField(store.resolvedProximityDisplayName, text: $displayName,
                      prompt: .fieldPrompt(verbatim: store.resolvedProximityDisplayName))
                .font(FernletFramedFont.fieldBold)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(WorldPalette.bark)
                .submitLabel(.done)
                .focused($nameFieldFocused)
                // Commit only when the user finishes — on Return, and when focus leaves the
                // field — never per keystroke. The old `.onChange` wrote the name to the synced
                // blob on every character AND fired on the `.onAppear` seed, and it would
                // persist a half-typed or empty name (which is also what a mesh peer sees, since
                // the display name rides the discovery broadcast) if the user navigated away
                // mid-edit. `commitDisplayName` rejects an empty value and restores the stored one.
                .onSubmit { commitDisplayName() }
                .onChange(of: nameFieldFocused) { _, focused in
                    if !focused { commitDisplayName() }
                }
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 54)
        .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius)
            .strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius).fill(WorldPalette.ink.opacity(0.22)).offset(y: 3) }
    }

    /// The search field. It still matches a fingerprint (someone who has one to hand can paste it),
    /// but it says "name": a fingerprint is not something the list asks anyone to know.
    private var searchRow: some View {
        FriendsSearchField(prompt: "Search by name", text: $searchText)
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 8, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// All / Friends / Blocked segment control.
    private var filterPicker: some View {
        HubSectionPicker(
            sections: FriendListFilter.allCases,
            selection: $filter
        ) { $0.title }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// The peer rows themselves (or the empty state), each expandable in place and swipeable.
    @ViewBuilder
    private func peerList(_ peers: [ProximityTrustedPeerRecord], lastPeerID: UUID?) -> some View {
        if peers.isEmpty {
            FriendsEmptyNote(text: Text(emptyStateText))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        } else {
            // One framed card of rows (b2-friend-list): the List keeps the swipe actions.
            ForEach(peers) { peer in
                peerCell(peer, isLast: peer.id == lastPeerID)
                    .fernletFramedListRow(isFirst: peer.id == peers.first?.id, isLast: peer.id == lastPeerID)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        swipeActions(for: peer)
                    }
            }
        }
    }

    /// One peer row: the summary line, the expanded detail card when selected, and the divider.
    private func peerCell(_ peer: ProximityTrustedPeerRecord, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            peerRow(peer)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        selected = selected?.id == peer.id ? nil : peer
                        revealedSafetyCode = nil
                    }
                }

            if let expanded = selected, expanded.id == peer.id {
                peerDetailCard(peer)
                    .padding(.bottom, 12)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// The always-available route to the safety explainer — blocking happens on this screen, so the
    /// page that explains reporting (and what happens next) belongs at the end of it, not only in
    /// Settings › Privacy.
    private var safetyFooterRow: some View {
        // A ZStack-hidden link under a framed card: inside a `List` a bare NavigationLink hangs the
        // system chevron outside the card, next to the card's own pixel one.
        ZStack {
            NavigationLink {
                SafetyReportingView()
                    .fernletPushedPage("Safety & reporting")
            } label: {
                EmptyView()
            }
            .opacity(0)
            FriendsLinkCard(title: Text("Safety & reporting"), sprite: FriendsSprites.heartMoss)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("friends.safetyReporting")
        .listRowInsets(EdgeInsets(top: 18, leading: 16, bottom: 28, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Remove / block-or-unblock / report, the swipe mirror of the detail card's actions.
    @ViewBuilder
    private func swipeActions(for peer: ProximityTrustedPeerRecord) -> some View {
        Button(role: .destructive) {
            peerToRemove = peer
        } label: {
            Label("Remove", systemImage: "trash")
        }

        if peer.blockedAt == nil {
            Button {
                askToBlock(peer)
            } label: {
                Label("Block", systemImage: "hand.raised")
            }
            .tint(Color.terracotta)
        } else {
            Button {
                store.unblockProximityPeer(signingPublicKey: peer.signingPublicKey)
            } label: {
                Label("Unblock", systemImage: "hand.raised.slash")
            }
            .tint(Color.moss)
        }

        if peer.reportedAt == nil {
            Button {
                reportSubject = personSubject(for: peer)
            } label: {
                Label("Report", systemImage: "flag")
            }
            .tint(Color.goldenrod)
        } else {
            Button {
                store.withdrawProximityPeerReport(signingPublicKey: peer.signingPublicKey)
            } label: {
                Label("Withdraw report", systemImage: "flag.slash")
            }
            .tint(Color.slate)
        }
    }

    /// The report flow's subject for one person: their key and the name this list shows, with the household's
    /// words when they live with you (`rp1`).
    private func personSubject(for peer: ProximityTrustedPeerRecord) -> PeerReportSubject? {
        PeerReportSubject.person(signingPublicKey: peer.signingPublicKey, displayName: shownName(peer))?
            .livingWith(householdSafety.householdName(peer.fingerprint))
    }

    /// Block asks first: the household's prompt for someone you live with (`bl1`), today's otherwise.
    private func askToBlock(_ peer: ProximityTrustedPeerRecord) {
        if let household = householdSafety.householdName(peer.fingerprint) {
            housemateToBlock = HouseholdBlockAsk(subject: peer, name: shownName(peer), household: household)
        } else {
            peerToBlock = peer
            blockConfirmShown = true
        }
    }

    /// Blocks one person and closes their open card.
    private func block(_ peer: ProximityTrustedPeerRecord) {
        store.blockProximityPeer(signingPublicKey: peer.signingPublicKey)
        if selected?.id == peer.id { selected = nil }
    }

    /// Files a person's report — recorded in the trust vault on this device, the person blocked —
    /// and closes their open card.
    private func fileReport(_ subject: PeerReportSubject, reason: ReportReason) {
        store.reportProximityPeer(signingPublicKey: subject.signingPublicKey, reason: reason)
        if selected?.signingPublicKey == subject.signingPublicKey { selected = nil }
    }

    /// Confirm/cancel for the remove alert. Removing revokes trust and forgets the friend's cached
    /// state, so it asks first — the most destructive of the three row actions used to be the only
    /// one that fired silently.
    @FernletPromptButtons
    private func removeAlertActions(_ peer: ProximityTrustedPeerRecord) -> [FernletPromptButton] {
        FernletPromptButton("Remove", role: .destructive) {
            store.revokeTrustedProximityPeer(signingPublicKey: peer.signingPublicKey)
            if selected?.id == peer.id { selected = nil }
            peerToRemove = nil
        }
        FernletPromptButton("Cancel", role: .cancel) { peerToRemove = nil }
    }

    /// Confirm/cancel for the block alert.
    @FernletPromptButtons
    private var blockAlertActions: [FernletPromptButton] {
        FernletPromptButton("Block", role: .destructive) {
            if let peer = peerToBlock { block(peer) }
            peerToBlock = nil
        }
        FernletPromptButton("Cancel", role: .cancel) {
            peerToBlock = nil
        }
    }

    /// The block alert's explanatory line (nil when no peer is pending).
    private var blockAlertMessage: Text? {
        peerToBlock.map { peer in
            Text("Blocking \(shownName(peer)) will hide their content from you and yours from them.")
        }
    }

    // MARK: - Peer row

    private func peerRow(_ peer: ProximityTrustedPeerRecord) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: shownName(peer))
                    .font(.fernlet(.headerMedium))
                    .foregroundStyle(Color.bark)

                // The raw hex fingerprint lives behind the expanded detail card's "Safety code", not
                // on every row: it is a verification tool, not a name, and a wall of hex made the
                // roster read as a security console rather than a list of friends.

                Text("Last seen \(peer.lastSeenAt.relativeFormatted)")
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.slate)
            }

            Spacer()

            if peer.blockedAt == nil && peer.revokedAt == nil {
                if store.isCloseFriend(fingerprint: peer.fingerprint) {
                    Text("Close")
                        .font(.fernlet(.labelSmall))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(Color.parchment)
                        .background(Color.fern, in: Capsule())
                }
                fuzzyStateChip(for: peer)
            }
            statusBadge(for: peer)
        }
        .padding(.vertical, 12)
    }

    /// A friend's fuzzy vibe (thriving/okay/struggling) from the last time you met — never a number.
    /// Shows an "as of …" qualifier once it's more than a couple of days old; nothing at all past 30 days.
    @ViewBuilder
    private func fuzzyStateChip(for peer: ProximityTrustedPeerRecord) -> some View {
        if let cached = store.cachedFriendState(fingerprint: peer.fingerprint) {
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 5) {
                    Circle().fill(fuzzyColor(cached.fuzzyState)).frame(width: 7, height: 7)
                    Text(verbatim: cached.fuzzyState.displayName)
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.bark)
                }
                if Date().timeIntervalSince(cached.capturedAt) > 48 * 3600 {
                    Text("as of \(cached.capturedAt.relativeFormatted)")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                }
            }
        }
    }

    private func fuzzyColor(_ state: FriendFuzzyState) -> Color {
        switch state {
        case .thriving: Color.moss
        case .okay: Color.goldenrod
        case .struggling: Color.terracotta
        }
    }

    @ViewBuilder
    private func statusBadge(for peer: ProximityTrustedPeerRecord) -> some View {
        if peer.blockedAt != nil {
            Text("Blocked")
                .font(.fernlet(.labelSmall))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(Color.terracotta)
                .background(Color.terracotta.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.terracotta.opacity(0.20), lineWidth: 1))
        } else if peer.revokedAt != nil {
            Text("Removed")
                .font(.fernlet(.labelSmall))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(Color.slate)
                .background(Color.cream, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bark.opacity(0.10), lineWidth: 1))
        } else {
            Text("Friend")
                .font(.fernlet(.labelSmall))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .foregroundStyle(Color.parchment)
                .background(Color.moss, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    // MARK: - Expanded detail card

    private func peerDetailCard(_ peer: ProximityTrustedPeerRecord) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                detailRow("Friends since", value: peer.firstAcceptedAt.formatted(date: .abbreviated, time: .omitted))
                detailRow("Last seen", value: peer.lastSeenAt.formatted(date: .abbreviated, time: .shortened))
                // "Mode: Uwb/Manual" was transport trivia in a friend's card — how the two phones
                // met changes nothing the user can act on. The Connection Inspector still shows it.
                if let revokedAt = peer.revokedAt {
                    detailRow("Revoked", value: revokedAt.formatted(date: .abbreviated, time: .omitted))
                }
                if let blockedAt = peer.blockedAt {
                    detailRow("Blocked since", value: blockedAt.formatted(date: .abbreviated, time: .omitted))
                }
                if let reportedAt = peer.reportedAt {
                    detailRow("Reported", value: reportedAt.formatted(date: .abbreviated, time: .omitted))
                }
                safetyCodeDisclosure(peer)
            }

            if peer.blockedAt == nil && peer.revokedAt == nil && store.settings.allowNearbyHearts {
                Divider().overlay(Color.bark.opacity(0.08))
                heartRow(peer)
            }

            Divider().overlay(Color.bark.opacity(0.08))

            // These four ACT on a person, so they take the 44pt action pill rather than the 34pt
            // selection chip, and stack at accessibility text sizes instead of splitting words.
            AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
                if peer.blockedAt == nil {
                    Button("Block") { askToBlock(peer) }
                        .buttonStyle(ActionPillButtonStyle(.destructive))
                } else {
                    Button("Unblock") {
                        store.unblockProximityPeer(signingPublicKey: peer.signingPublicKey)
                        if selected?.id == peer.id { selected = nil }
                    }
                    .buttonStyle(ActionPillButtonStyle(.primary))
                }

                Button("Remove") { peerToRemove = peer }
                    .buttonStyle(ActionPillButtonStyle(.destructive))

                if peer.reportedAt == nil {
                    Button("Report") { reportSubject = personSubject(for: peer) }
                        .buttonStyle(ActionPillButtonStyle(.destructive))
                } else {
                    // The report only: a reported person stays blocked until Unblock (owner, 2026-11).
                    Button("Withdraw report") {
                        store.withdrawProximityPeerReport(signingPublicKey: peer.signingPublicKey)
                    }
                    .buttonStyle(ActionPillButtonStyle(.secondary))
                    .accessibilityIdentifier("friends.withdrawReport")
                }
            }
        }
        .padding(16)
        .background(Color.cream, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.bark.opacity(0.08), lineWidth: 1))
    }

    // MARK: - Send good vibes

    /// In-person hearts, delivered over the hangout's own link when this friend is in it, and otherwise over the
    /// presence radio (mesh redesign Phase 4b), which rests during a hangout (2026-12-17). The button
    /// lights up only while the friend is linked or recognized nearby and the 5-minute per-friend
    /// cooldown is clear; sending runs a multi-second connect → verify → send pipeline surfaced
    /// below. No counts of sent or received hearts appear anywhere.
    @ViewBuilder
    private func heartRow(_ peer: ProximityTrustedPeerRecord) -> some View {
        // In-person hearts require presence (Group 2). When hearts are on but the presence layer is
        // off, every friend would otherwise read a dead "Not nearby" — surface an actionable
        // enable-presence state instead. Reachability is only meaningful once presence is on.
        // Away delivery is the exception: it needs no radio, so with it on the presence prompt is a
        // dead end (it hides the only Send button that would still work) — the friend is just
        // `.notNearby`, and `sendHeartBlock` renders the dead-drop path.
        // A friend linked in the hangout needs no presence radio either.
        let overHangout = store.heartTravelsOverHangout(to: peer.fingerprint)
        let affordance = PresenceManager.heartAffordance(
            heartsEnabled: store.settings.allowNearbyHearts,
            presenceEnabled: store.settings.allowNearbyPresence || overHangout,
            reachable: overHangout || store.presenceManager.isReachable(fingerprint: peer.fingerprint),
            awayDeliveryEnabled: store.settings.heartsAwayDelivery)

        VStack(alignment: .leading, spacing: 10) {
            if affordance == .needsPresence {
                needsPresenceHeartBlock()
            } else {
                sendHeartBlock(peer, reachable: affordance == .reachable)
            }
        }
    }

    /// Hearts-on + presence-off: hearts can't function without the presence layer, so offer to
    /// turn it on rather than leaving a perpetually-dead "Not nearby" (Group 2).
    @ViewBuilder
    private func needsPresenceHeartBlock() -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.softTaupe)
                .frame(width: 7, height: 7)
            Text("Nearby Friends is off")
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.slate)
        }

        Button {
            store.setAllowNearbyPresence(true)
        } label: {
            Text("Turn on Nearby Friends to send hearts")
                .font(.fernlet(.label))
                .foregroundStyle(Color.parchment)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Color.moss, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("friends.enablePresence")

        Text("Hearts are sent in person over Nearby Friends — turn it on to see when this friend is close by.")
            .font(.fernlet(.bodySmall))
            .foregroundStyle(Color.slate)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .fernletWrappingText()
    }

    @ViewBuilder
    private func sendHeartBlock(_ peer: ProximityTrustedPeerRecord, reachable: Bool) -> some View {
        let onCooldown = !store.heartLedger.canSendHeart(to: peer.fingerprint)
        let sending = heartSendInProgress
        let firstName = shownFirstName(peer)
        let awayEnabled = store.settings.heartsAwayDelivery
        // "Queued but not yet at the drop-off" — an uploaded heart drops out of this count, so it
        // reads as "still waiting on us", not "still undelivered".
        let pendingDrops = reachable ? 0 : store.heartDropService.pendingCount(for: peer)
        // Nothing-silent: whenever delivery is not actually happening, the row must say so instead
        // of repeating the "delivered while you're apart" promise.
        let awayProblem = reachable ? nil : awayDeliveryProblemText

        presenceLine(reachable: reachable)

        sendHeartButton(
            peer: peer,
            reachable: reachable,
            awayEnabled: awayEnabled,
            onCooldown: onCooldown,
            sending: sending,
            firstName: firstName
        )

        heartHelperText(
            onCooldown: onCooldown,
            reachable: reachable,
            awayEnabled: awayEnabled,
            awayProblem: awayProblem,
            pendingDrops: pendingDrops,
            firstName: firstName
        )

        heartStatusLines
    }

    /// The presence line: a soft moss dot means you're actually together (good-vibes 10c);
    /// otherwise a muted taupe dot — warmth is a thing you do side by side.
    private func presenceLine(reachable: Bool) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(reachable ? Color.moss : Color.softTaupe)
                .frame(width: 7, height: 7)
            Text(reachable ? "Nearby now" : "Not nearby")
                .font(.fernlet(.labelSmall))
                .foregroundStyle(reachable ? Color.moss : Color.slate)
        }
    }

    /// The Send button and the first-away-send consent alert it raises.
    private func sendHeartButton(
        peer: ProximityTrustedPeerRecord,
        reachable: Bool,
        awayEnabled: Bool,
        onCooldown: Bool,
        sending: Bool,
        firstName: String
    ) -> some View {
        Button {
            awayStatus = nil
            if reachable {
                // B21: the in-session heart's soft tap, at the same moment — the tap that sends.
                // The status line below ("Connecting to…", then "Sent…") is its visual twin.
                FernletFeedback.system.play(.logged)
                if store.heartTravelsOverHangout(to: peer.fingerprint) {
                    store.meshFeatures.hearts.sendSessionHeart(to: peer)
                } else {
                    store.presenceManager.sendHeart(to: peer)
                }
            } else if awayEnabled {
                recordAwayOutcome(store.heartDropService.queueHeart(to: peer), firstName: firstName)
            } else {
                // First away-send: explicit consent before the one proximity feature that
                // touches the network does anything (nothing-silent).
                awayConsentPeer = peer
            }
        } label: {
            SendGoodVibesLabel(state: SendGoodVibesLabel.state(onCooldown: onCooldown, reachable: reachable || awayEnabled, sending: sending))
        }
        .buttonStyle(.plain)
        .disabled(onCooldown || sending)
        .accessibilityIdentifier("friends.sendHeart")
        // `presenting:` hands the button the friend, so the action reads no state the prompt's binding clears.
        .fernletPrompt(
            "Deliver hearts later?",
            isPresented: $awayConsentPeer.isPresent(), presenting: awayConsentPeer, tone: .serious
        ) { consented in
            FernletPromptButton("Turn on") {
                store.setHeartsAwayDelivery(true)
                recordAwayOutcome(
                    store.heartDropService.queueHeart(to: consented),
                    firstName: shownFirstName(consented)
                )
                awayConsentPeer = nil
            }
            FernletPromptButton("Not now", role: .cancel) { awayConsentPeer = nil }
        } message: { _ in
            Text("When a friend isn't nearby, Fernlet seals the heart end-to-end and leaves it in a shared iCloud drop-off under a rotating tag only that friend's device can recognize — never a name. It's delivered when they next open Fernlet.\n\nThis is separate from iCloud Sync: only hearts go there, never your own data, and it works whether or not you sync Fernlet. It's the only nearby feature that uses the network, and you can turn it off any time in Settings — which also deletes the hearts still waiting there.")
        }
    }

    /// The one line under the button explaining the current state: cooldown, an away-delivery
    /// problem, what is already queued, or the in-person-only default.
    @ViewBuilder
    private func heartHelperText(
        onCooldown: Bool,
        reachable: Bool,
        awayEnabled: Bool,
        awayProblem: String?,
        pendingDrops: Int,
        firstName: String
    ) -> some View {
        if onCooldown {
            // An unloaded ledger also reads as "on cooldown" (fail-closed refuse) — but the
            // cooldown copy would be a lie there, so say what is actually wrong (Track A).
            Text(store.heartLedger.isLoaded
                 ? "You just sent \(firstName) some warmth — hearts settle for a few minutes."
                 : "Fernlet couldn't reach its own notes just now — unlock and reopen to send hearts.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .fernletWrappingText()
        } else if !reachable {
            if awayEnabled {
                if let awayProblem {
                    Text(awayProblem)
                        .font(.fernlet(.bodySmall))
                        // T1-3: text ink, not the `goldenrod` accent (2.22:1).
                        .foregroundStyle(Color.goldenrodInk)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .fernletWrappingText()
                        .accessibilityIdentifier("friends.awayProblem")
                } else {
                    // One count-bearing key, its English "A heart is …" / "%lld hearts are …" forms
                    // authored as plural variations in the catalog, not an `== 1` branch here.
                    (pendingDrops > 0
                     ? Text("\(pendingDrops) hearts are tucked away for \(firstName) — delivered when they next open Fernlet.")
                     : Text("Not together right now — a heart sent now is delivered while you're apart."))
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.slate)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .fernletWrappingText()
                }
            } else {
                Text("Hearts travel in person for now — tap Send to turn on delivery while apart.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fernletWrappingText()
            }
        }
    }

    /// The transient status lines: the away-queue outcome, the hangout heart's, and the live-send pipeline's state.
    @ViewBuilder
    private var heartStatusLines: some View {
        if let awayStatus {
            Text(awayStatus)
                .font(.fernlet(.bubble))
                .foregroundStyle(Color.moss)
                .frame(maxWidth: .infinity, alignment: .center)
                .fernletWrappingText()
        }

        if let line = SessionHeartStatusCopy.line(store.meshFeatures.hearts.sessionHeartState) {
            Text(line)
                .font(.fernlet(.bubble))
                .foregroundStyle(Color.moss)
                .frame(maxWidth: .infinity, alignment: .center)
                .fernletWrappingText()
        }

        if let status = heartStatusText {
            status
                .font(.fernlet(.bubble))
                .foregroundStyle(Color.moss)
                .frame(maxWidth: .infinity, alignment: .center)
                .fernletWrappingText()
        }
    }

    /// The one honest sentence for whatever is stopping away hearts right now, or nil when delivery
    /// is healthy. `queueHeart` returns `.queued` even when the drop-off is unreachable — the heart
    /// really is saved — so this is what keeps the row from promising an arrival it can't make.
    private var awayDeliveryProblemText: String? {
        guard store.settings.heartsAwayDelivery else { return nil }
        return AwayHeartsCopy.friendRowLine(for: store.heartDropService.deliveryProblem)
    }

    private func recordAwayOutcome(_ outcome: HeartDropService.QueueOutcome, firstName: String) {
        // The away line set below is this haptic's visual twin, whichever way the queue answered.
        FernletFeedback.system.play(Self.awayHeartEvent(for: outcome))
        awayStatus = AwayHeartsCopy.queueLine(for: outcome, firstName: firstName, problem: awayDeliveryProblemText)
    }

    /// What a tap that tucks a heart away feels like (report B21): the in-session heart's soft
    /// `logged` when the heart was saved, `limit` when a limit turned it away (the line says which
    /// and until when), and `failed` when it was refused outright.
    static func awayHeartEvent(for outcome: HeartDropService.QueueOutcome) -> FernletFeedbackEvent {
        switch outcome {
        case .queued: .logged
        case .rateLimited, .dailyLimitReached, .backlogFull: .limit
        case .storageUnavailable, .disabled, .failed: .failed
        }
    }

    private var heartSendInProgress: Bool {
        switch store.presenceManager.heartSendState {
        case .connecting, .verifying: return true
        default: return false
        }
    }

    /// The presence pipeline's status line. Names go through `SessionHeartStatusCopy.shownRecipient`:
    /// the state carries the trust-vault name, which is the fingerprint for a friend kept before
    /// their name arrived. `.failed`'s sentence is the manager's, built on
    /// `PresenceManager.firstName(of:in:)`, which applies the same rule, and already resolved in this
    /// device's language (`FernletSocialCopy.Presence`), so it is drawn verbatim; the other three are
    /// this view's own keys.
    private var heartStatusText: Text? {
        switch store.presenceManager.heartSendState {
        case .idle:
            nil
        case .connecting(let recipientName):
            Text("Connecting to \(SessionHeartStatusCopy.shownRecipient(recipientName))...")
        case .verifying(let recipientName):
            Text("Saying hello to \(SessionHeartStatusCopy.shownRecipient(recipientName))...")
        case .sent(let recipientName):
            Text("Sent \(SessionHeartStatusCopy.shownRecipient(recipientName)) some good vibes.")
        case .failed(let message):
            Text(verbatim: message)
        }
    }

    /// One "label … value" line of the detail card: the label is copy, the value a formatted date.
    private func detailRow(_ label: LocalizedStringKey, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.slate)
            Spacer(minLength: 12)
            Text(value)
                .font(.fernlet(.body))
                .foregroundStyle(Color.bark)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
    }

    /// The friend's safety code (their identity fingerprint), collapsed until asked for.
    ///
    /// The one place in the app a fingerprint is still shown (owner decision 2026-09-29): it is a
    /// verification tool, not part of knowing someone, so it sits behind a deliberate tap on a card
    /// that is itself a deliberate expansion. A plain `.borderless` button rather than a
    /// `DisclosureGroup`: this card lives inside a `List` row beside other buttons, where a
    /// default-styled control can claim the whole row's tap.
    ///
    /// - Parameter peer: The friend whose card this is.
    /// - Returns: The toggle, and the code beneath it once revealed.
    private func safetyCodeDisclosure(_ peer: ProximityTrustedPeerRecord) -> some View {
        let isRevealed = revealedSafetyCode == peer.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    revealedSafetyCode = isRevealed ? nil : peer.id
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Safety code")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                    Image(systemName: isRevealed ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.slate)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .fernletTapTarget()
            .accessibilityValue(isRevealed ? Text("Shown") : Text("Hidden"))
            .accessibilityIdentifier("friends.safetyCode.toggle")
            if isRevealed {
                FingerprintText(peer.fingerprint, color: Color.bark, lineLimit: 2)
            }
        }
    }

    /// What a person reads for a friend (2026-09-29): their chosen name, or "Someone you met" for
    /// a friend kept before their name arrived, whose record filed the fingerprint as the name.
    ///
    /// Display only. Search still matches the stored name and the fingerprint.
    ///
    /// - Parameter peer: A trust-vault record.
    /// - Returns: The text to render.
    private func shownName(_ peer: ProximityTrustedPeerRecord) -> String {
        PeerNameDisplay.shown(peer.displayName, fingerprint: peer.fingerprint, placeholder: .met, in: .fernlet)
    }

    /// The first word of ``shownName(_:)`` for the hearts copy, or "Someone you met" whole: taking
    /// the first word of the placeholder would read "Someone".
    ///
    /// - Parameter peer: A trust-vault record.
    /// - Returns: The text to interpolate.
    private func shownFirstName(_ peer: ProximityTrustedPeerRecord) -> String {
        PeerNameDisplay.firstName(peer.displayName, fingerprint: peer.fingerprint, placeholder: .met, in: .fernlet)
    }

    // MARK: - Display name

    /// Persists the edited mesh display name, but only if it is non-empty after trimming — an empty
    /// field falls back to the stored value rather than clearing the user's name (which also rides
    /// the mesh discovery broadcast). Idempotent, so committing an unchanged name is a cheap no-op.
    private func commitDisplayName() {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            displayName = store.settings.proximityDisplayName
            return
        }
        guard trimmed != store.settings.proximityDisplayName else { return }
        store.setProximityDisplayName(trimmed)
    }

    // MARK: - Filtering

    private var filteredPeers: [ProximityTrustedPeerRecord] {
        var peers = store.trustedProximityPeers.sorted { $0.lastSeenAt > $1.lastSeenAt }
        switch filter {
        case .all: break
        case .friends: peers = peers.filter { $0.blockedAt == nil && $0.revokedAt == nil }
        case .blocked: peers = peers.filter { $0.blockedAt != nil }
        }
        if !searchText.isEmpty {
            let query = searchText.lowercased()
            peers = peers.filter {
                $0.displayName.lowercased().contains(query) ||
                $0.fingerprint.lowercased().contains(query)
            }
        }
        return peers
    }

    /// `LocalizedStringKey`, so all three lines extract. The interpolated one becomes the format
    /// key `No one matches "%@".` with the search term as an argument — which is what lets a
    /// translator move the quoted term to wherever their language puts it.
    private var emptyStateText: LocalizedStringKey {
        // Everyday words, not security-console words: this list is people you've met, not "peers".
        if !searchText.isEmpty { return "No one matches \"\(searchText)\"." }
        switch filter {
        case .all, .friends: return "No friends yet — meet up in person to add one."
        case .blocked: return "No one is blocked."
        }
    }
}

/// The "Send good vibes" affordance label in its presentation states (good-vibes 10c).
///
/// A filled terracotta button when ready, a spinner while the multi-second send pipeline runs, a
/// soft filled "cooldown" state within the 5-minute window, and a muted state when the friend
/// isn't nearby. Presentation only — the enabling/disabling and the send action stay with the
/// caller (``FriendListView``'s heart row; ``DisposableCameraView`` reuses just the
/// ``SendGoodVibesLabel/state(onCooldown:reachable:sending:)`` mapping for its compact form).
struct SendGoodVibesLabel: View {
    /// The four presentation states; derive one with `state(onCooldown:reachable:sending:)` so
    /// every surface ranks sending > cooldown > reachability identically.
    enum SendState { case ready, sending, cooldown, notNearby }

    var state: SendState

    static func state(onCooldown: Bool, reachable: Bool, sending: Bool) -> SendState {
        if sending { return .sending }
        if onCooldown { return .cooldown }
        return reachable ? .ready : .notNearby
    }

    var body: some View {
        HStack(spacing: 9) {
            if state == .sending {
                // `label` below already reads "Sending…"; the spinner is the drawn half of the
                // same state and would otherwise be an empty leaf in front of it.
                FernletLoadingMark(.leaves, size: .small, tint: Color.parchment)
            } else {
                Image(systemName: state == .cooldown ? "checkmark" : "heart.fill")
                    .font(.subheadline.weight(.semibold))
            }
            Text(label)
                .font(.fernlet(.label))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(background, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .shadow(
            color: state == .ready ? Color.terracotta.opacity(0.32) : .clear,
            radius: state == .ready ? 10 : 0,
            y: state == .ready ? 4 : 0
        )
    }

    /// A key, not a `String`: `Text(String)` is the verbatim overload, which kept all three out of
    /// the catalog.
    private var label: LocalizedStringKey {
        switch state {
        case .ready, .notNearby: "Send good vibes"
        case .sending: "Sending..."
        case .cooldown: "Sent just now"
        }
    }

    private var foreground: Color {
        switch state {
        case .ready, .sending: Color.parchment
        case .cooldown: Color.terracotta.opacity(0.7)
        case .notNearby: Color.bark.opacity(0.35)
        }
    }

    private var background: Color {
        switch state {
        case .ready, .sending: Color.terracotta
        case .cooldown: Color.dustyRose.opacity(0.16)
        case .notNearby: Color.bark.opacity(0.06)
        }
    }
}

private extension Date {
    // A single shared formatter. `RelativeDateTimeFormatter` is expensive to construct, and this
    // ran once per peer row ("Last seen …") plus again in the fuzzy-state chip, on every render —
    // rebuilding a formatter each time. MainActor-isolated because the view reads it on the main
    // actor and `RelativeDateTimeFormatter` is not Sendable.
    @MainActor
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    @MainActor
    var relativeFormatted: String {
        Date.relativeFormatter.localizedString(for: self, relativeTo: Date())
    }
}

/// Copy for "away hearts are not being delivered right now", in ONE place, and the line a tap that
/// tucks a heart away answers with.
///
/// Two surfaces answer the same question — a friend's row ("will this heart reach them?") and the
/// Settings toggle ("I turned this on, is it working?") — and the review round that added
/// `HeartDropService.DeliveryProblem` exists precisely because the app used to promise delivery it
/// wasn't making. Two hand-written mappings would drift into two different explanations of the same
/// condition, and a view's private computed cannot be tested; this can. Every line is a whole
/// sentence key resolved in this device's language; the undelivered count is ONE key whose English
/// "A heart couldn't …" / "%lld hearts couldn't …" forms are plural variations in the catalog, not
/// an `== 1` branch here.
enum AwayHeartsCopy {
    /// Friend-scoped: read directly under a heart button, so it speaks about hearts travelling.
    static func friendRowLine(for problem: HeartDropService.DeliveryProblem?) -> String? {
        switch problem {
        case nil:
            return nil
        case .noAccount:
            return String(localized: "friends.awayHearts.row.noAccount",
                          defaultValue: "Hearts can't travel while you're apart until this iPhone is signed in to iCloud.",
                          comment: "Under a friend's heart button when hearts delivered while apart need an iCloud sign-in")
        case .uploadFailing(let since):
            return String(localized: "friends.awayHearts.row.uploadFailing",
                          defaultValue: "Hearts sent since \(dayLabel(since)) haven't reached the drop-off yet — Fernlet keeps trying.",
                          comment: "Under a friend's heart button when saved hearts have not uploaded yet. %@ is a date, e.g. 'Oct 20, 2026'.")
        case .undeliverable(let count):
            return undeliverable(count)
        case .storageUnavailable:
            return storageUnavailableRowLine
        case .incomingUnreachable(let since):
            return String(localized: "friends.awayHearts.row.incomingUnreachable",
                          defaultValue: "Fernlet hasn't been able to check for hearts since \(dayLabel(since)) — yours still send.",
                          comment: "Under a friend's heart button when checking for hearts sent to you keeps failing. %@ is a date, e.g. 'Oct 20, 2026'.")
        }
    }

    /// Feature-scoped: sits under the toggle, so it speaks about the feature's health.
    static func settingsLine(for problem: HeartDropService.DeliveryProblem?) -> String? {
        switch problem {
        case nil:
            return nil
        case .noAccount:
            return String(localized: "friends.awayHearts.settings.noAccount",
                          defaultValue: "Not signed in to iCloud — hearts can't be delivered yet.",
                          comment: "Under the deliver-hearts-while-apart setting when this iPhone is not signed in to iCloud")
        case .uploadFailing(let since):
            return String(localized: "friends.awayHearts.settings.uploadFailing",
                          defaultValue: "Hearts sent since \(dayLabel(since)) haven't reached the drop-off yet. Fernlet keeps trying.",
                          comment: "Under the deliver-hearts-while-apart setting when saved hearts have not uploaded yet. %@ is a date, e.g. 'Oct 20, 2026'.")
        case .undeliverable(let count):
            return undeliverable(count)
        case .storageUnavailable:
            return String(localized: "friends.awayHearts.settings.storageUnavailable",
                          defaultValue: "Fernlet couldn't read its saved hearts just now. Unlock and reopen, and it will retry.",
                          comment: "Under the deliver-hearts-while-apart setting when Fernlet's own heart records cannot be read right now")
        case .incomingUnreachable(let since):
            return String(localized: "friends.awayHearts.settings.incomingUnreachable",
                          defaultValue: "Hearts sent to you since \(dayLabel(since)) haven't been picked up yet. Fernlet keeps trying.",
                          comment: "Under the deliver-hearts-while-apart setting when checking for hearts sent to you keeps failing. %@ is a date, e.g. 'Oct 20, 2026'.")
        }
    }

    /// The line a tap that tucks a heart away for a friend who is not nearby answers with.
    ///
    /// - Parameters:
    ///   - outcome: What the drop-off queue did with the heart.
    ///   - firstName: The friend's first name, through `PeerNameDisplay.firstName`.
    ///   - problem: The friend-row delivery problem line (``friendRowLine(for:)``) when delivery is
    ///     currently failing: the heart IS saved, so the line says so, but never alongside a
    ///     delivery promise the service cannot keep.
    /// - Returns: The resolved line.
    static func queueLine(for outcome: HeartDropService.QueueOutcome, firstName: String, problem: String?) -> String {
        switch outcome {
        case .queued:
            guard let problem else {
                return String(localized: "friends.awayHearts.queued",
                              defaultValue: "Your heart is tucked away for \(firstName) — it'll be delivered while you're apart.",
                              comment: "After tapping Send for a friend who isn't nearby: the heart is saved for later delivery. %@ is the friend's first name.")
            }
            return String(localized: "friends.awayHearts.queuedWithProblem",
                          defaultValue: "\(firstName)'s heart is tucked away and safe. \(problem)",
                          comment: "After tapping Send for a friend who isn't nearby while delivery is failing. %1$@ is the friend's first name; %2$@ is a whole sentence saying what is wrong.")
        case .rateLimited:
            return String(localized: "friends.awayHearts.rateLimited",
                          defaultValue: "You just sent \(firstName) some warmth — hearts settle for a few minutes.",
                          comment: "After tapping Send again within a few minutes. %@ is the friend's first name.")
        case .dailyLimitReached:
            // Distinct from `.rateLimited` on purpose: the wait is until tomorrow, and the
            // five-minute copy would be a lie the user would sit through and disbelieve.
            return String(localized: "friends.awayHearts.dailyLimitReached",
                          defaultValue: "\(firstName) has had all of today's hearts from you — send another tomorrow.",
                          comment: "After tapping Send once today's hearts for this friend are used up. %@ is the friend's first name.")
        case .backlogFull:
            return String(localized: "friends.awayHearts.backlogFull",
                          defaultValue: "A few hearts are already waiting for \(firstName) — they'll arrive first.",
                          comment: "After tapping Send when several saved hearts are already waiting for this friend. %@ is the friend's first name.")
        case .storageUnavailable:
            // Track A nothing-silent: the heart was REFUSED (not saved), so no "tucked away".
            return storageUnavailableRowLine
        case .disabled, .failed:
            return String(localized: "friends.awayHearts.queueFailed", defaultValue: "Couldn't tuck that heart away just now.",
                          comment: "After tapping Send for a friend who isn't nearby, when the heart could not be saved")
        }
    }

    /// Fernlet's own heart records cannot be read: the friend row's problem line, and the answer to
    /// a tap the store refused for the same reason.
    private static var storageUnavailableRowLine: String {
        String(localized: "friends.awayHearts.row.storageUnavailable",
               defaultValue: "Fernlet couldn't reach its own notes just now — unlock and reopen to send hearts.",
               comment: "Under a friend's heart button when Fernlet's own heart records cannot be read right now, so no heart can be sent or saved")
    }

    /// The undelivered-hearts line both surfaces share. One count-bearing key: English reads
    /// "A heart couldn't be delivered before it expired." at one through its plural variation.
    private static func undeliverable(_ count: Int) -> String {
        String(localized: "friends.awayHearts.undeliverable",
               defaultValue: "\(count) hearts couldn't be delivered before they expired.",
               comment: "Under a friend's heart button and under the deliver-hearts-while-apart setting: saved hearts that expired before delivery. %lld is how many.")
    }

    private static func dayLabel(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}
