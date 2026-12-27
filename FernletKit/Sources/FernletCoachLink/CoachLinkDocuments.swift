import Foundation

/// The document of a link without its address: how a plan or a recipe travels when the coach hands it over in person.
///
/// It is the same JSON a text link holds, so there is one format. A document may be longer than a link's, and doesn't grow too old.
public nonisolated enum CoachLinkDocuments {
    /// The largest document handed over. It is looked at before a byte is parsed.
    public static let maxBytes = 240 * 1024

    /// The document of `link`, checked with the reader's own code. The link must name the coach by id: the phone refuses one that doesn't.
    public static func data(for link: CoachLink) throws(CoachLinkMakeFailure) -> Data {
        guard link.coach?.id != nil else { throw .invalidContent }
        let document = try CoachLinkWriter.checkedDocument(for: link)
        guard document.count <= maxBytes else { throw .tooLong(characters: document.count) }
        return document
    }

    /// The link written in `data`.
    ///
    /// Whom it is addressed to isn't looked at here. The caller checks that, as for a text link.
    ///
    /// - Parameters:
    ///   - kind: What the hand-over said it is.
    ///   - id: The id the hand-over gave it.
    ///   - coach: The id of the coach who proved to be handing it over. A document that names anyone else, or nobody, is refused.
    public static func link(in data: Data, kind: CoachLinkKind, id: UUID, from coach: UUID) throws(CoachLinkReadFailure) -> CoachLink {
        guard data.count <= maxBytes else { throw .incomplete }
        let link = try CoachLinkDocument.link(from: data, kind: kind)
        guard link.id == id, link.coach?.id == coach else { throw .incomplete }
        return link
    }
}
