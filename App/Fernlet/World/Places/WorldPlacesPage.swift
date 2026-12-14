import FernletDomainModel
import FernletFoundation
import FernletLock
import FernletUI
import SwiftUI
import WorldMapStore

/// Private's fourth tab, Places: "Where you've been" (design `b2-where-been`, approved 2026-10-23; World
/// build step 5c, owner's option A), drawn as a book since 2026-12-02 (the Private books, owner's pick 4A).
/// Sealed like the journal: read only here, under the Private tab's hub key, after the captures waiting on
/// the device are folded in.
///
/// - **A page per kept day** (`kept 30 days`), the oldest first; the book opens on the newest
///   (``PlacesBookModel``). A day's page (``PlacesBookDayPage``) has its name, "Out and about", a small sketch
///   of the day drawn by Fernlet alone (the day's saved lines and the places' points on plain ground, never
///   Apple's map: Apple must not receive a past day's area), its stops in time order (an everyday place, or a
///   walk or run with its length) and, on the newest day, the note on what is collected. "Delete this day"
///   at its foot asks first; a day's delete also deletes its walks' and runs' saved lines (the workouts stay
///   in Move).
/// - **Places you return to**, the last page (``PlacesBookReturnedPage``): a visit count each, never dates.
///   Tap one to rename it; one with Apple's reference also opens in Apple Maps (form answer 53: its button in
///   the rename alert, the row's long-press menu and its VoiceOver action), which fetches and shows the name
///   and address; nothing is kept. "Delete all of it" at its foot asks first.
/// - **One place, or one stop** (W-14, `ref-del-*`): Delete this place, from the rename alert, the long-press
///   menu or VoiceOver, takes the place and every stop there; a tap on a stop on any day's page deletes that
///   stop alone, by a day's delete's count rule. Each behind a confirmation; homes and hotels stay.
/// - **The bar under the book**: ‹ and › turn a page (a swipe does too) and the middle, the page's name,
///   opens the contents (``PlacesBookContents``). With nothing kept the book has two pages and no contents.
///
/// **Names** (World build round 5, the MapKit terms): a place keeps only Apple's reference to it, so its
/// name and kind are asked for again by that reference while this page is open (`names`, in memory only).
/// A place the person renamed shows their name; offline, or with no reference, a place shows as "A place
/// you return to" until it is renamed.
///
/// A decoy, which never has the hub key, shows the book empty and deletes nothing real. When Private locks,
/// the log and the names are dropped, the contents close and the book is back at its opening page.
struct WorldPlacesPage: View {
    var store: FernletStore
    @Environment(\.duoLayout) private var duo
    @State private var log: PlaceLog?
    /// The names Apple Maps gave again for this look, by place id (in memory only).
    @State private var names: [UUID: WorldPlaceName] = [:]
    /// The page the book is open at (``PlacesBookModel``'s numbers).
    @State private var page = 0
    /// Counts the times the book was set down at a page with no turn (a reload, a delete): the book's identity.
    @State private var seat = 0
    /// Whether the contents are up.
    @State private var showsContents = false
    @State private var renaming: PlaceRecord?
    @State private var newName = ""
    @State private var confirmsDeleteAll = false
    /// The day whose delete confirmation is up.
    @State private var deletingDay: Date?
    /// The Remember this place sheet, opened from a place to make it a home or a hotel (round 6).
    @State private var homeSheet: WorldPlaceSheetMode?
    /// Open in Apple Maps found nothing (offline, or the place is gone): its alert is up.
    @State private var mapsFailed = false
    /// The place whose delete confirmation is up (W-14, `ref-del-confirm`).
    @State private var deletingPlace: PlaceRecord?
    @Environment(FernletLockService.self) private var lockService
    /// Where the hub remembers this book open while Private is open (``PrivateBookMemory``).
    @Environment(PrivateBookMemory.self) private var bookMemory: PrivateBookMemory?

