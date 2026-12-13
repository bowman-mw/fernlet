import Foundation
import Testing

/// The grep-wall behind "the photo never leaves your device" (owner, 2026-12-12): a picture reaches a
/// language model in exactly one shipping file, under the tier that cannot leave the device, and that file
/// names no server model and no sealed photo store.
///
/// The type half is `FernletModelRouterTests`: the `picture` tier resolves to the on-device model or to
/// nothing. This half keeps a second door from opening beside it.
@Suite struct MealPhotoPrivacyTests {
    /// The one file that may hand a picture to a model.
    private static let reader = "FoundationMealPhotoReader.swift"
    /// The shipping roots.
    private static let roots = ["App/Fernlet", "App/FernletWidgets", "App/FernletShareExtension", "FernletKit/Sources"]

    /// The code of every shipping Swift file, its comments dropped, by file name.
    private static func shippingCode() throws -> [(name: String, code: String)] {
        var files: [(String, String)] = []
        for root in roots {
            let url = RepoRoot.url.appendingPathComponent(root)
            let walker = try #require(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil))
            for case let file as URL in walker where file.pathExtension == "swift" {
                files.append((file.lastPathComponent, code(in: try String(contentsOf: file, encoding: .utf8))))
            }
        }
        return files
    }

    /// `source` without its `//` lines, so a comment may say what the code may not do.
    private static func code(in source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// Whether `code` makes a Foundation Models picture prompt: an `Attachment(` of its own, not the tail of
    /// another name (`UNNotificationAttachment(`).
    private static func makesAttachment(_ code: String) -> Bool {
        code.range(of: #"(?<![A-Za-z0-9_])(Attachment|ImageAttachmentContent|ImageAttachment)\s*[(<]"#, options: .regularExpression) != nil
    }

    @Test func onlyTheMealPhotoReaderHandsAModelAPicture() throws {
        let files = try Self.shippingCode()
        #expect(files.count > 800, "the shipping roots moved; this wall reads nothing")
        #expect(files.filter { Self.makesAttachment($0.code) }.map(\.name) == [Self.reader])
    }

    @Test func theReaderRunsOnlyAtThePictureTierOnThisDevice() throws {
        let code = try #require(try Self.shippingCode().first { $0.name == Self.reader }?.code)
        #expect(code.contains("gate.dispatch(tier: .picture, userInvoked: true)"))
        #expect(code.components(separatedBy: ".dispatch(").count == 2, "one call, one tier")
        #expect(code.contains("destination == .onDeviceFoundationModels"))
        #expect(code.contains("model: SystemLanguageModel.default"))
        for forbidden in ["PrivateCloudCompute", "privateCloudCompute", "MealPhotoStore", "ProgressPhotoStore",
                          "PrivateMediaStore", "SoloCameraRoll", "URLSession", "FileManager", "imageURL"] {
            #expect(!code.contains(forbidden), "\(Self.reader) names \(forbidden)")
        }
    }

    /// The wall trips on a second door, and not on a notification's attachment.
    @Test func theWallSeesAPlantedPicture() {
        #expect(Self.makesAttachment("let p = Attachment(image)"))
        #expect(Self.makesAttachment("Attachment<ImageAttachmentContent>(image)"))
        #expect(!Self.makesAttachment("UNNotificationAttachment(identifier: \"a\")"))
        #expect(!Self.makesAttachment(Self.code(in: "    // Attachment(image) goes here")))
    }
}
