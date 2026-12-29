import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// What the Log panel's Care tile says under its name.
nonisolated enum CareTileWording: Equatable, Sendable {
    /// Nothing stamped today: "none yet".
    case noneYet
    /// The narrow tile: the number of tasks stamped, alone.
    case count(Int)
    /// "N stamped".
    case stamped(Int)
}

/// One group of the pin board: its heading and its notes, in the person's order.
nonisolated struct CarePinBoardGroup: Identifiable, Equatable {
    /// The time of day the notes belong to.
    let group: CareGroup
    /// The group's tasks. Never empty: a group with no tasks is not on the board.
    let tasks: [PersonalCareTask]

    var id: String { group.id }
}

/// The Personal care pin board's rules (owner, 2026-12-02), as pure values a test can read: which
/// groups are on the board, a stamp's tilt, when the whole board is stamped, and the Care tile's words.
///
/// The board shows no count and marks nothing as skipped: a note is stamped or it is not, and a fresh
/// board comes every morning.
nonisolated enum CareBoardRules {
    /// The board's groups, Morning then Anytime then Evening, leaving out a group with no tasks.
    static func groups(of tasks: [PersonalCareTask]) -> [CarePinBoardGroup] {
        PersonalCareTask.groupCases.compactMap { group in
            let own = tasks.filter { $0.careGroup == group }
            guard !own.isEmpty else { return nil }
            return CarePinBoardGroup(group: group, tasks: own)
        }
    }

    /// A stamp's tilt in degrees, −6…+6, the same every time for one task: the sum of the id's Unicode
    /// scalars mod 13, minus 6.
    static func stampTilt(forTaskID id: String) -> Int {
        let remainder = id.unicodeScalars.reduce(0) { ($0 + Int($1.value % 13)) % 13 }
        return remainder - 6
    }

    /// Whether every note on today's board is stamped. A board with no notes is not.
    static func isAllStamped(taskIDs: [String], done: Set<String>) -> Bool {
        guard !taskIDs.isEmpty else { return false }
        return taskIDs.allSatisfy { done.contains($0) }
    }

    /// The Care tile's words for `completed` tasks stamped today. Never "N of M": the tile counts what
    /// was done, not what was left.
    static func tileWording(completed: Int, short: Bool) -> CareTileWording {
        guard completed > 0 else { return .noneYet }
        return short ? .count(completed) : .stamped(completed)
    }
}

/// The Personal care pin board (owner, 2026-12-02): a felt board with one paper note per task, grouped
/// under a strip for Morning, Anytime and Evening. A tap stamps a note with a moss postmark; a second
/// tap lifts the stamp. When every note is stamped a slip at the bottom says so.
///
/// Three columns of notes; one column of rows at the accessibility text sizes. The board holds no
/// state: the sheet hands it the groups and the ids stamped today, and toggles the store on a tap.
struct CarePinBoard: View {
    /// The groups to pin up (``CareBoardRules/groups(of:)``).
    let groups: [CarePinBoardGroup]
    /// The ids of the tasks stamped today.
    let doneIDs: Set<String>
    /// The framed look the board is drawn in.
    let look: FernletFramedLook
    /// What a tap on a note does.
    let onToggle: (PersonalCareTask) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The gap between notes, across and down.
    private static let noteSpacing: CGFloat = 9

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFrameRule.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 14) {
            ForEach(groups) { group in
                section(group)
            }
            if CareBoardRules.isAllStamped(taskIDs: groups.flatMap(\.tasks).map(\.id), done: doneIDs) {
                CareBoardSlip(look: look)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { CareBoardFelt().clipShape(shape) }
        .overlay(shape.strokeBorder(look.ink, lineWidth: FernletFrameRule.frameWidth))
        .background { shape.fill(look.shadow).offset(y: FernletFrameRule.shadowOffset) }
    }

    /// One group: its strip, then its notes in three columns (one at the accessibility text sizes).
    private func section(_ group: CarePinBoardGroup) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            CareBoardStrip(group: group.group, look: look)
            EqualColumnGrid(columns: dynamicTypeSize.isAccessibilitySize ? 1 : 3,
                            horizontalSpacing: Self.noteSpacing, verticalSpacing: Self.noteSpacing) {
                ForEach(group.tasks) { task in
                    CareBoardNote(task: task, group: group.group, isDone: doneIDs.contains(task.id), look: look) {
                        onToggle(task)
                    }
                }
            }
        }
    }
}

