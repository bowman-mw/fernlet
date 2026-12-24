import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI
import UIKit

// The recipe page's sections in the one design language: `b2-recipe-detail` (draft 3) on top and
// `b3-recipe-notes` (draft 2) at the bottom, one page (approved 2026-10-24). ``RecipeDetailView`` owns
// the data and the actions; these draw them.

/// The page's first card: the photo slot beside the name and its yield (`b2-recipe-detail`, inspired by
/// the owner's "look at stardew valley" note). At accessibility sizes the photo sits above the name.
struct RecipePageHeaderCard<PhotoSlot: View>: View {
    let name: String
    let yieldLine: Text
    /// Whose it is, in a household (step 2d); nil draws today's card.
    var tag: HouseholdRecipePage?
    @ViewBuilder let photoSlot: () -> PhotoSlot
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                             : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        FernletCard {
            layout {
                photoSlot()
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: name)
                        .font(RecipeType.pageTitle)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    yieldLine
                        .font(FernletFramedFont.bodyBold)
                        .foregroundStyle(look?.dim ?? Color.slate)
                    if let tag, let line = tag.tagLine {
                        HouseholdRecipeChip(face: tag.tagLook, isMe: tag.tagIsMine, text: Text(line)).padding(.top, 2)
                            .accessibilityIdentifier("recipe.household.tag")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The 110-pt photo slot: a dashed "Add photo" square with the pixel camera, or the person's own photo
/// with a small framed ✕ to delete it. Either opens the camera or the library (``PhotoCaptureControl``).
struct RecipePhotoSlot: View {
    let photo: UIImage?
    let onCamera: (UIImage) -> Void
    let onLibraryData: (Data) -> Void
    let onLibraryFailed: () -> Void
    let onDelete: () -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            PhotoCaptureControl(onCameraCapture: onCamera, onLibraryPickData: { data, _ in onLibraryData(data) },
                                onLibraryPickFailed: onLibraryFailed, allowsLibraryChoice: true) {
                slotFace
            }
            .accessibilityIdentifier(photo == nil ? "recipeDetail.addPhoto" : "recipeDetail.replacePhoto")
            if photo != nil {
                Button(action: onDelete) {
                    FernletIcon(.close, scale: 2)
                        .frame(width: 28, height: 28)
                        .background(look?.raised ?? Color.cream, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(look?.ink ?? Color.bark, lineWidth: 2))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: 8, y: 8)
                .accessibilityLabel("Delete this recipe photo")
                .accessibilityIdentifier("recipeDetail.deletePhoto")
            }
        }
        .frame(width: 110, height: 110)
    }

    @ViewBuilder private var slotFace: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        if let photo {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .accessibilityIgnoresInvertColors()
                .frame(width: 110, height: 110)
                .clipShape(shape)
                .overlay(shape.strokeBorder(look?.ink ?? Color.clear, lineWidth: 2))
        } else {
            VStack(spacing: 6) {
                // At the accessibility sizes the words alone fill the slot; the camera would ride its edge.
                if !dynamicTypeSize.isAccessibilitySize {
                    WorldSpriteView(sprite: WorldSprites.camera, scale: 3)
                }
                Text("Add photo")
                    .font(FernletFramedFont.rowDetailBold)
                    .foregroundStyle(look?.link ?? Color.moss)
                    .multilineTextAlignment(.center)
                    // The slot stays 110 pt; at the largest sizes the words shrink rather than cut off.
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 6)
            }
            .frame(width: 110, height: 110)
            .overlay(shape.strokeBorder(look?.ink ?? Color.moss, style: StrokeStyle(lineWidth: 2, dash: [6, 5])))
            .contentShape(shape)
        }
    }
}

