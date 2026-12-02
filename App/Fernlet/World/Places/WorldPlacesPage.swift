import FernletFoundation
import FernletLock
import FernletUI
import SwiftUI
import WorldMapStore

/// Private's fourth tab, Places: "Where you've been" (design `b2-where-been`, approved 2026-10-23; World
/// build step 5c, owner's option A). Sealed like the journal: read only here, under the Private tab's hub
/// key, after the captures waiting on the device are folded in.
///
/// - **The latest day** (`kept 30 days`): its stops in time order (an everyday place, or a walk or run with
///   its length) and a small sketch of the day drawn by Fernlet alone (the day's saved lines and the places'
///   points on plain ground, never Apple's map: Apple must not receive a past day's area), then the note on
///   what is collected.
/// - **Places you return to**: a visit count each, never dates. Tap one to rename it; one with Apple's
///   reference also opens in Apple Maps (form answer 53: its button in the rename alert, the row's long-press
///   menu and its VoiceOver action), which fetches and shows the name and address; nothing is kept.
/// - **One place, or one stop** (W-14, `ref-del-*`): Delete this place, from the rename alert, the long-press
///   menu or VoiceOver, takes the place and every stop there; a tap on a stop on any day's card deletes that
///   stop alone, by Delete a day's count rule. Each behind a confirmation; homes and hotels stay.
/// - **The last 30 days** (every day's card), **Delete a day** and **Delete all of it**, each delete behind a
///   confirmation; a day's delete also deletes its walks' and runs' saved lines (the workouts stay in Move).
///
/// **Names** (World build round 5, the MapKit terms): a place keeps only Apple's reference to it, so its
/// name and kind are asked for again by that reference while this page is open (`names`, in memory only).
/// A place the person renamed shows their name; offline, or with no reference, a place shows as "A place
/// you return to" until it is renamed.
///
/// A decoy, which never has the hub key, shows the page empty and deletes nothing real.
struct WorldPlacesPage: View {
    var store: FernletStore
    @State private var log: PlaceLog?
    /// The names Apple Maps gave again for this look, by place id (in memory only).
    @State private var names: [UUID: WorldPlaceName] = [:]
    @State private var path: [WorldPlacesRoute] = []
    @State private var renaming: PlaceRecord?
    @State private var newName = ""
    @State private var confirmsDeleteAll = false
    /// The Remember this place sheet, opened from a place to make it a home or a hotel (round 6).
    @State private var homeSheet: WorldPlaceSheetMode?
    /// Open in Apple Maps found nothing (offline, or the place is gone): its alert is up.
    @State private var mapsFailed = false
    /// The place whose delete confirmation is up (W-14, `ref-del-confirm`).
    @State private var deletingPlace: PlaceRecord?
    @Environment(FernletLockService.self) private var lockService

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(WorldPlacesCopy.title)
                        .font(Font.custom(FernletFontName.frauncesSemiBold, size: 34, relativeTo: .largeTitle))
                        .foregroundStyle(WorldPalette.bark)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    latestDay
                    returnedPlaces
                    actions
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 30)
            }
            .fernletPageBackground()
            .navigationDestination(for: WorldPlacesRoute.self) { route in destination(route) }
        }
        // Read again whenever the lock changes: the page is built under the Private tab's gate, before
        // the hub key exists, so the first read finds nothing until the person unlocks.
        .task(id: lockService.state) { reload() }
        .task(id: log) { await resolveNames() }
        .fernletPrompt(Text(WorldPlacesCopy.renameTitle), isPresented: isRenaming, tone: .serious, text: $newName,
                       fieldPrompt: Text("Place name")) {
            if let renaming { renameButtons(renaming) }
        }
        .modifier(WorldPlaceDeleteConfirmation(place: $deletingPlace, names: names, onDelete: deletePlace))
        .fernletPrompt(Text(WorldPlacesCopy.openInMapsFailed), isPresented: $mapsFailed, tone: .serious) {
            FernletPromptButton("OK", role: .cancel)
        }
        .sheet(item: $homeSheet) { mode in
            WorldRememberPlaceSheet(store: store, mode: mode) {
                homeSheet = nil
                reload()
            }
        }
        .fernletPrompt(Text(WorldPlacesCopy.deleteAllTitle), isPresented: $confirmsDeleteAll, tone: .serious) {
            FernletPromptButton("Delete", role: .destructive) { deleteAll() }
            FernletPromptButton("Cancel", role: .cancel)
        } message: {
            Text(WorldPlacesCopy.deleteAllMessage)
        }
        .accessibilityIdentifier("private.places")
    }

    /// The rename prompt's buttons for `place`, which each button keeps: the prompt has closed, and
    /// `renaming` is nil again, by the time a button's action runs.
    @FernletPromptButtons
    private func renameButtons(_ place: PlaceRecord) -> [FernletPromptButton] {
        FernletPromptButton("Save", role: .main) { rename(place) }
        // Round 6 (`ref-home-set`): a place you return to can become a home or your hotel.
        FernletPromptButton(Text(WorldHomeCopy.makeHome)) { homeSheet = .remember(start: place.point, kind: .home) }
        // Round 6b (form answer 53): the place in Apple Maps, by its reference.
        if WorldPlaceRenameButton.order(for: place).contains(.openInMaps) {
            FernletPromptButton(Text(WorldPlacesCopy.openInMaps)) { openInMaps(place) }
        }
        // W-14 (`ref-del-alert`): its confirmation follows.
        FernletPromptButton(Text(WorldPlacesDeleteCopy.deletePlace), role: .destructive) { deletingPlace = place }
        FernletPromptButton("Cancel", role: .cancel)
    }

    /// The latest day's card, or the empty one.
    @ViewBuilder
    private var latestDay: some View {
        if let log, let day = log.days().first {
            WorldPlacesDayCard(day: day, stops: log.stops(on: day), places: log.places, names: names, store: store, showsNote: true,
                               homes: store.worldHomes, outAndAbout: log.outAndAbout(on: day)) { _ = deleteStop($0) }
        } else {
            WorldPlacesEmptyCard()
        }
    }

    /// Places you return to: a tap renames a place; its menu and actions open it in Maps or delete it.
    private var returnedPlaces: some View {
        // Homes and hotels are not places you return to (round 6, `ref-home-where`).
        WorldReturnedPlacesCard(places: (log?.returnedTo ?? []).filter { !store.worldHomes.isHomeOrHotel($0.point) },
                                names: names, onOpenInMaps: openInMaps, onDelete: { deletingPlace = $0 }) { place in
            newName = place.label ?? names[place.id]?.name ?? ""
            renaming = place
        }
    }

    /// The last 30 days, Delete a day, Delete all of it.
    private var actions: some View {
        let hasDays = !(log?.days().isEmpty ?? true)
        return FernletFramedSection(header: nil) {
            NavigationLink(value: WorldPlacesRoute.days) {
                FernletRowLabel(title: Text(WorldPlacesCopy.lastDays))
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: true))
            .disabled(!hasDays)
            NavigationLink(value: WorldPlacesRoute.deleteDay) {
                FernletRowLabel(title: Text(WorldPlacesCopy.deleteDay))
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: true))
            .disabled(!hasDays)
            Button { confirmsDeleteAll = true } label: {
                FernletRowLabel(title: Text(WorldPlacesCopy.deleteAll), destructive: true)
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: true))
            .accessibilityIdentifier("private.places.deleteAll")
        }
    }

    /// A pushed page.
    @ViewBuilder
    private func destination(_ route: WorldPlacesRoute) -> some View {
        switch route {
        case .days:
            WorldPlacesDaysPage(log: log ?? .empty, names: names, store: store) { deleteStop($0) }
        case .deleteDay:
            WorldPlacesDeleteDayPage(log: log ?? .empty) { day in
                if store.deleteWorldPlaceDay(day) { FernletFeedback.system.play(.done) }
                reload()
            }
        }
    }
}

