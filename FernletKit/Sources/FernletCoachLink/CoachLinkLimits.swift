import FernletDomainModel

/// The bounds a coach link is written and read within.
public nonisolated enum CoachLinkLimits {
    /// The longest whole address the writer makes, in its https form. Links of this length were tapped whole
    /// through Messages on real phones; longer ones are not promised.
    public static let maxAddressCharacters = 3_400

    /// How many characters of the packed text stand between two separators. Part of the format.
    ///
    /// Messages finds a link in a message the way `NSDataDetector` does, which now and then cuts a long run
    /// of base64url short. It has not been seen to cut one that has a "_" at regular places.
    public static let charactersBetweenSeparators = 64

    /// How many days after it was made a link stops opening.
    ///
    /// The owner's open question: 90 is a placeholder until they choose. This is the only place it is set.
    public static let daysBeforeExpiry = 90

    /// The largest document a link holds, before compression. A link's declared length is held to this before
    /// a byte is inflated.
    public static let maxDocumentBytes = 12 * 1024

    /// The most new videos a link may announce; a larger number is read as this one.
    public static let maxNewVideoCount = 999

    /// The longest coach's name kept from a link; the rest is cut.
    public static let maxCoachNameCharacters = CoachPlanLimits.maxNameCharacters

    /// The longest packed text the reader looks at, separators included: a little over what the largest
    /// frame needs, so anything longer is turned away before any work is done.
    static let maxReadablePackedCharacters = 5_100

    /// The largest document the writer compresses to measure. Past this it is too long whatever it packs to.
    static let maxMeasurableDocumentBytes = CoachPlanLimits.maxPastedBytes

    /// ``daysBeforeExpiry`` in seconds.
    static let secondsBeforeExpiry = Double(daysBeforeExpiry) * 86_400
}
