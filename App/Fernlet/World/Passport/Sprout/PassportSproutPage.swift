import FernletDomainModel
import FernletScoring
import FernletSocial
import FernletUI
import SwiftUI
import WorldMapStore

/// Page 1 of Sprout's passport, Sprout's own page (World-Passport-Spec §4, `ps-sprout`, `ps-sprout-home`,
/// approved 2026-10-30): laid out like a passport's photo page, holding everything the close-up
/// (`ref-comp-close`) and Customize (`b2-customize`) held, and the shop (`ps-parity`).
///
/// From the top: the header; the photo (Sprout at 4 pt a pixel in its current look; tap to pet, with the
/// close-up's reactions at photo size) with its ghost at map size; the details (Name, Feeling, Shape, Care);
/// Sprout's line in the light bubble, in a slot that keeps one height; the two machine-readable lines; Wardrobe
/// (which holds what Sprout's wearing since 2026-11-18) and Creation Studio; Your shop with the coins, and for the hour after a session the gold Friend shops row; This
/// is home (or the home's line with Manage) and App colors.
///
/// **In the book.** The book shows this as page 1's content and wraps the book in a `NavigationStack`: this view
/// fills the paper inside the page's 2-pt border, draws its own insets (``contentInsets``: the gutter on the
/// spine side, room for the page number at the foot), fits the page without scrolling (``PassportSproutFit``:
/// tighter spacing, then a step or more smaller text) and scrolls with a fade at the foot only when nothing fits
/// (the largest text on the shortest iPhones), and pushes its pages with `navigationDestination`. It names its stack
/// "Passport", so each pushed page's Back reads "Passport". The Remember this place sheet (This is home) and
/// Settings › Home map (Manage) are its own sheets. Pass `isStudioDraftDirty` to block the book's close while
/// a Creation Studio pushed from here holds unsaved paint.
///
/// **Decoy.** In a decoy session it shows a fresh passport (§9, ``PassportSproutModel``): petting keeps nothing,
/// as on the close-up.
struct PassportSproutPage: View {
    var store: FernletStore
    /// The opt-in body-signal reading, as the map companion reads it.
    var bodySignal: CompanionBodySignal?
    /// Raised while a Creation Studio pushed from this page holds unsaved paint.
    @Binding var isStudioDraftDirty: Bool
    /// Reports whether the page is scrolled to its top, so the book's swipe down closes it only then (§1).
    var onTop: (Bool) -> Void = { _ in }
    @State private var route: PassportSproutRoute?
    @State private var placeSheet: WorldPlaceSheetMode?
    @State private var managesHomes = false
    @State private var showsHousehold = false
    @State private var governor = PetInteractionGovernor()
    @State private var reaction = WorldCloseUpReaction.none
    @State private var petCount = 0
    @State private var playfulUntil: Date?
    @State private var showsFade = false
    @State private var library: PassportLibrary
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.passportPageIsLeafCopy) private var isLeafCopy

    /// The page's insets inside the paper (`.pppage` padding): 12 on top and on the outer side, 23 on the spine
    /// side (over the gutter shade), 30 at the foot for the page number.
    static let contentInsets = EdgeInsets(top: 12, leading: 23, bottom: 30, trailing: 12)

    init(store: FernletStore, bodySignal: CompanionBodySignal? = nil, isStudioDraftDirty: Binding<Bool> = .constant(false),
         onTop: @escaping (Bool) -> Void = { _ in }) {
        self.store = store
        self.bodySignal = bodySignal
        self.onTop = onTop
        _isStudioDraftDirty = isStudioDraftDirty
        _library = State(initialValue: PassportLibrary(openAtlas: { [store] in store.worldFog.atlas.openedAtlas },
                                                       seaNeighbours: { [store] in store.worldFog.atlas.seaNeighbours() }))
    }

    var body: some View {
        inNavigation(page)
            .sheet(item: $placeSheet) { mode in
                WorldRememberPlaceSheet(store: store, mode: mode) { placeSheet = nil }
            }
            .sheet(isPresented: $managesHomes) {
                WorldHomesManageSheet(store: store) { managesHomes = false }
            }
            .sheet(isPresented: $showsHousehold) { HouseholdHouseSheetHost(store: store) }
    }

    /// The page's title and pushed pages in the passport's navigation stack; none for a turning leaf's copy.
    @ViewBuilder
    private func inNavigation(_ page: some View) -> some View {
        if isLeafCopy {
            page
        } else {
            page
                .navigationTitle(Text(verbatim: PassportSproutCopy.passport))
                .navigationDestination(item: $route, destination: destination)
        }
    }

    /// The page itself, its clock moved on each minute, fitted to the page (owner 2026-11-15: page 1 no longer
    /// scrolls): the first of ``PassportSproutFit/rungs(for:)`` that fits, else, only when none does (the largest
    /// text on the shortest iPhones), the page scrolling inside the book with a fade at its foot.
    private var page: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = companion(at: context.date)
            let model = makeModel(now: now, date: context.date)
            ViewThatFits(in: .vertical) {
                ForEach(PassportSproutFit.rungs(for: dynamicTypeSize), id: \.self) { rung in
                    fitted(model: model, now: now, rung: rung)
                }
                scrolling(model: model, now: now)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// The page at one rung, standing still in the book (the swipe down closes it from anywhere).
    private func fitted(model: PassportSproutModel, now: WorldCompanionNow, rung: PassportSproutFit) -> some View {
        content(model: model, now: now, rung: rung)
            .dynamicTypeSize(rung.size)
            .padding(Self.contentInsets)
            .onAppear { onTop(true) }
    }

    /// The last resort: the page at the person's own size (to the first accessibility size) scrolling inside the
    /// book, with the fade at the foot while there is more below.
    private func scrolling(model: PassportSproutModel, now: WorldCompanionNow) -> some View {
        let rung = PassportSproutFit(size: min(dynamicTypeSize, .accessibility1), compact: true)
        return ScrollView {
            content(model: model, now: now, rung: rung)
                .dynamicTypeSize(rung.size)
                .padding(Self.contentInsets)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height - geometry.contentOffset.y - geometry.containerSize.height > 4
        } action: { _, hasMore in
            showsFade = hasMore
        }
        // The book's swipe down closes only from the top, so it never fights the page's own scroll.
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y <= $0.contentInsets.top * -1 + 2 } action: { _, top in
            onTop(top)
        }
        .overlay(alignment: .bottom) { if showsFade { PassportSproutFade() } }
    }

    /// The page's contents, top to bottom, at `rung`'s spacing.
    private func content(model: PassportSproutModel, now: WorldCompanionNow, rung: PassportSproutFit) -> some View {
        VStack(spacing: rung.compact ? 6 : 10) {
            PassportSproutHeader()
            identity(model: model, now: now, rung: rung)
            thought(name: model.name)
            PassportSproutMachineLines(lines: model.machineLines)
            PassportSproutCloset(act: act)
            PassportSproutShop(model: model, act: act)
            PassportSproutBottomRow(model: model, act: act)
        }
        .environment(\.passportSproutCompact, rung.compact)
    }

    /// Sprout's line: a pet's reaction while it shows, else the ambient thought, in a bubble whose slot keeps the room of
    /// every line it can show now, so a change of line never moves the page below (owner 2026-11-18).
    private func thought(name: String) -> some View {
        let ambient = store.companionAmbientThought(addressing: termOfAddress)
        return PassportSproutLine(text: reaction.line ?? ambient,
                                  reserved: [ambient] + WorldCloseUpReaction.lines(name: name))
    }

    /// The photo beside the details; the details under it at the largest text sizes.
    private func identity(model: PassportSproutModel, now: WorldCompanionNow, rung: PassportSproutFit) -> some View {
        let layout = rung.size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rung.compact ? 6 : 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 11))
        return layout {
            photo(model: model, now: now)
            PassportSproutDetails(model: model)
        }
    }

    /// The photo, tapped to pet. VoiceOver: "Sprout, Thriving. Tap to pet."
    private func photo(model: PassportSproutModel, now: WorldCompanionNow) -> some View {
        var pose = now.pose
        pose.settled = reaction.blushes
        let highContrast = contrast == .increased
        return PassportSproutPhoto(
            grid: WorldCompanionPainter.paint(state: now.state, look: now.look, pose: pose, increasedContrast: highContrast),
            ghost: WorldCompanionPainter.paint(state: now.state, look: now.look, pose: now.pose, increasedContrast: highContrast),
            reaction: reaction, petCount: petCount,
            scene: WorldCompanionSceneKind(model.appearance.background), light: WorldSceneLight(now.pose))
            .contentShape(Rectangle())
            .onTapGesture(perform: pet)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: PassportSproutCopy.photoLabel(name: model.name, state: PassportSproutFeeling.spokenState(of: now))))
            .accessibilityHint(Text(verbatim: PassportSproutCopy.photoHint))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { pet() }
            .accessibilityInputLabels([Text(WorldCloseUpCopy.petInputLabel(name: model.name))])
            .accessibilityIdentifier("passport.sprout.photo")
    }

    /// The pushed page for `route`; each names "Passport" as its Back.
    @ViewBuilder
    private func destination(_ route: PassportSproutRoute) -> some View {
        switch route {
        case .wardrobe:
            WardrobeView(store: store, studioDraftIsDirty: $isStudioDraftDirty, showsWearing: true)
        case .creationStudio:
            CreationStudioView(store: store, draftIsDirty: $isStudioDraftDirty, onExit: { self.route = nil },
                               backTitle: PassportBookCopy.passport)
        case .yourShop:
            YourShopView(store: store)
                .fernletPushedPage("Your shop")
        case .friendShops:
            FriendShopView(store: store, shop: store.meshFeatures.clothingShop)
                .fernletPushedPage("Friend shops")
        case .appColors:
            AppColorsPage(store: store)
        }
    }

    /// Does what a control on the page asked for.
    private func act(_ action: PassportSproutAction) {
        switch action {
        case .pet: pet()
        case .wardrobe: route = .wardrobe
        case .creationStudio: route = .creationStudio
        case .yourShop: route = .yourShop
        case .friendShops: route = .friendShops
        case .appColors: route = .appColors
        case .manageHomes: managesHomes = true
        case .openHousehold: showsHousehold = true
        case .thisIsHome:
            // ref-comp-home-add: Home picked, the pin where the person stands; with 2 homes the sheet asks
            // which to replace (ref-home-set).
            guard case .away(let point) = place() else { return }
            placeSheet = WorldCloseUpAfterClose.thisIsHome(point).placeSheet
        }
    }

    /// One pet: paced and cued as the map's pet and the close-up's, then the reaction for the governor's answer.
    private func pet() {
        playfulUntil = Date().addingTimeInterval(3 * 60)
        let response = WorldCompanionPet.register(governor: governor, store: store)
        if let cue = HomeView.petFeedbackEvent(for: response) { FernletFeedback.system.play(cue) }
        let next = WorldCloseUpReaction.make(for: response, name: store.worldCompanionName)
        petCount += 1
        let id = petCount
        withAnimation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.5)) { reaction = next }
        Task {
            do {
                try await Task.sleep(for: .seconds(WorldCloseUpMotion.reactionHold))
            } catch {
                return
            }
            guard petCount == id else { return }
            withAnimation(.easeOut(duration: 0.3)) { reaction = .none }
        }
    }

    /// Whether the page shows a decoy's fresh passport.
    private var isDecoy: Bool {
        store.duressSessionActive || UITestSupport.passportSproutShowsDecoy
    }

    /// The companion at `date` as the map draws it; in a decoy, as it first looked (Circle, the sprout).
    private func companion(at date: Date) -> WorldCompanionNow {
        let now = WorldCompanionLook.current(store: store, at: date, night: .map, bodySignal: bodySignal, playfulUntil: playfulUntil)
        guard isDecoy else { return now }
        let look = WorldCompanionLook(appearance: .standard, state: now.state, asleep: now.pose.asleep)
        return WorldCompanionNow(state: now.state, look: look, pose: now.pose, emotion: now.emotion)
    }

    /// Where the person stands (the DEBUG harness can stage it).
    private func place() -> WorldCloseUpPlace {
        UITestSupport.passportSproutPlace ?? WorldCloseUpPlace.current(store: store)
    }

    /// The page's model now.
    private func makeModel(now: WorldCompanionNow, date: Date) -> PassportSproutModel {
        let decoy = isDecoy
        let status = WorldStatus.make(score: store.score, goldHearts: decoy ? 0 : store.goldHeartCount(at: date),
                                      macros: store.macroTotals, targets: store.nutritionTargets,
                                      bottles: store.day.bottleCount, bottleTarget: store.settings.hydrationTarget)
        return PassportSproutModel.make(
            name: CustomizeNightCopy.companionName(store), feeling: PassportSproutFeeling.text(of: now), state: now.state,
            appearance: store.settings.companionAppearance, status: status,
            listed: store.listedShopItems.count, coins: store.coinBalance,
            friendShopMinutes: WorldShopButton.minutesLeft(store: store, at: date), place: place(),
            household: store.household.house?.household,
            counts: PassportSproutCounts(progress: library.progress(of: store.worldFog.atlas.book)), isDecoy: decoy)
    }
}