extension WorldPlacesPage {
    /// Whether the rename alert is up.
    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    /// Reads the log afresh, folding in what waits on the device (nothing while Private is closed or in a
    /// decoy, and then no names are held either).
    private func reload() {
        log = store.worldPlaceLog()
        if log == nil { names = [:] }
        // The homes and hotel name the timeline's leaves and returns (round 6).
        store.reloadWorldHomes()
    }

    /// Asks Apple Maps again, by reference, for the name of each place the person hasn't named (at most
    /// ``PlaceLog/maxPlaces``, one at a time, each shown as it comes); a name already asked for this look is
    /// kept. Stops when the page goes.
    private func resolveNames() async {
        let places = (log?.places ?? []).prefix(PlaceLog.maxPlaces)
        for place in places where place.label == nil && place.placeID != nil && names[place.id] == nil {
            guard !Task.isCancelled else { return }
            if let name = await store.worldPlaceName(for: place) { names[place.id] = name }
        }
    }

    /// Opens `place` in Apple Maps by its reference; says so, with the failed cue, when Maps found nothing.
    private func openInMaps(_ place: PlaceRecord) {
        Task {
            guard await store.openWorldPlaceInAppleMaps(place) else {
                FernletFeedback.system.play(.failed)
                mapsFailed = true
                return
            }
        }
    }

