import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The line in the bubble under a plate; the serial tells the same words said twice apart.
nonisolated struct WorldPlateSaying: Equatable, Sendable {
    /// The line, resolved.
    let text: String
    /// Its place in this plate's lines.
    let serial: Int
}

/// Sprout on a World panel's title plate (Game feel item 1, the owner's pick S1, approved 2026-12-02): it
/// stands beside the ✕ in what it wears and feels on the map, reacts to what the person does on the panel
/// (``WorldPlateReaction``), and says one short line in a bubble under the plate (``WorldPlateLines``).
///
/// **When it speaks.** The first time each panel opens each day, then with a small chance on later opens
/// (``WorldPlateVoice``); after a moment (a meal, a workout); and when tapped while quiet. A tap while a line
/// shows hides it, and so does a touch anywhere else. Never on the Private panel, never while it sleeps, and
/// not at all once "Sprout talks in panels" is off.
///
/// **Its own day comes first.** Asleep, winding down, or on a resting or sick day it shows no reaction; a sick
/// or a low day swaps every opening line for a gentle one.
///
/// **Accessibility.** One button named with the companion's name, its state and feeling as the value. The
/// bubble is decoration: a new line is spoken once, as an announcement. On Today the card under the plate
/// already reads Sprout, and on Private it is only company, so there the plate's Sprout is hidden from VoiceOver.
/// Reduce Motion holds every reaction to one still.
struct WorldPlateSprout: View {
    let store: FernletStore
    let panel: WorldPanel
    /// Whether this is a panel's own first page: there it opens with a line and answers a tap. A page pushed
    /// under the plate, or a frame opened over a panel, keeps Sprout but not its opening line.
    let isRootPage: Bool
    /// The bubble's line, which the frame draws under its plate.
    @Binding var saying: WorldPlateSaying?
    /// Whether its panel is on screen.
    @State private var isActive = false
    @State private var play: WorldPlatePlay?
    /// A moment that happened under a sheet, held until the sheet has closed.
    @State private var waiting: WorldPlateMoment?
    /// A line to say shortly: after the panel has opened, or once a meal is chewed.
    @State private var due: WorldPlateDueLine?
    /// Where Sprout stands on the screen, so a touch on it is its own tap and not "elsewhere".
    @State private var spot = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.worldAppColors) private var appColors

    /// The identifier of the plate's Sprout, on every panel.
    static let identifier = "world.plate.sprout"

    var body: some View {
        TimelineView(WorldMoodSchedule(isRunning: isActive)) { _ in
            figure(now: now)
        }
        .onAppear { opened() }
        .onDisappear { closed() }
        .onChange(of: WorldPlateDaySnapshot(store: store)) { old, new in
            if let moment = WorldPlateDaySnapshot.moment(from: old, to: new) { receive(moment) }
        }
        .onChange(of: WorldPlateMoments.shared.latest) { _, posted in
            if let posted { receive(posted.moment) }
        }
        .onChange(of: appColors) { _, _ in receive(.lookChanged) }
        .onChange(of: FernletSheetPresence.shared.open) { _, open in
            guard open == 0, let moment = waiting else { return }
            waiting = nil
            perform(moment)
        }
        .task(id: play) { await endPlay() }
        .task(id: due) { await sayWhenDue() }
        .task(id: saying) { await fadeLine() }
    }

    /// The companion as every World picture draws it now.
    private var now: WorldCompanionNow {
        WorldCompanionLook.current(store: store, at: WorldPlateCopy.clock, night: .map)
    }

    /// Whether Sprout speaks at all here: not on Private.
    private var isSilent: Bool { panel == .personal }

    /// The sprite with its tap and its one accessibility element.
    private func figure(now: WorldCompanionNow) -> some View {
        WorldPlateSprite(now: now, play: play, isActive: isActive)
            .contentShape(Rectangle())
            .onTapGesture { tapped() }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spot = $0 }
            .background {
                WorldPlateTouchWatch(isWatching: saying != nil) { point in
                    if !spot.contains(point) { hideLine() }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: WorldRecenterCopy.companionName(store)))
            .accessibilityValue(Text(verbatim: now.spokenStatus))
            .accessibilityAddTraits(answersTaps ? .isButton : [])
            .accessibilityAction { tapped() }
            .accessibilityHint(answersTaps ? Text(saying == nil ? WorldPlateCopy.saysALine : WorldPlateCopy.hidesTheLine) : Text(verbatim: ""))
            .accessibilityInputLabels([Text(verbatim: WorldRecenterCopy.companionName(store))])
            .accessibilityIdentifier(Self.identifier)
            .accessibilityHidden(isSilent || panel == .today)
    }

    /// Whether a tap does anything: a panel's first page, off Private, with its lines on.
    private var answersTaps: Bool { isRootPage && !isSilent && WorldPlateVoice.isEnabled() }

    // MARK: Opening and closing

    /// The panel came on screen: Move's stretch, and the opening line when it is due.
    private func opened() {
        isActive = true
        let now = now
        guard !isSilent else { return }
        if panel == .move, WorldPlatePainter.reacts(state: now.state, pose: now.pose) {
            play = WorldPlatePlay(reaction: .stretch, began: Date())
        }
        guard isRootPage, !now.isSleeping, WorldPlateVoice.isEnabled(), !WorldPlateCopy.staysQuietForTests else { return }
        let decoy = store.duressSessionActive, hub = WorldPlateMoments.shared
        let spoken = hub.hasSpoken(on: panel, dayKey: store.todayKey, decoy: decoy)
        guard WorldPlateVoice.speaksOnOpen(alreadySpoken: spoken, roll: Double.random(in: 0..<1)) else { return }
        hub.recordSpoken(on: panel, dayKey: store.todayKey, decoy: decoy)
        guard let line = openingLine(now: now) else { return }
        due = WorldPlateDueLine(text: line, at: Date().addingTimeInterval(0.4))
    }

    /// The panel left the screen: nothing plays, waits or shows.
    private func closed() {
        isActive = false
        (play, waiting, due, saying) = (nil, nil, nil, nil)
    }

    /// The next opening line for this panel on this day.
    private func openingLine(now: WorldCompanionNow) -> String? {
        let facts = WorldPlateLineFacts(isUnwell: store.isSick(on: store.todayKey), isLow: now.state == .resting,
                                        nothingLoggedToday: store.hasNoUserLogsToday)
        let set = facts.isUnwell ? "unwell" : facts.isLow ? "low" : panel.rawValue
        let turn = WorldPlateMoments.shared.nextTurn(for: set)
        return WorldPlateLines.opening(for: panel, facts: facts, turn: turn).map(AddressedCopy.plain)
    }

    // MARK: Moments

    /// Something happened: now, or once the sheet over the panel has closed.
    private func receive(_ moment: WorldPlateMoment) {
        guard isActive, !isSilent else { return }
        if FernletSheetPresence.shared.open > 0 {
            waiting = moment
        } else {
            perform(moment)
        }
    }

    /// Plays a moment's reaction and lines up its words: after the chew for a meal, at once for the rest.
    private func perform(_ moment: WorldPlateMoment) {
        let now = now
        guard isActive, WorldPlatePainter.reacts(state: now.state, pose: now.pose) else { return }
        if let reaction = moment.reaction { play = WorldPlatePlay(reaction: reaction, began: Date()) }
        hideLine()
        guard WorldPlateVoice.isEnabled(), !WorldPlateCopy.staysQuietForTests else { return }
        let turn = WorldPlateMoments.shared.nextTurn(for: moment.rawValue)
        let wait = moment.reaction == .eat && !reduceMotion ? 1.2 : 0.2
        due = WorldPlateDueLine(text: AddressedCopy.plain(WorldPlateLines.line(for: moment, turn: turn)),
                                at: Date().addingTimeInterval(wait))
    }

    /// A tap, or VoiceOver's activation: hides the line that shows, or says the next one.
    private func tapped() {
        let now = now
        guard answersTaps, !now.isSleeping else { return }
        guard saying == nil else { return hideLine() }
        if let line = openingLine(now: now) { say(line) }
    }

    // MARK: The line

    /// Shows a line and speaks it once to VoiceOver.
    private func say(_ text: String) {
        withAnimation(.easeInOut(duration: 0.22)) {
            saying = WorldPlateSaying(text: text, serial: (saying?.serial ?? 0) + 1)
        }
        FernletAnnouncer.system.announce(.status, resolved: text)
    }

    /// Fades the line away.
    private func hideLine() {
        guard saying != nil else { return }
        withAnimation(.easeInOut(duration: 0.35)) { saying = nil }
    }

    /// Says the line that is due, when its moment comes.
    private func sayWhenDue() async {
        guard let line = due else { return }
        do {
            try await Task.sleep(for: .seconds(max(0, line.at.timeIntervalSinceNow)))
        } catch {
            return
        }
        due = nil
        say(line.text)
    }

    /// A line's 6 seconds on screen (longer with VoiceOver or Switch Control), then it fades.
    private func fadeLine() async {
        guard saying != nil, !WorldPlateCopy.holdsLinesForTests else { return }
        let window = FernletDismissalWindow.system.window(standard: .seconds(6), assistive: FernletDismissalWindow.assistiveNoticeWindow)
        do {
            try await Task.sleep(for: window)
        } catch {
            return
        }
        hideLine()
    }

    /// Ends a reaction when its frames are done.
    private func endPlay() async {
        guard let playing = play, let duration = playing.reaction.duration else { return }
        do {
            try await Task.sleep(for: .seconds(max(0, duration - Date().timeIntervalSince(playing.began))))
        } catch {
            return
        }
        play = nil
    }
}

