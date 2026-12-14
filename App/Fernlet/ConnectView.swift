import ProximityKit
import FernletConnections
import FernletSocial
import SwiftUI
import UIKit
import FernletDomainModel
import PrivateMediaStore
import FernletUI
import FernletProximityUI
import FernletConnections

/// The pages the Album panel pushes onto its own `NavigationStack`, as path values.
///
/// A path — rather than the view-destination links these used to be — is what lets a re-tap of the
/// tab pop them back to the album (``TabReselectModifier``). Pages pushed from these in turn
/// (Friends & Blocks → Safety & reporting) stay their own navigation and come off with them.
///
/// Since `b4-mem-root` the album's page has no links of its own: Home opens these (the root's
/// `openFriends(_:)`), each one page deep so the plate's Back reads "Album" — Friends nearby and
/// Activities from the blue button, Friend shops from the gold shop button.
///
/// `friendShop` closes with its window: the view-destination link it replaced vanished with the card
/// when the one-hour window lapsed (or closed early, or sharing was turned off) and popped the shop, so
/// the album pops it itself at that moment (``shopClosesAt(sharingEnabled:windowExpiresAt:)``,
/// ``closingShop(_:)``).
nonisolated enum FriendsRoute: Hashable {
    /// Group Activities — from the blue button's "Start an activity", and from Friends nearby.
    case activities
    /// Friends & Blocks — from Friends nearby's "You appear as" display-name hint (Settings pushes the
    /// same page in its own stack, `b4-mem-settings-friends`).
    case friendList
    /// Friends nearby (`b4-mem-blue-*`): starting a session, joining a hangout, making a friend.
    case nearby
    /// The friend shops exchanged during the last session — from Home's gold shop button.
    case friendShop
    /// Your own shop (`b2-shop-editor`): what friends nearby can buy from you. Pushed from Friend
    /// shops, so it closes with the shop window too (``closingShop(_:)`` drops what sits above it).
    case yourShop
    /// One photo of the wall, from a print on Home's photo wall (`ref-wall-photo`): never pushed; the
    /// album opens that photo in its carousel (`b2-album-post`) at that photo, with "‹ Album" back to the
    /// grid and ✕ back to Home.
    case wallPhoto(UUID)

    /// When a pushed friend shop has to close: its window's expiry, or `.distantPast` — at once —
    /// when no window is open or nearby clothing sharing is off (the two conditions under which the
    /// shop-window card, the shop's only entry point, is not drawn).
    static func shopClosesAt(sharingEnabled: Bool, windowExpiresAt: Date?) -> Date {
        guard sharingEnabled, let windowExpiresAt else { return .distantPast }
        return windowExpiresAt
    }

    /// `path` with the friend shop, and anything pushed above it, taken off. Unchanged when the
    /// shop is not pushed.
    static func closingShop(_ path: [FriendsRoute]) -> [FriendsRoute] {
        guard let shop = path.firstIndex(of: .friendShop) else { return path }
        return Array(path[..<shop])
    }
}

// MARK: - FriendsView

/// The Album panel's root (the Friends panel before `b4-mem-name`): the photo album, the same in a
/// session as at any other time (World Review Batch 4 `b4-mem-root` and `b4-mem-session`, draft 2).
///
/// **Just the album** (owner, 2026-10-24): the title, "Together, and just you.", search and the 3-wide
/// grid with the "Just you" sets, plus the notices that are about the album or come back to it ("Photos
/// waiting for you" after a session, the photo shelf, held deliveries, the launch restore's card). The
/// friend controls moved: starting a session, joining a hangout and making a friend to Home's blue
/// button and the page it opens (``FriendsNearbyPage``, pushed here so the discovery radio runs as it
/// did on the Friends tab), Activities there too, Friend shops to Home's gold shop button
/// (``WorldShopButton``), Friends & Blocks to Settings, the camera to the blue button, and Messages,
/// Session info and Leave to Home's session button (``WorldSessionButton``). The
/// ``ConnectionSuccessOverlay`` — played off `hasCommittedPeer`, the "is there a peer right now"
/// predicate (P6 item 2) — still celebrates a session's commit; a session started from Friends nearby
/// then closes the panel back to Home, where the session button now sits.
///
/// **The session-end PHOTO review is not this view's** (session photos U3, 2026-09-30: "the pop up
/// screen for selecting photos should be the first thing shown"). ``SessionPhotoReviewCoordinator``
/// presents it app-wide in its own overlay window, above whatever tab or sheet is up. This view
/// keeps two pieces of it: the ``PendingPhotoReviewCard`` in the album's nearby-status slot while
/// photos are waiting (its "Choose photos" re-presents a review put off with "Not now"), and the
/// launch restore's resume OFFER withheld while the review blocks discovery.
///
/// The compact keep-as-friends prompt for a session that produced NO photos is the root's now
/// (``KeepFriendsPromptHost``, owner 2026-10-24: "Show it wherever you are, Home included"). This
/// view tells the root which of its covers is up (``albumCoverIsUp``), so the prompt is never
/// requested over one, and reads whether the prompt is up (``keepFriendsPromptIsUp``), so its heal
/// arm never celebrates in the same transaction as that sheet.
struct FriendsView: View {
    var store: FernletStore
    @Binding var activeSheet: FernletSheet?
    @Binding var isTabBarCompact: Bool
    @Binding var tabResetToken: Int
    /// A page Home asked for (Friends nearby, Activities, Friend shops): pushed one deep when it is set,
    /// then cleared.
    @Binding var requestedRoute: FriendsRoute?
    /// Closes the panel back to Home: after a session started from Friends nearby.
    var onFinished: () -> Void = {}
    /// Whether the root's keep-as-friends prompt is up (``KeepFriendsPromptHost``).
    var keepFriendsPromptIsUp: Bool = false
    /// Out: whether one of this view's full-screen covers is up (a wall photo, a "Just you" set, the
    /// celebration), so the root never requests its prompt over one.
    @Binding var albumCoverIsUp: Bool

    /// The album over `store`, with the tab's bindings; Home's page asks, the close-to-Home and the
    /// root prompt's two flags are optional (a test host passes none).
    init(store: FernletStore, activeSheet: Binding<FernletSheet?>, isTabBarCompact: Binding<Bool>,
         tabResetToken: Binding<Int>, requestedRoute: Binding<FriendsRoute?> = .constant(nil),
         onFinished: @escaping () -> Void = {}, keepFriendsPromptIsUp: Bool = false,
         albumCoverIsUp: Binding<Bool> = .constant(false)) {
        self.store = store
        _activeSheet = activeSheet
        _isTabBarCompact = isTabBarCompact
        _tabResetToken = tabResetToken
        _requestedRoute = requestedRoute
        self.onFinished = onFinished
        self.keepFriendsPromptIsUp = keepFriendsPromptIsUp
        _albumCoverIsUp = albumCoverIsUp
    }