/// One way of laying page 1 out to fit the page without scrolling (owner 2026-11-15): a Dynamic Type size and
/// whether the spacing is tightened. ``rungs(for:)`` lists them best first; the page takes the first that fits.
nonisolated struct PassportSproutFit: Hashable, Sendable {
    /// The text size the page is drawn at.
    let size: DynamicTypeSize
    /// Whether the gaps between the page's parts are tightened.
    let compact: Bool

    /// The most steps smaller than the person's text the page may go below the accessibility sizes.
    static let maxSteps = 3
    /// The most steps smaller at the accessibility sizes (their text stays large; past this the page scrolls).
    static let maxAccessibilitySteps = 1

    /// The rungs for the person's text size `size` (taken to the first accessibility size at most, as the page
    /// grows no further): their size as laid out, then tightened, then tightened at each of up to ``maxSteps`` sizes
    /// smaller (``maxAccessibilitySteps`` at the accessibility sizes), never below the smallest.
    static func rungs(for size: DynamicTypeSize) -> [PassportSproutFit] {
        let capped = min(size, .accessibility1)
        let sizes = DynamicTypeSize.allCases
        guard let at = sizes.firstIndex(of: capped) else { return [PassportSproutFit(size: capped, compact: true)] }
        let steps = capped.isAccessibilitySize ? maxAccessibilitySteps : maxSteps
        let smaller = sizes[max(at - steps, 0) ..< at].reversed().map { PassportSproutFit(size: $0, compact: true) }
        assert(smaller.count <= maxSteps)
        return [PassportSproutFit(size: capped, compact: false), PassportSproutFit(size: capped, compact: true)] + smaller
    }
}

