import FernletDomainModel
import FernletUI
import SwiftUI
import WorldMapStore

/// Where the book is in its opening and closing (World-Passport-Spec §1): how far it has risen from Sprout (0 at
/// Sprout, 1 in place), the cover's swing (0 closed, -180 open and lying to the left of the spine), the turned
/// pages' strength on the open cover, the veil's and the bar's strength, and the whole screen's fade (Reduce Motion
/// fades instead of rising and swinging).
nonisolated struct PassportBookMotion: Equatable, Sendable {
    var lift: Double = 0
    var cover: Double = 0
    var turnedPages: Double = 0
    var veil: Double = 0
    var chrome: Double = 0
    var fade: Double = 1

    /// The book open and still.
    static let open = PassportBookMotion(lift: 1, cover: -180, turnedPages: 1, veil: 1, chrome: 1, fade: 1)
}

/// Moves and scales the book between where Sprout stands (`anchor`, in global coordinates; the screen's centre
/// when nil) and its place: at `lift` 0 it is a small closed book at Sprout, at 1 in place.
struct PassportRiseEffect: ViewModifier {
    let lift: Double
    let anchor: CGPoint?
    let proxy: GeometryProxy

    init(lift: Double, anchor: CGPoint?, in proxy: GeometryProxy) {
        self.lift = lift
        self.anchor = anchor
        self.proxy = proxy
    }

    func body(content: Content) -> some View {
        let frame = proxy.frame(in: .global)
        let target = anchor ?? CGPoint(x: frame.midX, y: frame.midY)
        let away = 1 - lift
        content
            .scaleEffect(0.18 + 0.82 * lift)
            .offset(x: (target.x - frame.midX) * away, y: (target.y - frame.midY) * away)
    }
}

extension PassportBookScreen {
    // MARK: Opening and closing

    /// The first moment: the page this open starts on, then the rise and the cover's swing open to lie at the left
    /// of the spine, the turned pages settling on it (or the fade).
    func start(_ book: PassportBookModel) {
        landing = presenter.landing
        page = presenter.startPage(in: book)
        detail = presenter.demo?.detail
        flightsYear = presenter.demo?.flightsYear
        showsContents = presenter.demo?.opensContents ?? false
        if let found = presenter.demo?.importFound { importFlow.found = found }
        if presenter.demo?.opensWorld == true { showsWorld = true }
        if reduceMotion {
            motion = PassportBookMotion.open
            motion.fade = 0
            withAnimation(.easeInOut(duration: 0.2)) { motion.fade = 1 } completion: { pageFocused = true }
            return
        }
        withAnimation(.easeOut(duration: 0.25)) {
            motion.lift = 1
            motion.veil = 1
        } completion: {
            withAnimation(.easeInOut(duration: 0.3)) {
                motion.cover = -180
                motion.chrome = 1
            } completion: {
                withAnimation(.easeOut(duration: 0.12)) { motion.turnedPages = 1 }
                pageFocused = true
            }
        }
    }