    var body: some View {
        let book = PlacesBookModel(log: log, placeCount: returnedPlaces.count)
        stage(book)
            // Read again whenever the lock changes: the page is built under the Private tab's gate, before
            // the hub key exists, so the first read finds nothing until the person unlocks. A lock change
            // also closes the contents and a day's delete question and sets the book down at its opening page
            // (coming back to this tab while Private is open, at the page the hub remembers).
            .task(id: lockService.state) { reload(reopens: true) }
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
            .fernletPrompt(Text(WorldPlacesCopy.deleteDayTitle), isPresented: isDeletingDay, presenting: deletingDay,
                           tone: .serious) { day in
                FernletPromptButton("Delete", role: .destructive) { deleteDay(day) }
                FernletPromptButton("Cancel", role: .cancel)
            } message: { _ in
                Text(WorldPlacesCopy.deleteDayNote)
            }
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

    /// The book with its bar, and the contents over it while they are up.
    private func stage(_ book: PlacesBookModel) -> some View {
        // The open iPhone Duo shows this page on the left and the next one on the right, so neither is ever blank: the book
        // always ends with the places returned to.
        let shown = duo.foldX == nil ? page : min(page + 1, book.returnedPage)
        return PrivateBook(cover: .places, page: shown, onSwipe: { turn($0 == .next ? 1 : -1, in: book) },
                           leadingPage: { number in AnyView(content(number - 1, in: book)) }) {
            bar(book)
        } content: { number in
            content(number, in: book)
        }
        // A fresh book whenever it is set down at another page with no turn (a reload, a delete).
        .id(seat)
        .overlay {
            if showsContents {
                PlacesBookContents(book: book, current: page, onPick: { go(to: $0, in: book) }, onClose: { showsContents = false })
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("private.places")
    }

    /// Page `number`'s content. During a turn it is asked for the page just left too, which still draws: a
    /// number past the days is the last page (``PlacesBookModel/page(at:)``).
    @ViewBuilder
    private func content(_ number: Int, in book: PlacesBookModel) -> some View {
        switch book.page(at: number) {
        case .day(let day):
            let kept = log ?? .empty
            PlacesBookDayPage(day: day, stops: kept.stops(on: day), places: kept.places, names: names, store: store,
                              showsNote: number == book.openingPage, homes: store.worldHomes,
                              outAndAbout: kept.outAndAbout(on: day), onDeleteStop: deleteStop,
                              onDeleteDay: { deletingDay = day })
        case .nothingYet:
            PlacesBookEmptyPage()
        case .returnedTo:
            // A tap renames a place; its menu and actions open it in Maps or delete it.
            PlacesBookReturnedPage(places: returnedPlaces, names: names, onOpenInMaps: openInMaps,
                                   onDelete: { deletingPlace = $0 }, onRename: startRenaming,
                                   onDeleteAll: { confirmsDeleteAll = true })
        }
    }

    /// The bar under the book: ‹, the page's name, ›. With days kept the name opens the contents; with nothing
    /// kept it reads "1 of 2 · Where you've been" and opens nothing.
    private func bar(_ book: PlacesBookModel) -> some View {
        let name = PlacesBookPageName(page: book.page(at: page)).string
        let isEmpty = book.days.isEmpty
        let contents = PrivateBookBarMenu(label: Text(PassportBookCopy.contentsButton(page + 1, of: book.pageCount, named: name)),
                                          inputLabels: [LocalizedStringResource("\(name)"), PassportBookCopy.contents],
                                          action: { showsContents.toggle() })
        return PrivateBookBar(title: Text(verbatim: isEmpty ? "\(page + 1)" : name),
                              detail: isEmpty ? Text(PassportBookCopy.of(book.pageCount)) : nil,
                              tail: isEmpty ? Text(verbatim: "· \(name)") : nil,
                              previousLabel: PassportBookCopy.previousPage,
                              onPrevious: page > 0 ? { turn(-1, in: book) } : nil,
                              nextLabel: PassportBookCopy.nextPage,
                              onNext: page < book.returnedPage - (duo.foldX == nil ? 0 : 1) ? { turn(1, in: book) } : nil,
                              menu: isEmpty ? nil : contents)
    }
}

extension WorldPlacesPage {
    /// Places you return to, most visited first. Homes and hotels are not among them (round 6,
    /// `ref-home-where`).
    private var returnedPlaces: [PlaceRecord] {
        (log?.returnedTo ?? []).filter { !store.worldHomes.isHomeOrHotel($0.point) }
    }

    /// Whether the rename alert is up.
    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    /// Whether a day's delete confirmation is up.
    private var isDeletingDay: Binding<Bool> {
        Binding(get: { deletingDay != nil }, set: { if !$0 { deletingDay = nil } })
    }

    /// Turns one page on (1) or back (-1), when there is one.
    private func turn(_ step: Int, in book: PlacesBookModel) {
        go(to: page + step, in: book)
    }

    /// Turns to page `number`, held inside the book, and closes the contents. VoiceOver hears the page's
    /// number and name (a day's name or the last page's, never a place).
    private func go(to number: Int, in book: PlacesBookModel) {
        showsContents = false
        let target = book.clamped(number)
        guard target != page else { return }
        page = target
        remember(target, in: book)
        let name = PlacesBookPageName(page: book.page(at: target)).string
        // The page's name can be a date or a place's words: escaped for the reader's Markdown parse.
        let words = PassportBookCopy.turned(target + 1, of: book.pageCount, named: AddressedCopy.argument(name))
        FernletAnnouncer.system.announce(.status, resolved: AddressedCopy.plain(words))
    }

    /// Shows `next` and sets the book down where the reader should be, with no turn: on the page they were on
    /// when it is still there, else on a neighbour (``PlacesBookModel/landing(from:)``); with `reopens`, on
    /// the opening page with the contents and a day's delete question closed, or, while Private is open, on
    /// the page the hub remembers for this book (``PlacesBookModel/reopening(at:)``).
    private func show(_ next: PlaceLog?, reopens: Bool = false) {
        let before = PlacesBookModel(log: log, placeCount: 0).page(at: page)
        let book = PlacesBookModel(log: next, placeCount: 0)
        log = next
        if reopens {
            showsContents = false
            deletingDay = nil
        }
        // Nothing is remembered across a lock: the hub forgets, and a closed Private opens at the opening page.
        let remembered = lockService.isUnlocked(for: .privateHub) ? bookMemory?.placesPage : nil
        let landing = reopens ? book.reopening(at: remembered) : book.landing(from: before)
        remember(landing, in: book)
        guard landing != page else { return }
        page = landing
        seat &+= 1
    }

    /// Notes page `number` in the hub's memory. The opening page is noted as nothing, so the book still
    /// opens on the newest day after a newer one is kept.
    private func remember(_ number: Int, in book: PlacesBookModel) {
        bookMemory?.placesPage = book.remembered(number)
    }

    /// Reads the log afresh, folding in what waits on the device (nothing while Private is closed or in a
    /// decoy, and then no names are held either).
    private func reload(reopens: Bool = false) {
        let next = store.worldPlaceLog()
        if next == nil { names = [:] }
        // The homes and hotel name the timeline's leaves and returns (round 6).
        store.reloadWorldHomes()
        show(next, reopens: reopens)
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

    /// Opens the rename alert for `place`, with the name its row shows.
    private func startRenaming(_ place: PlaceRecord) {
        newName = place.label ?? names[place.id]?.name ?? ""
        renaming = place
    }

    /// Saves the new name of `place`.
    private func rename(_ place: PlaceRecord) {
        if let next = store.renameWorldPlace(place.id, to: newName) { show(next) }
        renaming = nil
    }

    /// Deletes `place` and every stop there, after its confirmation (`ref-del-confirm`).
    private func deletePlace(_ place: PlaceRecord) {
        finishDelete(store.deleteWorldPlace(place.id))
    }

    /// Deletes one stop, after its dialog (`ref-del-stop`). When it was its day's last, the day's page goes
    /// with it and the book is on a neighbour.
    private func deleteStop(_ stop: PlaceStop) {
        finishDelete(store.deleteWorldPlaceStop(stop.id))
    }

    /// Shows the log after a delete, with the done cue, or reads it again with the failed cue when the
    /// delete couldn't be done (as Delete all of it does).
    private func finishDelete(_ next: PlaceLog?) {
        FernletFeedback.system.play(next == nil ? .failed : .done)
        if let next { show(next) } else { reload() }
    }

    /// Deletes `day`, after its confirmation: its stops and its walks' and runs' saved lines. The book is
    /// then on the next newer day, else the next older, else "Nothing here yet".
    private func deleteDay(_ day: Date) {
        if store.deleteWorldPlaceDay(day) { FernletFeedback.system.play(.done) }
        reload()
    }

    /// Delete all of it, after its confirmation.
    private func deleteAll() {
        FernletFeedback.system.play(store.deleteAllWorldPlaces() ? .done : .failed)
        names = [:]
        reload()
    }
}