extension EnvironmentValues {
    /// Whether page 1 is drawn with its spacing tightened (``PassportSproutFit/compact``).
    @Entry var passportSproutCompact = false
}

/// Where page 1 goes: each pushed page (`b2-wardrobe`, which holds the slot pickers since 2026-11-18,
/// `b2-studio`, `b2-shop-editor`, `b2-friend-shop`, App colors).
nonisolated enum PassportSproutRoute: Hashable, Sendable {
    case wardrobe
    case creationStudio
    case yourShop
    case friendShops
    case appColors
}

/// The fade at the foot while there is more of the page below (`.ppfade`): the paper from clear, 46 pt tall.
struct PassportSproutFade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: PassportSproutInk.paper.opacity(0), location: 0),
                               .init(color: PassportSproutInk.paper, location: 0.7)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 46)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The Feeling field's words (§4): "Thriving · happy", the state then the feeling in a word; asleep says only
/// that, and with no feeling the state alone. Read from one picture of the companion (``WorldCompanionNow``).
enum PassportSproutFeeling {
    /// The field's text for `now`.
    static func text(of now: WorldCompanionNow) -> String {
        guard let emotion = now.emotion else { return now.state.displayName }
        guard !emotion.hidesTheDay else { return emotion.displayName }
        return PassportSproutCopy.feeling(state: now.state.displayName, word: word(of: now))
    }