/// A line Sprout is about to say, and when.
nonisolated struct WorldPlateDueLine: Equatable, Sendable {
    /// The line, resolved.
    let text: String
    /// When to say it.
    let at: Date
}

/// The plate Sprout's own words for VoiceOver, and the DEBUG screenshot hooks.
enum WorldPlateCopy {
    /// VoiceOver's hint while Sprout is quiet.
    static let saysALine = LocalizedStringResource(
        "plateSprout.hint.says", defaultValue: "Says a line.",
        comment: "World panels, VoiceOver hint on the companion standing on the title plate: activating it makes it say one short line (Spanish: Dice una frase.)")
    /// VoiceOver's hint while a line shows.
    static let hidesTheLine = LocalizedStringResource(
        "plateSprout.hint.hides", defaultValue: "Hides the line.",
        comment: "World panels, VoiceOver hint on the companion standing on the title plate while its speech bubble shows: activating it hides the bubble (Spanish: Oculta la frase.)")

    /// Under the UI tests Sprout says nothing by itself, so a panel's accessibility audit reads the same on
    /// every run; the `plateLine` scene (DEBUG screenshots) lets it speak. Always false in Release.
    static var staysQuietForTests: Bool {
        UITestSupport.isTestHarnessActive && !UITestSupport.worldHomeScenes.contains("plateLine")
    }

