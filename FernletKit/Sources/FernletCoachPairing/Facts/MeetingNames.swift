/// The names a coach's device and a trainee's phone meet under on the local network. Both apps read them here: with one letter of difference
/// the two would never find each other, or every message between them would fail to open.
///
/// Only the hosted session of ProximityKit uses them. The coach's device lists itself, and the phone looks. **A word here is never changed**;
/// another meaning gets another name.
public enum CoachMeetingNames {
    /// The Bonjour service type. It has to stand in the `NSBonjourServices` of both apps, or nothing is found and nothing says so.
    public static let serviceType = "_fernlet-trainee._udp"
    /// What the two ends of a connection agree on first.
    public static let alpn = "fernlet-trainee-v1"

    /// The hash the phone commits to its throwaway key with.
    public static let joinCommitment: StaticString = "coach-trainee.hosted.join-commitment.v1"
    /// The hash over everything that was said while joining.
    public static let joinTranscript: StaticString = "coach-trainee.hosted.join-transcript.v1"
    /// The salt of the keys of a session, and of the ``ConnectionMark``.
    public static let sessionKeys: StaticString = "coach-trainee.hosted.session-keys.v1"
    /// What stands in front of every sealed message.
    public static let sealedFrame: StaticString = "coach-trainee.hosted.sealed-frame.v1"

    /// The most characters of a name in the list. The coach's name is part of what is signed, so both apps have to cut a longer one alike.
    public static let longestName = 63
}
