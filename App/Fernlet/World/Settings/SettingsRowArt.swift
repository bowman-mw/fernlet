import SwiftUI

extension EnvironmentValues {
    /// Whether the rows below draw Settings' game-feel art: each row's pixel icon and, for a long line,
    /// its short version with More (game feel, item 3). Set by a Settings page; false everywhere else,
    /// so a switch row shared with another screen (Move › Workout setup, a cooking step's timer, the
    /// breathing screen) keeps its look there.
    @Entry var settingsRowArt: Bool = false
}
