//
//  WorkoutRouteSheet.swift
//  Fernlet
//
//  The route of one workout (watch plan step 6, D and E), opened from "Route" on its row in Move: a still of Apple's map
//  with the line drawn over it on the iPhone, the distance and climb, one written line that says the same for someone who
//  can't see the picture, Expand map, and Delete route. Only a rectangle goes to Apple, never the line, and only while
//  this is open (`Docs/No-Tracking-Wall.md` §4a).
//

import FernletLook
import SwiftUI
import UIKit
import FernletDomainModel
import FernletFoundation
import FernletUI
import WorldMapStore

// MARK: - What there is to show

/// What the sheet makes of a workout's saved line.
nonisolated enum WorkoutRouteLine: Equatable, Sendable {
    /// Not read yet.
    case loading
    /// A line a map can show.
    case drawn([RoutePoint])
    /// Read, but with no map to put it on (it crosses the antimeridian, or is a single point): the numbers alone.
    case undrawable
    /// The saved line can't be opened.
    case unreadable

    /// The case for what the store read for a workout that has a line.
    static func read(_ points: [RoutePoint]?) -> WorkoutRouteLine {
        guard let points else { return .unreadable }
        guard points.count >= 2, RouteFrame.viewport(around: points, aspect: 1) != nil else { return .undrawable }
        return .drawn(points)
    }
}

/// One picture asked of Apple's map: the ground, the size and the appearance. It holds nothing else, so nothing else can
/// be sent.
nonisolated struct WorkoutRoutePictureRequest: Equatable, Sendable {
    /// The strip along the bottom the line stays out of, for Apple's "Maps" logo (MapKit terms).
    static let creditBand: CGFloat = 24

    let viewport: MapViewport
    let size: CGSize
    let dark: Bool

    /// The request that shows all of `points` at `size`; nil before the view has a size, or for a line no map can show.
    static func make(for points: [RoutePoint], size: CGSize, dark: Bool) -> WorkoutRoutePictureRequest? {
        guard size.width >= 1, size.height > 2 * creditBand else { return nil }
        let lineHeight = size.height - creditBand
        guard var viewport = RouteFrame.viewport(around: points, aspect: Double(size.width / lineHeight)) else { return nil }
        // The line is framed in the part above the band; the band is more ground to the south.
        viewport.height *= Double(size.height / lineHeight)
        return WorkoutRoutePictureRequest(viewport: viewport, size: size, dark: dark)
    }
}

// MARK: - The sheet