    /// What the photo's VoiceOver label says after the name: "Asleep" while the feeling hides the day, as the
    /// Feeling field does, else the state (state map `companion-emotion#1`).
    static func spokenState(of now: WorldCompanionNow) -> String {
        if let emotion = now.emotion, emotion.hidesTheDay { return emotion.displayName }
        return now.state.displayName
    }

    /// The feeling in a word, lower case where the language writes it so ("happy", "contento").
    private static func word(of now: WorldCompanionNow) -> String? {
        switch now.emotion {
        case .happy?: String(localized: "passport.feeling.happy", defaultValue: "happy", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .sad?: String(localized: "passport.feeling.sad", defaultValue: "sad", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .tired?: String(localized: "passport.feeling.tired", defaultValue: "tired", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .sleepy?: String(localized: "passport.feeling.sleepy", defaultValue: "sleepy", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .hungry?: String(localized: "passport.feeling.hungry", defaultValue: "hungry", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .thirsty?: String(localized: "passport.feeling.thirsty", defaultValue: "thirsty", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .loved?: String(localized: "passport.feeling.loved", defaultValue: "loved", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .comforted?: String(localized: "passport.feeling.comforted", defaultValue: "comforted", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .playful?: String(localized: "passport.feeling.playful", defaultValue: "playful", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .calm?: String(localized: "passport.feeling.calm", defaultValue: "calm", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .frazzled?: String(localized: "passport.feeling.frazzled", defaultValue: "a little frazzled", comment: "Sprout's passport, Feeling field: the feeling in a word after the state, lower case mid-phrase")
        case .asleep?, nil: nil
        }
    }
}