/// "Each serving gives" (`b2-recipe-detail`): one framed tile per macro with its pixel art, "+16g" and
/// its name, then the whole recipe's line and any web-estimate caveat under them.
struct RecipeServingCard: View {
    let perServing: MacroTotals
    var showsCalories = false
    /// The whole recipe's line; nil for a product, which is one serving.
    var totalsLine: Text?
    var estimateNote: WebImportEstimateNote?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = dynamicTypeSize.isAccessibilitySize ? 1 : (showsCalories ? 4 : 3)
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Each serving gives")
                // Not lazy: every tile is built at every text size, and keeps its identity when the
                // columns change (``EqualColumnGrid``), so the audit's text-size pass can follow it. It takes
                // fewer columns where a name would break ("Carbohidratos" at xxxL, or with calories shown).
                EqualColumnGrid(columns: columns, horizontalSpacing: 8, verticalSpacing: 8) {
                    tile(WorldSprites.drumstick, value: Text("+\(perServing.protein)g"), name: String(localized: "Protein"))
                    tile(WorldSprites.wheat, value: Text("+\(perServing.carbs)g"), name: String(localized: "Carbs"))
                    tile(WorldSprites.fatDrop, value: Text("+\(perServing.fat)g"), name: String(localized: "Fat"))
                    if showsCalories {
                        tile(WorldSprites.stampMed, value: Text("\(perServing.calories)"), name: String(localized: "Calories"))
                    }
                }
                if let totalsLine {
                    totalsLine
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let estimateNote { estimateNote }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A tile's margin beside its words.
    private static let tileMargin: CGFloat = 4

    private func tile(_ sprite: WorldSprite, value: Text, name: String) -> some View {
        VStack(spacing: 2) {
            WorldSpriteView(sprite: sprite, scale: 3)
            value
                .font(FernletFramedFont.button)
                .foregroundStyle(look?.text ?? Color.bark)
            Text(verbatim: name)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .padding(.horizontal, Self.tileMargin)
        // The frame rule (`ref-frames-recipe`): inside the card the tile keeps its tint, not a frame.
        .fernletFrameRulePiece(.tile, fill: look?.raised ?? Color.cream, cornerRadius: 8)
        .accessibilityElement(children: .combine)
        .keepsWholeWords(name, font: FernletFramedFont.rowDetail, beside: 2 * Self.tileMargin)
    }
}

/// The page's three secondaries under Start cooking (`b2-recipe-detail`): Log it (the amount over the
/// meal types, ``RecipeLogMenu``), Share and Edit, each a framed button with its pixel icon.
///
/// Three equal thirds while the widest word fits a third, each button dropping its icon where the
/// third holds only the word (a longer language, "Registrarlo"); then one above the other, as at the
/// accessibility sizes. Never a word cut off inside a button.
///
/// One layout over the same three buttons at every size (`EqualColumnsOrStackLayout`), and only the
/// decorative icon comes and goes: the buttons and their words keep their identity, so the audit's
/// text-size pass follows them instead of finding them gone (it reported "Log it", "Share" and "Edit"
/// as clipped and not scaling while three `ViewThatFits` branches swapped them, 2026-11-30).
struct RecipePageActions: View {
    let subject: AmountSubject
    let onLog: (MealType, ChosenAmount) -> Void
    /// Opens the amount sheet on the amount chosen so far.
    let onOther: (ChosenAmount) -> Void
    let onShare: () -> Void
    let onEdit: () -> Void
    /// Whether the third button is My version: the recipe is somebody else's in a household (step 2d).
    var makesAVersion = false

    /// What a button gives back by dropping its icon: the 18-pt sprite and the 7-pt gap.
    static let iconWidth: CGFloat = 25

    var body: some View {
        Group {
            if makesAVersion {
                // "My version" is longer than a third of a phone: each button gets what its words need.
                RecipeActionsByNeedLayout(spacing: 8, iconWidth: Self.iconWidth) {
                    logAndShare
                    Button(action: onEdit) { Text(HouseholdRecipeCopy.myVersion).fixedSize().frame(maxWidth: .infinity) }
                        .layoutValue(key: RecipeActionsByNeedLayout.HasIcon.self, value: false)
                        .accessibilityIdentifier("recipeDetail.myVersion")
                }
            } else {
                EqualColumnsOrStackLayout(spacing: 8, shrinkableWidth: Self.iconWidth) {
                    logAndShare
                    Button(action: onEdit) { label(Text("Edit"), sprite: WorldSprites.pen) }
                        .accessibilityIdentifier("recipeDetail.edit")
                }
            }
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
    }

    @ViewBuilder private var logAndShare: some View {
        RecipeLogMenu(subject: subject, title: Text("Log it"), spokenLabel: Text("Log this recipe"), size: .regular,
                      showsPlus: true, fillsWidth: true, identifier: "recipeDetail.log", onLog: onLog, onOther: onOther)
        Button(action: onShare) { label(Text("Share"), sprite: WorldSprites.share) }
            .accessibilityIdentifier("recipeDetail.share")
    }

    private func label(_ title: Text, sprite: WorldSprite) -> some View {
        HStack(spacing: 7) {
            RecipeDroppableIcon { WorldPlaqueIcon(sprite: sprite, scale: 2) }
            title.fixedSize()
        }
        .frame(maxWidth: .infinity)
    }
}

/// Buttons beside each other, each as wide as its words need and an equal part of what is left; one under another where
/// their words don't fit. A button may drop its icon (``RecipeDroppableIcon``) unless it says it has none.
struct RecipeActionsByNeedLayout: Layout {
    /// Whether a button has an icon it can drop.
    struct HasIcon: LayoutValueKey {
        static let defaultValue = true
    }

    var spacing: CGFloat
    var iconWidth: CGFloat

    /// Each button's width in `width`, or nil when they stack.
    private func widths(in width: CGFloat?, subviews: Subviews) -> [CGFloat]? {
        guard let width, !subviews.isEmpty else { return nil }
        let needs = subviews.map { $0.sizeThatFits(.unspecified).width - ($0[HasIcon.self] ? iconWidth : 0) }
        let free = width - spacing * CGFloat(subviews.count - 1) - needs.reduce(0, +)
        return free < 0 ? nil : needs.map { $0 + free / CGFloat(subviews.count) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let gaps = spacing * CGFloat(max(subviews.count - 1, 0))
        guard let width = proposal.width else {
            let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
            return CGSize(width: ideals.map(\.width).reduce(gaps, +), height: ideals.map(\.height).max() ?? 0)
        }
        guard let widths = widths(in: width, subviews: subviews) else {
            let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
            return CGSize(width: width, height: heights.reduce(gaps, +))
        }
        let heights = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var origin = bounds.origin
        guard let widths = widths(in: bounds.width, subviews: subviews) else {
            for subview in subviews {
                let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
                origin.y += height + spacing
            }
            return
        }
        for (subview, width) in zip(subviews, widths) {
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: width, height: bounds.height))
            origin.x += width + spacing
        }
    }
}

/// A button's decorative icon, drawn while the button has room for it beside its word and left out
/// where it does not. The word stays outside, so it keeps one identity at every width.
struct RecipeDroppableIcon<Icon: View>: View {
    @ViewBuilder let icon: Icon

    var body: some View {
        ViewThatFits(in: .horizontal) {
            icon
            Color.clear.frame(width: 0, height: 0)
        }
        .accessibilityHidden(true)
    }
}

/// The Steps card (`b3-recipe-notes`): each step's number on a small wooden square beside its words,
/// with the step's tags under them in a quiet line, "Bake · 50–60 min · 350°F" (owner 2026-11-30), the
/// pixel clock before it when the step has a time. The line wraps under the words at every text size.
struct RecipeStepRow: View {
    let number: Int
    let step: RecipeStep
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RecipeStepBadge(number: number)
            VStack(alignment: .leading, spacing: 4) {
                Text(step.text)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fixedSize(horizontal: false, vertical: true)
                if let tags = RecipeStepTagText.line(for: step) {
                    RecipeStepTagLine(text: tags, showsClock: RecipeStepTagText.hasTime(step))
                }
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // One element saying the step's number, words and tags; the badge and the clock are decoration.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number). \(RecipeStepTagText.spokenStep(step))")
    }
}

/// A step's tag line as the recipe page and cooking mode draw it: the pixel clock when the step has a
/// time, then "Bake · 50–60 min · 350°F" in the quiet tag type, dim, wrapping rather than truncating.
/// Decoration for VoiceOver: each caller speaks the tags in its own step label.
struct RecipeStepTagLine: View {
    let text: String
    let showsClock: Bool
    /// The type the line is drawn in; the recipe page's quiet tag by default.
    var font: Font = FernletFramedFont.tag
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if showsClock {
                WorldSpriteView(sprite: WorldSprites.clock, scale: 2)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            }
            Text(verbatim: text)
                .font(font)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityHidden(true)
    }
}

/// The Notes card (`b3-recipe-notes` draft 2, the owner's note: "Notes should be with the rest of the
/// recipe"): the notes as written, with a small Edit that opens them in place. Cancel leaves them as
/// they were; Save hands the typed text back. A recipe with no notes offers "Add notes".
struct RecipeNotesCard: View {
    /// The notes as drawn (``StoredFoodNote/displayedRecipeNotes(_:)``).
    let notes: String
    let onSave: (String) -> Void
    /// A line under the notes: "Only you see your notes." on a recipe shared with a household (step 2d).
    var footnote: Text?
    /// What is being typed, nil while nothing is. The page holds it: an iPhone Duo folding moves this card from a book
    /// page to the single column, and the words must come with it.
    @Binding var draft: String?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel("Notes")
                    Spacer(minLength: 8)
                    if draft == nil { editButton }
                }
                if let draft {
                    editor(draft)
                } else if notes.isEmpty {
                    Text("No notes yet.")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(look?.dim ?? Color.slate)
                } else {
                    // A web address in the notes is a link: a recipe shared in from a page or a video
                    // keeps its address here (2026-11-30), and a tap opens it again.
                    Text(RecipeNotesLinks.linked(notes, linkColor: look?.link ?? Color.moss))
                        .font(FernletFramedFont.body)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                if let footnote, draft == nil {
                    footnote
                        .font(FernletFramedFont.note)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var editButton: some View {
        Button { draft = notes } label: {
            HStack(spacing: 6) {
                WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
                if notes.isEmpty { Text("Add notes") } else { Text("Edit") }
            }
        }
        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
        .accessibilityLabel(notes.isEmpty ? Text("Add notes") : Text("Edit notes"))
        .accessibilityIdentifier("recipeDetail.editNotes")
    }

    private func editor(_ text: String) -> some View {
        VStack(alignment: .trailing, spacing: 10) {
            SheetTextEditor(text: Binding(get: { draft ?? text }, set: { draft = $0 }),
                            placeholder: "prep notes, substitutions, storage", minHeight: 110)
                .accessibilityIdentifier("recipeDetail.notesEditor")
            HStack(spacing: 10) {
                Button("Cancel") { draft = nil }
                    .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                Button("Save") {
                    onSave(draft ?? text)
                    draft = nil
                }
                .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
                .accessibilityIdentifier("recipeDetail.saveNotes")
            }
        }
    }
}

/// Makes the web addresses in a recipe's notes tappable.
///
/// A recipe shared into Fernlet keeps the page's or video's address on a line of its notes (owner,
/// 2026-11-30: "so they can open and reference it at a later date"); so can any address a person types
/// there. Only `http` and `https` addresses become links, underlined and in the link colour, and a tap
/// hands the address to the system, which opens it in the browser or in the app that owns it. Fernlet
/// itself makes no request. The notes' text is never changed, only how it is drawn.
enum RecipeNotesLinks {
    /// Most addresses linked in one recipe's notes (R2/R3: the notes are free text).
    static let maxLinks = 16

    /// The web addresses in `notes`, with where each sits, in order, at most ``maxLinks``.
    static func webLinks(in notes: String) -> [(range: Range<String.Index>, url: URL)] {
        guard !notes.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        var found: [(range: Range<String.Index>, url: URL)] = []
        let matches = detector.matches(in: notes, options: [], range: NSRange(notes.startIndex..., in: notes))
        for match in matches where found.count < maxLinks {
            guard let url = match.url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  let range = Range(match.range, in: notes) else { continue }
            found.append((range: range, url: url))
        }
        return found
    }

    /// `notes` as drawn text, each web address a link in `linkColor`.
    static func linked(_ notes: String, linkColor: Color) -> AttributedString {
        var text = AttributedString(notes)
        for link in webLinks(in: notes) {
            guard let lower = AttributedString.Index(link.range.lowerBound, within: text),
                  let upper = AttributedString.Index(link.range.upperBound, within: text) else { continue }
            text[lower..<upper].link = link.url
            text[lower..<upper].underlineStyle = .single
            text[lower..<upper].foregroundColor = linkColor
        }
        return text
    }
}

/// Where a web recipe came from (`b3-recipe-notes`): the pixel globe, the host as a link that opens the
/// page in Fernlet's in-app Safari, and "Re-import from source" beside it.
struct RecipeSourceCard: View {
    let url: URL
    var isReimporting = false
    let onOpen: () -> Void
    /// Nil hides Re-import (a source Safari can't show).
    var onReimport: (() -> Void)?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                Button(action: onOpen) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        WorldSpriteView(sprite: WorldSprites.globe, scale: 2)
                        Text(verbatim: url.host() ?? url.absoluteString)
                            .font(FernletFramedFont.bodyBold)
                            .underline()
                            .foregroundStyle(look?.link ?? Color.moss)
                            .lineLimit(1)
                        Text("Where this recipe came from")
                            .font(FernletFramedFont.rowDetail)
                            .foregroundStyle(look?.dim ?? Color.slate)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recipeDetail.source")
                if let onReimport {
                    Button(action: onReimport) { Text("Re-import from source") }
                        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                        .disabled(isReimporting)
                        .accessibilityIdentifier("recipeDetail.reimport")
                }
            }
        }
    }
}
