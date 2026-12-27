import Foundation

extension FernletStore {
    /// Whether anything about a coach may be on screen: the pages, the rows in Settings and what its search finds.
    /// Never while ``CoachMeetingFeature`` is off, in a decoy, during a wipe, or for somebody too young.
    ///
    /// The passcode's lock has no say: it closes the private hub, and it is closed whenever the hub isn't open, so
    /// asking it would hide coaches from everybody with a passcode.
    var mayShowCoaches: Bool { CoachMeeting.isAllowed(self) }

    /// The coaches Settings lists. The book isn't asked where nothing about a coach may be shown.
    var coachesInSettings: [CoachRecord] { mayShowCoaches ? coachBook.coaches : [] }
}
