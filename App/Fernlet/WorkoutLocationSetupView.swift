import SwiftUI
import FernletDomainModel
import FernletHousehold
import FernletUI

/// "Your spaces" — the saved-location list plus equipment selection (2026-08-21 redesign, MOVE-34).
///
/// Three steps: the saved rows (with an "In use" badge on the active space and a one-line
/// equipment summary), an "Add a location" step where the presets live — filtered to the ones not
/// already saved, matched by name since `LocationTemplate.makeLocation()` mints fresh UUIDs — and
/// the equipment checklist. Saved rows own the first screen; presets are a step inside Add, so a
/// space never appears twice.
///
/// Chrome: Cancel + Done in the pinned `SheetHeader`. Done commits the draft (including which
/// space is "In use" — tapping a row only moves the badge until Done); Cancel discards the
/// not-yet-committed active switch. Deletes still persist at their confirm — a swipe-dismiss after
/// a delete must not silently resurrect the location — and the equipment step keeps committing on
/// every exit (save bar, back chevron, and the swipe-dismiss `onDisappear` backstop, guarded so a
/// brand-new not-yet-saved location isn't committed by a cancel-swipe). Those mid-draft persists
/// write `persistableActiveID` — the store's committed active id (or a pending equipment-step
/// "Train here") — never the list rows' staged `activeID`, so deleting or editing an unrelated
/// location can't smuggle a staged switch past Cancel.
///
/// The equipment step ends with "Weights I have" (``WorkoutWeightInventorySection``) for a space with
/// dumbbells, kettlebells or a barbell: the loads the planner may suggest there. It edits the same
/// draft and commits with the same exits as the equipment grid.
///
/// Adding a location never changes which one is ACTIVE: tapping a preset used to append it *and*
/// make it active, so merely peeking at "Home setup" and backing out re-pointed every future
/// suggestion at a gym the user doesn't train in — with no Save tapped and nothing said. The switch
/// is the row tap (badge moves, Done commits) or "Train here" on the equipment step; backing out
/// of a location that was never saved discards it.
///
/// In a household with its home gym on (step 3d) the equipment step has a switch, "This place is the household's". While it is on,
/// the step shows and edits the household's list in a draft of its own (``gymDraft``): the location in ``locations`` keeps its own
/// equipment, untouched, and the draft is saved with the same exits. Without a household the board is empty, and nothing here
/// differs from before.
struct WorkoutLocationSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var store: FernletStore

    /// Which of the sheet's three steps is showing: the saved-spaces list, the add-a-location
    /// step (presets + custom name), or the equipment checklist.
    ///
    /// Advancing to `.equipment` always sets `editingIndex` first, so the checklist always has a
    /// concrete location to edit.
    private enum Step { case location, add, equipment }

    @State private var step: Step = .location
    @State private var locations: [WorkoutLocation]
    @State private var activeID: UUID
    @State private var editingIndex: Int?
    /// The location an adder just appended, exactly as it was seeded. `leaveEquipmentStep()` compares
    /// against it so backing out of an untouched peek discards the location, while a location the
    /// user actually edited (equipment ticked, name changed) is committed rather than thrown away.
    @State private var newLocationSeed: WorkoutLocation?
    /// The equipment step's pending "Train here" switch. Set only by that button; committed by the
    /// equipment step's own exits (`commitEdits`), because "Save location" dismisses the whole
    /// sheet and a later Done may never come. The list rows' staged switch lives in `activeID`
    /// instead and belongs to Done/Cancel alone — mid-draft persists never write it
    /// (`persistableActiveID`).
    @State private var trainHereID: UUID?
    @State private var customName = ""
    @State private var pendingDestructiveAction: DestructiveConfirmation?
    /// The answer to the workout-space pin question, read once as the sheet opens (nil = not asked).
    @State private var pinAnswer: Bool? = WorldMapPreferences.rememberSpaces()
    /// The household's list as the person is changing it, while the equipment step shows the household's place.
    @State private var gymDraft: HouseholdGymDraft?
    /// A place just made from the household's card: it becomes the household's as it is first saved.
    @State private var gymNewPlaceID: UUID?
    /// What the household switch is asking.
    @State private var gymAsk: HouseholdGymAsk?
    /// What somebody else changed on the list while it is open here.
    @State private var gymChange = HouseholdGymListChange()
    /// World build: the sheet's paper and framed rows.
    @Environment(\.fernletFramedLook) private var look

    /// The sheet over `store`'s spaces; `startsAdding` opens it at the add step (the World map's "+ New space
    /// here", owner-approved 2026-12-01), `editing` at that space's equipment.
    init(store: FernletStore, startsAdding: Bool = false, editing: UUID? = nil) {
        self.store = store
        let locations = store.settings.workoutLocations
        _locations = State(initialValue: locations)
        _activeID = State(initialValue: store.settings.activeWorkoutLocation.id)
        let index = editing.flatMap { id in locations.firstIndex { $0.id == id } }
        _editingIndex = State(initialValue: index)
        _step = State(initialValue: index != nil ? .equipment : startsAdding ? .add : .location)
    }

    /// Two cards or tiles to a row (`comp-space-add`, `comp-space-equip`); one at the accessibility sizes,
    /// so a two-word piece of equipment keeps its whole name (T2-11).
    private func gridColumns(spacing: CGFloat) -> [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: count)
    }

    var body: some View {
        Group {
            switch step {
            case .location: locationStep
            case .add: addStep
            case .equipment: equipmentStep
            }
        }
        .background((look?.paper ?? Color.parchment).ignoresSafeArea())
        .destructiveConfirmation($pendingDestructiveAction)
        .onChange(of: gym.list) { _, list in takeInGymList(list) }
        .onChange(of: gym.place) { before, _ in gymPlaceChanged(from: before) }
        .onChange(of: gym.isOn) { _, isOn in if !isOn { forgetGym() } }
    }

    // MARK: - Location step (Your spaces)

    private var locationStep: some View {
        VStack(spacing: 0) {
            // Cancel + Done per the template (1c): Done commits the draft — including the active
            // switch a row tap staged — Cancel discards it. The subtitle is the explanatory
            // caption, and SheetHeader already drops it at accessibility sizes (1c·AX3).
            SheetHeader(
                title: "Your spaces",
                subtitle: "Suggestions only use what's here.",
                onCancel: { dismiss() },
                onDone: {
                    store.setWorkoutLocations(locations, activeID: activeID)
                    dismiss()
                }
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HouseholdGymLeftCard(household: store.household, places: locations)
                    if locations.isEmpty == false {
                        sectionHeader("Saved")
                        VStack(spacing: 10) {
                            ForEach(Array(locations.enumerated()), id: \.element.id) { index, location in
                                savedSpaceRow(location, index: index)
                            }
                        }
                    }

                    // `b1-pin-question`: asked once, here, until answered (never in a decoy session).
                    if WorkoutSpacePinQuestion.asks(answer: pinAnswer, decoy: store.duressSessionActive) {
                        WorkoutSpacePinQuestionCard { yes in
                            WorldMapPreferences.setRememberSpaces(yes)
                            pinAnswer = yes
                        }
                    }

                    if locations.count >= Self.maxLocations {
                        Text("You've saved \(Self.maxLocations) locations — remove one to add another.")
                            .font(.fernlet(.bubble))
                            .foregroundStyle(Color.slate)
                            .fernletWrappingText()
                    } else {
                        addLocationTile
                        // 1c·AX3: "the explanatory caption is the first thing to go" — the state
                        // caption renders only below accessibility sizes.
                        if !dynamicTypeSize.isAccessibilitySize {
                            savedStateCaption
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 10)
            }
        }
    }

    /// One saved row, wired to select (stage the active switch), edit, and delete.
    private func savedSpaceRow(_ location: WorkoutLocation, index: Int) -> some View {
        let shown = gym.shown(location, unit: userUnit)
        return SavedSpaceRow(
            location: shown,
            household: gym.householdName(of: location.id),
            isActive: location.id == activeID,
            summary: Self.equipmentSummary(shown),
            canDelete: locations.count > 1,
            onSelect: {
                // Draft semantics: the badge moves now, Done commits, Cancel reverts.
                activeID = location.id
            },
            onEdit: {
                // Edit equipment/name only — deliberately does NOT set `activeID`. It used to,
                // and because a later delete persists `activeID`, peeking at one location and
                // then deleting an unrelated one silently switched the user's active gym.
                editingIndex = index
                openGymDraft()
                step = .equipment
            },
            onDelete: { confirmRemoveLocation(index: index) }
        )
    }

    /// "Free weights, Machines, Cardio" — the categories this space has anything in, at most three.
    /// `static` so it is unit-testable without standing up the view.
    static func equipmentSummary(_ location: WorkoutLocation) -> String {
        EquipmentCategory.allCases
            .filter { location.selectedCount(in: $0) > 0 }
            .prefix(3)
            .map(\.label)
            .joined(separator: ", ")
    }

    /// The ONE "Add a location" tile the four always-shown preset cards collapsed into (MOVE-34);
    /// presets now live behind it, filtered to the ones not already saved.
    @ViewBuilder private var addLocationTile: some View {
        if let look {
            framedAddLocationTile(look)
        } else {
            plainAddLocationTile
        }
    }

    /// World build (`b1-pin-question`): the dashed ink card with the pixel plus in a sage tile, the
    /// Fraunces name and the pixel chevron.
    private func framedAddLocationTile(_ look: FernletFramedLook) -> some View {
        let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
        return Button { step = .add } label: {
            HStack(spacing: 14) {
                WorldSpriteView(sprite: WorldSprites.plus, scale: 3)
                    .frame(width: 36, height: 36)
                    .background(look.sage, in: RoundedRectangle(cornerRadius: 8))
                Text("Add a location")
                    .font(.custom(FernletFontName.frauncesSemiBold, size: 20, relativeTo: .title3))
                    .foregroundStyle(look.text)
                    .fernletWrappingText()
                Spacer(minLength: 0)
                FernletIcon(.chevron)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(16)
            .overlay(shape.strokeBorder(look.ink, style: StrokeStyle(lineWidth: FernletFramedLook.frameWidth, dash: [6, 5])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout.location.add")
    }

    private var plainAddLocationTile: some View {
        Button { step = .add } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.moss)
                    .frame(width: 34, height: 34)
                    .background(Color.moss.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
                Text("Add a location")
                    .font(.fernlet(.headerMedium))
                    .foregroundStyle(Color.bark)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.slate)
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .padding(16)
            .background(Color.cream.opacity(0.45), in: RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                    .foregroundStyle(Color.bark.opacity(0.22))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout.location.add")
    }

    /// The 1c state caption under the Add tile: how many spaces are saved and which presets are
    /// still behind Add ("2 spaces saved. Hotel gym and Home setup presets are behind Add.").
    ///
    /// Each half forks on its count in code — the `sessionMetaLine` / `deleteMessage` house
    /// pattern for singular copy — and the preset names interpolate as data: a template's `name`
    /// is the saved-vs-preset identity, so the sentence localizes around it, never through it.
    /// The caller hides this at accessibility sizes (1c·AX3).
    private var savedStateCaption: some View {
        (presetsBehindAddLine.map { Text("\(savedCountLine) \($0)") } ?? savedCountLine)
            .font(.fernlet(.bubble))
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
    }

    /// "2 spaces saved." — the caption's first sentence, forked so one space never reads plural.
    private var savedCountLine: Text {
        locations.count == 1
            ? Text("One space saved.")
            : Text("\(locations.count) spaces saved.")
    }

    /// "Hotel gym and Home setup presets are behind Add." — nil once every preset is saved.
    private var presetsBehindAddLine: Text? {
        let names = availableTemplates.map(\.displayName)
        guard let first = names.first else { return nil }
        if names.count == 1 { return Text("The \(first) preset is behind Add.") }
        let list = names.formatted(.list(type: .and))
        return Text("\(list) presets are behind Add.")
    }

    // MARK: - Add step (presets + custom)

    /// `comp-space-add` (approved 2026-10-25): "‹ Your spaces" and "Add a location"; the unsaved presets as
    /// framed cards two to a row, a line naming the ones already saved, then "Somewhere else": the framed
    /// name field and a small primary Add with a pixel plus, dim until the name has text.
    private var addStep: some View {
        VStack(spacing: 0) {
            YourSpacesStepHeader(title: "Add a location", titleText: String(localized: "Add a location")) {
                customName = ""
                step = .location
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if availableTemplates.isEmpty == false || gym.offersCard {
                        SectionLabel("Start from a preset")
                        LazyVGrid(columns: gridColumns(spacing: 10), spacing: 10) {
                            if gym.offersCard { HouseholdGymPresetCard(board: gym) { addHouseholdsGym() } }
                            ForEach(availableTemplates) { template in
                                YourSpacesPresetCard(template: template) { addFromTemplate(template) }
                            }
                        }
                    }
                    if let savedPresetsLine {
                        savedPresetsLine
                            .font(FernletFramedFont.note)
                            .foregroundStyle(look?.dim ?? Color.slate)
                            .fernletWrappingText()
                    }
                    SectionLabel("Somewhere else")
                    customLocationRow
                }
                .padding(16)
                .padding(.bottom, 10)
            }
        }
    }

    /// The presets not already saved. `makeLocation()` mints fresh UUIDs, so the template NAME is
    /// the only saved-vs-preset identity there is — which also makes a duplicate save impossible
    /// from here (a saved "Home setup" simply hides that preset).
    private var availableTemplates: [LocationTemplate] {
        let savedNames = Set(locations.map(\.name))
        return LocationTemplate.all.filter { savedNames.contains($0.name) == false }
    }

    /// "Full gym is already saved, so it isn't offered again." (`comp-space-add`): nil while every preset
    /// is still offered. Forked on the count, the names interpolated as data.
    private var savedPresetsLine: Text? {
        let savedNames = Set(locations.map(\.name))
        let saved = LocationTemplate.all.filter { savedNames.contains($0.name) }.map(\.displayName)
        guard let first = saved.first else { return nil }
        if saved.count == 1 { return Text("\(first) is already saved, so it isn't offered again.") }
        return Text("\(saved.formatted(.list(type: .and))) are already saved, so they aren't offered again.")
    }

    /// "Somewhere else": the framed Location name field and Add (a small primary with a pixel plus),
    /// stacked at the accessibility sizes.
    private var customLocationRow: some View {
        let isBlank = customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            TextField("Location name", text: $customName, prompt: .fieldPrompt("Location name"))
                .sheetTextInput()
                .submitLabel(.done)
                .onSubmit { addCustomLocation() }
            Button { addCustomLocation() } label: {
                HStack(spacing: 6) {
                    WorldSpriteView(sprite: WorldSprites.plus, scale: 2, tint: WorldPalette.onAccent)
                    Text("Add")
                }
            }
            .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
            .disabled(isBlank)
            .accessibilityIdentifier("workout.location.addCustom")
        }
    }

    // MARK: - Equipment step

    /// `comp-space-equip` and `comp-space-weights` (approved 2026-10-25): "‹ Your spaces" and "Equipment";
    /// the name chip, "What's available?" with its count and Train here; each category's framed tiles; for a
    /// space with free weights, "Weights I have" in one frame; "Save location" pinned in its bar.
    private var equipmentStep: some View {
        VStack(spacing: 0) {
            YourSpacesStepHeader(title: "Equipment", titleText: String(localized: "Equipment")) { leaveEquipmentStep() }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    equipmentIntro
                    equipmentChecklist
                        .disabled(isGymHeld)
                        .opacity(isGymHeld ? 0.55 : 1)
                    if isGymShown { HouseholdNote(text: Text(HouseholdGymCopy.onlyTheRoom)) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }

            YourSpacesSaveBar {
                commitEdits()
                dismiss()
            }
        }
        .householdGymPrompt($gymAsk, household: gym.household, place: editingLocation?.displayedName ?? "") { answerGym($0) }
        .onAppear { openGymDraft() }
        // Commit name + equipment edits on ANY exit from this step — including a swipe-dismiss, which
        // routes through neither the save bar nor the Back, so an edited-but-unsaved rename used
        // to evaporate exactly the way a delete once did. Guarded to fire only for a location that
        // already exists in the store (compare by id): a brand-new location added at this step lives
        // only in local @State until its save bar is tapped, so committing it on a cancel-swipe would
        // persist a location the user was still deciding on and break the "add commits at the save bar"
        // contract. A deleted row isn't in the store either, so this can never resurrect one. Committing
        // here and then again at a save bar / Back writes the same rows, so it stays idempotent.
        .onDisappear {
            if let editing = editingLocation,
               store.settings.workoutLocations.contains(where: { $0.id == editing.id }) {
                commitEdits()
            }
        }
    }

    /// Every category's tiles, then the weights.
    private var equipmentChecklist: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(EquipmentCategory.allCases) { category in
                equipmentCategorySection(category)
            }
            // "Weights I have": optional, below the grid, only for free-weight spaces.
            if let shown = shownLocation, WorkoutWeightInventorySection.applies(to: shown) {
                WorkoutWeightInventorySection(
                    weights: isGymShown ? gymWeightsBinding : editingWeightsBinding, capabilities: shown.capabilities,
                    userUnit: userUnit, shared: gymOtherWeights
                )
            }
        }
    }

    /// The name chip (tap it to rename), then "What's available?" in Fraunces with "5 selected" in moss
    /// ink, and Train here (or "Training here" with a check) at its end.
    private var equipmentIntro: some View {
        VStack(alignment: .leading, spacing: 14) {
            YourSpacesNameChip(name: editingNameBinding)
            householdSwitch
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What's available?")
                        .font(.custom(FernletFontName.frauncesSemiBold, size: 24, relativeTo: .title2))
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fernletWrappingText()
                    Text("\(shownLocation?.ownedEquipment.count ?? 0) selected")
                        .font(.custom(FernletFontName.dmSansBold, size: 13.5, relativeTo: .footnote))
                        .foregroundStyle(WorldPalette.mossInk)
                }
                Spacer(minLength: 8)
                activeLocationControl
            }
        }
        .padding(.top, 4)
    }

    /// The explicit "this is where I train" switch, and the quiet state when it already is.
    ///
    /// Adding a location no longer flips `activeID` behind the user's back, so this is where the
    /// switch is actually made — beside the equipment it's being made about.
    @ViewBuilder private var activeLocationControl: some View {
        if let editing = editingLocation {
            if editing.id == activeID {
                HStack(spacing: 6) {
                    WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: WorldPalette.mossInk)
                    Text("Training here")
                        .font(FernletFramedFont.buttonSmall)
                }
                .foregroundStyle(WorldPalette.mossInk)
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("workout.location.isActive")
            } else {
                Button("Train here") {
                    activeID = editing.id
                    // Unlike a list-row tap, this switch commits with THIS step's exit
                    // (`commitEdits`): "Save location" dismisses the whole sheet, so there is
                    // no later Done to carry it.
                    trainHereID = editing.id
                }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityHint("Plans your workouts around this space")
                .accessibilityIdentifier("workout.location.makeActive")
            }
        }
    }

    /// One category: its label with the moss square and "2 of 5", then its tiles two to a row.
    private func equipmentCategorySection(_ category: EquipmentCategory) -> some View {
        let items = GymEquipment.allCases.filter { $0.category == category }
        let selected = shownLocation?.selectedCount(in: category) ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(verbatim: category.label)
                Spacer(minLength: 8)
                Text("\(selected) of \(items.count)")
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
            LazyVGrid(columns: gridColumns(spacing: 8), spacing: 8) {
                ForEach(items) { item in
                    YourSpacesEquipmentTile(name: item.displayName,
                                            isSelected: shownLocation?.ownedEquipment.contains(item) ?? false) {
                        toggle(item)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private var editingLocation: WorkoutLocation? {
        guard let index = editingIndex, locations.indices.contains(index) else { return nil }
        return locations[index]
    }

    /// Writes straight into the edited location's name. The setter is guarded rather than force-indexed:
    /// `editingIndex` can outlive the row it points at (a delete shifts every later index down), and a
    /// binding that trapped on a stale index would crash the sheet instead of ignoring a dead keystroke.
    ///
    /// A blank name is allowed WHILE typing — clearing the field to retype is normal — and is repaired on
    /// commit, not by fighting the user's keystrokes mid-edit.
    ///
    /// The field shows a built-in location's name in the user's language (`displayedName`) and saves
    /// through `savedName(editing:)`, so text left as drawn keeps the stored English name — the name
    /// the presets list and the trainer export read.
    private var editingNameBinding: Binding<String> {
        Binding(
            get: { editingLocation?.displayedName ?? "" },
            set: { newValue in
                guard let index = editingIndex, locations.indices.contains(index) else { return }
                locations[index].name = locations[index].savedName(editing: newValue)
            }
        )
    }

    /// Writes straight into the edited location's weights, guarded like ``editingNameBinding``. Setting
    /// them here also drops an entry a newer build wrote that this one couldn't read: the last editor
    /// wins, as with every parked value.
    private var editingWeightsBinding: Binding<WorkoutWeightInventory> {
        Binding(
            get: { editingLocation?.weights ?? WorkoutWeightInventory() },
            set: { newValue in
                guard let index = editingIndex, locations.indices.contains(index) else { return }
                locations[index].weights = newValue
                locations[index].unreadableWeights = nil
            }
        )
    }

    /// Falls back to a usable name if the field was left blank, so a half-finished rename can't produce
    /// an unlabelled card the user can't tell apart from the others.
    private func repairBlankName() {
        guard let index = editingIndex, locations.indices.contains(index) else { return }
        if locations[index].name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            locations[index].name = "Location \(index + 1)"
        }
    }

    /// The active id a MID-DRAFT persist may write (a delete's confirm, an equipment edit's
    /// commit): a pending equipment-step "Train here" if one exists, else the store's COMMITTED
    /// active id — never the list rows' staged `activeID`, which only Done commits and Cancel
    /// reverts. Falls back to a surviving row only when the committed space itself is gone from
    /// the draft (it was just deleted).
    private var persistableActiveID: UUID {
        if let trainHereID, locations.contains(where: { $0.id == trainHereID }) {
            return trainHereID
        }
        let committed = store.settings.activeWorkoutLocation.id
        if locations.contains(where: { $0.id == committed }) { return committed }
        return locations.first?.id ?? activeID
    }

    /// Repairs a blank name and persists, so leaving the equipment step commits the edit regardless of
    /// HOW the user leaves it. Both exits (Save location, back chevron) go through here, so a rename
    /// can't be lost to a swipe-dismiss the same way a delete could — the bug this whole change is about.
    /// Persists `persistableActiveID`, not the staged `activeID`: an equipment edit's commit must not
    /// carry a list-row active switch into the store (the same silent-switch leak the `onEdit` comment
    /// records for deletes), while an explicit "Train here" on THIS step does commit here.
    private func commitEdits() {
        repairBlankName()
        store.setWorkoutLocations(locations, activeID: persistableActiveID)
        commitGym()
        // Persisted, so it is no longer a brand-new draft the back chevron may discard.
        newLocationSeed = nil
        // A committed "Train here" is the store's active id now; the pending marker is spent.
        trainHereID = nil
    }

    /// Whether the location being edited already exists in the store. A brand-new one lives only in
    /// local `@State` until its "Save location" bar is tapped.
    private var editingLocationIsSaved: Bool {
        guard let editing = editingLocation else { return false }
        return store.settings.workoutLocations.contains { $0.id == editing.id }
    }

    /// The back chevron. An existing location commits its edits (that is what makes a rename survive a
    /// later swipe-dismiss); a brand-new one is DISCARDED only while it is still exactly as the adder
    /// seeded it, because opening a preset to look at its equipment is a peek, not a decision to keep
    /// it. The moment the user ticks or unticks anything (or renames it) that is real work, and the
    /// chevron commits it rather than deleting it out from under them.
    private func leaveEquipmentStep() {
        if editingLocationIsSaved {
            commitEdits()
        } else if let index = editingIndex, locations.indices.contains(index) {
            if locations[index] == newLocationSeed, gymDraft?.hasChanges != true {
                let discarded = locations.remove(at: index)
                // Never leave `activeID` (or a pending "Train here") pointing at a location
                // that no longer exists.
                if trainHereID == discarded.id { trainHereID = nil }
                if activeID == discarded.id { activeID = store.settings.activeWorkoutLocation.id }
            } else {
                commitEdits()
            }
        }
        newLocationSeed = nil
        editingIndex = nil
        closeGymDraft()
        step = .location
    }

    private func sectionHeader(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.fernlet(.labelSmall))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(Color.slate)
    }

    private func toggle(_ item: GymEquipment) {
        guard !isGymShown else {
            gymDraft?.toggle(item)
            return
        }
        guard let index = editingIndex, locations.indices.contains(index) else { return }
        if locations[index].ownedEquipment.contains(item) {
            locations[index].ownedEquipment.remove(item)
        } else {
            locations[index].ownedEquipment.insert(item)
        }
    }

    /// R3: the saved-location list is fed by repeated user adds and persisted, so it carries an
    /// explicit cap at the point the input enters (both adders guard on it, and the add tile hides).
    private static let maxLocations = 12

    // Neither adder touches `activeID`: adding a place you sometimes train must not silently move
    // your training there. "Train here" on the equipment step (or tapping the saved row) does that.
    private func addFromTemplate(_ template: LocationTemplate) {
        guard locations.count < Self.maxLocations else { return }
        let location = template.makeLocation()
        locations.append(location)
        editingIndex = locations.count - 1
        newLocationSeed = location
        step = .equipment
    }

    private func addCustomLocation() {
        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.isEmpty == false, locations.count < Self.maxLocations else { return }
        let location = WorkoutLocation(name: name, ownedEquipment: [])
        locations.append(location)
        editingIndex = locations.count - 1
        newLocationSeed = location
        customName = ""
        step = .equipment
    }

    /// Deleting a location throws away the equipment the user checked off for it, and there is no undo,
    /// so it routes through the house destructive-confirmation pattern like every other irreversible
    /// action rather than firing straight off a tap.
    private func confirmRemoveLocation(index: Int) {
        guard locations.indices.contains(index) else { return }
        let location = locations[index]
        pendingDestructiveAction = DestructiveConfirmation(
            title: "Delete \(location.displayedName)?",
            message: Self.deleteMessage(equipmentCount: location.ownedEquipment.count),
            confirmLabel: "Delete",
            auditEvent: "workout.location.deleteConfirmed",
            tone: .ask,
            perform: { removeLocation(index: index) }
        )
    }

    /// The delete-confirm body. Pluralizes and special-cases zero, so the one dialog where copy matters
    /// most doesn't read "the 1 pieces" or "the 0 pieces" — an empty custom location is one Add-then-back
    /// away. `static` so it can be unit-tested without standing up the view.
    static func deleteMessage(equipmentCount count: Int) -> LocalizedStringKey {
        // Three WHOLE sentences rather than one sentence with a spliced-in clause. The clause
        // version could never be a catalog key (a `String` built at runtime is invisible to the
        // harvester), and even as a `%@` argument it would hand a translator a fragment they
        // cannot reorder, decline or agree with the rest of the sentence — which is most of the
        // languages this app will ever ship in.
        switch count {
        case 0:
            "This deletes the location and its equipment setup. Your logged workouts are not affected."
        case 1:
            "This deletes the location and the 1 piece of equipment you picked for it. Your logged workouts are not affected."
        default:
            "This deletes the location and the \(count) pieces of equipment you picked for it. Your logged workouts are not affected."
        }
    }

    private func removeLocation(index: Int) {
        guard locations.count > 1, locations.indices.contains(index) else { return }
        let removed = locations.remove(at: index)
        if trainHereID == removed.id { trainHereID = nil }
        if activeID == removed.id { activeID = persistableActiveID }
        // Persist NOW, not at "Done". `locations` is @State seeded from the store at init, so every
        // mutation here is local until Done or a save bar is tapped — and every step of this sheet can
        // be swipe-dismissed. A delete that only edited @State looked like it worked and then silently
        // came back on the next open, which is the worst shape for a destructive action: the user
        // believes it's gone. Add/edit still commit at their save bars, where the user has an explicit
        // "I'm finished" moment; a delete's moment is the confirm they just tapped.
        //
        // The persisted active id is `persistableActiveID` — the store's committed one — never the
        // staged `activeID`: this confirm committed the DELETE, while the badge a row tap moved still
        // waits for Done and reverts on Cancel (the onEdit comment's silent-switch bug, delete edition).
        store.setWorkoutLocations(locations, activeID: persistableActiveID)
    }
}

// MARK: - The household's home gym (step 3d)

private extension WorkoutLocationSetupView {
    /// The home gym as it stands; empty with no household, with the home gym off here and in a decoy.
    var gym: HouseholdGymBoard { store.household.gym }

    /// The person's own unit, for a list that has none yet.
    var userUnit: LoadUnit { WorkoutLoadContextBuilder.defaultUnit(for: .current) }

    /// Whether the place being edited is the household's, or becomes it as it is saved.
    var isEditingHouseholds: Bool {
        guard gym.isOn, let id = editingLocation?.id else { return false }
        return gym.isHouseholds(id) || id == gymNewPlaceID
    }

    /// Whether the equipment step shows the household's list.
    var isGymShown: Bool { isEditingHouseholds && gymDraft != nil }

    /// Whether the household's list can be looked at and not changed.
    var isGymHeld: Bool { isGymShown && gym.hold != nil }

    /// The place as the equipment step draws it: with the household's list where that is shown, else as it is.
    var shownLocation: WorkoutLocation? {
        guard var location = editingLocation, isGymShown, let draft = gymDraft else { return editingLocation }
        location.ownedEquipment = draft.equipment
        location.weights = draft.weights
        return location
    }

    var gymWeightsBinding: Binding<WorkoutWeightInventory> {
        Binding(get: { gymDraft?.weights ?? WorkoutWeightInventory() }, set: { gymDraft?.weights = $0 })
    }

    var gymOtherWeights: HouseholdGymOtherWeights? {
        guard isGymShown, let draft = gymDraft else { return nil }
        return HouseholdGymOtherWeights(draft) { gymDraft?.removeOther($0) }
    }

    /// Whether the place has a list of its own to go back to.
    var hasOwnGymList: Bool { gymNewPlaceID == nil && gym.placeHasOwnList }

    /// The switch and the one notice under it, where this place can be the household's.
    @ViewBuilder var householdSwitch: some View {
        if let id = editingLocation?.id, gym.offersSwitch(for: id) {
            HouseholdGymSwitchCard(board: gym, hasOwn: hasOwnGymList,
                                   isOn: Binding(get: { isEditingHouseholds }, set: { $0 ? askToTurnGymOn() : askToTurnGymOff() }))
            if isGymShown {
                HouseholdGymNoticeCard(notice: .shown(gym, changed: gymChange), board: gym, device: store.household.model.thisWord,
                                       keepsMine: gymDraft?.hasChanges == true, closeChanged: closeGymChange) {
                    store.household.gymActions.closeNews()
                }
            }
        }
    }

    // MARK: The switch

    func askToTurnGymOn() {
        guard let own = editingLocation.map({ HouseholdGymList($0) }) else { return }
        gymAsk = .turningOn(own: own, board: gym)
        // Both lists are empty: there is nothing to ask.
        if gymAsk == nil { answerGym(.on(.asItIs)) }
    }

    func askToTurnGymOff() {
        guard let location = editingLocation else { return }
        gymAsk = .turningOff(own: HouseholdGymList(location), hasOwn: hasOwnGymList)
    }

    /// An answer acts at once: what is unsaved here is saved first, the place itself too.
    func answerGym(_ answer: HouseholdGymAnswer) {
        guard gym.isOn, let location = editingLocation else { return }
        commitEdits()
        switch answer {
        case .on(let start):
            var list = gym.list
            if case .adding(let more) = start { list = list.adding(more).bounded() }
            // A place with nothing of its own has no list to go back to: it keeps a copy, as one made from the card does.
            store.household.gymActions.turnOn(location.id, HouseholdGymList(location) != HouseholdGymList() || location.unreadableWeights != nil, start)
            gymDraft = HouseholdGymDraft(list, unit: userUnit)
            gymChange = HouseholdGymListChange()
        case .off:
            store.household.gymActions.turnOff()
            closeGymDraft()
            takeInOwnList(of: location.id)
        }
    }

    // MARK: The draft

    /// Opens the household's list for the place being edited, where it is the household's and isn't open yet.
    func openGymDraft() {
        guard isEditingHouseholds, gymDraft == nil else { return }
        gymDraft = HouseholdGymDraft(gym.list, unit: userUnit)
    }

    func closeGymDraft() {
        gymDraft = nil
        gymNewPlaceID = nil
        gymChange = HouseholdGymListChange()
    }

    /// Saves the household's part with the rest of the step: a place from the card becomes the household's, and only what the
    /// person changed is written.
    func commitGym() {
        guard isEditingHouseholds, let id = editingLocation?.id else { return }
        if gymNewPlaceID == id {
            store.household.gymActions.turnOn(id, false, .asItIs)
            gymNewPlaceID = nil
        }
        guard let draft = gymDraft, draft.hasChanges, gym.hold == nil else { return }
        store.household.gymActions.save(draft.base, draft.list)
        gymDraft = HouseholdGymDraft(draft.list, unit: userUnit)
    }

    /// Somebody else's change comes into the open list, and is said once.
    func takeInGymList(_ list: HouseholdGymList) {
        guard isGymShown, var draft = gymDraft else { return }
        let changes = draft.rebase(onto: list)
        gymDraft = draft
        guard !changes.isEmpty else { return }
        gymChange.take(changes, bar: list.bar)
        guard !gymChange.isEmpty else { return }
        let said = HouseholdGymWording.changed(gymChange, keepsMine: draft.hasChanges)
        let title = AddressedCopy.plain(HouseholdGymCopy.changedTitle)
        FernletAnnouncer.system.announce(.status, resolved: "\(title). \(said)")
    }

    /// Closes "This list just changed", and New here with it, which would say the same once more.
    func closeGymChange() {
        if Set(gym.news).isSubset(of: gymChange.added) { store.household.gymActions.closeNews() }
        gymChange = HouseholdGymListChange()
    }

    /// A place stopped being the household's, here or anywhere: it may have a copy of the list now, which this sheet must not
    /// save over with the equipment it read as it opened.
    func gymPlaceChanged(from before: UUID?) {
        if let before, before != gym.place { takeInOwnList(of: before) }
        if isEditingHouseholds { openGymDraft() } else if gymDraft != nil { forgetGym() }
    }

    /// Reads one place's own equipment again from what is saved.
    func takeInOwnList(of id: UUID) {
        guard let index = locations.firstIndex(where: { $0.id == id }),
              let saved = store.settings.workoutLocations.first(where: { $0.id == id }) else { return }
        locations[index].ownedEquipment = saved.ownedEquipment
        locations[index].unknownEquipmentTokens = saved.unknownEquipmentTokens
        locations[index].weights = saved.weights
        locations[index].unreadableWeights = saved.unreadableWeights
    }

    /// Nothing of the household stays up once it is off the screens.
    func forgetGym() {
        gymAsk = nil
        closeGymDraft()
    }

    /// The household's card: a place of the person's own name for it, with nothing of its own. Like a preset it is saved at Save
    /// location, and only then becomes the household's.
    func addHouseholdsGym() {
        guard gym.offersCard, locations.count < Self.maxLocations else { return }
        let location = HouseholdGymNewPlace.make(notIn: locations)
        locations.append(location)
        editingIndex = locations.count - 1
        newLocationSeed = location
        gymNewPlaceID = location.id
        gymDraft = HouseholdGymDraft(gym.list, unit: userUnit)
        step = .equipment
    }
}

/// One saved row on the "Your spaces" list (MOVE-34): name, item count with an equipment summary,
/// the "In use" badge on the active space, and the edit / delete chips.
///
/// Tapping the row stages the active switch (the badge moves; the sheet's Done commits it). At
/// accessibility sizes the badge moves under the name instead of competing for its line, and the
/// summary drops to the count alone (1c·AX3).
private struct SavedSpaceRow: View {
    let location: WorkoutLocation
    /// The household whose equipment list the space uses, by name; nil for every other space.
    let household: String?
    let isActive: Bool
    /// "Free weights, Machines, Cardio" — empty when nothing is ticked.
    let summary: String
    /// The last space can't be deleted — there'd be nothing to fall back to.
    let canDelete: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 10) {
                Group {
                    if look != nil {
                        WorldSpriteView(sprite: WorldSprites.pin, scale: 3)
                    } else {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 18))
                            .foregroundStyle(Color.moss)
                    }
                }
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    if dynamicTypeSize.isAccessibilitySize {
                        Text(location.displayedName)
                            .font(.fernlet(.headerMedium))
                            .foregroundStyle(Color.bark)
                        if isActive { inUseBadge }
                    } else {
                        HStack(spacing: 8) {
                            Text(location.displayedName)
                                .font(.fernlet(.headerMedium))
                                .foregroundStyle(Color.bark)
                            if isActive { inUseBadge }
                        }
                    }
                    if let household { HouseholdGymNameLine(household: household) }
                    metaLine
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                }
                Spacer(minLength: 8)
                if canDelete {
                    LocationCardChip(systemImage: "trash", tint: Color.terracottaInk) { onDelete() }
                        .accessibilityLabel("Delete \(location.displayedName)")
                        .accessibilityIdentifier("workout.location.delete")
                }
                LocationCardChip(systemImage: "pencil", tint: Color.slate) { onEdit() }
                    .accessibilityLabel("Edit \(location.displayedName)")
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(14)
            .modifier(SavedSpaceRowFrame(isActive: isActive))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("workout.location.card")
        .accessibilityHint("Suggestions will use this space")
        // T1-5: a hand-rolled selection row — "In use" is otherwise a badge in the label only,
        // not a state VoiceOver announces the way `.isSelected` does.
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .fernletContextMenu {
            if canDelete {
                FernletMenuButton("Remove", role: .destructive, action: onDelete, icon: {
                    WorldSpriteView(sprite: WorldSprites.bin, scale: 2, tint: Color.terracottaInk)
                })
            }
        }
    }

    /// "22 items · Free weights, Machines, Cardio"; count only at accessibility sizes (1c·AX3).
    /// A `Text` so "items" localizes — the equipment summary interpolates as data.
    private var metaLine: Text {
        let count = location.ownedEquipment.count
        guard !dynamicTypeSize.isAccessibilitySize, !summary.isEmpty else {
            return Text("\(count) items")
        }
        return Text("\(count) items · \(summary)")
    }

    @ViewBuilder private var inUseBadge: some View {
        if let look {
            // `b1-pin-question`: a framed sage tag in the link ink.
            Text("In use")
                .font(FernletFramedFont.tag)
                .foregroundStyle(look.link)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(look.sage, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
        } else {
            Text("In use")
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.moss)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.moss.opacity(0.14), in: Capsule())
        }
    }

    @Environment(\.fernletFramedLook) private var look
}

/// A saved space's card: World build, framed paper with the accent frame on the space in use
/// (`b1-pin-question`); today, cream with a moss edge on the active one.
private struct SavedSpaceRowFrame: ViewModifier {
    let isActive: Bool
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        if let look {
            let shape = RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius, style: .continuous)
            content
                .background(look.paper, in: shape)
                .overlay(shape.strokeBorder(isActive ? look.accent : look.ink, lineWidth: isActive ? 3 : FernletFramedLook.frameWidth))
                .background { shape.fill(look.shadow).offset(y: 3) }
        } else {
            content
                .background(Color.cream, in: RoundedRectangle(cornerRadius: 18))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(isActive ? Color.moss.opacity(0.5) : Color.bark.opacity(0.07), lineWidth: isActive ? 2 : 1)
                )
        }
    }
}

/// One trailing action chip on a saved-location row (delete / edit).
///
/// The glyph stays ~26pt; the frame + contentShape expand only the tap target to Apple's 44pt
/// minimum, so a near-miss doesn't fall through to the row button underneath. Accessibility label
/// and identifier stay at the call site, where each chip names itself.
private struct LocationCardChip: View {
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .padding(6)
                .background(Color.parchment.opacity(0.8), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
