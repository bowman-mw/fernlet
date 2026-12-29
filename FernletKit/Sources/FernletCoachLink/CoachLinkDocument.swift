import FernletDomainModel
import FernletExchange
import Foundation

/// The JSON document inside a link, version 1. Its keys are FROZEN: the website reads them too.
///
/// Exactly one of `plan` and `recipe` is there. A plan's own coach fields are left empty, since `coach`
/// says it once for both kinds.
nonisolated struct CoachLinkDocument: Codable {
    static let formatTag = "fernlet.coach.link"
    static let newestVersion = 1

    var format = CoachLinkDocument.formatTag
    var version = CoachLinkDocument.newestVersion
    var id: UUID
    /// Whole seconds since 1970.
    var made: Int
    var coach: CoachLinkCoach?
    var to: UUID?
    var newVideos: Int?
    var plan: CoachPlan?
    /// See ``CoachLinkProof``. A reader from before it was there leaves it out.
    var proof: String?
    var recipe: SharedRecipePayload?

    /// `link` as it is written, or nil when its date is no whole number of seconds.
    init?(_ link: CoachLink) {
        guard let seconds = Int(exactly: link.made.timeIntervalSince1970) else { return nil }
        id = link.id
        made = seconds
        coach = link.coach
        to = link.addressee
        newVideos = link.newVideoCount > 0 ? link.newVideoCount : nil
        switch link.content {
        case .plan(let content): plan = CoachLink.plan(content, by: nil)
        case .recipe(let content): recipe = content
        }
    }

    /// The document's bytes: keys sorted, slashes as they are, so one link has one spelling.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

// MARK: - Reading

nonisolated extension CoachLinkDocument {
    /// The two keys every version of the document has, read before anything else.
    private struct Header: Decodable {
        var format: String
        var version: Int
    }

    /// The versions of what is inside, read before the whole of it.
    private struct ContentVersions: Decodable {
        /// A plan's version, and the id that tells a plan sent twice from a new one.
        struct Plan: Decodable {
            var schemaVersion: Int?
            var planID: UUID?
        }
        /// A recipe's version.
        struct Recipe: Decodable { var version: Int }
        var plan: Plan?
        var recipe: Recipe?
    }

    /// The link written in `data`, which came through an address of `kind`.
    ///
    /// Versions come first, so a newer Fernlet's link asks for an update and is never called broken. What is
    /// left is decoded by the plan's and the recipe's own bounded decoders.
    static func link(from data: Data, kind: CoachLinkKind) throws(CoachLinkReadFailure) -> CoachLink {
        let decoder = JSONDecoder()
        let header: Header = try decoded(data, with: decoder)
        guard header.format == formatTag, header.version > 0 else { throw .incomplete }
        guard header.version <= newestVersion else { throw .needsUpdate }
        let versions: ContentVersions = try decoded(data, with: decoder)
        guard (versions.plan?.schemaVersion ?? 0) <= CoachPlan.newestReadableSchemaVersion,
              (versions.recipe?.version ?? 0) <= 1 else { throw .needsUpdate }
        // A plan without an id would be given a new one at every tap, and look new each time.
        guard versions.plan == nil || versions.plan?.planID != nil else { throw .incomplete }
        let document: CoachLinkDocument = try decoded(data, with: decoder)
        var link = CoachLink(id: document.id, made: Date(timeIntervalSince1970: TimeInterval(document.made)),
                         coach: document.coach, addressee: document.to, newVideoCount: document.newVideos ?? 0,
                         content: try document.content(of: kind))
        if let written = document.proof {
            guard let proof = CoachLinkProof(written, in: data) else { throw .incomplete }
            link.proof = proof
        }
        return link
    }

    /// The plan or recipe, whichever `kind` asks for. Anything else is refused.
    private func content(of kind: CoachLinkKind) throws(CoachLinkReadFailure) -> CoachLinkContent {
        switch (kind, plan, recipe) {
        case (.plan, let plan?, nil):
            // What else is wrong with a plan is the review's to say, in words.
            guard plan.format == CoachPlan.formatTag, !(plan.days.isEmpty && plan.edits.isEmpty) else {
                throw .incomplete
            }
            // Its own coach fields are never read: only `coach` says who it is from.
            return .plan(CoachLink.plan(plan, by: nil))
        case (.recipe, nil, let recipe?):
            do {
                try ExchangeRecipePayloadValidator.validate(recipe)
            } catch {
                throw .incomplete
            }
            return .recipe(recipe)
        default:
            throw .incomplete
        }
    }

    /// `data` as a `Value`, any failure being an incomplete link.
    private static func decoded<Value: Decodable>(
        _ data: Data, with decoder: JSONDecoder
    ) throws(CoachLinkReadFailure) -> Value {
        do {
            return try decoder.decode(Value.self, from: data)
        } catch {
            throw .incomplete
        }
    }
}