    @State private var showConnectionAnimation = false
    /// The name the celebration shows: sampled at commit, and adopted once if it arrives while the
    /// overlay is still up (Option 1b withholds it until the peer's first post-commit envelope).
    /// Nil shows "Connected" alone, never an identifier in its place.
    @State private var connectionPeerName: String?
    /// A session started while Friends nearby was in front: close back to Home once its celebration
    /// has played (``finishAfterSessionStart()``).
    @State private var closesAfterCelebration = false
    /// Whether the album is on screen (the Friends panel is open): only then does it host the
    /// session's prompts.
    @State private var albumIsVisible = false
    /// The removal proposal this panel is asking about, if any.
    @State private var activeRemovalProposal: MeshRemovalProposalPayload?
    /// "Your friend's here" is felt on a session's first commit only; a link that blips and heals
    /// replays the overlay in silence (report B20, ``SessionConnectCue``).
    @State private var connectCue = SessionConnectCue()
    @State private var selectedAlbumPostID: UUID?
    /// The photo the feed shows now, kept on an iPhone Duo only (``noteShown(post:photo:)``).
    @State private var shownFeedPhotoID: UUID?
    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo
    /// The Album's own plate, which names the photo open beside the grid.
    @Environment(\.fernletPlateNavigation) private var plateNavigation
    /// The photo a print on Home's photo wall asked for, until the album is on screen to open it.
    @State private var wallPhotoRequest: UUID?
    /// The photo the open feed started at, when Home's photo wall opened it (`ref-wall-photo`): the feed
    /// then shows "‹ Album" (back to the grid) and its ✕ goes back to Home. Nil for a feed the grid opened.
    @State private var feedOpenedFromWall: UUID?
    /// The solo camera's photos in this album (`b4-mem-solo-waiting`, `-revealed`, `-open`): the
    /// "Just you" sets and the count still held until tonight. Empty in a decoy.
    @State private var soloAlbum = SoloAlbumModel()
    /// The "Just you" set opened full screen, if any.
    @State private var openSoloSetID: String?
    /// The road trips' photos in this album (owner, 2026-11-10: "Keep the photos", "Yes, in the Album"): one set per
    /// trip, kept after Delete map history. Empty in a decoy.
    @State private var roadTripSets: [RoadTripAlbumSet] = []
    /// The road trip set opened full screen, if any.
    @State private var openRoadTripSet: RoadTripAlbumSet?
    @State private var sessionSearchText = ""
    /// The bubble picked in the row under the search (game feel item 14): All, Just you, or one friend's photos.
    /// Back to All each time the Album closes.
    @State private var albumFilter: AlbumFilter = .all
    @State private var cacheWarningDismissed = false
    /// P7 item 5: the restore card is dismissable for this instance of the surface; the value it
    /// presents is the manager's, sampled on appear.
    @State private var sessionResumeDismissed = false
    /// The album stack's pushed pages. Cleared in one write when the Friends tab is re-tapped, and
    /// when a session that had swapped the album out for the camera ends (see
    /// ``handleSessionSurfaceChange(wasInSession:nowInSession:)``).
    @State private var path: [FriendsRoute] = []
    /// The album root's own scroll-to-top token; `tabReselect` bumps it only when nothing is pushed.
    @State private var scrollToTopToken = 0
    /// Friends nearby's side of meeting by tapping phones: its rings, its line, and whether its question is up.
    @State private var nearbyTapCue = TapToConnectHomeCue()

    private var manager: MeshNetworkManager { store.meshNetworkManager }
    /// Fernlet's mesh features over ``manager``: the clothing shop and its post-session window live there,
    /// and the session photos (`features.photos`): the friend-photo wall, the review batch and its
    /// keep-as-friend candidates.
    private var features: FernletMeshFeatures { store.meshFeatures }
    /// The app-level presenter of the session-end photo review (session photos U3).
    private var reviewCoordinator: SessionPhotoReviewCoordinator { store.sessionPhotoReviewCoordinator }

    var body: some View {
        photoAlbumView
        // F4: the harness proved `.fullScreenCover` does NOT remove the presenting content from
        // the accessibility tree on its own — VoiceOver/Switch Control could still reach the
        // album underneath while the celebration overlay plays. This is the covered-content
        // half; see the overlay's own `.isModal` note below for why that trait alone wasn't enough.
        .accessibilityHidden(showConnectionAnimation)
        .fullScreenCover(isPresented: $showConnectionAnimation) {
            ConnectionSuccessOverlay(peerName: connectionPeerName) {
                withAnimation(.easeInOut(duration: 0.4)) {
                    showConnectionAnimation = false
                }
            }
            .presentationBackground(.clear)
        }
        .onAppear {
            // Already in session when returning to the panel: no celebration, and no haptic.
            connectCue.surfaceAppeared(inSession: manager.isInSession)
        }
        .onChange(of: manager.isSessionLive) { _, live in
            guard !live else { return }
            connectCue.sessionEnded()
        }
        // The root's keep-as-friends prompt is never requested over one of this view's covers.
        .onChange(of: albumCoverPresented, initial: true) { _, up in albumCoverIsUp = up }
        .onChange(of: manager.isInSession) { wasInSession, nowInSession in
            handleSessionSurfaceChange(wasInSession: wasInSession, nowInSession: nowInSession)
        }
        .onChange(of: manager.hasCommittedPeer) { hadPeer, hasPeer in
            handleCommittedPeerChange(hadPeer: hadPeer, hasPeer: hasPeer)
        }
        .onChange(of: connectedPeerName()) { _, name in
            adoptDisclosedPeerName(name)
        }
        .fullScreenCover(isPresented: .duoCover(duo, isOpen: selectedAlbumPostID != nil) { selectedAlbumPostID = nil },
                         onDismiss: { if duo.foldX == nil { feedOpenedFromWall = nil } }) {
            hangoutFeed(openAt: selectedAlbumPostID)
        }
    }

    /// The hangouts' photos, opened at one: the full-screen feed, or on the open iPhone Duo the page beside the grid.
    private func hangoutFeed(openAt postID: UUID?) -> some View {
        FriendPhotoFeedView(
            posts: shownPhotoWallPosts,
            initialPostID: postID,
            initialPhotoID: shownFeedPhotoID ?? feedOpenedFromWall,
            photos: features.photos,
            store: store,
            onBack: feedOpenedFromWall == nil ? nil : { selectedAlbumPostID = nil },
            onShow: duo.isPhone ? nil : { noteShown(post: $0, photo: $1) },
            onDismiss: { if feedOpenedFromWall == nil { selectedAlbumPostID = nil } else { closeWallFeedToHome() } }
        )
    }

    /// Where the feed is, so an iPhone Duo folding or unfolding opens it again at the same photo.
    private func noteShown(post: UUID, photo: UUID?) {
        guard selectedAlbumPostID != nil else { return }
        if selectedAlbumPostID != post { selectedAlbumPostID = post }
        shownFeedPhotoID = photo
    }

    /// Whether ANY presenter this surface must not present over is up right now — the one predicate
    /// that stands between "a presentation is showing" and a second presentation request SwiftUI
    /// silently drops (P6 item 2 fix review, finding P2-2).
    ///
    /// `body` hangs the celebration `fullScreenCover` (`$showConnectionAnimation`) and the album photo
    /// feed's `fullScreenCover` (`$selectedAlbumPostID`) off ONE anchor, the "Just you" set opens a
    /// third, a road trip's set a fourth, Friends nearby's tap question a fifth (``nearbyTapCue``), and the root's keep-as-friends sheet (``keepFriendsPromptIsUp``, ``KeepFriendsPromptHost``)
    /// may be up over all of them. A commit while any is up must not request the celebration: two
    /// presentations in one transaction drop one, nothing resets `showConnectionAnimation`, and
    /// `.accessibilityHidden(showConnectionAnimation)` on the whole `ZStack` latches VoiceOver and
    /// Switch Control out of the Album until the next peer loss or session end. The celebration's own
    /// flag is deliberately absent: it is what the heal arm is deciding whether to raise.
    private var aPresentationIsUp: Bool {
        // On the open iPhone Duo a photo stands beside the grid and covers nothing.
        keepFriendsPromptIsUp || nearbyTapCue.isQuestionSheetUp
            || duo.foldX == nil && (selectedAlbumPostID != nil || openSoloSetID != nil || openRoadTripSet != nil)
    }

    /// Whether Friends nearby is the page on top of the panel, with nothing of the app's over it: where phones
    /// tapped together meet, beside Home.
    private var nearbyIsOnTop: Bool {
        albumIsVisible && path.last == .nearby && !albumCoverPresented && !keepFriendsPromptIsUp && activeSheet == nil
    }

    /// Whether one of this view's own full-screen covers is up (reported to the root's prompt).
    private var albumCoverPresented: Bool {
        isPhotoCoverUp || showConnectionAnimation
    }

    /// Whether an opened photo covers the Album. On the open iPhone Duo it stands beside the grid and covers nothing.
    private var isPhotoCoverUp: Bool {
        duo.foldX == nil && (selectedAlbumPostID != nil || openSoloSetID != nil || openRoadTripSet != nil)
    }

    /// The **layout** half of the session transition: what surface the Social tab draws.
    ///
    /// `isInSession`, because that is the predicate `body`'s own swap reads (the session camera's
    /// full-screen cover follows it too; the root no longer dresses the tab in camera chrome). A founded
    /// mesh outlives its links by design (P6 item 2), so a blip deliberately does **not** take the
    /// camera down: the pair still holds a mesh with a ledger, a capture during the blip is sealed
    /// into custody and drained when the link heals, and the radios come back through
    /// `startFriendsDiscovery`'s resume arm. Only a session that is really over — End Session, or a
    /// launch with no mesh — swaps back to the album.
    ///
    /// The keep-as-friends prompt this edge used to trigger is the root's (``KeepFriendsPromptHost``),
    /// which watches the session ending itself.
    private func handleSessionSurfaceChange(wasInSession: Bool, nowInSession: Bool) {
        guard wasInSession, !nowInSession else { return }
        connectCue.sessionEnded()
        // The album never swapped out, so its pushed pages stay (the camera is Home's now, and closes
        // itself on this edge).
        showConnectionAnimation = false
    }

