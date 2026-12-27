import FernletCoachPairing

/// A coach's device in the list. Its name is only what it says: a tap tries the saved keys of coaches with that name, and the device has to
/// prove that it is one of them.
nonisolated struct CoachMeetingRow: Identifiable, Equatable, Sendable, CoachUnprinted {
    /// The radio's own id of the listing.
    let id: String
    let invitation: Invitation
    /// A coach with this name is saved, so a tap connects without a scan.
    let isSaved: Bool
    /// It was tapped, and it hasn't proved yet who it is.
    var isDialling = false

    var name: String { invitation.coachName.text }
    /// The coach number.
    var number: String { invitation.listNumber.digits }

    /// Nil when the pairing rules don't take the name or the number: such a device is not shown.
    ///
    /// - Parameter savedNames: The names of the coaches who are met without pairing.
    init?(_ listing: CoachListing, savedNames: Set<ShownName>) {
        guard let name = ShownName(listing.name), let number = ListNumber(listing.number) else { return nil }
        id = listing.id
        invitation = Invitation(coachName: name, listNumber: number, version: PairingVersion.current)
        isSaved = savedNames.contains(name)
    }
}