    /// The closing: the turned pages lift off the open cover, the cover swings shut over the page round the spine,
    /// and the book sinks back to Sprout (or it fades), then it goes.
    func finish() {
        showsContents = false
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.2)) { motion.fade = 0 } completion: { presenter.dismiss() }
            return
        }
        withAnimation(.easeIn(duration: 0.08)) { motion.turnedPages = 0 }
        withAnimation(.easeInOut(duration: 0.3)) {
            motion.cover = 0
            motion.chrome = 0
        } completion: {
            withAnimation(.easeIn(duration: 0.25)) {
                motion.lift = 0
                motion.veil = 0
            } completion: { presenter.dismiss() }
        }
    }

    // MARK: Turning

    /// One page on (`by` 1) or back (-1); in an A to Z view, the next or previous continent; in a year's log, the
    /// next (older) or previous (newer) year.
    func step(_ by: Int, in book: PassportBookModel) {
        if flightsYear != nil {
            stepYear(by)
            return
        }
        if roadTripsYear != nil {
            stepRoadTripYear(by)
            return
        }
        if let detail {
            guard case .continent(let continent) = detail,
                  let position = AtlasContinentOrder.position(of: continent) else { return }
            let next = position + by
            guard AtlasContinentOrder.order.indices.contains(next) else { return }
            stepDetail(.continent(AtlasContinentOrder.order[next]))
            return
        }
        go(to: page + by, in: book)
    }

    /// Turns to page `number`: the leaf swings away in one smooth motion (``PassportTurn/duration``) with a light
    /// haptic, or a 0.15 s cross-fade with Reduce Motion. A turn asked for during another lands that one at once
    /// and swings on from the page it was uncovering, so a quick run of swipes keeps up. VoiceOver hears the new page.
    func go(to number: Int, in book: PassportBookModel) {
        let target = book.clamped(number)
        guard target != page else { return }
        detail = nil
        flightsYear = nil
        roadTripsYear = nil
        yearToRefocus = nil
        pageOnTop = true
        FernletFeedback.system.play(.tick)
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.15)) { page = target }
            announce(book)
            return
        }
        turn = PassportTurn(from: page, to: target, id: (turn?.id ?? 0) &+ 1)
        page = target
        announce(book)
    }

    /// Ends the turn `id` once its leaf has swung away (a newer turn that replaced it carries on).
    func finishTurn(_ id: Int) {
        guard turn?.id == id else { return }
        turn = nil
    }

    /// "Page 3 of 6, Stamps, 14 August to 21 September".
    private func announce(_ book: PassportBookModel) {
        let name = AddressedCopy.plain(PassportBookCopy.name(of: book.page(at: page)))
        let words: LocalizedStringResource
        if case .stamps(let index) = book.page(at: page), let dates = book.dates(onStampPage: index) {
            words = PassportBookCopy.turned(page, of: book.pageCount, named: AddressedCopy.argument(name),
                                            from: AddressedCopy.argument(PassportBookDates.dayMonth(dates.first)),
                                            to: AddressedCopy.argument(PassportBookDates.dayMonth(dates.last)))
        } else {
            words = PassportBookCopy.turned(page, of: book.pageCount, named: AddressedCopy.argument(name))
        }
        FernletAnnouncer.system.announce(.status, resolved: AddressedCopy.plain(words))
    }

    /// A name tapped in the index or the A to Z view: turn to its page and wiggle its stamp.
    func turnFromIndex(to number: Int, kind: PassportStampEntry.Kind, token: String, in book: PassportBookModel) {
        wiggle = PassportWiggle(kind: kind, token: token, count: (wiggle?.count ?? 0) + 1)
        go(to: number, in: book)
    }

    /// Opens an A to Z view inside the book, steps to another, or (nil) goes back to the index.
    func stepDetail(_ next: PassportIndexDetail?) {
        FernletFeedback.system.play(.tick)
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.15)) { detail = next }
        } else {
            detail = next
        }
    }

    // MARK: A year's log

    /// Opens `year`'s log on the Flights page; VoiceOver goes to its header.
    func openYear(_ year: Int) {
        yearTakesFocus = true
        yearToRefocus = nil
        showYear(year)
    }

    /// Closes the open log, back to the Flights page; VoiceOver goes back to the year's row.
    func closeYear() {
        yearToRefocus = flightsYear
        showYear(nil)
    }

    /// Steps to the year `by` places along the list (1 older, -1 newer) and reads it out, VoiceOver staying where it is.
    func stepYear(_ by: Int) {
        guard let flightsYear, let flights = flightsModel, let position = flights.position(ofYear: flightsYear),
              flights.years.indices.contains(position + by) else { return }
        let log = flights.years[position + by]
        yearTakesFocus = false
        showYear(log.year)
        FernletAnnouncer.system.announce(.status, resolved: PassportFlightsCopy.yearSpoken(log))
    }

    /// Shows `year`'s log, or the Flights page itself for nil.
    private func showYear(_ year: Int?) {
        FernletFeedback.system.play(.tick)
        pageOnTop = true
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.15)) { flightsYear = year }
        } else {
            flightsYear = year
        }
    }

    /// Sideways turns the page (or steps the continent or the year); down, from the top of the page, closes the book.
    func swipe(_ book: PassportBookModel) -> some Gesture {
        DragGesture(minimumDistance: 24).onEnded { value in
            let across = value.translation.width, down = value.translation.height
            if abs(across) > 60, abs(across) > abs(down) {
                step(across < 0 ? 1 : -1, in: book)
            } else if down > 120, down > abs(across) * 1.5, pageOnTop {
                requestClose()
            }
        }
    }
}

/// The seven continents in the passport's order, for stepping between their A to Z views.
nonisolated enum AtlasContinentOrder {
    static let order = AtlasContinent.passportOrder

    /// `continent`'s place in ``order``.
    static func position(of continent: AtlasContinent) -> Int? {
        order.firstIndex(of: continent)
    }
}
