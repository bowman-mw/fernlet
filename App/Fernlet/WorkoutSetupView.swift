import FernletLook
import SwiftUI
import FernletDomainModel
import FernletHousehold
import FernletUI

/// The "Equipment & limits" setup sheet — captures the durable workout context the suggestion
/// engine reads.
///
/// Covers the chosen split (auto or an explicit pick from the recommendations), where the user
/// trains and the equipment there (via ``WorkoutLocationSetupView``), weekly frequency, experience
/// (with the synced "Warm-up sets before heavy lifts" switch, ``WarmUpSetsToggle``), sport/interests and the pool length the suggested pool swims are written for (``PoolLengthField``), and areas to work around: a None · Mild · Severe picker per body area, the
/// rested-muscle chips and the free-text note (``WorkoutInjurySection``, ``WorkoutInjuryDraft``), and
/// the way into the user's own exercises, hidden exercises and saved swaps
/// (``WorkoutExercisePreferencesEntry``), which save as they change rather than with this draft —
/// plus the guided runner's cue switches (Workout haptics, Workout sounds and
/// Spoken cues, ``WorkoutCueSettingsSection``) and its heart-rate switches and "My max heart
/// rate", which are device-local rather than part of the synced profile and are stored on Save like the rest. Changing the split is a plain edit — a neutral note beside the options
/// says training has been consistent, where a confirmation dialog used to interrupt the save; the sheet
/// guards its draft like the other entry sheets instead.
struct WorkoutSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The user's term of address, which a split summary may agree with (Recovery Flow's does).
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    var store: FernletStore

    @State private var profile: WorkoutProfile
    @State private var interestsText: String
    @State private var injuryDraft: WorkoutInjuryDraft
    @State private var selectedSplitID: String?
    /// Session length and the stretch switches (``WorkoutSessionOptions``), saved with the rest.
    @State private var sessionOptions: WorkoutSessionOptions
    @State private var showingLocations = false
    /// The runner's cue switches, a draft like every other field: device-local, stored on Save.
    @State private var cuePreferences: FernletFeedbackPreferences
    /// The "Spoken cues" switch, a draft the same way.
    @State private var spokenCues: Bool
    /// "Warm-up sets before heavy lifts": nil until chosen (the level's default shows), synced on Save.
    @State private var warmUpSets: Bool?
    private let initialWarmUpSets: Bool?
    @State private var strengthFocus: WorkoutStrengthFocus
    private let initialStrengthFocus: WorkoutStrengthFocus
    /// The pool the suggested pool swims are written for (``PoolLengthField``), synced on Save.
    @State private var poolLength: PoolLength
    private let initialPoolLength: PoolLength
    /// "Use food logs in workout notes": nil until chosen (reads as on), synced on Save.
    @State private var foodAware: Bool?
    private let initialFoodAware: Bool?
    /// "Lighter week": this week marked as a deload week, under any goal; saved on Save.
    @State private var deloadThisWeek: Bool
    private let initialDeloadThisWeek: Bool
    /// The heart-rate switches' draft (device-local, like the cue switches).
    @State private var zonePreferences: WorkoutZonePreferences
    /// "My max heart rate" as typed (device-local, stored on Save when changed; emptied clears it).
    @State private var maxHeartRateText: String
    private let initialMaxHeartRateText: String
    /// The age estimate of the maximum heart rate (Tanaka), in whole bpm, for the field's footnote.
    private let estimatedMaxHeartRate: Int
    /// The higher maximum hard cardio showed, while it is in use; "Back to 180" clears the draft, and Save does it.
    @State private var learnedMaxHeartRate: Int?
    private let initialLearnedMaxHeartRate: Int?
    private let recommendedSplits: [TrainingSplit]
    private let originalSelectedSplitID: String?
    private let currentSplitName: String
    /// Computed once at init, not in `body`: the consistency read walks recent days, and the body
    /// re-evaluates on every keystroke in the interests / sport / injury fields.
    private let isTrainingConsistently: Bool
    /// The seeded values, so a swipe-away can tell an untouched sheet from typed days / experience /
    /// injury notes — which used to be thrown away silently, this sheet having neither a Cancel nor
    /// an `interactiveDismissDisabled`.
    private let initialProfile: WorkoutProfile
    private let initialInterestsText: String
    private let initialInjuryDraft: WorkoutInjuryDraft
    private let initialCuePreferences: FernletFeedbackPreferences
    private let initialSessionOptions: WorkoutSessionOptions
    private let initialSpokenCues: Bool
    private let initialZonePreferences: WorkoutZonePreferences
    /// Whether Fernlet shares workouts with Apple Health — read once at init (it reads keychain-backed
    /// switches); the heart-rate switch needs it to turn on.
    private let healthSharingAllowed: Bool
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize


    init(store: FernletStore) {
        self.store = store
        self.recommendedSplits = store.recommendedSplits()
        let settings = store.settings
        let selected = settings.workoutProfile.selectedSplitID
        let active = selected.flatMap { id in WorkoutSplitCatalog.all.first { $0.id == id } }
            ?? recommendedSplits.first ?? WorkoutSplitCatalog.fallback
        self.originalSelectedSplitID = selected
        self.currentSplitName = active.displayName
        self.isTrainingConsistently = store.workoutConsistency() != .low
        _selectedSplitID = State(initialValue: settings.workoutProfile.selectedSplitID)
        _profile = State(initialValue: settings.workoutProfile)
        let seedInterests = settings.workoutProfile.interests.joined(separator: ", ")
        _interestsText = State(initialValue: seedInterests)
        let draft = WorkoutInjuryDraft(profile: settings.workoutProfile)
        _injuryDraft = State(initialValue: draft)
        self.initialProfile = settings.workoutProfile
        self.initialInterestsText = seedInterests
        self.initialInjuryDraft = draft
        let cues = WorkoutCuePreferences.stored()
        _cuePreferences = State(initialValue: cues)
        self.initialCuePreferences = cues
        _sessionOptions = State(initialValue: settings.workoutSessionOptions)
        self.initialSessionOptions = settings.workoutSessionOptions
        let spoken = WorkoutCuePreferences.spokenEnabled()
        _spokenCues = State(initialValue: spoken)
        self.initialSpokenCues = spoken
        _warmUpSets = State(initialValue: settings.workoutWarmUpSets)
        self.initialWarmUpSets = settings.workoutWarmUpSets
        _strengthFocus = State(initialValue: settings.workoutStrengthFocus)
        self.initialStrengthFocus = settings.workoutStrengthFocus
        _poolLength = State(initialValue: settings.workoutPoolLength)
        self.initialPoolLength = settings.workoutPoolLength
        _foodAware = State(initialValue: settings.workoutFoodAware)
        self.initialFoodAware = settings.workoutFoodAware
        _deloadThisWeek = State(initialValue: store.isDeloadThisWeek)
        self.initialDeloadThisWeek = store.isDeloadThisWeek
        let zones = WorkoutZonePreferences.current()
        _zonePreferences = State(initialValue: zones)
        self.initialZonePreferences = zones
        let maxText = WorkoutZonePreferences.maxHeartRate().map(String.init) ?? ""
        _maxHeartRateText = State(initialValue: maxText)
        self.initialMaxHeartRateText = maxText
        self.estimatedMaxHeartRate = Int(HeartRateZones.tanakaMaximum(age: store.effectiveUserProfile.age).rounded())
        _learnedMaxHeartRate = State(initialValue: store.learnedMaxHeartRateInUse)
        self.initialLearnedMaxHeartRate = store.learnedMaxHeartRateInUse
        self.healthSharingAllowed = store.isWorkoutHealthSharingEnabled
    }

    /// Any field diverges from what the sheet opened on. Shallow by design — a swipe-away guard,
    /// not a change tracker.
    private var isDirty: Bool {
        profile != initialProfile
            || interestsText != initialInterestsText
            || injuryDraft != initialInjuryDraft
            || selectedSplitID != originalSelectedSplitID
            || cuePreferences != initialCuePreferences
            || sessionOptions != initialSessionOptions
            || spokenCues != initialSpokenCues
            || warmUpSets != initialWarmUpSets
            || strengthFocus != initialStrengthFocus
            || poolLength != initialPoolLength
            || foodAware != initialFoodAware
            || deloadThisWeek != initialDeloadThisWeek
            || zonePreferences != initialZonePreferences
            || maxHeartRateText != initialMaxHeartRateText
            || learnedMaxHeartRate != initialLearnedMaxHeartRate
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    splitSection
                    locationsEntry
                    frequencySection
                    WorkoutSessionSection(options: $sessionOptions)
                    sportInterestsSection
                    WorkoutInjurySection(draft: $injuryDraft, notes: $profile.injuryNotes)
                    WorkoutExercisePreferencesEntry(store: store)
                    WorkoutCueSettingsSection(
                        preferences: $cuePreferences, spoken: $spokenCues,
                        zones: $zonePreferences, maxHeartRate: $maxHeartRateText,
                        healthSharingAllowed: healthSharingAllowed, estimatedMaximum: estimatedMaxHeartRate
                    )
                    // Right under "My max heart rate", the section's last field.
                    LearnedMaxHeartRateLine(learned: $learnedMaxHeartRate, typed: maxHeartRateText, estimate: estimatedMaxHeartRate)
                }
                .padding(20)
                .padding(.bottom, 10)
            }

            SheetSaveBar(label: "Save") { commit() }
        }
        // World build (`b3-workout-setup` draft 2): the sheet's paper; framed radio cards and rows.
        .background((look?.paper ?? Color.parchment).ignoresSafeArea())
        // Presented from another sheet, so it inherits none of the app's tint: without this the
        // Stepper's +/- render iOS blue against the parchment palette.
        .tint(Color.moss)
        .keyboardDoneToolbar()
        // The 2026-08-21 template chrome in one line: the pinned SheetHeader (Cancel + title),
        // blocked swipe-dismiss while dirty, and the discard prompt on Cancel.
        .fernletDraftGuard(isDirty: isDirty, title: "Workout setup",
                           titleWords: String(localized: "Workout setup")) { dismiss() }
        .sheet(isPresented: $showingLocations) {
            WorkoutLocationSetupView(store: store)
                .fernletSheet()
        }
        // Turning "Heart rate during workouts" on is the one place Fernlet asks Apple Health to let it
        // read heart rate — at the person's own tap, never silently. Health shows its sheet only if
        // they have not answered before.
        .onChange(of: zonePreferences.liveHeartRate) { _, isOn in
            guard isOn, healthSharingAllowed else { return }
            Task { await store.requestLiveHeartRateAccess() }
        }
    }

    // MARK: Sections

    private var splitSection: some View {
        SheetField("Your split") {
            VStack(alignment: .leading, spacing: 8) {
                // `String(localized:)`, not a bare String literal, which never reaches the catalog; the card
                // measures the name's words. Split names, summaries and tags are already localized by the domain.
                splitOption(
                    title: String(localized: "Auto — recommended"),
                    subtitle: recommendedSplits.first.map { Text("Currently: \($0.displayName)") }
                        ?? Text("Picks the best split for you"),
                    tag: nil,
                    selected: selectedSplitID == nil,
                    badge: nil
                ) { selectedSplitID = nil }

                ForEach(recommendedSplits) { split in
                    splitOption(
                        title: split.displayName,
                        subtitle: Text(verbatim: split.summary(addressing: termOfAddress)),
                        tag: Text(verbatim: "\(split.specificity.label) · \(split.frequencySummary)"),
                        selected: selectedSplitID == split.id,
                        badge: split.id == recommendedSplits.first?.id ? String(localized: "Recommended") : nil
                    ) { selectedSplitID = split.id }
                }

                if let consistencyNote {
                    Text(consistencyNote)
                        .font(.fernlet(.bubble))
                        .foregroundStyle(Color.slate)
                        .fernletWrappingText()
                }
            }
        }
    }

    /// A neutral note beside the options, where a confirmation dialog used to sit.
    ///
    /// Changing your split is not destructive, so it doesn't earn a dialog — and the old one said
    /// switching "restarts that momentum", which is the guilt framing this app doesn't do. It also
    /// rendered without its cancel button on iOS 26, so tapping outside abandoned the whole save.
    private var consistencyNote: String? {
        guard isTrainingConsistently else { return nil }
        return String(localized: "workoutSetup.consistencyNote",
                      defaultValue: "You've been consistent with \(currentSplitName) — keep it unless something changed.",
                      comment: "Workout setup: a neutral note beside the split options. The argument is the split's name.")
    }

    @ViewBuilder
    private func splitOption(
        title: String,
        subtitle: Text?,
        tag: Text?,
        selected: Bool,
        badge: String?,
        action: @escaping () -> Void
    ) -> some View {
        if let look {
            Button(action: action) {
                SetupSplitCard(title: title, subtitle: subtitle, tag: tag, badge: badge, selected: selected, look: look)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            plainSplitOption(title: Text(verbatim: title), subtitle: subtitle, tag: tag, selected: selected, badge: badge.map { Text(verbatim: $0) }, action: action)
        }
    }

    /// Today's radio row.
    private func plainSplitOption(
        title: Text, subtitle: Text?, tag: Text?, selected: Bool, badge: Text?, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.moss : Color.slate)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        title
                            .font(.fernlet(.headerMedium))
                            .foregroundStyle(Color.bark)
                        if let badge {
                            badge
                                .font(.fernlet(.labelSmall))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.moss.opacity(0.18), in: Capsule())
                                .foregroundStyle(Color.moss)
                        }
                    }
                    if let subtitle {
                        subtitle.font(.fernlet(.bodySmall)).foregroundStyle(Color.slate)
                    }
                    if let tag {
                        // F3: text ink, not the `moss` accent (3.74:1, fails 4.5:1 small text).
                        tag.font(.fernlet(.labelSmall)).foregroundStyle(Color.mossInk)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.parchment.opacity(selected ? 0.95 : 0.55), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.moss.opacity(0.5) : Color.bark.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
        // T1-5: a hand-rolled radio row — the filled/outline circle glyph is the only visual
        // selection cue, invisible to VoiceOver and Differentiate Without Color without this.
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var locationsEntry: some View {
        if look != nil {
            // `b3-workout-setup`: a framed card with the pin in a tile, the space, its gear, a chevron.
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Locations & equipment").padding(.horizontal, 4)
                MoveLinkCard(title: Text(store.trainingSettings.activeWorkoutLocation.displayedName), sprite: WorldSprites.pin,
                             detail: householdsEquipment ?? Text("\(store.trainingSettings.activeWorkoutLocation.ownedEquipment.count) pieces of equipment"),
                             identifier: "workout.setup.locations") { showingLocations = true }
            }
        } else {
            plainLocationsEntry
        }
    }

    /// "9 pieces of equipment · Maple Street", where the space uses the household's list (step 3d); nil for the person's own.
    private var householdsEquipment: Text? {
        let gym = store.household.gym
        return gym.householdName(of: store.trainingSettings.activeWorkoutLocation.id).map { household in
            Text("\(Text("\(gym.list.thingCount) pieces of equipment")) · \(Text(verbatim: household))")
        }
    }

    /// Today's locations row.
    private var plainLocationsEntry: some View {
        SheetField("Locations & equipment") {
            Button { showingLocations = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.moss)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.trainingSettings.activeWorkoutLocation.displayedName)
                            .font(.fernlet(.headerMedium))
                            .foregroundStyle(Color.bark)
                        Text("\(store.trainingSettings.activeWorkoutLocation.ownedEquipment.count) pieces of equipment")
                            .font(.fernlet(.labelSmall))
                            .foregroundStyle(Color.slate)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.slate)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.cream, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bark.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var frequencySection: some View {
        VStack(alignment: .leading, spacing: 18) {
            if look != nil {
                // `b3-workout-setup`: one framed row, the framed stepper holding "3 days a week".
                FernletFramedSection {
                    // The stepper goes under the words where one of them would break beside it (Spanish "semana").
                    WholeWordsStack(spacing: 10, stackSpacing: 10, stacks: dynamicTypeSize.isAccessibilitySize) {
                        Text("Days per week")
                            .font(MoveFont.rowTitle)
                            .foregroundStyle(look?.text ?? Color.bark)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .keepsWholeWords(String(localized: "Days per week"), font: MoveFont.rowTitle)
                        // One key with a plural rule ("1 day a week"), not an English "s" spliced in.
                        FernletStepper("Days per week", value: $profile.trainingDaysPerWeek, in: 1...6, step: 1,
                                       display: Text("\(profile.trainingDaysPerWeek) days a week"))
                    }
                    .padding(.vertical, 8)
                }
            } else {
                SheetField("Days per week") {
                    Stepper(value: $profile.trainingDaysPerWeek, in: 1...6) {
                        // One key with a plural rule ("1 day a week"), not an English "s" spliced in.
                        Text("\(profile.trainingDaysPerWeek) days a week")
                            .foregroundStyle(Color.bark)
                    }
                }
            }

            // G8 (2026-10-20): the experience field asked as a training age. The same stored level —
            // nothing new is kept — and each lift's own log refines it on this device.
            SheetField("How long have you lifted regularly?") {
                VStack(alignment: .leading, spacing: 8) {
                    FlowLayout(spacing: 8) {
                        ForEach(ExperienceLevel.allCases) { level in
                            Button(level.trainingAgeLabel) { FernletFeedback.system.select(level, in: &profile.experience) }
                                .buttonStyle(ChipButtonStyle(selected: profile.experience == level))
                        }
                    }
                    Text("This sets how often Fernlet moves your lifts on. Each lift's own log fine-tunes it.")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                        .fernletWrappingText()
                }
            }

            focusField

            if profile.experience != .beginner {
                OneRepMaxOptIn(isOn: $profile.oneRepMaxTesting)
            }

            WarmUpSetsToggle(choice: $warmUpSets, experience: profile.experience)

            FoodLogsToggle(choice: $foodAware)

            DeloadWeekToggle(isOn: $deloadThisWeek)
        }
    }

    /// G6 (2026-10-20): Strength, Size, or Both — what the lifting aims at, with a line on what each does.
    private var focusField: some View {
        SheetField("Training focus") {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(WorkoutStrengthFocus.allCases) { focus in
                        Button(focus.displayName) { FernletFeedback.system.select(focus, in: &strengthFocus) }
                            .buttonStyle(ChipButtonStyle(selected: strengthFocus == focus))
                    }
                }
                Text(verbatim: strengthFocus.summary)
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            }
        }
    }

    private var sportInterestsSection: some View {
        VStack(alignment: .leading, spacing: 18) {
            if store.settings.selectedGoal == .sportsPrep {
                SheetField("Sport") {
                    TextField("e.g. basketball, soccer, climbing", text: $profile.sport,
                              prompt: .fieldPrompt("e.g. basketball, soccer, climbing"))
                        .sheetTextInput()
                }
            }
            SheetField("Interests") {
                TextField("e.g. kettlebells, mobility, running", text: $interestsText,
                          prompt: .fieldPrompt("e.g. kettlebells, mobility, running"))
                    .sheetTextInput()
            }
            PoolLengthField(length: $poolLength)
        }
    }

    // MARK: Helpers

    private func commit() {
        var updated = profile
        updated.interests = interestsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.isEmpty == false }
        updated = injuryDraft.applied(to: updated)

        store.setWorkoutProfile(updated)
        store.setSelectedSplit(selectedSplitID)
        WorkoutCuePreferences.save(cuePreferences)
        store.setWorkoutSessionOptions(sessionOptions)
        WorkoutCuePreferences.saveSpoken(spokenCues)
        store.setWorkoutWarmUpSets(warmUpSets)
        store.setWorkoutStrengthFocus(strengthFocus)
        store.setWorkoutPoolLength(poolLength)
        store.setWorkoutFoodAware(foodAware)
        if deloadThisWeek != initialDeloadThisWeek { store.markDeloadWeek(start: store.todayKey, isDeload: deloadThisWeek) }
        WorkoutZonePreferences.save(zonePreferences)
        WorkoutZonePreferences.saveMaxHeartRate(typed: maxHeartRateText, opened: initialMaxHeartRateText)
        if learnedMaxHeartRate != initialLearnedMaxHeartRate { store.useEstimatedMaxHeartRate() }
        // The watch hears at once whether it may read heart rate.
        store.offerTodaysPlanToWatch()
        dismiss()
    }
}

