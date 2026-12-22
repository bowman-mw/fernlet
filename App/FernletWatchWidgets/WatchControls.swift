import AppIntents
import SwiftUI
import WidgetKit

/// The watch's own Water control (pick F): one bottle more, with the iPhone near or not. In Control Center, the Smart Stack,
/// or on the Action button of an Apple Watch Ultra.
struct WatchWaterControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WatchPiece.waterControl, provider: WatchWaterCount()) { count in
            ControlWidgetButton(action: WatchAddBottleIntent()) {
                Label {
                    Text(verbatim: WatchPieceWords.water)
                    if let count { Text(verbatim: count) }
                } icon: {
                    // VoiceOver would read the picture's file name.
                    Image(WatchPieceArt.dropSymbol, label: Text(verbatim: WatchPieceWords.water))
                }
            }
        }
        .displayName("Log a bottle of water")
    }
}

/// "2 of 4 bottles" for the control. Nil in Apple's gallery, where any number would be made up, and before the watch's first
/// unlock.
struct WatchWaterCount: ControlValueProvider {
    var previewValue: String? { nil }

    func currentValue() async throws -> String? {
        guard let today = WatchWater.shared()?.today(at: Date()) else { return nil }
        return WatchPieceWords.bottles(today.bottles, of: today.target)
    }
}

/// The Breathe control (pick F): opens slow breathing on the watch.
struct WatchBreatheControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WatchPiece.breatheControl) {
            ControlWidgetButton(action: WatchOpenBreathingIntent(target: .breathe)) {
                Label {
                    Text(verbatim: WatchPieceWords.breathe)
                } icon: {
                    Image(WatchPieceArt.leafSymbol, label: Text(verbatim: WatchPieceWords.breathe))
                }
            }
        }
        .displayName("Breathe")
        .description("Opens slow breathing on your watch.")
    }
}