/// "Route" on a workout's row. It closes itself once the route is deleted; the workout keeps its distance and climb.
struct WorkoutRouteSheet: View {
    let workout: Workout
    var store: FernletStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.fernletFramedLook) private var look
    @State private var line: WorkoutRouteLine = .loading
    @State private var isExpanded = false
    @State private var asksToDelete = false

    private var name: Text { Text(verbatim: workout.displayedName) }

    /// The written line, once the route is read and has a shape to tell.
    private var sentence: String? {
        guard case .drawn(let points) = line else { return nil }
        return WorkoutRouteWords.sentence(for: RouteShape.describe(points), workout: workout)
    }

    var body: some View {
        FernletFocusedFlow(title: name, onClose: { dismiss() }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    when
                    if case .drawn(let points) = line { WorkoutRouteMap(points: points, fills: false) }
                    numbers
                    note
                    actions
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
            }
        }
        // Read once, here: the list never opens a line.
        .onAppear {
            if line == .loading { line = .read(store.worldRoute(for: workout.id)) }
        }
        .fullScreenCover(isPresented: $isExpanded) { expanded }
        .fernletPrompt(Text(WorkoutRouteWords.deleteTitle), isPresented: $asksToDelete, tone: .ask) {
            FernletPromptButton(Text(WorkoutRouteWords.keep), role: .cancel)
            FernletPromptButton(Text(WorkoutRouteWords.delete), role: .destructive,
                                identifier: "workout.route.delete.confirm") { deleteRoute() }
        } message: {
            Text(WorkoutRouteWords.deleteMessage)
        }
    }

    /// "Tuesday · 29 min".
    private var when: some View {
        let day = WorkoutRouteWords.day(of: workout.completedAt)
        return Group {
            if let minutes = workout.duration { Text("\(day) · \(minutes) min") } else { Text(verbatim: day) }
        }
        .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.body)
        .foregroundStyle(look?.dim ?? Color.slate)
        .fernletWrappingText()
    }

    /// "2.4 mi", then "up 84 ft · down 80 ft" beside it or under it.
    private var numbers: some View {
        PassportFlowLayout(spacing: 10, lineSpacing: 2) {
            if let metres = OutdoorWords.metres(of: workout) {
                Text(verbatim: OutdoorWords.distance(metres: metres))
                    .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
            }
            if let climb = OutdoorWords.climb(up: workout.elevationGainMeters, down: workout.elevationLossMeters) {
                Text(verbatim: climb)
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
                    .padding(.top, 5)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.route.numbers")
    }

    /// The written line, or that the route can't be read.
    @ViewBuilder private var note: some View {
        if line == .unreadable {
            WorkoutRouteNote(text: Text(WorkoutRouteWords.unreadable))
                .accessibilityIdentifier("workout.route.unreadable")
        } else if let sentence {
            WorkoutRouteNote(text: Text(verbatim: sentence))
                .accessibilityIdentifier("workout.route.sentence")
        }
    }

    /// Expand map and Delete route, one under the other where they don't fit a line.
    private var actions: some View {
        PassportFlowLayout(spacing: 18, lineSpacing: 4) {
            if case .drawn = line {
                Button { isExpanded = true } label: { Text(WorkoutRouteWords.expand) }
                    .foregroundStyle(look?.link ?? Color.moss)
                    .fernletTapTarget()
                    .accessibilityIdentifier("workout.route.expand")
            }
            Button(role: .destructive) { asksToDelete = true } label: { Text(WorkoutRouteWords.delete) }
                .foregroundStyle(Color.terracottaInk)
                .fernletTapTarget()
                .accessibilityIdentifier("workout.route.delete")
        }
        .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
        .buttonStyle(.plain)
    }

    /// The same map at full height, with the written line under it.
    @ViewBuilder private var expanded: some View {
        if case .drawn(let points) = line {
            FernletFocusedFlow(title: name, onClose: { isExpanded = false }) {
                VStack(alignment: .leading, spacing: 12) {
                    WorkoutRouteMap(points: points, fills: true)
                    if let sentence { WorkoutRouteNote(text: Text(verbatim: sentence)) }
                }
                .padding(.bottom, 12)
            }
        }
    }

    /// Deletes the line and closes; a deletion that didn't go through leaves the sheet as it was.
    private func deleteRoute() {
        let isGone = store.deleteWorkoutRoute(workout.id)
        FernletFeedback.system.play(isGone ? .done : .failed)
        if isGone { dismiss() }
    }
}

/// One quiet line of the route sheet.
private struct WorkoutRouteNote: View {
    let text: Text
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        text
            .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.body)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
    }
}

// MARK: - The map

/// The route over a still of Apple's muted map: the picture is asked for while this is on screen, and the line and its two
/// ends are drawn here, on the iPhone. Until the picture comes, and without a signal, the line stands on plain paper.
///
/// Hidden from VoiceOver: the sheet's written line says what it shows.
private struct WorkoutRouteMap: View {
    let points: [RoutePoint]
    /// Whether it takes all the height there is (Expand map) rather than a card's.
    let fills: Bool

    @Environment(\.fernletFramedLook) private var look
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var size: CGSize = .zero
    /// The last answer, with the request it is for: an answer for another size or appearance is never drawn.
    @State private var answer: Answer?

    /// What came back for one request; no picture when there was no signal.
    private struct Answer {
        let request: WorkoutRoutePictureRequest
        let picture: UIImage?
    }

    private var request: WorkoutRoutePictureRequest? {
        .make(for: points, size: size, dark: colorScheme == .dark)
    }

