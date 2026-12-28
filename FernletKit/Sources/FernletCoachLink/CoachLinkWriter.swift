import FernletCoachPairing
import FernletDomainModel
import FernletExchange
import Foundation

/// Makes the address for a plan or a recipe. The Coach app's half of the link; Fernlet only reads.
public nonisolated enum CoachLinkWriter {
    /// The https address of `link`.
    ///
    /// Everything is after the "#", so a web server sees only `/plan/` or `/recipe/`. The finished address
    /// is measured and looked for in a message before it is handed back.
    ///
    /// - Parameter key: The coach's lasting key, to sign it with. The link has to name the coach by id then. Without one the link is from nobody in
    ///   particular, as links were before.
    public static func url(for link: CoachLink, signedBy key: CoachLastingKey? = nil) throws(CoachLinkMakeFailure) -> URL {
        let document = try checkedDocument(for: link, signedBy: key)
        guard document.count <= CoachLinkLimits.maxMeasurableDocumentBytes else {
            // Not packed at all, so the count is the document's own.
            throw .tooLong(characters: document.count)
        }
        let packed: String
        do {
            packed = CoachLinkPacking.text(for: try CoachLinkFrame.bytes(document: document, kind: link.kind))
        } catch {
            throw .invalidContent
        }
        guard let url = CoachLinkAddress.url(kind: link.kind, packed: packed) else { throw .invalidContent }
        let address = url.absoluteString
        guard address.count <= CoachLinkLimits.maxAddressCharacters,
              document.count <= CoachLinkLimits.maxDocumentBytes else {
            throw .tooLong(characters: address.count)
        }
        guard CoachLinkMessageCheck.findsWhole(address) else { throw .notRecognised }
        return url
    }

    /// The document of `link`, after the reader's own code has opened it: a link is never made that a
    /// phone would call broken.
    static func checkedDocument(for link: CoachLink, signedBy key: CoachLastingKey? = nil) throws(CoachLinkMakeFailure) -> Data {
        guard isValid(link.content), var document = CoachLinkDocument(link) else { throw .invalidContent }
        if let key {
            guard link.coach?.id != nil, let proof = CoachLinkProof.text(for: document, by: key) else { throw .notSigned }
            document.proof = proof
        }
        do {
            let data = try document.encoded()
            _ = try CoachLinkDocument.link(from: data, kind: link.kind)
            return data
        } catch {
            throw .invalidContent
        }
    }

    /// Whether a phone could keep `content`. A name no plan defines is not a fault here: which exercises
    /// the person has is only known on their phone.
    private static func isValid(_ content: CoachLinkContent) -> Bool {
        switch content {
        case .plan(let plan):
            return !plan.validate(knownExerciseNames: []).contains { $0.isBlocking && $0.kind != .undefinedExercise }
        case .recipe(let recipe):
            do {
                try ExchangeRecipePayloadValidator.validate(recipe)
                return true
            } catch {
                return false
            }
        }
    }
}

/// Whether Messages would make the whole of an address one link.
///
/// `NSDataDetector` cuts some long addresses short exactly as Messages does, so an address it does not find
/// whole is one a client could not tap.
nonisolated enum CoachLinkMessageCheck {
    /// Whether `address` is found whole, alone and inside a sentence.
    static func findsWhole(_ address: String) -> Bool {
        let detector: NSDataDetector
        do {
            detector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        } catch {
            return false
        }
        return ["", "Here is your plan: "].allSatisfy { before in
            let after = before.isEmpty ? "" : " See you soon."
            let text = before + address + after
            let wanted = NSRange(location: before.utf16.count, length: address.utf16.count)
            let found = detector.matches(in: text, range: NSRange(location: 0, length: text.utf16.count))
            return found.count == 1 && found.first?.range == wanted
        }
    }
}