    /// The **lifecycle** half: the connection choreography.
    ///
    /// `hasCommittedPeer`, because that is the predicate the manager's three session-end hooks and the
    /// root's keep-as-friends prompt (``KeepFriendsPromptHost``) read (P6 item 2) — for a founded pair
    /// `isInSession` never dips, so hanging the choreography off it would leave a healed link
    /// replaying nothing.
    ///
    /// The heal arm reads ``aPresentationIsUp`` — every presenter it must not present over, the root's
    /// keep prompt included (fix review finding P2-2) — and both non-celebrating exits clear
    /// `showConnectionAnimation` (review finding P2-4). A heal is seconds away in the same room, and
    /// nothing else ever resets `showConnectionAnimation` once the cover fails to present — the flag
    /// is lowered inside the cover's own completion — so `.accessibilityHidden(showConnectionAnimation)`
    /// would latch VoiceOver and Switch Control out of the whole Album for the rest of the session. The
    /// root withdraws its own prompt, unconsumed, on the same commit edge.
    private func handleCommittedPeerChange(hadPeer: Bool, hasPeer: Bool) {
        if !hadPeer && hasPeer {
            // B20: the session's first commit is felt; a heal is not. Either arm below may be the
            // first: a wall photo or the keep prompt that is up when a session's first commit lands
            // takes the presentation arm, with no overlay — the haptic still answers it.
            if let cue = connectCue.committed() { FernletFeedback.system.play(cue) }
            if aPresentationIsUp {
                // Skipping the fullScreenCover avoids presenting it in the same transaction as the
                // root prompt's withdrawal or over a cover (one of the two would drop). The photo
                // review is the overlay's, which never presents over a live session.
                showConnectionAnimation = false
            } else {
                connectionPeerName = connectedPeerName()
                withAnimation { showConnectionAnimation = true }
            }
        } else if hadPeer && !hasPeer {
            // A celebration cover still up over a session that just lost its peer has nothing left
            // to celebrate: take it down and hand the surface to what is behind it, and
            // `handleSessionSurfaceChange` owns the ended case. Leaving the flag set is the a11y latch
            // above.
            if showConnectionAnimation {
                showConnectionAnimation = false
            }
        }
    }

    // MARK: - Photo album