/// One split as a framed radio card (`b3-workout-setup` draft 2): the name (with a gold
/// "Recommended" tag on the first recommendation), its summary, its breadth and days in the link ink,
/// and a framed check box; the chosen card takes an accent frame and a filled box with a pixel tick. The box
/// goes under the words where a word of the name would break beside it (large text).
private struct SetupSplitCard: View {
    let title: String
    let subtitle: Text?
    let tag: Text?
    let badge: String?
    let selected: Bool
    let look: FernletFramedLook

    /// The tag's gold (`b2-recipe-book`'s "Rough estimate" gold), with dark ink in both modes.
    private static let gold = Color(.sRGB, red: 242 / 255, green: 210 / 255, blue: 122 / 255, opacity: 1)

    /// What `FernletTag` takes beside its words.
    private static let tagMargins: CGFloat = 14

    /// The name and the gold tag: the tick box goes under them where one of their words would break beside it.
    private var measuredWords: [(words: String, font: Font)] {
        [(words: title, font: MoveFont.rowTitle)] + (badge.map { [(words: $0, font: FernletFramedFont.tag)] } ?? [])
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        WholeWordsStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                FlowLayout(spacing: 6) {
                    Text(verbatim: title)
                        .font(MoveFont.rowTitle)
                        .foregroundStyle(look.text)
                    if let badge { FernletTag(text: Text(verbatim: badge), fill: Self.gold) }
                }
                if let subtitle {
                    subtitle.font(FernletFramedFont.body).foregroundStyle(look.dim).fernletWrappingText()
                }
                if let tag {
                    tag.font(MoveFont.rowDetail).foregroundStyle(look.link)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .keepsWholeWords(measuredWords, beside: badge == nil ? 0 : Self.tagMargins)
            checkBox
        }
        .padding(15)
        .background(look.paper, in: shape)
        .overlay(shape.strokeBorder(selected ? look.accent : look.ink, lineWidth: selected ? 3 : FernletFramedLook.frameWidth))
        .background { shape.fill(look.shadow).offset(y: 3) }
        .contentShape(shape)
    }

