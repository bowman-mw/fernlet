import FernletDomainModel
import Foundation

/// What a coach link carries.
public nonisolated enum CoachLinkKind: Equatable, Hashable, Sendable, CaseIterable {
    /// A workout plan.
    case plan
    /// A recipe.
    case recipe
}

/// The coach a link says it is from. Only ``CoachLink/origin(among:)`` says whether it is, and it vouches for the id alone. Anyone can type a name, one of this
/// phone's other coaches too, so an app shows the name it has saved for that id.
public nonisolated struct CoachLinkCoach: Codable, Equatable, Sendable {
    /// The coach's stable id, when the link gives one. An id, never a name.
    public var id: UUID?
    /// The name the link gives, on one line, without control or direction-changing characters, cut to
    /// ``CoachLinkLimits/maxCoachNameCharacters``. It can be empty.
    public var name: String

    /// A coach, the name cleaned as ``name`` says.
    public init(id: UUID? = nil, name: String) {
        self.id = id
        self.name = Self.cleaned(name)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decodeIfPresent(UUID.self, forKey: .id),
                  name: try c.decodeIfPresent(String.self, forKey: .name) ?? "")
    }

    /// Wire JSON keys. FROZEN.
    private enum CodingKeys: String, CodingKey { case id, name }

    /// `name` made safe to draw: it comes from someone else's link.
    private static func cleaned(_ name: String) -> String {
        let oneLine = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var kept = String.UnicodeScalarView()
        for scalar in oneLine.unicodeScalars
        where scalar.properties.generalCategory != .control && !scalar.properties.isBidiControl {
            kept.append(scalar)
        }
        return String(String(kept).prefix(CoachLinkLimits.maxCoachNameCharacters)).trimmingCharacters(in: .whitespaces)
    }
}

/// The one thing a link holds.
public nonisolated enum CoachLinkContent: Equatable, Sendable {
    /// A workout plan.
    case plan(CoachPlan)
    /// A recipe.
    case recipe(SharedRecipePayload)
}

/// One plan or recipe a coach sends as a link, as written by ``CoachLinkWriter`` and read by
/// ``CoachLinkReader``.
///
/// The coach is said once. For a plan, `coachID` and `coachDisplayName` always equal ``coach``: the
/// initializer fills them, the link writes only ``coach``, and the reader fills them again. A plan given
/// without a link coach lends its own.
public nonisolated struct CoachLink: Equatable, Identifiable, Sendable {
    /// This link's own id, new for every link made.
    public let id: UUID
    /// When it was made, to the second.
    public let made: Date
    /// Who the link says it is from. See ``CoachLinkCoach``.
    public let coach: CoachLinkCoach?
    /// The trainee it was made for, by the id the coach gives them and never a name. Nil for a link anyone may use.
    public let addressee: UUID?
    /// How many new videos the coach has for this, to come over at the next meeting.
    public let newVideoCount: Int
    /// The plan or the recipe.
    public let content: CoachLinkContent
    /// The signature the link came with, good or not. Only the reader fills it: a link that was just made has none.
    public internal(set) var proof: CoachLinkProof?

    /// Which of the two it holds.
    public var kind: CoachLinkKind {
        switch content {
        case .plan: .plan
        case .recipe: .recipe
        }
    }

    /// A link, with `made` cut to whole seconds, the video count held in bounds, and a plan's coach made
    /// the same as the link's (see the type's note).
    public init(id: UUID = UUID(), made: Date = Date(), coach: CoachLinkCoach? = nil, addressee: UUID? = nil,
                newVideoCount: Int = 0, content: CoachLinkContent) {
        self.id = id
        self.made = Date(timeIntervalSince1970: made.timeIntervalSince1970.rounded(.down))
        self.addressee = addressee
        self.newVideoCount = min(max(newVideoCount, 0), CoachLinkLimits.maxNewVideoCount)
        switch content {
        case .plan(let plan):
            let said = Self.said(coach ?? CoachLinkCoach(id: plan.coachID, name: plan.coachDisplayName))
            self.coach = said
            self.content = .plan(Self.plan(plan, by: said))
        case .recipe:
            self.coach = Self.said(coach)
            self.content = content
        }
    }

    /// `coach` cleaned, or nil when it says nothing.
    private static func said(_ coach: CoachLinkCoach?) -> CoachLinkCoach? {
        guard let coach else { return nil }
        let clean = CoachLinkCoach(id: coach.id, name: coach.name)
        return clean.id == nil && clean.name.isEmpty ? nil : clean
    }

    /// `plan` as written by `coach`, or by nobody, at the lowest version that carries it.
    static func plan(_ plan: CoachPlan, by coach: CoachLinkCoach?) -> CoachPlan {
        var copy = plan
        copy.coachID = coach?.id
        copy.coachDisplayName = coach?.name ?? ""
        return copy.atLowestSchemaVersion
    }
}

/// Why a link could not be made.
public nonisolated enum CoachLinkMakeFailure: Error, Equatable, Sendable {
    /// It does not fit in ``CoachLinkLimits/maxAddressCharacters``; `characters` is how long it came out.
    case tooLong(characters: Int)
    /// The finished address would not be found whole in a message.
    case notRecognised
    /// The plan or recipe is one the reader would refuse.
    case invalidContent
    /// The coach's key didn't sign it, or the link names no coach by id.
    case notSigned
}

/// Why a link could not be read. Carries nothing of the link's content, so it is safe to log.
public nonisolated enum CoachLinkReadFailure: Error, Equatable, Sendable {
    /// The address is not a coach link at all.
    case notACoachLink
    /// Part of it is missing or changed.
    case incomplete
    /// A newer Fernlet made it.
    case needsUpdate
    /// It is whole, but older than ``CoachLinkLimits/daysBeforeExpiry`` days.
    case expired(kind: CoachLinkKind)
}
