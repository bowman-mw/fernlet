import Observation
import SwiftUI

/// What the companion does on a sheet's title line (Game feel item 1, approved 2026-12-02). A sheet asks for
/// it with ``SwiftUICore/View/fernletSheetCompanion(_:)``; ``SheetHeader`` draws it at the right end of the
/// title line, feet on the title's baseline, where the top right corner is free (no Done). A sheet never shows
/// one of the companion's lines.
nonisolated public enum FernletSheetCompanion: Equatable, Sendable {
    /// It keeps the person company.
    case idle
    /// It dozes while the sheet is open (Sleep).
    case dozing
    /// It writes while the person types on the sheet (the journal editor).
    case writing
}

/// Draws the companion for a sheet's title line. The app installs one at its root, beside its icon renderer;
/// this module never draws the pixel companion itself.
public struct FernletSheetCompanionRenderer: Sendable {
    /// The companion's picture for `mode`, laid out at its body's footprint with its feet on the bottom edge.
    public let render: @MainActor @Sendable (FernletSheetCompanion) -> AnyView

    public init(_ render: @escaping @MainActor @Sendable (FernletSheetCompanion) -> AnyView) {
        self.render = render
    }
}

public extension EnvironmentValues {
    /// What the companion does on this sheet's title line; nil (the default) draws none.
    @Entry var fernletSheetCompanion: FernletSheetCompanion? = nil
    /// Draws the companion on a sheet's title line; nil draws none.
    @Entry var fernletSheetCompanionRenderer: FernletSheetCompanionRenderer? = nil
}

public extension View {
    /// Puts the companion on this sheet's title line. Apply at the root of a sheet's content, beside
    /// ``SwiftUICore/View/fernletSheet()``:
    ///
    /// ```swift
    /// .sheet(isPresented: $loggingSleep) { SleepSheet(…).fernletSheetCompanion(.dozing).fernletSheet() }
    /// ```
    ///
    /// Only everyday sheets ask for it: never First aid, the lock, recovery codes, Delete everything, backups,
    /// sharing or the camera.
    func fernletSheetCompanion(_ mode: FernletSheetCompanion?) -> some View {
        environment(\.fernletSheetCompanion, mode)
    }
}

/// How many framed sheets (``SwiftUICore/View/fernletSheet()``) are on screen. A panel's companion reads it
/// to hold a reaction until the sheet that caused it has closed, so the person sees it.
@Observable
public final class FernletSheetPresence {
    /// The one count for the app.
    public static let shared = FernletSheetPresence()

    /// Framed sheets on screen now.
    public private(set) var open = 0

    /// A framed sheet appeared.
    public func sheetAppeared() {
        open += 1
    }

    /// A framed sheet went away.
    public func sheetDisappeared() {
        open = max(0, open - 1)
    }
}