    /// Everything above the album (`b4-mem-root`): the subtitle, "Photos waiting for you" on top after a
    /// session, the notices that come and go (the restore card, held deliveries, the photo shelf), and
    /// the search field over a non-empty album.
    private var albumHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScreenHeader(title: "Album", subtitle: "Together, and just you.", identifier: "screen.friends")
            // Session photos U3: photos from the last session waiting for the choice, on top.
            pendingPhotoReviewCard
            // P7 item 5: what the launch restore found, on this surface and nothing modal — an
            // offer, an ending named as ended, or a file set aside; silent for a deferral. Sampled
            // from the manager, dismissable, gone once a session surface is up. It stays on the
            // album, the tab the radios resume on. P8 item 7 shares the slot and takes it first: a
            // refused, expired or system-ended background continuation is news about the session
            // running NOW.
            sessionResumeBanner
            RoutedDeliveryHoldBanner(hold: manager.routedDeliveryHold)
            if !features.photos.meshPhotos.isEmpty {
                cacheWarningBanner
            }
            if !features.photos.meshPhotos.isEmpty || !soloAlbum.sets.isEmpty || !roadTripSets.isEmpty {
                FriendsSearchField(prompt: "Search by friend or hangout name", text: $sessionSearchText)
            }
            // The solo camera's photos still held (b4-mem-solo-waiting): when they show, in the
            // camera's own words.
            if soloAlbum.heldCount > 0 {
                SoloWaitingNote(count: soloAlbum.heldCount, companionName: companionName)
            }
        }
    }

    /// The companion's name (``FernletStore/worldCompanionName``), as the Today card says it.
    private var companionName: String {
        store.worldCompanionName
    }

    /// DEBUG screenshots (the hooks answer nil in Release, and the demo seed is DEBUG-only): one page
    /// pushed, or a solo album scene. (The camera on your own is Home's blue button's, and so is its hook.)
    private func applyScreenshotHooks() {
        if let route = FriendsUITestHooks.initialRoute, path.isEmpty { path = [route] }
        plantSoloAlbumDemoIfAsked()
    }

    /// Pushes the page Home asked for, one deep (so the plate's Back reads "Album"), and clears the ask.
    /// A wall photo is not a page: it waits for the album to be on screen, then opens as the feed.
    private func takeRequestedRoute() {
        guard let route = requestedRoute else { return }
        requestedRoute = nil
        if case .wallPhoto(let photoID) = route {
            wallPhotoRequest = photoID
            openRequestedWallPhoto()
        } else {
            path = [route]
        }
    }

    /// Opens the photo a print on Home's photo wall asked for (`ref-wall-photo`): its post's carousel at
    /// that photo, over the album's grid, at once (no slide: the tap on the print is what opened it). A
    /// photo the wall no longer holds (deleted or reported since) leaves the album's grid showing.
    private func openRequestedWallPhoto() {
        guard albumIsVisible, let photoID = wallPhotoRequest else { return }
        wallPhotoRequest = nil
        guard let post = features.photos.photoWallPosts.first(where: { $0.photos.contains { $0.id == photoID } }) else {
            openRequestedOwnSet(holding: photoID)
            return
        }
        sessionSearchText = ""
        albumFilter = .all
        path.removeAll()
        feedOpenedFromWall = photoID
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { selectedAlbumPostID = post.id }
    }

    /// Opens the "Just you" day or the road trip that holds a print's photo, full screen over the album.
    private func openRequestedOwnSet(holding photoID: UUID) {
        guard !store.duressSessionActive else { return }
        soloAlbum.refresh(roll: store.soloCameraRoll())
        if let photoSet = soloAlbum.sets.first(where: { $0.photoIDs.contains(photoID) }) {
            openSoloSetID = photoSet.id
        } else {
            openRoadTripSet = store.roadTripAlbumSets().first { $0.photoIDs.contains(photoID) }
        }
    }

    /// Closes a feed the photo wall opened straight back to Home (its ✕), with no slide over the album.
    private func closeWallFeedToHome() {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { selectedAlbumPostID = nil }
        feedOpenedFromWall = nil
        onFinished()
    }

    /// A session went live: when Friends nearby was in front, close back to Home once the celebration
    /// has played, where the session button now holds Messages, Session info and Leave.
    private func noteSessionStarted(_ inSession: Bool) {
        guard inSession, path.last == .nearby else { return }
        closesAfterCelebration = true
    }

    /// Closes back to Home after a session started from Friends nearby (the celebration has gone, or
    /// never presented within its own length).
    private func finishAfterSessionStart() {
        guard closesAfterCelebration, !showConnectionAnimation else { return }
        closesAfterCelebration = false
        path.removeAll()
        onFinished()
    }

    /// The fallback for a celebration that never presented (another presentation was up): closes once
    /// the celebration's own length has passed.
    private func finishAfterCelebrationLength() async {
        guard closesAfterCelebration else { return }
        do {
            try await Task.sleep(for: .seconds(3))
        } catch {
            return
        }
        finishAfterSessionStart()
    }

    /// DEBUG screenshots: plants the solo album's demo photos, reads them, and opens the first set for
    /// the open scene. Empty in Release (the seed is DEBUG-only).
    private func plantSoloAlbumDemoIfAsked() {
        #if DEBUG
        guard let raw = FriendsUITestHooks.soloAlbumScene, let scene = SoloAlbumDemoSeed.Scene(rawValue: raw),
              !store.duressSessionActive, SoloAlbumDemoSeed.plant(scene, in: store) else { return }
        soloAlbum.refresh(roll: store.soloCameraRoll())
        if scene == .open { openSoloSetID = soloAlbum.sets.first?.id }
        #endif
    }

    private var photoAlbumView: some View {
        NavigationStack(path: $path) {
            DuoListAndPage {
                albumList
            } page: {
                openPhotoPage
            }
            .fernletPageBackground()
            .navigationTitle("")
            .navigationDestination(for: FriendsRoute.self) { friendsDestination($0) }
        }
        // Re-tapping Friends pops everything pushed here back to the album; at the album it scrolls up.
        .tabReselect(token: $tabResetToken, scrollToTopToken: $scrollToTopToken, isAtRoot: { path.isEmpty }) {
            path.removeAll()
        }
        .task(id: friendShopClosesAt) { await closeFriendShopWhenWindowLapses() }
        // DEBUG screenshots (nothing in Release): a pushed page, a solo album scene.
        .task { applyScreenshotHooks() }
        // Home's asks (b4-mem-blue-*, b4-mem-home-shop): the page, one deep.
        .onChange(of: requestedRoute, initial: true) { _, _ in takeRequestedRoute() }
        // A session started from Friends nearby goes back to Home once it is celebrated.
        .onChange(of: manager.isInSession) { _, inSession in noteSessionStarted(inSession) }
        .onChange(of: showConnectionAnimation) { _, _ in finishAfterSessionStart() }
        .task(id: closesAfterCelebration) { await finishAfterCelebrationLength() }
        // The solo camera's photos (b4-mem-solo-*): read on appear and when the decoy flips (the camera
        // is Home's, so the album reads afresh each time it opens); a decoy reads nothing. A tapped
        // "Just you" set opens full screen.
        // A solo photo's card names its place when it is a workout space's (World build step 5c); a photo
        // with no place can be put on the map through the store (round 6, `ref-tag-photo`).
        .onAppear {
            soloAlbum.placeName = { [store] in store.soloPhotoPlaceName(for: $0) }
            soloAlbum.placesStore = store
        }
        .modifier(SoloAlbumHost(album: soloAlbum, openSetID: $openSoloSetID,
                                refreshKey: [store.duressSessionActive],
                                roll: { store.duressSessionActive ? nil : store.soloCameraRoll() }))
        // The road trips' photos (owner 2026-11-10: "Yes, in the Album"), one set per trip, kept after Delete map
        // history: read on appear and when the trip roll, the trips or the decoy change; a decoy reads nothing. A
        // tapped set opens in the trip photo viewer.
        .modifier(RoadTripAlbumHost(store: store, sets: $roadTripSets, openSet: $openRoadTripSet))
        // The session's prompts (join requests, the session alert, removal requests) while this
        // panel is the surface on screen; Home's session button and the camera host them otherwise.
        .modifier(SessionPromptsModifier(
            manager: manager,
            isActive: albumIsVisible && manager.isInSession && !aPresentationIsUp,
            activeRemovalProposal: $activeRemovalProposal,
            leaveSessionConfirm: .constant(false),
            onConfirmEnd: {}
        ))
        .onChange(of: manager.pendingRemovalProposals) { _, pending in
            activeRemovalProposal = SessionRemovalQueue.next(current: activeRemovalProposal, pending: pending,
                                                             localFingerprint: manager.localFingerprint)
        }
        .onAppear { albumIsVisible = true }
        .onDisappear { albumIsVisible = false }
        // A print on Home's photo wall opens its photo once the album is on screen (`ref-wall-photo`); the bubble
        // row starts on All again each time the Album closes (a photo opening over it is not a close).
        .onChange(of: albumIsVisible) { _, visible in
            if !visible && !albumCoverPresented {
                albumFilter = .all
                // A photo left open beside the grid is not waiting the next time the Album opens.
                if !duo.isPhone { closeOpenPhotos() }
            }
            openRequestedWallPhoto()
        }
    }

    /// When the pushed friend shop has to close: `nil` while the shop is not pushed. Keys the album's
    /// close-the-shop watch, so the watch restarts when the shop is pushed or popped and whenever the
    /// window changes (a later session reopening it, or closing it early).
    private var friendShopClosesAt: Date? {
        // The DEBUG screenshot hook opens the shop with no window; it stays open for the shot.
        guard path.contains(.friendShop), FriendsUITestHooks.initialRoute != .friendShop else { return nil }
        return FriendsRoute.shopClosesAt(
            sharingEnabled: store.settings.allowNearbyClothingShares,
            windowExpiresAt: features.clothingShop.window?.expiresAt
        )
    }

    /// Pops the friend shop when its post-session window lapses, which the shop-window card's
    /// view-destination link used to do by vanishing at the minute tick; without it the pushed shop
    /// kept its catalogs browsable, and buyable, past the hour.
    private func closeFriendShopWhenWindowLapses() async {
        guard let closesAt = friendShopClosesAt else { return }
        let wait = closesAt.timeIntervalSinceNow
        if wait > 0 {
            do {
                try await Task.sleep(for: .seconds(wait))
            } catch {
                // Superseded: the shop was left, or the window changed and a newer watch owns it.
                return
            }
        }
        path = FriendsRoute.closingShop(path)
    }

    /// Resolves a ``FriendsRoute`` pushed onto the album to its page, each handing its title to the
    /// panel's plate (`b1-frame-push`: ‹ Album, the title, ✕).
    @ViewBuilder private func friendsDestination(_ route: FriendsRoute) -> some View {
        switch route {
        case .nearby:
            FriendsNearbyPage(store: store, tapCue: nearbyTapCue, isOnTop: nearbyIsOnTop)
                .fernletPushedPage("Friends nearby")
        case .activities:
            ActivitiesView(store: store)
                .fernletPushedPage("Activities")
        case .friendList:
            FriendListView(store: store, isTabBarCompact: $isTabBarCompact, tabResetToken: $scrollToTopToken)
                .environment(\.householdSafety, store.householdSafetyContext)
                .fernletPushedPage("Friends & Blocks")
        case .friendShop:
            FriendShopView(store: store, shop: features.clothingShop)
                .fernletPushedPage("Friend shops")
        case .yourShop:
            YourShopView(store: store)
                .fernletPushedPage("Your shop")
        case .wallPhoto:
            // Never pushed: a wall photo opens as the feed's cover (``takeRequestedRoute()``).
            EmptyView()
        }
    }

    // MARK: - Pending photo review card (session photos U3)

    /// "Photos waiting for you" while an ended session's photos wait for the choice — never over a
    /// live session, and never under a duress decoy (hide, never delete: the corpus is untouched,
    /// and a dead "Choose photos" would make the decoy distinguishable).
    @ViewBuilder
    private var pendingPhotoReviewCard: some View {
        if features.photos.hasOutstandingPhotoReview && !manager.isSessionLive && !store.duressSessionActive {
            PendingPhotoReviewCard(count: features.photos.pendingReviewPhotos.count) { reviewCoordinator.reopen() }
        }
    }

    /// The launch restore's card (network migration P7 item 5): `SessionResumeCopy.card(for:)` over
    /// `manager.sessionResumePresentation`, which is `.nothing` — no card — for a green field, a
    /// deferral or refusal the re-entry will retry, an offer already consumed, or a session surface
    /// up. Not modal, dismissable for this instance, and the same visual grammar as the discovery
    /// failure banner below.
    ///
    /// P8 item 7 shares the slot, and `MeshContinuationCardPresentation.slotDecision(continuation:resume:)`
    /// is the precedence — a value, not an `if` chain here: a LIVE spent claim (iOS refused this
    /// session background time, or ended the time it had) outranks a card about the last session,
    /// and once the claim's own session has ENDED it yields, because a session the person can pick
    /// back up is the more useful truth. The table answers nil for every claim that is idle, asked
    /// for or running, so nothing changes until item 6 feeds the claim.
    ///
    /// Both presentations are sampled exactly ONCE, above the decision, so the two arms cannot read
    /// different values of the same fact.
    @ViewBuilder
    private var sessionResumeBanner: some View {
        let continuation = MeshContinuationCardPresentation.card(
            state: store.meshContinuationState,
            lastAudit: store.meshContinuationLastAudit
        )
        // The resume OFFER is withheld while the session-photo review blocks discovery: its promise
        // ("keep this tab open … you'll reconnect") is false until the person has chosen.
        let resume: SessionResumeCard? = sessionResumeDismissed
            ? nil
            : SessionResumeCopy.card(for: reviewCoordinator.resumePresentation(manager.sessionResumePresentation))
        switch MeshContinuationCardPresentation.slotDecision(continuation: continuation, resume: resume) {
        case .continuation:
            if let continuation { continuationBanner(continuation) }
        case .resume:
            if let resume { resumeBanner(resume) }
        case .nothing:
            EmptyView()
        }
    }

    /// The launch restore's card itself, dismissable for this instance.
    ///
    /// - Parameter card: `SessionResumeCopy`'s answer for the manager's presentation.
    /// - Returns: The card.
    private func resumeBanner(_ card: SessionResumeCard) -> some View {
        FriendsNoticeCard(tone: .warn, symbolName: card.symbolName) {
            Text(card.title)
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
            Text(card.message)
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fixedSize(horizontal: false, vertical: true)
            Button(SessionResumeCopy.dismiss) { sessionResumeDismissed = true }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityIdentifier("friends.sessionResume.dismiss")
        }
        .accessibilityIdentifier("friends.sessionResume")
        // Owner-calls item 3 (2026-09-22): an ending is news ONCE. Appearing marks it shown in the
        // sealed context, so the next cold start is silent about it; this launch's card stays up
        // (the manager's presentation reads the copy loaded at launch). Offers and the
        // could-not-reopen card are not marked — the manager only writes for an ending.
        .onAppear { manager.acknowledgeSessionEndingPresented() }
    }

    /// The background continuation's card (network migration P8 item 7): what a refusal, an expiry
    /// or a system end means for the session the person is in.
    ///
    /// Same grammar as the resume card above and the discovery banner below, with no dismissal —
    /// it describes the session running right now (or, for a claim whose session has since ended and
    /// has no resume card to yield to, says so in the past tense), and it goes when the claim does.
    /// Combined into one accessibility element so VoiceOver reads the card as one thing and the UI
    /// suite can match its frozen identifier; there is nothing interactive inside it to swallow.
    ///
    /// - Parameter card: The table's answer for the store's claim.
    /// - Returns: The card.
    private func continuationBanner(_ card: MeshContinuationCard) -> some View {
        FriendsNoticeCard(tone: .warn, symbolName: card.symbolName) {
            Text(card.title)
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
            Text(card.message)
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(card.accessibilityIdentifier)
    }

    // MARK: - Cache soft-warning (spec §11: 900-photo warning ahead of the 1000 FIFO cap)

    @ViewBuilder
    private var cacheWarningBanner: some View {
        if features.photos.meshPhotos.count >= PrivateMediaStore.cacheWarningThreshold, !cacheWarningDismissed {
            FriendsNoticeCard(tone: .info, symbolName: "exclamationmark.circle") {
                Text("Your photo shelf is nearly full")
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                Text("You're keeping \(features.photos.meshPhotos.count) of \(PrivateMediaStore.maxCachedPhotos) shared photos. Once it's full, the oldest quietly make room for new ones — save any you'd like to keep.")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .overlay(alignment: .topTrailing) {
                Button {
                    cacheWarningDismissed = true
                } label: {
                    FernletIcon(.close, scale: 2)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .fernletIconButton("Dismiss photo shelf notice")
            }
        }
    }

    /// The album's own scroll: its notices and search, the bubble row, then the grid.
    private var albumList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                albumHeader
                    .padding(.horizontal, 16)
                if features.photos.meshPhotos.isEmpty && soloAlbum.isEmpty && roadTripSets.isEmpty {
                    // Game feel item 14: the grid it will fill, and a hint pointing at the blue button.
                    AlbumEmptyGrid()
                } else {
                    albumBubbleRow
                    // Edge to edge, three across, 2-pt gaps (b2-friends-root draft 3), the
                    // "Just you" sets among the hangouts (b4-mem-solo-revealed), under month signs.
                    photoGrid
                }
            }
            .padding(.top, 10)
            .fernletTabBarBottomClearance()
        }
        .fernletTabBarCompaction($isTabBarCompact, resetToken: $scrollToTopToken)
    }

    // MARK: - The open iPhone Duo's right half

    /// The photos beside the grid: what was tapped, or the newest until something is.
    @ViewBuilder private var openPhotoPage: some View {
        switch openEntry {
        case .post(let post):
            hangoutFeed(openAt: post.id)
        case .solo(let photoSet):
            SoloPhotoFeedView(album: soloAlbum, initialSetID: photoSet.id) { openSoloSetID = nil }
        case .roadTrip(let photoSet):
            RoadTripPhotoViewer(store: store, photoIDs: photoSet.photoIDs, origin: .album(title: photoSet.title)) {
                openRoadTripSet = nil
            }
            .id(photoSet.id)
        case nil:
            Color.clear.onAppear { plateNavigation?.detailTitle = nil }
        }
    }

    /// The tile whose photos stand beside the grid.
    private var openEntry: FriendsAlbumEntry<FriendPhotoWallPost>? {
        let entries = albumEntries
        return entries.first { entry in
            switch entry {
            case .post(let post): post.id == selectedAlbumPostID
            case .solo(let photoSet): photoSet.id == openSoloSetID
            case .roadTrip(let photoSet): photoSet.id == openRoadTripSet?.id
            }
        } ?? entries.first
    }

    /// Closes whatever photos are open, before another tile's are.
    private func closeOpenPhotos() {
        selectedAlbumPostID = nil
        openSoloSetID = nil
        openRoadTripSet = nil
        shownFeedPhotoID = nil
        feedOpenedFromWall = nil
    }

    // MARK: - Photo grid

    /// Three across with 2-pt gaps, square tiles edge to edge, no frames (b2-friends-root draft 3).
    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    /// The album's tiles under their month signs (game feel item 14), the current month's sign pinned to the top while
    /// you scroll through it: while solo photos are held, the "Tonight" tile leads this month (b4-mem-solo-waiting);
    /// then the hangouts, the "Just you" sets (b4-mem-solo-revealed) and the road trips' sets (owner 2026-11-10: "Yes,
    /// in the Album"), newest first. A filter or search that keeps nothing says so in one line.
    @ViewBuilder private var photoGrid: some View {
        let months = albumMonths
        let openID = duo.foldX == nil ? nil : openEntry?.id
        if months.isEmpty {
            FriendsEmptyNote(text: noMatchLine)
                .padding(.horizontal, 16)
        } else {
            LazyVGrid(columns: columns, spacing: 2, pinnedViews: [.sectionHeaders]) {
                ForEach(months) { month in
                    Section {
                        if month.leadsWithHeldTile { SoloWaitingTile(count: soloAlbum.heldCount) }
                        ForEach(month.entries) { albumTile($0, openID: openID) }
                    } header: {
                        AlbumMonthSign(title: AlbumFriendFilter.monthTitle(month.start, now: .now, calendar: .current))
                    }
                }
            }
        }
    }

    /// One tile of the grid, marked when its photos stand beside it.
    private func albumTile(_ entry: FriendsAlbumEntry<FriendPhotoWallPost>, openID: String?) -> some View {
        albumTileButton(entry).duoOpenMark(entry.id == openID)
    }

    /// A hangout's post, a "Just you" set or a road trip's set.
    @ViewBuilder private func albumTileButton(_ entry: FriendsAlbumEntry<FriendPhotoWallPost>) -> some View {
        switch entry {
        case .post(let post):
            postTile(post)
        case .solo(let photoSet):
            Button {
                if !duo.isPhone { closeOpenPhotos() }
                openSoloSetID = photoSet.id
            } label: {
                SoloSetTile(photoSet: photoSet, thumbnail: { soloAlbum.thumbnailData(for: $0) })
            }
            .buttonStyle(.plain)
            .accessibilityLabel(SoloSetTile.accessibilityLabel(for: photoSet))
            .accessibilityInputLabels(SoloSetTile.inputLabels)
            .accessibilityIdentifier("friends.soloSet")
        case .roadTrip(let photoSet):
            roadTripTile(photoSet)
        }
    }

    /// One road trip's tile: a real Button like a "Just you" set's, with its spoken label and short Voice Control
    /// names; it opens the trip's photos in the trip photo viewer.
    private func roadTripTile(_ photoSet: RoadTripAlbumSet) -> some View {
        Button {
            if !duo.isPhone { closeOpenPhotos() }
            openRoadTripSet = photoSet
        } label: {
            RoadTripSetTile(photoSet: photoSet, thumbnail: { store.roadTripPhotoThumbnail($0) })
        }
        .buttonStyle(.plain)
        .accessibilityLabel(RoadTripSetTile.accessibilityLabel(for: photoSet))
        .accessibilityInputLabels(RoadTripSetTile.inputLabels)
        .accessibilityIdentifier("friends.roadTripSet")
    }

    /// The hangouts' posts, the "Just you" sets and the road trips' sets the search and the picked bubble keep,
    /// merged newest first.
    private var albumEntries: [FriendsAlbumEntry<FriendPhotoWallPost>] {
        let filter = effectiveAlbumFilter
        let sets = filter.showsOwnSets && SoloAlbum.matches(sessionSearchText) ? soloAlbum.sets : []
        let trips = filter.showsOwnSets ? roadTripSets.filter { RoadTripAlbum.matches(sessionSearchText, set: $0) } : []
        return SoloAlbum.merged(posts: shownPhotoWallPosts,
                                date: { $0.session?.startedAt ?? $0.coverPhoto.addedAt },
                                sets: sets, trips: trips)
    }

    /// The grid's months: ``albumEntries`` in runs of one month, the "Tonight" tile leading this month while solo
    /// photos are held and the filter and search keep it.
    private var albumMonths: [AlbumMonth<FriendPhotoWallPost>] {
        let showsHeld = soloAlbum.heldCount > 0 && SoloAlbum.matches(sessionSearchText) && effectiveAlbumFilter.showsHeldTile
        return AlbumFriendFilter.months(albumEntries, date: { AlbumFriendFilter.date(of: $0) },
                                        heldTileAt: showsHeld ? .now : nil, calendar: .current)
    }

    /// The hangouts' posts the search keeps, only the picked friend's hangouts when one is picked: what the grid
    /// shows and what a tapped tile's feed pages through.
    private var shownPhotoWallPosts: [FriendPhotoWallPost] {
        AlbumFriendFilter.posts(filteredPhotoWallPosts, for: effectiveAlbumFilter)
    }

    /// Everyone who was at a hangout in the Album, never this phone (game feel item 14): the bubble row's friends.
    private var albumFriends: [AlbumFriend] {
        AlbumFriendFilter.friends(in: features.photos.photoWallPosts, excluding: manager.localFingerprint)
    }

    /// Whether the Album holds photos of your own: "Just you" sets, photos held until tonight, or road trips.
    private var hasOwnAlbumPhotos: Bool {
        !soloAlbum.isEmpty || !roadTripSets.isEmpty
    }

    /// The picked bubble, or All when what it named has gone.
    private var effectiveAlbumFilter: AlbumFilter {
        AlbumFriendFilter.effective(albumFilter, friends: albumFriends, hasOwnPhotos: hasOwnAlbumPhotos)
    }

    /// The bubble row (game feel item 14): only once a friend's photo is in the Album (owner pick, 2026-12-02).
    @ViewBuilder private var albumBubbleRow: some View {
        let friends = albumFriends
        if !friends.isEmpty {
            AlbumBubbleRow(friends: AlbumBubbleFriend.resolve(friends, store: store), showsJustYou: hasOwnAlbumPhotos,
                           ownLook: WorldCompanionLook(appearance: store.settings.companionAppearance, state: .thriving,
                                                       asleep: false,
                                                       items: store.duressSessionActive ? [] : store.wornCustomItems),
                           selection: Binding(get: { effectiveAlbumFilter }, set: { albumFilter = $0 }))
        }
    }

    /// The line when the search and the picked bubble keep nothing: "No photos with Sam match “ski”." or "No photos
    /// match “ski”.".
    private var noMatchLine: Text {
        let query = sessionSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .friend(let fingerprint) = effectiveAlbumFilter,
           let friend = AlbumBubbleFriend.resolve(albumFriends.filter { $0.fingerprint == fingerprint }, store: store).first {
            return Text("No photos with \(friend.name) match “\(query)”.",
                        comment: "Album: a friend's bubble and the search together keep no photos; the friend's first name, then the search")
        }
        return Text("No photos match “\(query)”.", comment: "Album: the search keeps no photos; the search text")
    }

    /// One hangout's tile: a real Button, not a tap gesture on a colour — VoiceOver could neither name
    /// nor activate the old cells, so the album was unopenable without sight.
    private func postTile(_ post: FriendPhotoWallPost) -> some View {
        Button {
            if !duo.isPhone { closeOpenPhotos() }
            selectedAlbumPostID = post.id
        } label: {
            albumPhotoCell(post)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(albumCellLabel(post))
        .accessibilityInputLabels(albumCellInputLabels(post))
    }

    /// Short spoken alternatives for one album cell — the Voice Control half of T2-12.
    ///
    /// ``albumCellLabel(_:)`` is a whole SENTENCE ending in a date and a photo count, so a Voice
    /// Control user had to say "tap Photo from Alex, 12 Aug 2026, carousel, 4 photos" to open one
    /// cell. Input labels are ADDITIVE — the spoken VoiceOver label is unchanged, and it stays a
    /// sentence deliberately: a photo cell has no other text, so the sender and date are the only
    /// thing distinguishing one grey square from the next.
    ///
    /// The friend's name leads because it is the only short candidate that DIFFERS between cells,
    /// and the first input label is what Voice Control's numbered overlay shows (the same reason
    /// ``MoveView``'s calendar leads with "Day 4" rather than "Day"). It is `verbatim` — a person's
    /// name is never localized — and an empty name is dropped rather than offered as a blank
    /// command. "Photo" is kept as the generic fallback: duplicates across the grid are what the
    /// numbered overlay is for.
    private func albumCellInputLabels(_ post: FriendPhotoWallPost) -> [Text] {
        let sender = post.coverPhoto.senderName
        guard !sender.isEmpty else {
            return post.isCarousel ? [Text("Photo"), Text("Carousel")] : [Text("Photo")]
        }
        guard post.isCarousel else {
            return [Text(verbatim: sender), Text("Photo"), Text("Photo from \(sender)")]
        }
        return [Text(verbatim: sender), Text("Photo"), Text("Carousel"), Text("Photo from \(sender)")]
    }

    /// What VoiceOver says for one album cell: who shared it, when, and whether it opens a carousel.
    private func albumCellLabel(_ post: FriendPhotoWallPost) -> Text {
        let cover = post.coverPhoto
        let when = cover.addedAt.formatted(date: .abbreviated, time: .omitted)
        if post.isCarousel {
            return Text("Photo from \(cover.senderName), \(when), carousel, \(post.photos.count) photos")
        }
        return Text("Photo from \(cover.senderName), \(when)")
    }

    private var filteredPhotoWallPosts: [FriendPhotoWallPost] {
        let posts = features.photos.photoWallPosts
        let query = sessionSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return posts }
        return posts.filter { post in
            guard let session = post.session else { return false }
            return session.meshName?.lowercased().contains(query) == true
                || session.participants.contains {
                    $0.displayName.lowercased().contains(query) || $0.fingerprint.lowercased().contains(query)
                }
        }
    }

    /// One square tile: the cover photo filling it, and the pixel stack mark on a carousel.
    private func albumPhotoCell(_ post: FriendPhotoWallPost) -> some View {
        WorldPalette.paperShade
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                LazyFriendPhotoImage(loadData: { features.photos.thumbnailData(for: post.coverPhoto) }, contentMode: .fill)
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                if post.isCarousel {
                    WorldSpriteView(sprite: FriendsSprites.stack, scale: 2)
                        .padding(8)
                }
            }
    }

    // MARK: - Helper

    /// The committed peer's chosen name, or nil while it is withheld (or when nothing on hand is a
    /// name). Never the fingerprint and never the transport's instance name: the celebration shows
    /// "Connected" alone rather than an identifier (2026-09-29).
    private func connectedPeerName() -> String? {
        for slot in manager.slots where slot.fingerprint != nil {
            switch slot.coordinator.state {
            case .connected(let p), .transferring(let p, _),
                 .awaitingProximityCommit(let p), .awaitingManualCommit(let p),
                 .awaitingUserConfirmation(let p):
                return PeerNameDisplay.personName(p.displayName, fingerprint: p.fingerprint, in: .fernlet)
            default:
                break
            }
        }
        return nil
    }

    /// Hands the celebration the peer's name when it arrives after the commit it celebrates.
    ///
    /// The commit happens with the name still withheld, and the peer's first post-commit envelope
    /// (usually a heartbeat, well inside the overlay's two seconds) discloses it. Adopted once:
    /// only while the overlay is up, and only over a missing name.
    ///
    /// - Parameter name: ``connectedPeerName()``'s new answer.
    private func adoptDisclosedPeerName(_ name: String?) {
        guard showConnectionAnimation, connectionPeerName == nil, let name else { return }
        connectionPeerName = name
    }
}