    var body: some View {
        let request = request
        let current = answer.flatMap { $0.request == request ? $0 : nil }
        VStack(alignment: .leading, spacing: 8) {
            card(request, picture: current?.picture)
            if let current, current.picture == nil {
                WorkoutRouteNote(text: Text(WorkoutRouteWords.noMap))
                    .accessibilityIdentifier("workout.route.noMap")
            }
        }
        .task(id: request) { await load(request) }
    }

    /// The framed picture, or paper, with the line on it.
    private func card(_ request: WorkoutRoutePictureRequest?, picture: UIImage?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack {
            look?.paper ?? Color.cream
            if let picture {
                Image(uiImage: picture).resizable().accessibilityIgnoresInvertColors()
            }
            if let request {
                WorkoutRouteDrawing(points: points, viewport: request.viewport, dark: request.dark)
            }
        }
        .modifier(WorkoutRouteMapSize(fills: fills))
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .clipShape(shape)
        .overlay(shape.strokeBorder(look?.ink ?? Color.bark.opacity(0.3), lineWidth: look == nil ? 1 : FernletFramedLook.frameWidth))
        .accessibilityHidden(true)
    }

    /// Asks Apple's map for the rectangle, the one thing about a route that leaves the iPhone.
    private func load(_ request: WorkoutRoutePictureRequest?) async {
        guard let request else { return }
        let picture = await AppleMapSnapshot.image(of: request.viewport, size: request.size, scale: displayScale, dark: request.dark)
        guard !Task.isCancelled else { return }
        answer = Answer(request: request, picture: picture)
    }
}

/// A card's shape (the approved drawing's 240 by 150), or all the room there is.
private struct WorkoutRouteMapSize: ViewModifier {
    let fills: Bool

    func body(content: Content) -> some View {
        if fills {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            content.aspectRatio(1.6, contentMode: .fit)
        }
    }
}

/// The line, its start in green and its finish in red.
struct WorkoutRouteDrawing: View {
    let points: [RoutePoint]
    let viewport: MapViewport
    let dark: Bool
    /// The two ends differ by more than their color when the person asks for that: the finish is a square.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differsWithoutColor

    var body: some View {
        Canvas { context, size in
            let places = points.map { viewport.screenPoint(for: $0.point, in: size) }
            guard let start = places.first, let finish = places.last else { return }
            var path = Path()
            path.addLines(places)
            let style = { (width: CGFloat) in StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round) }
            context.stroke(path, with: .color(dark ? Color.black.opacity(0.5) : WorldPalette.gameCream.opacity(0.9)), style: style(7))
            context.stroke(path, with: .color(dark ? WorldPalette.nightTrail : WorldPalette.trail), style: style(4))
            let radius = Self.startRadius(start: start, finish: finish)
            mark(Path(ellipseIn: Self.box(round: start, radius: radius)), color: Self.startColor, in: &context)
            let box = Self.box(round: finish, radius: Self.markRadius)
            mark(differsWithoutColor ? Path(box) : Path(ellipseIn: box), color: Self.finishColor, in: &context)
        }
        .allowsHitTesting(false)
    }

    /// The two ends' colors, as drawn on the approved page; each stands in a white ring.
    static let startColor = Color(red: 0.298, green: 0.478, blue: 0.251)
    static let finishColor = Color(red: 0.706, green: 0.271, blue: 0.173)
    static let markRadius: CGFloat = 6

    /// The start's radius: wider where the route comes back onto it, so the finish drawn over it doesn't hide it.
    static func startRadius(start: CGPoint, finish: CGPoint) -> CGFloat {
        hypot(start.x - finish.x, start.y - finish.y) < markRadius * 2 ? markRadius * 2 : markRadius
    }

    private static func box(round center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private func mark(_ shape: Path, color: Color, in context: inout GraphicsContext) {
        context.fill(shape, with: .color(color))
        context.stroke(shape, with: .color(.white), lineWidth: 2)
    }
}

// MARK: - Words

