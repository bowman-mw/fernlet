#if DEBUG
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// DEBUG-only: the four shared pieces (Game feel item 2) raised for real at launch, for the
/// screenshots no launch hook could reach before: a menu, a prompt and a strip all need a tap.
/// Opened by `FERNLET_UI_TEST_WORLD_GALLERY=<scene>`; nothing is loaded, read or stored.
///
/// Scenes: `pieceLoading` (the page alone: every loading mark), `pieceMenu` (the paper menu, opened
/// from its button), `pieceAsk` (an everyday question, with Sprout), `pieceProblem` (a note that
/// something didn't work), `pieceSerious` (a serious prompt: no art), `piecePlain` (the same question
/// on a Private page), `pieceChoices` (three answers with icons, stacked), `pieceField` (a prompt
/// with a text field) and `pieceStrip` (the logged strip). Its words are verbatim: DEBUG copy.
struct WorldSharedPiecesGallery: View {
    static let scenes: Set<String> = [
        "pieceLoading", "pieceMenu", "pieceAsk", "pieceProblem", "pieceSerious", "piecePlain", "pieceChoices",
        "pieceField", "pieceStrip",
    ]

    let scene: String
    @State private var toasts = FernletToastPresenter()
    /// Raised a moment after the page has laid out, so the menu knows where its button is.
    @State private var isUp = false

    var body: some View {
        WorldPanelFrame(panel: .food, onClose: {}) {
            SharedPiecesPage(menuOpen: scene == "pieceMenu" ? $isUp : .constant(false))
                .modifier(SharedPiecesPrompt(scene: scene, isUp: $isUp))
        }
        .overlay(alignment: .bottom) {
            FernletToastHost(toasts).padding(.horizontal, 16).padding(.bottom, 24)
        }
        .environment(\.fernletPromptArt, FernletPromptArt { Self.art(for: $0) })
        .worldDesignLanguage()
        .task {
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            isUp = true
            if scene == "pieceStrip" { toasts.show(Self.strip) }
        }
    }

    /// The prompt art without a store: Sprout as it starts, the bandage, the "i".
    private static func art(for tone: FernletPromptTone) -> AnyView? {
        switch tone {
        case .ask:
            AnyView(WorldCompanionSprite(state: .thriving,
                                         look: WorldCompanionLook(appearance: .standard, state: .thriving, asleep: false),
                                         isActive: false, pixelScale: 2))
        case .problem: AnyView(WorldSpriteView(sprite: WorldSprites.bandage, scale: 4))
        case .fact: AnyView(WorldSpriteView(sprite: FoodSprites.info, scale: 4))
        case .serious: nil
        }
    }

    /// A snack's logged strip, as `MealLogNotification.strip` builds it.
    private static var strip: FernletToastItem {
        let chips = [("+26 P", FoodMacroKind.protein), ("+18 C", .carbs), ("+6 F", .fat)].map { words, kind in
            FernletToastChip(Text(verbatim: words), fill: kind.colour.opacity(kind.tagFillOpacity))
        }
        return FernletToastItem(
            title: Text(verbatim: "Snack logged"), detail: Text(verbatim: "Greek yogurt with berries"), chips: chips,
            identifier: "mealToast", landing: nil, onUndo: {}, tapLabel: Text(verbatim: "Adjust"), onTap: {}
        ) {
            MealTypeIcon(type: .snack, scale: 3)
        }
    }
}

/// The page under every scene: a menu's button, a held card and the loading marks.
private struct SharedPiecesPage: View {
    @Binding var menuOpen: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FernletMenu(isPresented: $menuOpen) { rows } label: {
                    Text(verbatim: "Log a meal")
                }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                marks(.leaves)
                marks(.ring)
                HStack(spacing: 10) {
                    FernletLoadingMark(.ring, size: .small, tint: WorldPalette.iconInk)
                    Text(verbatim: "Looking that up").font(FernletFramedFont.rowTitle)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @FernletMenuRows private var rows: [FernletMenuRow] {
        FernletMenuSection(Text(verbatim: "Log as")) {
            for type in [MealType.breakfast, .lunch, .dinner, .snack] {
                FernletMenuButton(Text(verbatim: type.rawValue), isSelected: type == .dinner, action: {}) {
                    MealTypeIcon(type: type)
                }
            }
        }
        FernletMenuSection {
            FernletMenuButton(Text(verbatim: "Rename"), action: {}) { WorldSpriteView(sprite: WorldSprites.penInk, scale: 2) }
            FernletMenuButton(Text(verbatim: "Remove"), role: .destructive, action: {}) {
                WorldSpriteView(sprite: WorldSprites.bin, scale: 2)
            }
        }
    }

    private func marks(_ style: FernletLoadingStyle) -> some View {
        HStack(spacing: 24) {
            FernletLoadingMark(style, size: .small)
            FernletLoadingMark(style, size: .regular)
            FernletLoadingMark(style, size: .large)
        }
    }
}

/// Raises the scene's prompt over the page.
private struct SharedPiecesPrompt: ViewModifier {
    let scene: String
    @Binding var isUp: Bool
    @State private var name = "Corner cafe"

    func body(content: Content) -> some View {
        content
            .modifier(SharedPiecesQuestion(isPresented: shows("pieceAsk"), tone: .ask))
            .modifier(SharedPiecesQuestion(isPresented: shows("pieceSerious"), tone: .serious))
            .background {
                Color.clear.modifier(SharedPiecesQuestion(isPresented: shows("piecePlain"), tone: .ask)).fernletPlainPrompts()
            }
            .fernletPrompt(Text(verbatim: "Couldn't save this"), isPresented: shows("pieceProblem"), tone: .problem) {
                FernletPromptButton(Text(verbatim: "OK"), role: .cancel)
            } message: {
                Text(verbatim: "It's still here. Try again in a moment.")
            }
            .fernletPrompt(Text(verbatim: "Add a picture"), isPresented: shows("pieceChoices"), tone: .ask) {
                FernletPromptButton(Text(verbatim: "Take photo"), action: {}) { WorldSpriteView(sprite: WorldSprites.photo, scale: 2) }
                FernletPromptButton(Text(verbatim: "Choose from library"), action: {}) {
                    WorldSpriteView(sprite: WorldSprites.onigiri, scale: 2)
                }
                FernletPromptButton(Text(verbatim: "Cancel"), role: .cancel)
            }
            .fernletPrompt(Text(verbatim: "Rename this place"), isPresented: shows("pieceField"), tone: .serious,
                           text: $name, fieldPrompt: Text(verbatim: "Place name")) {
                FernletPromptButton(Text(verbatim: "Save"), role: .main)
                FernletPromptButton(Text(verbatim: "Cancel"), role: .cancel)
            }
    }

    /// The raised flag, for this scene's prompt only.
    private func shows(_ wanted: String) -> Binding<Bool> {
        scene == wanted ? $isUp : .constant(false)
    }
}

/// A removal question in one tone.
private struct SharedPiecesQuestion: ViewModifier {
    let isPresented: Binding<Bool>
    let tone: FernletPromptTone

    func body(content: Content) -> some View {
        content.fernletPrompt(Text(verbatim: "Remove this workout?"), isPresented: isPresented, tone: tone) {
            FernletPromptButton(Text(verbatim: "Remove"), role: .destructive)
            FernletPromptButton(Text(verbatim: "Keep it"), role: .cancel)
        } message: {
            Text(verbatim: "Leg day, 42 minutes. Its sets go too.")
        }
    }
}
#endif
