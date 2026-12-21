import FernletDomainModel
import SwiftUI

/// The watch app's one place that speaks to VoiceOver. The iPhone's is `FernletAnnouncer`, which the watch cannot link
/// (`WatchBoundaryTests`); `FernletAnnouncerTests` allows these two and no other.
///
/// It takes a resource, resolved here in the person's language through `AddressedCopy.plain`, so neither a key nor a
/// translation's markup is ever spoken as itself.
enum WatchAnnouncer {
    /// Says `words` to VoiceOver, if it is running.
    static func say(_ words: LocalizedStringResource) {
        AccessibilityNotification.Announcement(AddressedCopy.plain(words)).post()
    }
}