    /// Saves the new name of `place`.
    private func rename(_ place: PlaceRecord) {
        if let next = store.renameWorldPlace(place.id, to: newName) { log = next }
        renaming = nil
    }

    /// Deletes `place` and every stop there, after its confirmation (`ref-del-confirm`).
    private func deletePlace(_ place: PlaceRecord) {
        finishDelete(store.deleteWorldPlace(place.id))
    }

    /// Deletes one stop, after its dialog (`ref-del-stop`); the log after it, or nil when it couldn't.
    @discardableResult
    private func deleteStop(_ stop: PlaceStop) -> PlaceLog? {
        finishDelete(store.deleteWorldPlaceStop(stop.id))
    }

    /// Shows the log after a delete, with the done cue, or reads it again with the failed cue when the
    /// delete couldn't be done (as Delete all of it does). Returns `next`.
    @discardableResult
    private func finishDelete(_ next: PlaceLog?) -> PlaceLog? {
        FernletFeedback.system.play(next == nil ? .failed : .done)
        if let next { log = next } else { reload() }
        return next
    }

    /// Delete all of it, after its confirmation.
    private func deleteAll() {
        FernletFeedback.system.play(store.deleteAllWorldPlaces() ? .done : .failed)
        path = []
        names = [:]
        reload()
    }
}

/// The pages Places pushes.
nonisolated enum WorldPlacesRoute: Hashable, Sendable {
    /// Every day's card.
    case days
    /// The days, each with its delete.
    case deleteDay
}

/// "The last 30 days": every day's card, newest first; a tap on any stop asks to delete it (W-14).
struct WorldPlacesDaysPage: View {
    let log: PlaceLog
    /// The names asked for again on the Places page, by place id.
    let names: [UUID: WorldPlaceName]
    var store: FernletStore
    /// Deletes one stop; the log after it, or nil when it couldn't be done.
    let onDeleteStop: (PlaceStop) -> PlaceLog?
    /// The log after this page's last delete, shown in place of the one it was pushed with.
    @State private var updated: PlaceLog?

    var body: some View {
        let log = updated ?? self.log
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(log.days(), id: \.self) { day in
                    WorldPlacesDayCard(day: day, stops: log.stops(on: day), places: log.places, names: names, store: store,
                                       showsNote: false, homes: store.worldHomes, outAndAbout: log.outAndAbout(on: day)) { stop in
                        if let next = onDeleteStop(stop) { updated = next }
                    }
                }
            }
            .padding(16)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: String(localized: WorldPlacesCopy.lastDays))
    }
}

/// "Delete a day": the days, newest first, each deleted after a confirmation.
struct WorldPlacesDeleteDayPage: View {
    let log: PlaceLog
    let onDelete: (Date) -> Void
    @State private var days: [Date] = []
    @State private var confirming: Date?

    var body: some View {
        ScrollView {
            FernletFramedSection(header: nil, footer: Text(WorldPlacesCopy.deleteDayNote)) {
                ForEach(days, id: \.self) { day in
                    Button { confirming = day } label: {
                        FernletRowLabel(title: Text(WorldPlacesCopy.dayName(day)),
                                        detail: Text(WorldPlacesCopy.stopCount(log.stops(on: day).count)))
                    }
                    .buttonStyle(FernletRowButtonStyle(showsChevron: false))
                }
            }
            .padding(16)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: String(localized: WorldPlacesCopy.deleteDay))
        .onAppear { days = log.days() }
        .fernletPrompt(Text(WorldPlacesCopy.deleteDayTitle), isPresented: isConfirming, presenting: confirming,
                       tone: .serious) { day in
            FernletPromptButton("Delete", role: .destructive) {
                onDelete(day)
                days.removeAll { $0 == day }
            }
            FernletPromptButton("Cancel", role: .cancel)
        } message: { _ in
            Text(WorldPlacesCopy.deleteDayNote)
        }
    }

    /// Whether a day's confirmation is up.
    private var isConfirming: Binding<Bool> {
        Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })
    }
}