// MARK: - Full-screen photo feed

/// The full-screen, vertically scrolling feed of photo-wall posts, opened from the album grid
/// (`b2-album-post`): under the Friends panel's wooden plate, which names the hangout on screen, each
/// post is its photos at 4:5 with the counter and pixel dots, then a paper card with the friend's name,
/// the date and the four framed actions. Scrolling down moves to the next hangout.
///
/// Scrolls to `initialPostID` on appear and renders each post as a
/// ``FriendPhotoCarouselPostView``. Dismisses itself when the last photo is deleted (or reported)
/// so the viewer never sits on a blank screen.
///
/// Hosts the people-report flow for every post's flag (App Review guideline 1.2, 2026-10-15) — here
/// rather than on a post, so a post emptied by its report does not take the "Reported" note with it.
private struct FriendPhotoFeedView: View {
    let posts: [FriendPhotoWallPost]
    let initialPostID: UUID?
    /// The photo the first post opens at (a print on Home's photo wall, `ref-wall-photo`); nil opens
    /// every post at its first photo.
    var initialPhotoID: UUID? = nil
    /// The session photos whose wall the feed shows (the composition's `photos`).
    let photos: MeshSessionPhotos
    /// The store a photo's Report… files through (App Review guideline 1.2).
    let store: FernletStore
    /// "‹ Album" on the plate, back to the album's grid: set when Home's photo wall opened the feed, whose
    /// ✕ (``onDismiss``) then goes back to Home.
    var onBack: (() -> Void)? = nil
    /// Hears which post and photo are on screen; nil on an ordinary iPhone, which never needs to open the feed again.
    var onShow: ((UUID, UUID?) -> Void)? = nil
    let onDismiss: () -> Void