    /// DEBUG screenshots (`plateLine`) keep a line up; the scene list is empty in Release.
    static var holdsLinesForTests: Bool { UITestSupport.worldHomeScenes.contains("plateLine") }

    /// The moment Sprout is drawn for: now, or noon today under the DEBUG screenshot scene `plateNoon`, so a
    /// picture taken at night can show Sprout awake with its line. Display only; always now in Release.
    static var clock: Date {
        guard UITestSupport.worldHomeScenes.contains("plateNoon") else { return Date() }
        return Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date()) ?? Date()
    }
}

/// Sprout on a sheet's title line (Game feel item 1): company on the everyday logging sheets, dozing on Sleep,
/// writing while the person types in the journal. It never speaks on a sheet and takes no taps; the sheet
/// header hides it from VoiceOver. ``renderer`` is what the app hands FernletUI's sheet header.
struct WorldSheetSprout: View {
    /// What it does on this sheet.
    let mode: FernletSheetCompanion
    @Environment(\.worldPlateStore) private var store
    @State private var play: WorldPlatePlay?
    /// When the person last typed.
    @State private var typed: Date?

    /// Draws Sprout for FernletUI's `SheetHeader`.
    static let renderer = FernletSheetCompanionRenderer { mode in AnyView(WorldSheetSprout(mode: mode)) }

    var body: some View {
        if let store {
            TimelineView(WorldMoodSchedule(isRunning: true)) { _ in
                WorldPlateSprite(now: WorldCompanionLook.current(store: store, at: WorldPlateCopy.clock, night: .map), play: play)
            }
            // The sprite keeps a row under its shadow; the header stands it on the title's baseline.
            .offset(y: WorldPlateSprite.scale)
            .onAppear { if mode == .dozing { play = WorldPlatePlay(reaction: .doze, began: Date()) } }
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { _ in
                guard mode == .writing else { return }
                if play == nil { play = WorldPlatePlay(reaction: .write, began: Date()) }
                typed = Date()
            }
            .task(id: typed) { await restThePencil() }
        }
    }

    /// Puts the pencil down a moment after the last keystroke.
    private func restThePencil() async {
        guard typed != nil else { return }
        do {
            try await Task.sleep(for: .seconds(1.2))
        } catch {
            return
        }
        play = nil
    }
}
