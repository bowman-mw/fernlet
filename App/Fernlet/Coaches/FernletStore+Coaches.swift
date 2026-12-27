import FernletLock
import Foundation

extension FernletStore {
    /// Whether anything about a coach may be on screen: the pages, the rows in Settings and what its search finds.
    /// Never while ``CoachMeetingFeature`` is off, in a decoy, behind the lock, during a wipe, or for somebody too young.
    var mayShowCoaches: Bool {
        if case .locked = lockState { return false }
        return CoachMeeting.isAllowed(self)
    }

    /// The coaches Settings lists. The book isn't asked where nothing about a coach may be shown.
    var coachesInSettings: [CoachRecord] { mayShowCoaches ? coachBook.coaches : [] }
}