    /// The photo sender the report flow is open for, if any.
    @State private var reportSubject: PeerReportSubject?
    /// Whether this stands beside the Album's grid (the open iPhone Duo).
    @Environment(\.duoIsDetailPane) private var isBesideList
    /// The post at the top of the feed now: the plate names its hangout.
    @State private var visiblePostID: UUID?

    var body: some View {
        WorldPanelFrame(panel: .friends, title: plateTitle, backTitle: onBack == nil ? nil : WorldPanel.friends.title,
                        onBack: onBack, onClose: onDismiss) {
            GeometryReader { geometry in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(posts) { post in
                            FriendPhotoCarouselPostView(
                                post: post,
                                photos: photos,
                                photoHeight: DuoLayout.photoHeight(in: geometry.size, besideList: isBesideList),
                                startPhotoID: post.id == initialPostID ? initialPhotoID : nil,
                                onShowPhoto: { if post.id == visiblePostID { onShow?(post.id, $0) } },
                                reportSubject: { PeerReportSubject.photo($0, senderKey: store.reportableSenderKey(of: $0)) },
                                requestReport: { reportSubject = $0 }
                            )
                            .id(post.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollPosition(id: $visiblePostID, anchor: .top)
                .onAppear { visiblePostID = initialPostID ?? posts.first?.id }
                // Another tile tapped while the grid stands beside this (the open iPhone Duo).
                .onChange(of: initialPostID) { _, post in if let post, post != visiblePostID { visiblePostID = post } }
                .onChange(of: visiblePostID) { old, post in if let post, old != nil { onShow?(post, nil) } }
            }
        }
        .peerReportFlow($reportSubject) { subject, reason in store.reportWallPhoto(subject, reason: reason) }
        .onChange(of: posts.isEmpty) { _, isEmpty in
            // Deleting the last remaining photo empties the feed; dismiss instead of leaving the
            // viewer on a blank screen.
            if isEmpty { onDismiss() }
        }
    }

    /// The plate's title: the visible hangout's session name, else the friend's name, else Friends.
    private var plateTitle: String? {
        let post = posts.first { $0.id == visiblePostID } ?? posts.first
        guard let post else { return nil }
        if let name = post.session?.meshName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            return name
        }
        let sender = post.coverPhoto.senderName
        return sender.isEmpty ? nil : sender
    }
}

/// One post in the full-screen feed: a paged carousel of a session's photos with save, favorite,
/// delete and — on another person's photo — report actions, in a paper card under the photo.
///
/// The flag (App Review guideline 1.2, 2026-10-15) asks the feed to open the app's people-report
/// flow for the photo's sender; filing it blocks them on this phone and deletes the photo from the
/// wall (`FernletStore.reportWallPhoto(_:reason:)`). This device's own photos carry no flag.
///
/// Tracks its own selected page — the pager, its auto-fading counter and dots, the action buttons and
/// the card are the shared album post parts (`AlbumPostParts.swift`), which the solo camera's "Just
/// you" sets draw too — and re-anchors the selection when a deletion removes the current page — the
/// post id is stable for aggregated sessions, so the view is reused without re-init. Saving rehydrates the metadata-only payload
/// from the encrypted disk cache (`MeshSessionPhotos.hydratedPhotos`) before handing bytes to
/// `FriendPhotoLibrarySaver`, and never reports a false success when decryption fails.
private struct FriendPhotoCarouselPostView: View {
    let post: FriendPhotoWallPost
    /// The session photos whose wall holds this post (the composition's `photos`).
    let photos: MeshSessionPhotos
    /// The carousel's height.
    let photoHeight: CGFloat
    /// Hears the photo this post shows, each time it changes.
    var onShowPhoto: (UUID) -> Void = { _ in }
    /// A photo's sender as a report subject; nil for this device's own photo (no flag).
    let reportSubject: (FriendPhotoPayload) -> PeerReportSubject?
    /// Opens the feed's report flow for a subject.
    let requestReport: (PeerReportSubject) -> Void