/// The route sheet's words.
nonisolated enum WorkoutRouteWords {
    static let route = LocalizedStringResource("workoutRoute.button", defaultValue: "Route",
                                               comment: "Button on a logged workout in Move, beside Share and Edit: opens the map of where it went")
    static let expand = LocalizedStringResource("workoutRoute.expand", defaultValue: "Expand map",
                                                comment: "Workout route sheet: shows the map at full height")
    static let delete = LocalizedStringResource("workoutRoute.delete", defaultValue: "Delete route",
                                                comment: "Workout route sheet: deletes the saved line, after a question; the workout stays")
    static let deleteTitle = LocalizedStringResource("workoutRoute.delete.title", defaultValue: "Delete this route?",
                                                     comment: "Title of the question before deleting a workout's route")
    static let deleteMessage = LocalizedStringResource("workoutRoute.delete.message",
                                                       defaultValue: "Your workout keeps its distance and climb. This can't be undone.",
                                                       comment: "The question before deleting a workout's route: what stays")
    static let keep = LocalizedStringResource("workoutRoute.delete.keep", defaultValue: "Keep it",
                                              comment: "Cancel button of the delete-route question: keeps the route")
    static let noMap = LocalizedStringResource("workoutRoute.noMap", defaultValue: "The map can't load right now. Your route is still saved.",
                                               comment: "Workout route sheet, under the route drawn on plain paper, when Apple's map didn't load")
    static let unreadable = LocalizedStringResource("workoutRoute.unreadable",
                                                    defaultValue: "This route can't be read. Your workout is still saved.",
                                                    comment: "Workout route sheet, when the saved line can't be opened")

    /// "Tuesday" for the last seven days, "Dec 2" before them, when a weekday alone would name the wrong week.
    static func day(of date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 7
        // It starts its line: Spanish writes "domingo", and "Domingo" there.
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone,
                                     capitalizationContext: .beginningOfSentence)
        return date.formatted((0..<7).contains(days) ? style.weekday(.wide) : style.day().month(.abbreviated))
    }

    /// The written line for `shape`, with the workout's own distance, so it never says another number than the one drawn
    /// beside it; nil without a shape or a distance.
    static func sentence(for shape: RouteShape?, workout: Workout, imperial: Bool? = nil, locale: Locale = .current) -> String? {
        guard let shape, let metres = OutdoorWords.metres(of: workout) else { return nil }
        let imperial = imperial ?? WorkoutMeasurementEntry.usesImperial
        let length = span(metres: metres, imperial: imperial, locale: locale)
        switch shape.form {
        case .loop:
            return withArticle(loop(shape.firstHeading, span: length))
        case .oneWay(let endDistance):
            let apart = away(metres: endDistance, imperial: imperial, locale: locale)
            return withArticle(oneWay(shape.firstHeading, span: length, away: apart))
        }
    }

    /// "2.4-mile", before "loop" or "route".
    static func span(metres: Double, imperial: Bool, locale: Locale) -> String {
        let value = OutdoorWords.shown(metres: metres, imperial: imperial)
        let number = value.formatted(OutdoorWords.number(value).locale(locale))
        return imperial
            ? String(localized: "workoutRoute.span.miles", defaultValue: "\(number)-mile",
                     comment: "Workout route sheet: how long the route is, inside 'A 2.4-mile loop that ends where it started'. The argument is the number.")
            : String(localized: "workoutRoute.span.kilometers", defaultValue: "\(number)-kilometer",
                     comment: "Workout route sheet: how long the route is, inside 'A 3.9-kilometer loop that ends where it started'. The argument is the number.")
    }

    /// "0.8 miles", before "from where it started". The number always has a decimal, so the noun is never singular.
    static func away(metres: Double, imperial: Bool, locale: Locale) -> String {
        let value = OutdoorWords.shown(metres: metres, imperial: imperial)
        let number = value.formatted(OutdoorWords.number(value).locale(locale))
        return imperial
            ? String(localized: "workoutRoute.away.miles", defaultValue: "\(number) miles",
                     comment: "Workout route sheet: how far the end is from the start, inside 'a route that ends 0.8 miles from where it started'. The argument is a number with a decimal, such as 0.8 or 1.0.")
            : String(localized: "workoutRoute.away.kilometers", defaultValue: "\(number) kilometers",
                     comment: "Workout route sheet: how far the end is from the start, inside 'a route that ends 1.3 kilometers from where it started'. The argument is a number with a decimal, such as 0.8 or 1.0.")
    }

    /// English's "An" before a number that starts with a vowel sound ("An 8.2-mile loop"). No other language's sentence
    /// starts with "A " and a number, so nothing else changes.
    static func withArticle(_ sentence: String) -> String {
        guard sentence.hasPrefix("A ") else { return sentence }
        let rest = sentence.dropFirst(2)
        let whole = rest.prefix { $0.isNumber }
        return whole.hasPrefix("8") || whole == "11" || whole == "18" ? "An \(rest)" : sentence
    }

    /// A route back to its start: one whole sentence per heading, so each language orders its own.
    private static func loop(_ heading: CompassPoint?, span: String) -> String {
        switch heading {
        case .n:
            String(localized: "workoutRoute.loop.n", defaultValue: "A \(span) loop that ends where it started, heading north first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .ne:
            String(localized: "workoutRoute.loop.ne", defaultValue: "A \(span) loop that ends where it started, heading north-east first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .e:
            String(localized: "workoutRoute.loop.e", defaultValue: "A \(span) loop that ends where it started, heading east first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .se:
            String(localized: "workoutRoute.loop.se", defaultValue: "A \(span) loop that ends where it started, heading south-east first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .s:
            String(localized: "workoutRoute.loop.s", defaultValue: "A \(span) loop that ends where it started, heading south first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .sw:
            String(localized: "workoutRoute.loop.sw", defaultValue: "A \(span) loop that ends where it started, heading south-west first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .w:
            String(localized: "workoutRoute.loop.w", defaultValue: "A \(span) loop that ends where it started, heading west first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case .nw:
            String(localized: "workoutRoute.loop.nw", defaultValue: "A \(span) loop that ends where it started, heading north-west first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        case nil:
            String(localized: "workoutRoute.loop.noHeading", defaultValue: "A \(span) loop that ends where it started.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The argument is a distance, as in '2.4-mile'.")
        }
    }

    /// A route that ends somewhere else: one whole sentence per heading.
    private static func oneWay(_ heading: CompassPoint?, span: String, away: String) -> String {
        switch heading {
        case .n:
            String(localized: "workoutRoute.oneWay.n", defaultValue: "A \(span) route that ends \(away) from where it started, heading north first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .ne:
            String(localized: "workoutRoute.oneWay.ne", defaultValue: "A \(span) route that ends \(away) from where it started, heading north-east first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .e:
            String(localized: "workoutRoute.oneWay.e", defaultValue: "A \(span) route that ends \(away) from where it started, heading east first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .se:
            String(localized: "workoutRoute.oneWay.se", defaultValue: "A \(span) route that ends \(away) from where it started, heading south-east first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .s:
            String(localized: "workoutRoute.oneWay.s", defaultValue: "A \(span) route that ends \(away) from where it started, heading south first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .sw:
            String(localized: "workoutRoute.oneWay.sw", defaultValue: "A \(span) route that ends \(away) from where it started, heading south-west first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .w:
            String(localized: "workoutRoute.oneWay.w", defaultValue: "A \(span) route that ends \(away) from where it started, heading west first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case .nw:
            String(localized: "workoutRoute.oneWay.nw", defaultValue: "A \(span) route that ends \(away) from where it started, heading north-west first.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        case nil:
            String(localized: "workoutRoute.oneWay.noHeading", defaultValue: "A \(span) route that ends \(away) from where it started.",
                   comment: "Workout route sheet: describes the route's line, also for VoiceOver. The arguments are distances, as in '2.4-mile' and '0.8 miles'.")
        }
    }
}