    /// The framed box: filled with the accent and ticked when chosen.
    private var checkBox: some View {
        WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: look.onAccent)
            .opacity(selected ? 1 : 0)
            .frame(width: 26, height: 26)
            .fernletFramed(look, fill: selected ? look.accent : look.raised, cornerRadius: 6)
            .accessibilityHidden(true)
    }
}

/// The opt-in for true one-rep-max tests at the monthly strength check, for intermediate and
/// advanced lifters only. Turning it on asks for a confirmation that carries the safety warnings;
/// turning it off is immediate. Off, the check stays submaximal — which Fernlet treats as the better
/// guide to training loads anyway.
private struct OneRepMaxOptIn: View {
    @Binding var isOn: Bool
    @State private var confirming = false
    /// The user's term of address, which the confirmation's safety line agrees with (*adolorido*).
    @Environment(\.fernletTermOfAddress) private var termOfAddress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { isOn }, set: { wantsOn in
                if wantsOn { confirming = true } else { isOn = false }
            })) {
                Text("True max at monthly strength checks")
                    .foregroundStyle(Color.bark)
            }
            .toggleStyle(FernletFramedToggleStyle())
            .accessibilityIdentifier("workout.setup.oneRepMax")
            Text("Off, the check is a few lighter sets and one hard set — easier on you, and usually the better guide to your training weights.")
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
        }
        .fernletPrompt("Test a true max?", isPresented: $confirming, tone: .serious) {
            FernletPromptButton("Turn on") { isOn = true }
            FernletPromptButton("Cancel", role: .cancel)
        } message: {
            // An alert's message takes a `Text`, not a view, so this is AddressedCopy rather than AddressedText.
            Text(AddressedCopy.attributed("Only with a spotter or safety arms. Stop if your form breaks, and skip it when you're sore, sick or short on sleep.", addressing: termOfAddress))
        }
    }
}