    @State private var selectedPhotoID: UUID
    @State private var pendingDeletePhotoID: UUID?
    @State private var saveErrorMessage: PhotoSaveFailure?
    @State private var savedPhotoIDs: Set<UUID> = []
    /// Photos with a save Task already running — the per-photo in-flight cap (R3).
    @State private var inFlightSaveIDs: Set<UUID> = []

    /// One post's carousel, opened at `startPhotoID` when the post holds it (a print on Home's photo
    /// wall, `ref-wall-photo`), else at its first photo.
    init(
        post: FriendPhotoWallPost, photos: MeshSessionPhotos, photoHeight: CGFloat, startPhotoID: UUID? = nil,
        onShowPhoto: @escaping (UUID) -> Void = { _ in },
        reportSubject: @escaping (FriendPhotoPayload) -> PeerReportSubject?,
        requestReport: @escaping (PeerReportSubject) -> Void
    ) {
        self.post = post
        self.photos = photos
        self.photoHeight = photoHeight
        self.onShowPhoto = onShowPhoto
        self.reportSubject = reportSubject
        self.requestReport = requestReport
        let start = post.photos.first { $0.id == startPhotoID }
        self._selectedPhotoID = State(initialValue: start?.id ?? post.photos.first?.id ?? post.coverPhoto.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            AlbumPostPager(ids: post.photos.map(\.id), selection: $selectedPhotoID, height: photoHeight) { id in
                if let photo = post.photos.first(where: { $0.id == id }) {
                    carouselPhoto(photo)
                }
            }

            header
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
        .onChange(of: selectedPhotoID) { _, photo in onShowPhoto(photo) }
        .onChange(of: post.photos) { _, newPhotos in
            // A deleted photo can leave selectedPhotoID pointing at a now-missing page (the post id
            // is stable for aggregated sessions, so this view is reused without re-init). Re-anchor
            // to a surviving photo so the TabView page and indicators stay consistent.
            if !newPhotos.contains(where: { $0.id == selectedPhotoID }) {
                selectedPhotoID = newPhotos.first?.id ?? post.coverPhoto.id
            }
        }
        // An `alert`, not a `confirmationDialog`: on iOS 26 the dialog renders as a popover that
        // suppresses the `.cancel`-role button, so the user saw a lone red "Delete" and no way out —
        // and the popover anchored to the view root rather than the picture being deleted.
        .fernletPrompt(
            "Delete this picture?",
            isPresented: $pendingDeletePhotoID.isPresent(),
            presenting: pendingDeletePhotoID,
            tone: .ask
        ) { id in
            deleteConfirmationButtons(for: id)
        } message: { _ in
            Text("This removes it from this device. It can't be undone.")
        }
        .photoSaveFailureAlert("Couldn't Save Photo", failure: $saveErrorMessage)
    }

    /// Actions of the per-photo delete confirmation dialog, for the photo `id` the prompt is about.
    @FernletPromptButtons
    private func deleteConfirmationButtons(for id: UUID) -> [FernletPromptButton] {
        FernletPromptButton("Delete", role: .destructive) {
            photos.deletePhoto(id)
            pendingDeletePhotoID = nil
        }
        FernletPromptButton("Cancel", role: .cancel) { pendingDeletePhotoID = nil }
    }

    /// The paper card under the photo: the friend's name and the date, then Save, Favorite, Delete and
    /// Report as framed pixel-icon buttons for the photo on screen (`b2-album-post`).
    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                nameAndDate
                Spacer(minLength: 6)
                photoActions(selectedPhoto)
            }
            VStack(alignment: .leading, spacing: 10) {
                nameAndDate
                photoActions(selectedPhoto)
            }
        }
        .albumPostCard()
    }

    /// The sender's name over the date the photo was added.
    private var nameAndDate: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: selectedPhoto.senderName)
                .font(FernletFramedFont.cardTitle)
                .foregroundStyle(WorldPalette.bark)
            Text(selectedPhoto.addedAt, style: .date)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(WorldPalette.dim)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func carouselPhoto(_ photo: FriendPhotoPayload) -> some View {
        Color.clear
            .overlay {
                LazyFriendPhotoImage(
                    loadData: { photos.imageData(for: photo) },
                    contentMode: .fit,
                    shouldLoad: shouldLoad(photo)
                )
            }
            .frame(maxWidth: .infinity)
            .frame(height: photoHeight)
    }

    /// Save, Favorite (a session's post only), Delete and Report (another person's photo only).
    private func photoActions(_ photo: FriendPhotoPayload) -> some View {
        HStack(spacing: 8) {
            let isSaved = savedPhotoIDs.contains(photo.id)
            // The glyph turns into a tick when it's done — the label has to say the same thing, or
            // VoiceOver keeps offering a save that already happened.
            framedActionButton(sprite: isSaved ? WorldSprites.check : FriendsSprites.download,
                               accessibilityLabel: isSaved ? "Saved to Photos" : "Save this picture to your Photos library") {
                savePhoto(photo)
            }
            if post.session != nil {
                let isFavorite = photos.favoritePhotoID(for: post) == photo.id
                framedActionButton(sprite: isFavorite ? WorldSprites.heartSm : FriendsSprites.heartOutline,
                                   accessibilityLabel: "Favorite this photo", selected: isFavorite) {
                    photos.toggleFavorite(photoID: photo.id, in: post)
                    // The heart filling (or emptying) is the visual; the button only shows
                    // on a session's post, where a toggle always changes the favorite.
                    FernletFeedback.system.play(.tick)
                }
            }
            framedActionButton(sprite: FriendsSprites.trash, accessibilityLabel: "Delete this picture") {
                pendingDeletePhotoID = photo.id
            }
            if let subject = reportSubject(photo) {
                framedActionButton(sprite: FriendsSprites.flag, accessibilityLabel: "Report this picture") {
                    requestReport(subject)
                }
            }
        }
    }

    /// One framed 44-pt pixel-icon button on raised paper.
    ///
    /// - Parameter accessibilityLabel: `LocalizedStringKey`, not `String` — the argument's STATIC
    ///   TYPE is what picks SwiftUI's localizing `accessibilityLabel(_:)` overload, and a `String`
    ///   parameter silently opted all three call sites out (review T2-1).
    private func framedActionButton(
        sprite: WorldSprite,
        accessibilityLabel: LocalizedStringKey,
        selected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        // The shared album post action (`AlbumPostParts.swift`), which the "Just you" sets use too.
        AlbumPostActionButton(sprite: sprite, accessibilityLabel: accessibilityLabel, selected: selected, action: action)
    }

    private func savePhoto(_ photo: FriendPhotoPayload) {
        // R3 (bounded task fan-out): at most one in-flight save per photo. Without this, a double
        // tap writes the same image to the Photos library twice — the second Task starts long
        // before the first has updated `savedPhotoIDs`.
        guard !savedPhotoIDs.contains(photo.id), !inFlightSaveIDs.contains(photo.id) else { return }
        inFlightSaveIDs.insert(photo.id)
        Task {
            defer { inFlightSaveIDs.remove(photo.id) }
            // Persistent-gallery photos are stored metadata-only in memory; rehydrate the bytes
            // from the encrypted disk cache before handing them to the photo library.
            let hydrated = photos.hydratedPhotos([photo])
            // If the bytes can't be loaded/decrypted, don't report a false success.
            guard !hydrated.isEmpty else {
                saveErrorMessage = .generic
                return
            }
            do {
                try await FriendPhotoLibrarySaver.save(hydrated)
                savedPhotoIDs.insert(photo.id)
                // A failure's cue is the shared failure alert's (`photoSaveFailureAlert`).
                FernletFeedback.system.play(.done)
            } catch {
                saveErrorMessage = FriendPhotoLibrarySaver.userFacingFailure(for: error, photoCount: 1)
            }
        }
    }

    private var selectedIndex: Int {
        post.photos.firstIndex(where: { $0.id == selectedPhotoID }) ?? 0
    }

    private func shouldLoad(_ photo: FriendPhotoPayload) -> Bool {
        guard let index = post.photos.firstIndex(where: { $0.id == photo.id }) else { return false }
        return abs(index - selectedIndex) <= 1
    }

    private var selectedPhoto: FriendPhotoPayload {
        post.photos[selectedIndex]
    }

}