/// The board's felt: the felt colour under a faint dot grid every 14 pt (ink at 14 % in light mode,
/// cream at 10 % in dark), drawn as ``FernletDottedPage`` draws a page's. Decoration.
private struct CareBoardFelt: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dot = colorScheme == .dark ? WorldPalette.gameCream.opacity(0.10) : WorldPalette.ink.opacity(0.14)
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(WorldPalette.felt))
            let step: CGFloat = 14
            var dots = Path()
            let columns = min(Int(size.width / step) + 1, 200), rows = min(Int(size.height / step) + 1, 200)
            for row in 0..<rows {
                for column in 0..<columns {
                    dots.addEllipse(in: CGRect(x: CGFloat(column) * step + 6, y: CGFloat(row) * step + 6,
                                               width: 2.4, height: 2.4))
                }
            }
            context.fill(dots, with: .color(dot))
        }
        .accessibilityHidden(true)
    }
}

/// A group's strip on the board: the group's sprite and its name in the section-label style, on raised
/// paper in a thin square ink frame, as wide as its words. A heading to VoiceOver.
private struct CareBoardStrip: View {
    let group: CareGroup
    let look: FernletFramedLook

    var body: some View {
        HStack(spacing: 6) {
            // The pale moon all but vanishes on light paper, so it takes the dim ink, as a task's does.
            WorldSpriteView(sprite: Self.sprite(for: group), scale: 2, tint: group == .evening ? look.dim : nil)
            Text(verbatim: group.label)
                .font(FernletFramedFont.sectionLabel)
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(look.text)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(look.raised)
        .overlay(Rectangle().strokeBorder(look.ink, lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The group's sprite: the sunrise, the sun, the moon.
    static func sprite(for group: CareGroup) -> WorldSprite {
        switch group {
        case .morning: LogSheetSprites.sunrise
        case .anytime: WorldSprites.sun
        case .evening: WorldSprites.moon
        }
    }
}

/// How many times each counter task was done today, by task id (toggles are absent). Set by the sheet that
/// pins the board, so ``CarePinBoard``'s own signature stays what it was.
private struct CareTaskCountsKey: EnvironmentKey {
    static let defaultValue: [String: Int] = [:]
}

extension EnvironmentValues {
    var careTaskCounts: [String: Int] {
        get { self[CareTaskCountsKey.self] }
        set { self[CareTaskCountsKey.self] = newValue }
    }
}

/// One task's note: paper in the group's colour, framed in ink, with a push pin over its top edge, a
/// ring and the task's name. The ring holds the task's sprite inside a dashed circle until the note is
/// stamped; then it is the stamp (``CareStamp``).
///
/// One `Button`: VoiceOver hears the task's name, "completed" or "not done yet", and "selected" on a
/// stamped note. At the accessibility text sizes the ring sits before the name and the task's sprite
/// gives way, so the ring is empty until stamped.
struct CareBoardNote: View {
    /// The task this note is for.
    let task: PersonalCareTask
    /// The group the note is pinned under, which picks its paper.
    let group: CareGroup
    /// Whether the task is stamped today.
    let isDone: Bool
    /// The framed look the note is drawn in.
    let look: FernletFramedLook
    /// What a tap does.
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.careTaskCounts) private var counts

    /// "2/5" for a counter, nil for a toggle.
    private var progress: String? {
        task.isCounter ? "\(counts[task.id] ?? 0)/\(task.targetCount)" : nil
    }

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 6))
        Button(action: action) {
            layout {
                CareNoteRing(isDone: isDone, sprite: stacked ? nil : Self.ringSprite(forSymbol: task.systemImage),
                             tint: PersonalCareSprites.tint(forSymbol: task.systemImage),
                             tilt: CareBoardRules.stampTilt(forTaskID: task.id))
                name(stacked: stacked)
            }
            .padding(.horizontal, stacked ? 12 : 6)
            .padding(.top, 13)
            .padding(.bottom, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: stacked ? .leading : .top)
            .fernletFramed(look, fill: Self.paper(for: group), cornerRadius: 3)
            .overlay(alignment: .top) {
                WorldSpriteView(sprite: LogSheetSprites.pushPin, scale: 2).offset(y: -5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(task.isCounter
                            ? Text("\(counts[task.id] ?? 0) of \(task.targetCount)")
                            : Text(isDone ? "completed" : "not done yet"))
        .accessibilityAddTraits(isDone ? [.isSelected] : [])
        // `task.id` is the frozen persisted token, which is what an identifier is allowed to be.
        .accessibilityIdentifier("careBoard.note.\(task.id)")
    }

    /// The task's name: bold, centred under the ring on up to three lines; beside the ring and unlimited
    /// at the accessibility text sizes.
    private func name(stacked: Bool) -> some View {
        Text(verbatim: progress.map { "\(task.displayLabel) \($0)" } ?? task.displayLabel)
            .font(stacked ? FernletFramedFont.rowTitleBold : FernletFramedFont.noteBold)
            .foregroundStyle(look.text)
            .multilineTextAlignment(stacked ? .leading : .center)
            .lineLimit(stacked ? nil : 3)
            .minimumScaleFactor(stacked ? 1 : 0.85)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: stacked ? .leading : .center)
    }

    /// A note's paper by group: warm yellow for Morning, light paper for Anytime, lilac for Evening.
    static func paper(for group: CareGroup) -> Color {
        switch group {
        case .morning: WorldPalette.noteMorning
        case .anytime: WorldPalette.paperLight
        case .evening: WorldPalette.noteEvening
        }
    }

    /// The sprite inside a note's dashed ring, or nil for an empty ring: a task the person wrote
    /// themselves maps to the check sprite, and a check must never be drawn for "not done".
    static func ringSprite(forSymbol symbol: String) -> WorldSprite? {
        let sprite = PersonalCareSprites.sprite(forSymbol: symbol)
        guard sprite != WorldSprites.check else { return nil }
        return sprite
    }
}

/// A note's 44-pt ring: a dashed circle around the task's sprite, or the stamp once the task is done.
/// The stamp lands from 1.35 times its size in about 0.18 s; under Reduce Motion it is simply there.
/// Decoration: the note says "completed" or "not done yet" itself.
private struct CareNoteRing: View {
    let isDone: Bool
    /// The task's sprite, or nil for an empty ring.
    let sprite: WorldSprite?
    /// The sprite's one colour, or nil for its own colours.
    let tint: Color?
    /// The stamp's tilt in degrees.
    let tilt: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The ring's diameter.
    static let side: CGFloat = 44

    var body: some View {
        ZStack {
            if isDone {
                CareStamp(tilt: tilt)
                    .transition(reduceMotion ? .identity : .asymmetric(insertion: .scale(scale: 1.35), removal: .identity))
            } else {
                Circle()
                    .strokeBorder(WorldPalette.noteRing, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .overlay {
                        if let sprite { WorldPlaqueIcon(sprite: sprite, scale: 2, tint: tint) }
                    }
                    .transition(.identity)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isDone)
        .accessibilityHidden(true)
    }
}

/// The stamp on a finished note: a rubber-stamp postmark in one ink, moss. An outer 2-pt circle, an
/// inner 1-pt circle 3 pt inside it, and the pixel check at the centre, the whole stamp turned by the
/// task's own tilt (``CareBoardRules/stampTilt(forTaskID:)``).
///
/// Drawn here, not with `PassportPostmark`: that one takes a passport stamp's art, palette ink and fixed
/// 48-pt drawing. Outline only, so it never reads as the Stamp book's gold disc.
struct CareStamp: View {
    /// The stamp's turn in degrees.
    let tilt: Int

    var body: some View {
        let ink = WorldPalette.mossInk
        ZStack {
            Circle().strokeBorder(ink, lineWidth: 2)
            Circle().strokeBorder(ink, lineWidth: 1).padding(5)
            WorldSpriteView(sprite: WorldSprites.check, scale: 3, tint: ink)
        }
        .rotationEffect(.degrees(Double(tilt)))
        .accessibilityHidden(true)
    }
}

/// The slip pinned at the bottom of a board whose every note is stamped: "All stamped for today." on
/// raised paper in a thin square ink frame, a push pin over its top edge, centred.
private struct CareBoardSlip: View {
    let look: FernletFramedLook

    var body: some View {
        Text("All stamped for today.")
            .font(FernletFramedFont.bodyBold)
            .foregroundStyle(look.text)
            .multilineTextAlignment(.center)
            .fernletWrappingText()
            .padding(.horizontal, 14)
            .padding(.top, 11)
            .padding(.bottom, 8)
            .background(look.raised)
            .overlay(Rectangle().strokeBorder(look.ink, lineWidth: 1.5))
            .overlay(alignment: .top) {
                WorldSpriteView(sprite: LogSheetSprites.pushPin, scale: 2).offset(y: -5)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
    }
}
