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

    /// Removes a coach, with their videos and the copies they gave. Plans and recipes stay.
    ///
    /// The files go first, so that nothing of theirs is left behind a coach who is no longer listed. When it throws the coach is still
    /// there, and removing them again finishes it.
    func removeCoach(_ coach: CoachRecord) throws {
        if case .unreadable = coachBook.key(for: coach.id) { throw CoachBookProblem.keychain }
        if let coachID = coach.coachID { try coachFiles.deleteAll(from: coachID) }
        try coachBook.remove(coach.id)
    }
}