// MARK: - Connection success overlay

/// The full-screen "Connected" celebration shown the moment a session commits.
///
/// Runs a fixed spring-and-fade choreography (card rise, expanding rings, auto-exit) and calls
/// `onComplete` when finished so ``FriendsView`` can flip into the in-session camera.
struct ConnectionSuccessOverlay: View {
    /// The peer's chosen name, or nil while it is withheld: then "Connected" is the headline on its
    /// own. Never an identifier in a name's place (2026-09-29: the fingerprint in display type was
    /// the "large string of characters" at the moment of connecting).
    let peerName: String?
    let onComplete: () -> Void

    @State private var cardOffset: CGFloat = 100
    @State private var cardOpacity: Double = 0
    @State private var ringsScale: CGFloat = 0.3
    @State private var ringsOpacity: Double = 1
    /// The choreography task, held so `onDisappear` can cancel it (and so a cancelled overlay never
    /// calls `onComplete`).
    @State private var animationTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .stroke(Color.moss.opacity(0.35 - Double(i) * 0.10), lineWidth: 1.5)
                        .frame(
                            width: 100 + CGFloat(i) * 70,
                            height: 100 + CGFloat(i) * 70
                        )
                }
            }
            .scaleEffect(ringsScale)
            .opacity(ringsOpacity)

            VStack(spacing: 20) {
                ZStack {
                    Circle()
                        .fill(Color.moss.opacity(0.15))
                        .frame(width: 84, height: 84)
                    Image(systemName: "person.fill.checkmark")
                        .font(.system(size: 36))
                        .foregroundStyle(Color.moss)
                }

                headline
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 36)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 32, x: 0, y: 10)
            .offset(y: cardOffset)
            .opacity(cardOpacity)
        }
        // T1-4: a blocking celebration overlay — nothing behind it should be reachable while it
        // runs its fixed choreography. F4 correction: the harness proved `.isModal` alone is a
        // no-op here — this view has no covered SIBLING for the trait to scope against, it is
        // presented through `.fullScreenCover`, so the real fix is `FriendsView`'s
        // `.accessibilityHidden(showConnectionAnimation)` on the covered content. Left in place
        // (harmless, and correct if this view is ever composed into a sibling-bearing container
        // instead) rather than removed.
        .accessibilityAddTraits(.isModal)
        .onAppear { runAnimation() }
        .onDisappear { animationTask?.cancel() }
    }

    /// The name over a small "Connected" caption, or "Connected" as the headline while there is no
    /// name. The existing "Connected" key serves both, so the nameless state adds no string.
    @ViewBuilder
    private var headline: some View {
        if let peerName {
            VStack(spacing: 6) {
                Text(verbatim: peerName)
                    .font(.fernlet(.display))
                    .foregroundStyle(Color.bark)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("Connected")
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.moss)
                    .textCase(.uppercase)
                    .tracking(1.4)
            }
        } else {
            Text("Connected")
                .font(.fernlet(.display))
                .foregroundStyle(Color.bark)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    private func runAnimation() {
        withAnimation(.spring(response: 0.55, dampingFraction: 0.76)) {
            cardOffset = 0
            cardOpacity = 1
            ringsScale = 1.7
        }
        animationTask?.cancel()
        animationTask = Task {
            // Every step's sleep result feeds the decision to continue (R7): `Task.sleep` throws
            // exactly on cancellation, and an overlay that went away has nothing to complete — so a
            // cancelled choreography returns WITHOUT calling `onComplete`, which would otherwise
            // change the parent's state behind a dismissed view.
            do {
                try await Task.sleep(for: .milliseconds(900))
            } catch {
                return
            }
            withAnimation(.easeOut(duration: 0.55)) {
                ringsOpacity = 0
            }
            do {
                try await Task.sleep(for: .milliseconds(1400))
            } catch {
                return
            }
            withAnimation(.easeInOut(duration: 0.4)) {
                cardOffset = -70
                cardOpacity = 0
            }
            do {
                try await Task.sleep(for: .milliseconds(400))
            } catch {
                return
            }
            onComplete()
        }
    }
}
