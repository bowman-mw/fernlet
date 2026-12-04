// RecipePostFetchTests.swift
// FernletTests
//
// Instagram / TikTok post reading (owner picks 2026-11-30): what a request to either site carries
// (the cleaned address, the Safari name its page is asked under, `Accept-Language: en`, nothing else), what counts as
// a refusal, the pacing (40 posts a day per site, an hour's rest after a refusal, never a retry), how
// the two sites' pages are read, how a run-on caption gets its lines back, and the tiers in order:
// caption, the creator's own website, the post's pictures, TikTok's spoken words. Also (owner picks
// 2026-12-02): a caption with ingredients and no steps takes its steps from the spoken words, and a
// post shared from Safari is read by the post reader, as a link-only share is.
//
// Nothing here touches a network: every request goes to `CannedRecipePostTransport`. Every caption,
// page and file below is a made-up look-alike; no creator's words or pictures are in this file.

import Foundation
import Testing
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

/// A transport that answers each address from a table and records every request it was asked for.
/// An address with no entry fails as a dropped connection does.
nonisolated final class CannedRecipePostTransport: RecipePostTransporting, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [URLRequest] = []
    private var answers: [String: RecipePostAnswer]

    init(_ answers: [String: RecipePostAnswer] = [:]) {
        self.answers = answers
    }

    /// Every request made, in order.
    var requests: [URLRequest] { lock.withLock { seen } }
    /// The addresses asked for, in order.
    var addresses: [String] { requests.compactMap { $0.url?.absoluteString } }

    func answer(for request: URLRequest, maxBytes: Int, stayingOn site: RecipePostSite?) async throws -> RecipePostAnswer {
        let found = lock.withLock { () -> RecipePostAnswer? in
            seen.append(request)
            return request.url.flatMap { answers[$0.absoluteString] }
        }
        guard let found else { throw RecipePostTransportError.network }
        return found
    }

    /// A 200 answer holding `text`, as if `address` (or `final`) answered.
    static func page(_ text: String, at address: String, final: String? = nil, status: Int = 200) -> RecipePostAnswer {
        RecipePostAnswer(statusCode: status, finalURL: URL(string: final ?? address), mimeType: "text/html", body: Data(text.utf8))
    }
}

extension RecipePostReader {
    /// A reader that reaches no network (every request fails as offline) on a scratch tally. What the
    /// share-review tests use, so a test that ends at a post's link can never ask the real sites.
    static func offline() -> RecipePostReader {
        RecipePostReader(
            transport: CannedRecipePostTransport(),
            defaults: UserDefaults(suiteName: "RecipePostTests.offline.\(UUID().uuidString)") ?? UserDefaults())
    }
}

@MainActor
struct RecipePostFetchTests {
    // MARK: - Fixtures (made up)

    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    private final class FetchLog: @unchecked Sendable {
        var urls: [URL] = []
    }

    static let linedCaption = "Garlic Ramen\n\nIngredients:\n200 g ramen\n2 cloves garlic\n1 tbsp soy sauce\n\nMethod:\n1. Boil the ramen.\n2. Stir in the garlic."
    static let runOnCaption = "Garlic ramen in ten minutes, the easiest dinner you will make this week!  Ingredients: 200g ramen 2 cloves garlic, minced 1 tbsp soy sauce 1/2 cup stock (about 120 ml) salt to taste  Method: 1. Boil the ramen for 4 minutes. 2. Fry the garlic for 2 minutes. 3. Toss it all together. Serves 2. Enjoy! #ramen #dinner"
    static let commentsCaption = "The creamiest ramen you will ever make, recipe in the comments! #ramen #easydinner"
    static let slideText = "Garlic Ramen\nIngredients:\n200 g ramen\n2 cloves garlic\n1 tbsp soy sauce\n1. Boil the ramen."
    static let webVTT = "WEBVTT\n\n00:00:00.000 --> 00:00:02.000\nToday we are making garlic ramen.\n\n00:00:02.000 --> 00:00:05.000\nIngredients:\n\n00:00:05.000 --> 00:00:08.000\n200 g ramen\n\n00:00:08.000 --> 00:00:11.000\n2 cloves garlic\n\n00:00:11.000 --> 00:00:14.000\nBoil it all for four minutes.\n"
    /// A caption that lists the ingredients and leaves the method to the video, and that video's speech.
    static let steplessCaption = "Garlic Ramen\n\nIngredients:\n200 g ramen\n2 cloves garlic\n1 tbsp soy sauce\n\n#ramen #dinner"
    static let steplessPartsCaption = "Garlic Ramen\n\nFor the broth:\n500 ml stock\n1 tbsp soy sauce\n\nFor the noodles:\n200 g ramen\n2 cloves garlic"
    static let spokenMethod = [
        "Hey everyone, welcome back to my kitchen.", "Today it is garlic ramen.",
        "First we are going to boil the ramen for four minutes.", "While that goes, mince the garlic.",
        "A little soy sauce goes in next.", "Okay.", "Then toss everything together in the pan.",
        "And that is dinner, see you next time."
    ]
    /// `sentences` as a spoken-words file, one timed line each.
    static func webVTT(of sentences: [String]) -> String {
        "WEBVTT\n\n" + sentences.enumerated().map { "00:00:0\($0.offset).000 --> 00:00:0\($0.offset + 1).000\n\($0.element)\n" }
            .joined(separator: "\n")
    }
    /// A spoken-words file's answer as TikTok's file host gives it.
    static func spokenAnswer(_ file: String, status: Int = 200) -> RecipePostAnswer {
        RecipePostAnswer(statusCode: status, finalURL: URL(string: spokenFile), mimeType: "video/mp4", body: Data(file.utf8))
    }
    /// What Safari hands over for a post's page: the site's buttons and counts around the caption on one line.
    static let safariPageText = "Log in\nFor You\nExplore\nmade.up.cook\nFollow\n12.4K\n318\n"
        + "Garlic Ramen  Ingredients: 200 g ramen 2 cloves garlic 1 tbsp soy sauce  #ramen #dinner\n"
        + "original sound - made.up.cook\nYou may like\nLog in to comment"
    /// The same page around a caption with no recipe in it.
    static let safariChatterText = "Log in\nFor You\nExplore\nmade.up.cook\nFollow\n12.4K\n318\n"
        + "Rainy night noodles, you have to come over for these  #ramen #dinner\n"
        + "original sound - made.up.cook\nYou may like\nLog in to comment"
    static let recipeJSONLD = """
    {"@type":"Recipe","name":"Garlic Ramen","recipeYield":"2",
     "recipeIngredient":["200 g ramen","2 cloves garlic"],"recipeInstructions":["Boil the ramen."]}
    """

    static let instagramPost = "https://www.instagram.com/p/AbCdEf12345/"
    static let instagramReel = "https://www.instagram.com/reels/XyZ98765432/"
    static let instagramEmbed = "https://www.instagram.com/p/AbCdEf12345/embed/captioned/"
    static let tiktokVideo = "https://www.tiktok.com/@made.up.cook/video/7700000000000000001"
    static let spokenFile = "https://v16m-webapp.tiktokcdn-us.com/made/up/asr?x=1"

    /// An Instagram post page look-alike whose `og:title` carries `caption`.
    static func instagramPage(caption: String) -> String {
        let escaped = caption
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#x27;").replacingOccurrences(of: "\n", with: "&#xa;")
        return "<html><head><meta property=\"og:image\" content=\"https://scontent-xyz1-1.cdninstagram.com/v/a.jpg\" />"
            + "<meta property=\"og:url\" content=\"https://www.instagram.com/a.made.up.cook/reel/XyZ98765432/\" />"
            + "<meta property=\"og:title\" content=\"A Made Up Cook on Instagram: &quot;\(escaped)&quot;\" /></head><body></body></html>"
    }

    static func slideAddress(_ index: Int) -> String { "https://scontent-xyz1-1.cdninstagram.com/v/slide-\(index)-1080.jpg?oh=a&oe=b" }

    /// An Instagram embed page look-alike: `contextJSON` holding a carousel of `slides` pictures.
    static func embedPage(caption: String, slides: Int, extraSlide: [String: Any]? = nil, isVideo: Bool = false) throws -> String {
        var edges: [[String: Any]] = (0..<slides).map { index in
            ["node": ["display_url": "https://scontent-xyz1-1.cdninstagram.com/v/slide-\(index)-orig.jpg", "display_resources": [
                ["config_width": 640, "config_height": 800, "src": "https://scontent-xyz1-1.cdninstagram.com/v/slide-\(index)-640.jpg"],
                ["config_width": 1080, "config_height": 1352, "src": slideAddress(index)],
                ["config_width": 3273, "config_height": 4096, "src": "https://scontent-xyz1-1.cdninstagram.com/v/slide-\(index)-orig.jpg"]
            ]]]
        }
        if let extraSlide { edges.append(["node": extraSlide]) }
        var media: [String: Any] = [
            "is_video": isVideo, "edge_media_to_caption": ["edges": [["node": ["text": caption]]]],
            "edge_media_to_comment": ["count": 6]
        ]
        if slides > 0 || extraSlide != nil { media["edge_sidecar_to_children"] = ["edges": edges] }
        if slides == 0, extraSlide == nil {
            media["display_resources"] = [["config_width": 1080, "config_height": 1352, "src": slideAddress(0)]]
        }
        let context: [String: Any] = ["context": ["gql_data": ["shortcode_media": media]]]
        let inner = try #require(String(data: try JSONSerialization.data(withJSONObject: context), encoding: .utf8))
        let literal = try #require(String(data: try JSONSerialization.data(withJSONObject: inner, options: .fragmentsAllowed), encoding: .utf8))
        return "<html><body><script>s.handle({\"require\":[[\"Embed\",\"init\",[],[{\"contextJSON\":\(literal),\"z\":2}]]]});</script></body></html>"
    }

    /// A TikTok post page look-alike with `item` under `scope`.
    static func tiktokPage(scope: String = "webapp.reflow.video.detail", status: Int = 0, item: [String: Any]?) throws -> String {
        var detail: [String: Any] = ["statusCode": status]
        if let item { detail["itemInfo"] = ["itemStruct": item] }
        let root: [String: Any] = ["__DEFAULT_SCOPE__": ["webapp.app-context": ["region": "US"], scope: detail]]
        let json = try #require(String(data: try JSONSerialization.data(withJSONObject: root), encoding: .utf8))
        return "<html><head><script id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\" type=\"application/json\">\(json)</script></head></html>"
    }

    static func spokenWordsBlock() -> [String: Any] {
        ["subtitleInfos": [
            ["Format": "webvtt", "LanguageCodeName": "spa-ES", "Source": "MT", "Url": "https://v16m-webapp.tiktokcdn-us.com/made/up/mt"],
            ["Format": "webvtt", "LanguageCodeName": "eng-US", "Source": "ASR", "Url": spokenFile]
        ]]
    }

    /// A fake JPEG whose fifth byte says which slide it is, so the injected text reader can tell.
    static func slidePicture(_ index: Int) -> RecipePostAnswer {
        RecipePostAnswer(
            statusCode: 200, finalURL: URL(string: slideAddress(index)), mimeType: "image/jpeg",
            body: Data([0xFF, 0xD8, 0xFF, 0xE0, UInt8(index), 0, 0, 0, 0, 0, 0, 0]))
    }

    /// `text` as a URL (a helper, so a `#require` is never nested inside another macro).
    private static func url(_ text: String) throws -> URL {
        try #require(URL(string: text))
    }

    private static func scratchDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "RecipePostFetchTests.\(UUID().uuidString)"))
    }

    /// A share reader with AI off whose post reader asks `transport`. `slideTexts` is what the injected
    /// text reader finds on each fetched slide; `html` is what a creator's own page answers with.
    private static func reader(
        _ transport: CannedRecipePostTransport, defaults: UserDefaults, now: Date = Date(timeIntervalSince1970: 1_800_000_000),
        html: String? = nil, slideTexts: [String] = [], log: FetchLog = FetchLog()
    ) -> SharedRecipeReader {
        let ramen = FoodItem(name: "Ramen", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 5, carbs: 10, fat: 2), micronutrients: Micronutrients(),
                             category: "Fixtures", source: .usda, tags: [])
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return SharedRecipeReader(
            catalog: FoodCatalog(source: InMemoryBundledFoodSource([ramen])), aiEnabled: false,
            gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off),
            fetchPage: { url in
                log.urls.append(url)
                guard let html else { throw RecipeWebImportError.fetchFailed }
                return html
            },
            recognizeLines: { data in
                guard data.count > 4, slideTexts.indices.contains(Int(data[data.startIndex + 4])) else { return [] }
                return RecognizedLinesFixture.stacked(slideTexts[Int(data[data.startIndex + 4])])
            },
            postReader: RecipePostReader(transport: transport, defaults: defaults, now: { now }))
    }

    private static func seed(_ reading: SharedRecipeReading) -> PastedRecipeSeed? {
        if case .recipe(let seed) = reading { return seed }
        return nil
    }

    private static func gap(_ reading: SharedRecipeReading) -> SharedRecipeGap? {
        if case .gap(let gap, _) = reading { return gap }
        return nil
    }

    private static func record(_ link: String, text: String? = nil) -> SharedRecipeInboxRecord {
        SharedRecipeInboxRecord(urlString: link, text: text)
    }

    /// A share from Safari: the address and what Safari read from the page it had loaded.
    private static func safariRecord(_ link: String, jsonLD: [String]? = nil, pageText: String? = nil) -> SharedRecipeInboxRecord {
        SharedRecipeInboxRecord(urlString: link, title: "TikTok - Make Your Day", jsonLD: jsonLD,
                                pageText: pageText ?? safariPageText)
    }

    /// A transport that answers the made-up TikTok video with `caption` and its spoken-words file with `spoken`.
    private static func tiktokTransport(caption: String, spoken: RecipePostAnswer?) throws -> CannedRecipePostTransport {
        let page = try tiktokPage(item: ["desc": caption, "video": spokenWordsBlock()])
        var answers = [tiktokVideo: CannedRecipePostTransport.page(page, at: tiktokVideo)]
        if let spoken { answers[spokenFile] = spoken }
        return CannedRecipePostTransport(answers)
    }

    // MARK: - The link

    @Test func aSharedLinkIsCutToThePostsOwnAddress() throws {
        func asked(_ text: String) throws -> String {
            try #require(RecipePostLink(try Self.url(text))).url.absoluteString
        }
        #expect(try asked("https://www.instagram.com/reels/XyZ98765432/?igsh=MWx5abc&utm_source=ig_web#top") == Self.instagramReel)
        #expect(try asked("https://www.tiktok.com/@made.up.cook/video/7700000000000000001?_r=1&_t=ZT-made-up") == Self.tiktokVideo)
        #expect(try asked("http://www.tiktok.com/@made.up.cook/video/7700000000000000001?lang=en") == Self.tiktokVideo)
        #expect(RecipePostLink(try Self.url("https://nottiktok.com/x")) == nil)
        #expect(RecipePostLink(try Self.url("https://noodles.example.com/ramen")) == nil)
        #expect(RecipePostLink(try Self.url("mailto:cook@tiktok.com")) == nil)
        #expect(RecipePostSite.site(forHost: "vm.tiktok.com") == .tiktok)
        #expect(RecipePostSite.site(forHost: "INSTAGRAM.com") == .instagram)
        #expect(RecipePostSite.site(forHost: "instagram.com.example.org") == nil)
    }

    @Test func aPostsCodeKindAndShortLinksAreTold() throws {
        func link(_ text: String) throws -> RecipePostLink { try #require(RecipePostLink(try Self.url(text))) }
        #expect(try link(Self.instagramPost).instagramCode == "AbCdEf12345")
        #expect(try link(Self.instagramPost).isInstagramPicturePost)
        #expect(try link("https://www.instagram.com/a.made.up.cook/p/AbCdEf12345/").instagramCode == "AbCdEf12345")
        #expect(try link(Self.instagramReel).instagramCode == "XyZ98765432")
        #expect(try !link(Self.instagramReel).isInstagramPicturePost, "a Reel is a video: no pictures to read")
        #expect(try link("https://www.instagram.com/p/../../accounts/embed").instagramCode == nil)
        #expect(try link(Self.tiktokVideo).instagramCode == nil)
        for short in ["https://vm.tiktok.com/ZMadeUp1/", "https://vt.tiktok.com/ZMadeUp1/", "https://www.tiktok.com/t/ZTmadeUp1/",
                      "https://www.instagram.com/share/reel/BAmadeUp12"] {
            #expect(try link(short).isShortLink, "\(short)")
            #expect(try link(short).instagramCode == nil, "\(short)")
        }
        #expect(try !link(Self.tiktokVideo).isShortLink)
        #expect(!RecipePostLink.isCode("ab/../cd"))
        #expect(!RecipePostLink.isCode("abc"))
    }

    @Test func loginAndChallengePagesAreARefusal() throws {
        for wall in ["https://www.instagram.com/accounts/login/?next=%2Fp%2FAbCdEf12345%2F", "https://www.instagram.com/challenge/",
                     "https://www.tiktok.com/login", "https://www.tiktok.com/login/phone-or-email"] {
            #expect(RecipePostLink.isTurnedAway(try Self.url(wall)), "\(wall)")
        }
        #expect(!RecipePostLink.isTurnedAway(try Self.url(Self.tiktokVideo)))
        #expect(!RecipePostLink.isTurnedAway(try Self.url("https://www.instagram.com/loginhelp.made.up/")))
    }

    // MARK: - What a request carries

    @Test func aRequestCarriesTheSafariNameAFixedLanguageAndNothingAboutThePerson() throws {
        let request = try #require(RecipePostClient.request(for: try Self.url(Self.tiktokVideo), accept: "text/html"))
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == FoodProductWebImporter.safariUserAgent)
        #expect(FoodProductWebImporter.safariUserAgent.contains("iPhone") && FoodProductWebImporter.safariUserAgent.contains("Safari"))
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "en")
        #expect(Set((request.allHTTPHeaderFields ?? [:]).keys) == ["User-Agent", "Accept-Language", "Accept"])
        #expect(request.httpShouldHandleCookies == false)
        #expect(request.httpBody == nil)
        #expect(RecipePostClient.request(for: try Self.url("http://www.tiktok.com/@a/video/1"), accept: "text/html") == nil)
        #expect(RecipePostClient.request(for: try Self.url("https://127.0.0.1/x"), accept: "text/html") == nil)
    }

    /// A TikTok video's page is asked for as desktop Safari, which keeps the caption's lines (the
    /// owner's pick, 2026-12-02); a photo post, Instagram, pictures and the spoken words stay the phone's.
    @Test func aTikTokVideosPageIsAskedForAsDesktopSafariAndNothingElseIs() async throws {
        func name(_ text: String) throws -> RecipePostClientName {
            RecipePostClient.name(for: try #require(RecipePostLink(try Self.url(text))))
        }
        #expect(try name(Self.tiktokVideo) == .desktop)
        #expect(try name("https://vm.tiktok.com/ZMadeUp1/") == .desktop)
        #expect(try name("https://www.tiktok.com/@made.up.cook/photo/7700000000000000002") == .phone)
        #expect(try name(Self.instagramPost) == .phone && name(Self.instagramReel) == .phone)
        let desktop = FoodProductWebImporter.desktopSafariUserAgent
        #expect(desktop.contains("Macintosh") && desktop.contains("Safari") && !desktop.contains("iPhone"))

        let transport = try Self.tiktokTransport(caption: "Made-up toast Ingredients: 2 slices bread 1 tbsp butter", spoken: nil)
        _ = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])
        let agents = transport.requests.map { $0.value(forHTTPHeaderField: "User-Agent") }
        #expect(agents.first == desktop)
        #expect(agents.dropFirst().allSatisfy { $0 == FoodProductWebImporter.safariUserAgent })
    }

    /// The desktop page carries no photo post, so a short link that leads to one is followed as the phone:
    /// the hop's name changes and the post is still asked for once.
    @Test func aShortLinkToAPhotoPostIsFollowedAsThePhone() async throws {
        let short = "https://vm.tiktok.com/ZMadeUp2/"
        let photo = "https://www.tiktok.com/@made.up.cook/photo/7700000000000000002"
        let asked = try #require(RecipePostClient.request(for: try Self.url(short), accept: "text/html", as: .desktop))
        func agent(hoppingTo address: String) throws -> String? {
            var hop = asked
            hop.url = try Self.url(address)
            let next = RecipePostRedirectGuard.next(after: hop, stayingOn: .tiktok, hop: 1)
            return try #require(next).value(forHTTPHeaderField: "User-Agent")
        }
        #expect(try agent(hoppingTo: photo + "?_r=1&_t=ZT-made-up") == FoodProductWebImporter.safariUserAgent)
        #expect(try agent(hoppingTo: Self.tiktokVideo + "?_r=1") == FoodProductWebImporter.desktopSafariUserAgent)
        #expect(try agent(hoppingTo: "https://www.tiktok.com/t/ZTmadeUp2/") == FoodProductWebImporter.desktopSafariUserAgent)

        let caption = "Made-up toast\nIngredients:\n2 slices bread\n1 tbsp butter"
        let page = try Self.tiktokPage(item: ["desc": caption, "imagePost": [:] as [String: Any]])
        let transport = CannedRecipePostTransport([short: CannedRecipePostTransport.page(page, at: short, final: photo)])
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(short), photos: [])
        #expect(transport.addresses == [short])
        #expect(Self.seed(reading)?.ingredients.count == 2)
    }

    @Test func theEmbedAddressIsBuiltOnlyFromARealPostCode() {
        #expect(RecipePostClient.instagramEmbedAddress(code: "AbCdEf12345")?.absoluteString == Self.instagramEmbed)
        #expect(RecipePostClient.instagramEmbedAddress(code: "../accounts/login") == nil)
        #expect(RecipePostClient.instagramEmbedAddress(code: "a?b=c&d") == nil)
    }

    @Test func aRedirectIsFollowedOnlyWithinTheSiteAndIsCutOfShareParameters() throws {
        func hop(_ text: String, on site: RecipePostSite?, hop: Int = 1) throws -> String? {
            RecipePostRedirectGuard.next(after: URLRequest(url: try Self.url(text)), stayingOn: site, hop: hop)?
                .url?.absoluteString
        }
        #expect(try hop("https://www.tiktok.com/@made.up.cook/video/7700000000000000001?_r=1&_t=ZT-made-up", on: .tiktok) == Self.tiktokVideo)
        #expect(try hop("https://www.instagram.com/reel/XyZ98765432/?igsh=abc", on: .instagram) == "https://www.instagram.com/reel/XyZ98765432/")
        #expect(try hop("https://www.instagram.com/accounts/login/?next=x", on: .instagram) == nil, "a login page")
        #expect(try hop("https://elsewhere.example.com/x", on: .tiktok) == nil, "off the site")
        #expect(try hop("https://www.instagram.com/p/AbCdEf12345/", on: .tiktok) == nil, "the other site")
        #expect(try hop("http://www.tiktok.com/@a/video/1", on: .tiktok) == nil, "not https")
        #expect(try hop(Self.tiktokVideo, on: nil) == nil, "a file's redirect is always refused")
        #expect(try hop(Self.tiktokVideo, on: .tiktok, hop: RecipePostRedirectGuard.maxHops + 1) == nil, "too many hops")
    }

    @Test func anyAnswerButThePostsPageIsARefusal() async throws {
        let url = try Self.url(Self.instagramPost)
        func outcome(_ answer: RecipePostAnswer?) async -> Result<RecipePostPageAnswer, RecipePostFailure> {
            let transport = CannedRecipePostTransport(answer.map { [Self.instagramPost: $0] } ?? [:])
            do { return .success(try await RecipePostClient.page(url, on: .instagram, transport: transport)) } catch { return .failure(error) }
        }
        let good = CannedRecipePostTransport.page("<html>ok</html>", at: Self.instagramPost)
        #expect(try await outcome(good).get().html == "<html>ok</html>")
        for status in [201, 204, 301, 302, 403, 404, 429, 500] {
            let answer = CannedRecipePostTransport.page("<html></html>", at: Self.instagramPost, status: status)
            #expect(await outcome(answer) == .failure(.refused), "status \(status)")
        }
        let login = CannedRecipePostTransport.page("<html>log in</html>", at: Self.instagramPost, final: "https://www.instagram.com/accounts/login/")
        #expect(await outcome(login) == .failure(.refused))
        let elsewhere = CannedRecipePostTransport.page("<html></html>", at: Self.instagramPost, final: "https://elsewhere.example.com/")
        #expect(await outcome(elsewhere) == .failure(.refused))
        #expect(await outcome(nil) == .failure(.unreachable), "no answer is not the site's refusal")
    }

    // MARK: - Reading the pages

    @Test func anInstagramCaptionIsReadWholeFromThePostPage() {
        let caption = "It's \"so\" good & ready in 10\n\nIngredients:\n200 g ramen"
        #expect(RecipePostPage.instagramCaption(inPostHTML: Self.instagramPage(caption: caption)) == caption)
        #expect(RecipePostPage.instagramCaption(inPostHTML: "<html><title>Login</title></html>") == nil, "no post data: a wall")
        let bare = "<meta content='A Made Up Cook on Instagram' property='og:title'>"
        let address = "<meta property=\"og:url\" content=\"https://www.instagram.com/p/AbCdEf12345/\">"
        #expect(RecipePostPage.instagramCaption(inPostHTML: bare + address) == "", "a post with no caption is not a wall")
        #expect(RecipePostPage.instagramCaption(inPostHTML: bare) == nil, "a title with no post address is not a post's page")
        let wall = "<meta property=\"og:title\" content=\"Instagram\"><meta property=\"og:url\" content=\"https://www.instagram.com/accounts/login/\">"
        #expect(RecipePostPage.instagramCaption(inPostHTML: wall) == nil, "a login page names itself, not a post")
        #expect(RecipePostPage.quotedCaption(in: "12 likes, 3 comments - a.made.up.cook on November 1, 2026: \"Mix well.\". ") == "Mix well.",
                "the caption keeps its own full stop")
    }

    @Test func anInstagramEmbedGivesEachSlideAt1080OnInstagramsOwnHosts() throws {
        let page = try Self.embedPage(caption: "Tartare \"three ways\"\nRecipe in the slides", slides: 10)
        let embed = try #require(RecipePostPage.instagramEmbed(inHTML: page))
        #expect(embed.caption == "Tartare \"three ways\"\nRecipe in the slides")
        #expect(embed.pictureURLs.map(\.absoluteString) == (0..<10).map(Self.slideAddress), "the 1080 rendition, in order")
        let strayHost = try Self.embedPage(caption: "x", slides: 10, extraSlide: ["display_url": "https://elsewhere.example.com/x.jpg"])
        let stray = try #require(RecipePostPage.instagramEmbed(inHTML: strayHost))
        #expect(stray.pictureURLs.isEmpty, "a slide on another host is never fetched, and a carousel is read whole or not at all")
        let long = try #require(RecipePostPage.instagramEmbed(inHTML: try Self.embedPage(caption: "x", slides: 30)))
        #expect(long.pictureURLs.count == RecipePostPage.maxPictures)
        let single = try #require(RecipePostPage.instagramEmbed(inHTML: try Self.embedPage(caption: "x", slides: 0)))
        #expect(single.pictureURLs.count == 1, "a single photo")
        let video = try #require(RecipePostPage.instagramEmbed(inHTML: try Self.embedPage(caption: "x", slides: 0, isVideo: true)))
        #expect(video.pictureURLs.isEmpty, "a video has no picture to read")
        #expect(RecipePostPage.instagramEmbed(inHTML: "<html></html>") == nil)
        #expect(RecipePostPage.instagramFileAddress("https://scontent-abc2-1.cdninstagram.com.elsewhere.example.com/x.jpg") == nil)
        #expect(RecipePostPage.instagramFileAddress("http://scontent-abc2-1.cdninstagram.com/x.jpg") == nil)
    }

    @Test func aTikTokPageIsReadInBothLayouts() throws {
        let phone = try #require(RecipePostPage.tiktokPost(inHTML: try Self.tiktokPage(
            item: ["desc": Self.runOnCaption, "video": Self.spokenWordsBlock()])))
        #expect(phone.caption == Self.runOnCaption, "the phone layout: the caption whole, on one line")
        #expect(phone.spokenWordsURL?.absoluteString == Self.spokenFile, "the creator's own speech before a translation")
        let pieces = Self.linedCaption.components(separatedBy: "\n").map { ["desc": $0] }
        let desktop = try #require(RecipePostPage.tiktokPost(inHTML: try Self.tiktokPage(
            scope: "webapp.video-detail", item: ["desc": "one line", "contents": pieces, "video": ["subtitleInfos": [[String: Any]]()]])))
        #expect(desktop.caption == Self.linedCaption, "the desktop layout keeps the caption's lines")
        #expect(desktop.spokenWordsURL == nil)
        #expect(RecipePostPage.tiktokPost(inHTML: try Self.tiktokPage(status: 10204, item: nil)) == nil, "TikTok says the post is gone")
        #expect(RecipePostPage.tiktokPost(inHTML: "<html><title>TikTok</title></html>") == nil)
    }

    @Test func aTikTokPhotoPostsPicturesComeOnlyFromTikToksOwnHosts() throws {
        let item: [String: Any] = ["desc": "recipe in the photos", "imagePost": ["images": [
            ["imageURL": ["urlList": ["https://p16-common-sign.tiktokcdn-us.com/made/up/1.jpeg?x=1", "https://p19-common-sign.tiktokcdn-us.com/made/up/1b.jpeg"]]],
            ["imageURL": ["urlList": ["https://elsewhere.example.com/2.jpeg"]]]
        ]]]
        let post = try #require(RecipePostPage.tiktokPost(inHTML: try Self.tiktokPage(item: item)))
        #expect(post.pictureURLs.isEmpty, "a picture on another host is never fetched, and a photo post is read whole or not at all")
        let own: [String: Any] = ["desc": "recipe in the photos", "imagePost": ["images": [
            ["imageURL": ["urlList": ["https://p16-common-sign.tiktokcdn-us.com/made/up/1.jpeg?x=1", "https://p19-common-sign.tiktokcdn-us.com/made/up/1b.jpeg"]]],
            ["imageURL": ["urlList": ["https://p16-common-sign.tiktokcdn-us.com/made/up/2.jpeg"]]]
        ]]]
        let whole = try #require(RecipePostPage.tiktokPost(inHTML: try Self.tiktokPage(item: own)))
        #expect(whole.pictureURLs.map(\.absoluteString) == ["https://p16-common-sign.tiktokcdn-us.com/made/up/1.jpeg?x=1",
                                                            "https://p16-common-sign.tiktokcdn-us.com/made/up/2.jpeg"])
        #expect(RecipePostPage.tiktokFileAddress("https://p16.tiktokcdn.xyz/x") == nil, "only .com")
        #expect(RecipePostPage.tiktokFileAddress("https://v16m-webapp.tiktokcdn-eu.com/x") != nil)
        #expect(RecipePostPage.tiktokFileAddress("https://tiktokcdn-us.com.elsewhere.example.com/x") == nil)
        #expect(RecipePostPage.tiktokFileAddress("https://tiktokcdn.example.com/x") == nil, "the name before the last dot decides")
        #expect(RecipePostPage.tiktokFileAddress("https://p16.tiktokcdn-elsewhere.com/x") == nil, "only a short region ending")
    }

    // MARK: - A run-on caption

    @Test func aRunOnCaptionGetsItsLinesBack() throws {
        #expect(RecipePostCaption.isRunOn(Self.runOnCaption))
        #expect(!RecipePostCaption.isRunOn(Self.linedCaption))
        #expect(!RecipePostCaption.isRunOn("Best ramen ever"))
        let lines = RecipePostCaption.lines(fromRunOn: Self.runOnCaption, languages: InputLanguages([])).components(separatedBy: "\n")
        for expected in ["Ingredients:", "200g ramen", "2 cloves garlic, minced", "1 tbsp soy sauce",
                         "Method:", "1. Boil the ramen for 4 minutes.", "2. Fry the garlic for 2 minutes."] {
            #expect(lines.contains(expected), "missing line: \(expected)")
        }
        #expect(lines.contains { $0.hasPrefix("1/2 cup stock (about 120 ml)") }, "an amount in brackets stays with its ingredient")
        #expect(lines.contains { $0.hasPrefix("Serves 2") }, "the servings on a line of their own")
        let draft = try #require(PastedRecipeReader.readLineByLine(lines.joined(separator: "\n"), languages: InputLanguages([])))
        #expect(draft.ingredients.count >= 4, "read \(draft.ingredients.map(\.original))")
        #expect(draft.servings == 2)
        #expect(draft.steps.count >= 3)
    }

    @Test func aNumberInTheTitleIsNotAStepAndACountedListIsSplit() throws {
        // The shape of a real phone-layout caption: a title with "Part 2.", the servings run into the
        // first amount, counted ingredients with no unit, ingredients with no amount, numbered steps.
        let caption = "The Sunday Roast Series, Part 2. Rosemary and Garlic Chicken with Mashed Potato. Makes enough for 4 4 chicken legs or Thighs 2 shallots 4 cloves garlic 2 bay leaves  200ml dry white wine 400g chicken stock  100ml double cream 1 tbsp dijon mustard 20g parsley Mashed potato Olive oil Butter 1. Season the chicken and brown it in a pan 2. Add the wine and let it bubble 3. Pour in the stock and simmer for 20 minutes  4. Stir in the cream and cook at 180c until golden #chicken #sundayroast"
        let text = RecipePostCaption.lines(fromRunOn: caption, languages: InputLanguages([]))
        let lines = text.components(separatedBy: "\n")
        #expect(lines.first == "The Sunday Roast Series, Part 2. Rosemary and Garlic Chicken with Mashed Potato.", "\"Part 2.\" is not a step")
        for expected in ["Makes enough for 4", "4 chicken legs or Thighs", "2 shallots", "4 cloves garlic", "2 bay leaves", "200ml dry white wine",
                         "400g chicken stock", "1 tbsp dijon mustard", "20g parsley", "Mashed potato", "Olive oil", "Butter",
                         "1. Season the chicken and brown it in a pan", "3. Pour in the stock and simmer for 20 minutes"] {
            #expect(lines.contains(expected), "missing line: \(expected) in \(lines)")
        }
        let draft = try #require(PastedRecipeReader.readLineByLine(text, languages: InputLanguages([])))
        #expect(draft.servings == 4)
        #expect(draft.ingredients.count >= 11, "read \(draft.ingredients.map(\.original))")
        #expect(draft.steps.count == 4, "read \(draft.steps)")
        #expect(draft.name.hasPrefix("The Sunday Roast Series"))

        func split(_ caption: String) -> [String] {
            RecipePostCaption.lines(fromRunOn: caption, languages: InputLanguages([])).components(separatedBy: "\n")
        }
        #expect(split("1. Mix it all. 2. Bake. Serves 2. Enjoy! Part 1. Intro") == ["1. Mix it all.", "2. Bake.", "Serves 2. Enjoy! Part 1. Intro"],
                "a servings number and a lone \"1.\" are not steps")
        #expect(split("2 Tbsp Dijon Mustard 1 Cup Greek Yogurt 3 Eggs") == ["2 Tbsp Dijon Mustard", "1 Cup Greek Yogurt", "3 Eggs"],
                "a title-case list is split at its amounts only")
        let paragraph = split("Pasta cremosa\n\nIngredientes: Pasta: 200g a 250g de pasta larga (o la que tengas).Salsa: 3 a 4 cucharadas de aceite.\n\n#pasta")
        #expect(paragraph.contains("Ingredientes:") && paragraph.contains("200g a 250g de pasta larga (o la que tengas)."), "\(paragraph)")
        #expect(paragraph.contains("3 a 4 cucharadas de aceite."), "a range is one amount: \(paragraph)")
    }

    @Test func bulletsEmojiDashesAndBracketedAmountsBreakARunOnCaption() {
        func lines(_ text: String) -> [String] {
            RecipePostCaption.lines(fromRunOn: text, languages: InputLanguages([])).components(separatedBy: "\n")
        }
        let emoji = lines("High protein bowl 🔥 🍗 500g chicken thigh 🍚 2 cups cooked rice 🥑 1 avocado 🌶 1 tsp chili flakes Marinate the chicken for 20 minutes then grill it.")
        #expect(emoji.contains("500g chicken thigh") && emoji.contains("2 cups cooked rice") && emoji.contains("1 avocado"))
        #expect(emoji.contains("1 tsp chili flakes"), "the sentence behind the last ingredient is its own line: \(emoji)")
        let dashes = lines("Brownies!! - 200g dark chocolate - 150g butter - 3 eggs - ¾ cup flour Bake 25 minutes at 180C.")
        #expect(dashes.contains("200g dark chocolate") && dashes.contains("3 eggs") && dashes.contains("¾ cup flour"), "\(dashes)")
        #expect(dashes.contains("Bake 25 minutes at 180C."), "an oven heat is not an amount: \(dashes)")
        let bracketed = lines("Flour (250g) Eggs (2 medium) Milk (300ml) Whisk and fry.")
        #expect(bracketed.prefix(3) == ["Flour (250g)", "Eggs (2 medium)", "Milk (300ml)"], "\(bracketed)")
        let spanish = lines("Salsa verde Ingredientes: 500 g tomatillos 2 chiles serranos 1 diente de ajo Preparación: Asa los tomatillos 10 minutos.")
        #expect(spanish.contains("500 g tomatillos") && spanish.contains("2 chiles serranos") && spanish.contains("1 diente de ajo"), "\(spanish)")
        #expect(spanish.contains("Asa los tomatillos 10 minutos."), "a time is not an amount: \(spanish)")
        #expect(lines("Prep 👉🏼 2 cups flour 👉🏼 1 tsp salt").contains("2 cups flour"), "a skin-tone bullet leaves nothing behind")
        #expect(lines("Preparation Time: 5 min Cook Time: 10 min") == ["Preparation Time: 5 min Cook Time: 10 min"], "not a steps heading")
        let prose = "We went to the market and I bought 3 things and spent 20 minutes chatting with the baker about how they proof dough."
        #expect(lines(prose) == [prose], "a sentence is left whole")
        #expect(lines("2 tbsp Dijon mustard 1 cup Greek yogurt").contains("2 tbsp Dijon mustard"), "a capitalised food stays with its amount")
        #expect(RecipePostCaption.lines(fromRunOn: Self.linedCaption).components(separatedBy: "\n")
                == Self.linedCaption.components(separatedBy: "\n").filter { !$0.isEmpty }, "a caption with its lines keeps them")
    }

    @Test func aCaptionsLinkToTheCreatorsOwnSiteIsFound() {
        func link(_ text: String) -> String? { RecipePostCaption.creatorLink(in: text)?.absoluteString }
        #expect(link("Full recipe at example.com/tartare 🙌 follow @made.up.cook for more") == "https://example.com/tartare")
        #expect(link("Recipe: http://www.example.org/recipes/pie#top") == "https://www.example.org/recipes/pie")
        #expect(link("link in bio! linktr.ee/madeup or instagram.com/madeup or youtu.be/abc") == nil)
        #expect(link("Get it on www.youtube.com/watch?v=abc then example.org/pie") == "https://example.org/pie")
        #expect(link("no link here, 2.5 cups e.g. flour, mail cook@example.com") == nil)
        #expect(link("follow @cook.example.com") == nil, "a handle is not a link")
        #expect(link(Self.commentsCaption) == nil)
    }

    @Test func spokenWordsAreTheFilesTextOnly() {
        let words = RecipePostCaption.spokenWords(fromWebVTT: "WEBVTT\nKind: captions\n\n1\n00:00:00.000 --> 00:00:02.000\nToday we make ramen.\n\n2\n00:00:02.000 --> 00:00:04.000\nStart with <c>200 grams</c> of ramen\n\n3\n00:00:04.000 --> 00:00:06.000\nStart with <c>200 grams</c> of ramen\n\n4\n00:00:06.000 --> 00:00:08.000\nand boil it. Then eat!\n")
        #expect(words == "Today we make ramen.\nStart with 200 grams of ramen and boil it.\nThen eat!")
        #expect(RecipePostCaption.spokenWords(fromWebVTT: "<html>not captions</html>").isEmpty)
        #expect(RecipePostCaption.spokenWords(fromWebVTT: String(repeating: "\u{0}", count: 64)).isEmpty, "a video's bytes are never read as words")
    }

    // MARK: - Pacing

    @Test func fortyPostsADayPerSiteAndAnHoursRestAfterARefusal() throws {
        let defaults = try Self.scratchDefaults()
        let morning = Date(timeIntervalSince1970: 1_800_000_000)
        for _ in 0..<RecipePostBudget.dailyCap {
            #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: morning) == .open)
            RecipePostTally.recordPost(for: .instagram, in: defaults, now: morning)
        }
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: morning) == .spent)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: morning) == .open, "each site has its own tally")
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: morning.addingTimeInterval(2 * 86_400)) == .open, "a new day")

        RecipePostTally.recordRefusal(for: .tiktok, in: defaults, now: morning)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: morning.addingTimeInterval(3_599)) == .resting)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: morning.addingTimeInterval(3_601)) == .open)
        RecipePostTally.recordRefusal(for: .instagram, in: defaults, now: morning)
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: morning) == .resting, "a rest outranks the cap")

        RecipePostTally.clearAll(in: defaults)
        #expect(defaults.object(forKey: RecipePostTally.tallyKey) == nil)
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: morning) == .open)
    }

    @Test func aTamperedTallyCannotRaiseTheCap() throws {
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        defaults.set(["instagram": ["day": RecipePostBudget.dayStamp(now), "used": -500]], forKey: RecipePostTally.tallyKey)
        #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: now).used == 0)
        defaults.set(["instagram": "nonsense", "tiktok": ["day": 7, "used": "x"]], forKey: RecipePostTally.tallyKey)
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: now) == .open)
        #expect(RecipePostTally.budget(for: .tiktok, in: defaults, now: now).used == 0)
    }

    @Test func aStoredRestNeverOutlastsAnHourFromNow() throws {
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        defaults.set(["tiktok": ["day": RecipePostBudget.dayStamp(now), "used": 1, "restUntil": now.timeIntervalSince1970 + 86_400 * 365]],
                     forKey: RecipePostTally.tallyKey)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .resting)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now.addingTimeInterval(3_601)) == .open)
    }

    @Test func theWipeFunnelClearsTheTally() throws {
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("RecipePostTally.clearAll()"), "Delete everything must clear the posts tally")
    }

    // MARK: - The tiers

    @Test func aCaptionWithTheRecipeIsOneRequestAndNothingMore() async throws {
        let transport = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page(Self.instagramPage(caption: Self.linedCaption), at: Self.instagramReel)
        ])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reading = await Self.reader(transport, defaults: defaults, now: now).read(
            Self.record("https://www.instagram.com/reels/XyZ98765432/?igsh=MWx5abc"), photos: [])
        let seed = try #require(Self.seed(reading))
        #expect(transport.addresses == [Self.instagramReel], "one request, to the shared address with igsh cut")
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.ingredients.count == 3)
        #expect(seed.shared?.url?.absoluteString == Self.instagramReel)
        #expect(seed.shared?.isSpokenWords == false)
        #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: now).used == 1)
    }

    @Test func aCaptionTheShareAlreadyCarriedIsReadWithNoRequest() async throws {
        let transport = CannedRecipePostTransport()
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(
            Self.record("https://www.tiktok.com/@made.up.cook/video/7700000000000000001?_r=1&_t=ZT-made-up", text: Self.linedCaption), photos: [])
        #expect(Self.seed(reading) != nil)
        #expect(transport.requests.isEmpty)
    }

    @Test func aTikTokRunOnCaptionIsSplitAndRead() async throws {
        let page = try Self.tiktokPage(item: ["desc": Self.runOnCaption, "video": Self.spokenWordsBlock()])
        let transport = CannedRecipePostTransport([Self.tiktokVideo: CannedRecipePostTransport.page(page, at: Self.tiktokVideo)])
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(
            Self.record("https://www.tiktok.com/@made.up.cook/video/7700000000000000001?_r=1&_t=ZT-made-up"), photos: [])
        let seed = try #require(Self.seed(reading))
        #expect(transport.addresses == [Self.tiktokVideo], "the address without _r and _t, and no spoken-words request")
        #expect(seed.ingredients.count >= 4)
        #expect(seed.servings == 2)
        #expect(!seed.steps.isEmpty && seed.shared?.stepsAreSpokenWords == false, "a caption with its own steps keeps them")
    }

    @Test func aShortLinkKeepsTheLongAddressItLedTo() async throws {
        let short = "https://vm.tiktok.com/ZMadeUp1/"
        let page = try Self.tiktokPage(item: ["desc": Self.linedCaption, "video": [String: Any]()])
        let transport = CannedRecipePostTransport([short: CannedRecipePostTransport.page(page, at: short, final: Self.tiktokVideo + "?_r=1&_t=ZT-made-up")])
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(short), photos: [])))
        #expect(seed.shared?.url?.absoluteString == Self.tiktokVideo, "the long address, cleaned")
    }

    @Test func aCaptionThatPointsAtTheCreatorsSiteReadsTheRecipeThere() async throws {
        let caption = "The creamiest ramen! Full recipe at example.com/garlic-ramen?utm_source=ig 🙌"
        let transport = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page(Self.instagramPage(caption: caption), at: Self.instagramReel)
        ])
        let log = FetchLog()
        let html = "<html><head><script type=\"application/ld+json\">\(Self.recipeJSONLD)</script></head><body>x</body></html>"
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults(), html: html, log: log).read(Self.record(Self.instagramReel), photos: [])
        let seed = try #require(Self.seed(reading))
        #expect(log.urls.map(\.absoluteString) == ["https://example.com/garlic-ramen"], "the creator's page, without the campaign parameter")
        #expect(transport.addresses == [Self.instagramReel], "nothing more is asked of Instagram")
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.shared?.displayHost == "example.com")
    }

    @Test func aCarouselsSlidesAreFetchedInOrderAndReadOnThePhone() async throws {
        let embed = try Self.embedPage(caption: "Recipe in the slides", slides: 3)
        let transport = CannedRecipePostTransport([
            Self.instagramPost: CannedRecipePostTransport.page(Self.instagramPage(caption: "Recipe in the slides ➡️"), at: Self.instagramPost),
            Self.instagramEmbed: CannedRecipePostTransport.page(embed, at: Self.instagramEmbed),
            Self.slideAddress(0): Self.slidePicture(0), Self.slideAddress(1): Self.slidePicture(1), Self.slideAddress(2): Self.slidePicture(2)
        ])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reading = await Self.reader(transport, defaults: defaults, now: now, slideTexts: ["", Self.slideText, ""]).read(
            Self.record(Self.instagramPost + "?igsh=abc&img_index=2"), photos: [])
        #expect(transport.addresses == [Self.instagramPost, Self.instagramEmbed, Self.slideAddress(0), Self.slideAddress(1), Self.slideAddress(2)])
        #expect(RecipePostReader.holdsRecipe(reading) || Self.seed(reading) != nil, "the slides' text was read into a recipe")
        #expect(Self.gap(reading) == nil)
        #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: now).used == 1, "one post, however many pictures")
        let pictureRequest = try #require(transport.requests.last)
        #expect(pictureRequest.value(forHTTPHeaderField: "Accept-Language") == "en")
        #expect(pictureRequest.value(forHTTPHeaderField: "User-Agent") == FoodProductWebImporter.safariUserAgent)
    }

    @Test func aSlideThatDoesNotArriveEndsTheFetchingAndNothingIsReadFromHalfACarousel() async throws {
        let embed = try Self.embedPage(caption: "Recipe in the slides", slides: 3)
        let transport = CannedRecipePostTransport([
            Self.instagramPost: CannedRecipePostTransport.page(Self.instagramPage(caption: "Recipe in the slides"), at: Self.instagramPost),
            Self.instagramEmbed: CannedRecipePostTransport.page(embed, at: Self.instagramEmbed),
            Self.slideAddress(0): Self.slidePicture(0), Self.slideAddress(2): Self.slidePicture(2)
        ])
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults(), slideTexts: [Self.slideText, "", ""]).read(
            Self.record(Self.instagramPost), photos: [])
        #expect(Self.gap(reading) == .postNoRecipe(.instagram))
        #expect(transport.addresses == [Self.instagramPost, Self.instagramEmbed, Self.slideAddress(0), Self.slideAddress(1)],
                "slide 2 is asked for once, never again, and slide 3 not at all")
    }

    @Test func aSlideAnsweredWithAnythingBut200IsARefusal() async throws {
        let embed = try Self.embedPage(caption: "Recipe in the slides", slides: 3)
        let forbidden = RecipePostAnswer(statusCode: 403, finalURL: URL(string: Self.slideAddress(1)), mimeType: "text/html", body: Data("no".utf8))
        let transport = CannedRecipePostTransport([
            Self.instagramPost: CannedRecipePostTransport.page(Self.instagramPage(caption: "Recipe in the slides"), at: Self.instagramPost),
            Self.instagramEmbed: CannedRecipePostTransport.page(embed, at: Self.instagramEmbed),
            Self.slideAddress(0): Self.slidePicture(0), Self.slideAddress(1): forbidden, Self.slideAddress(2): Self.slidePicture(2)
        ])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reading = await Self.reader(transport, defaults: defaults, now: now, slideTexts: [Self.slideText, "", ""]).read(
            Self.record(Self.instagramPost), photos: [])
        #expect(Self.gap(reading) == .postRefused(.instagram))
        #expect(transport.requests.count == 4, "slide 3 is not asked for after the refusal")
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: now) == .resting)
    }

    @Test func anEmbedPageThatIsRefusedSaysSoAndStartsTheRest() async throws {
        let transport = CannedRecipePostTransport([
            Self.instagramPost: CannedRecipePostTransport.page(Self.instagramPage(caption: "Recipe in the slides"), at: Self.instagramPost),
            Self.instagramEmbed: CannedRecipePostTransport.page("<html></html>", at: Self.instagramEmbed, status: 429)
        ])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.instagramPost), photos: [])) == .postRefused(.instagram))
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: now) == .resting)
    }

    @Test func anAddressThatIsNotAPostIsNeverAskedFor() async throws {
        let transport = CannedRecipePostTransport()
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for page in ["https://www.tiktok.com/@made.up.cook", "https://www.instagram.com/a.made.up.cook/", "https://www.tiktok.com/music/made-up-123"] {
            #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(page), photos: [])) == .pageUnreadable, "\(page)")
        }
        #expect(transport.requests.isEmpty)
        #expect(RecipePostTally.budget(for: .tiktok, in: defaults, now: now).used == 0)
        // A short link that lands on the front page is nothing to read, and not a refusal.
        let short = "https://vm.tiktok.com/ZMadeUp1/"
        let landed = CannedRecipePostTransport([short: CannedRecipePostTransport.page("<html>TikTok</html>", at: short, final: "https://www.tiktok.com/")])
        #expect(Self.gap(await Self.reader(landed, defaults: defaults, now: now).read(Self.record(short), photos: [])) == .pageUnreadable)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .open)
    }

    @Test func aThinCaptionSentWithTheLinkStillAsksThePost() async throws {
        let thin = "Ingredients:\n200 g ramen"
        let transport = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page(Self.instagramPage(caption: Self.linedCaption), at: Self.instagramReel)
        ])
        let full = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.instagramReel, text: thin), photos: [])))
        #expect(full.ingredients.count == 3, "one line is not the recipe: the post is read")
        let offline = CannedRecipePostTransport()
        let kept = try #require(Self.seed(await Self.reader(offline, defaults: try Self.scratchDefaults()).read(Self.record(Self.instagramReel, text: thin), photos: [])))
        #expect(kept.ingredients.count == 1, "when the post yields nothing, what the share carried is kept")
    }

    @Test func anOrdinaryPageFetchIsNeverRedirectedOntoTheTwoSites() {
        func follows(_ address: String) -> Bool { RecipeWebImporter.RedirectValidator.follows(URL(string: address)) }
        #expect(follows("https://www.example.org/recipe"))
        #expect(!follows("https://www.instagram.com/p/AbCdEf12345/"), "only the post client asks Instagram")
        #expect(!follows("https://vm.tiktok.com/ZMadeUp1/"), "only the post client asks TikTok")
        #expect(!follows("https://127.0.0.1/x"))
        #expect(!follows("http://www.example.org/recipe"))
    }

    @Test func aReelWithNoRecipeInItsCaptionAsksForNoPictures() async throws {
        let transport = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page(Self.instagramPage(caption: Self.commentsCaption), at: Self.instagramReel)
        ])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reading = await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.instagramReel), photos: [])
        #expect(Self.gap(reading) == .postNoRecipe(.instagram), "recipe in the comments: paste it or pick a screenshot")
        #expect(transport.addresses == [Self.instagramReel], "no embed page, no comments address")
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: now) == .open, "not a refusal: no rest")
    }

    @Test func tikTokSpokenWordsAreTheLastTierAndEveryRowIsMarkedCheck() async throws {
        let page = try Self.tiktokPage(item: ["desc": Self.commentsCaption, "video": Self.spokenWordsBlock()])
        let transport = CannedRecipePostTransport([
            Self.tiktokVideo: CannedRecipePostTransport.page(page, at: Self.tiktokVideo),
            Self.spokenFile: RecipePostAnswer(statusCode: 200, finalURL: URL(string: Self.spokenFile), mimeType: "video/mp4", body: Data(Self.webVTT.utf8))
        ])
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(transport.addresses == [Self.tiktokVideo, Self.spokenFile])
        #expect(seed.shared?.isSpokenWords == true)
        #expect(seed.ingredients.count == 2)
        #expect(seed.rowNotes.count == seed.ingredients.count, "every row carries a note")
        let everyRowIsFlagged = seed.rowNotes.values.allSatisfy { $0.match != .confident }
        #expect(everyRowIsFlagged)
        #expect(seed.rowNotes.values.contains { $0.match == .check }, "a bound row reads Check, not confident")
        #expect(seed.name == "Ramen", "the dish the post's tag names: a sentence of speech is never a name")
        #expect(!SharedRecipeReviewSheet.needsName(seed))
        #expect(PastedReadNote(seed: seed)?.isSpokenWords == true)
    }

    @Test func aFileThatIsNotSpokenWordsYieldsNothing() async throws {
        let page = try Self.tiktokPage(item: ["desc": Self.commentsCaption, "video": Self.spokenWordsBlock()])
        let transport = CannedRecipePostTransport([
            Self.tiktokVideo: CannedRecipePostTransport.page(page, at: Self.tiktokVideo),
            Self.spokenFile: RecipePostAnswer(statusCode: 200, finalURL: URL(string: Self.spokenFile), mimeType: "video/mp4", body: Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]))
        ])
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])
        #expect(Self.gap(reading) == .postNoRecipe(.tiktok))
    }

    // MARK: - A caption with no steps: the method spoken in the video (owner pick 2026-12-02)

    @Test func spokenStepsAreTheMiddleOfTheSpeechAsSpoken() {
        let steps = RecipePostCaption.spokenSteps(inSpokenWords: Self.spokenMethod.joined(separator: "\n"))
        #expect(steps == [
            "First we are going to boil the ramen for four minutes.", "While that goes, mince the garlic.",
            "A little soy sauce goes in next.", "Then toss everything together in the pan."
        ], "from the first cooking action to the last; the greeting, the goodbye and a one-word aside are dropped")
        for word in ["melting", "Added", "stirring", "baking,", "fried", "tosses", "sautéed", "whisk.", "añadimos", "mezcla"] {
            #expect(RecipePostCaption.namesAction(word), "\(word)")
        }
        for word in ["let", "put", "taste", "cheese", "seasonal", "to", "an"] {
            #expect(!RecipePostCaption.namesAction(word), "\(word)")
        }
        #expect(RecipePostCaption.spokenSteps(inSpokenWords: "Welcome back.\nBoil the ramen.\nSee you soon.").isEmpty,
                "one sentence with a cooking action is not a method")
        #expect(RecipePostCaption.spokenSteps(inSpokenWords: "Welcome back to my kitchen.\nThis song is my favourite.").isEmpty)
        let endless = "boil the ramen " + String(repeating: "and then stir it some more ", count: 20) + "\nthen toss it all together"
        #expect(RecipePostCaption.spokenSteps(inSpokenWords: endless).isEmpty, "speech with no sentence marks is not cut into steps")
        let long = (0..<200).map { "Stir it again, time number \($0)." }.joined(separator: "\n")
        #expect(RecipePostCaption.spokenSteps(inSpokenWords: long).count == RecipePostCaption.maxSpokenSteps)
    }

    @Test func aCaptionWithIngredientsAndNoStepsTakesItsStepsFromTheSpokenWords() async throws {
        let transport = try Self.tiktokTransport(caption: Self.steplessCaption, spoken: Self.spokenAnswer(Self.webVTT(of: Self.spokenMethod)))
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(transport.addresses == [Self.tiktokVideo, Self.spokenFile], "the post, then its spoken-words file; never the video")
        #expect(seed.name == "Garlic Ramen" && seed.ingredients.count == 3, "the name and ingredients stay the caption's")
        #expect(seed.steps.map(\.text) == [
            "Boil the ramen for four minutes.", "While that goes, mince the garlic.",
            "A little soy sauce goes in next.", "Toss everything together in the pan."
        ], "the method's sentences with the talk off their fronts (the helper is off here)")
        #expect(seed.shared?.spokenWords == [
            "First we are going to boil the ramen for four minutes.", "While that goes, mince the garlic.",
            "A little soy sauce goes in next.", "Then toss everything together in the pan."
        ], "what was said, for the review's row")
        #expect(seed.shared?.stepsWrittenByHelper == false)
        #expect(seed.shared?.stepsAreSpokenWords == true)
        #expect(seed.shared?.isSpokenWords == false, "the rows were read from the caption: not every one is marked Check")
        #expect(seed.rowNotes.count < seed.ingredients.count)
        let note = try #require(PastedReadNote(seed: seed))
        #expect(note.stepsAreSpokenWords)
        #expect(note.sentences.contains { $0.contains("words spoken in the video") })
        #expect(RecipePostTally.budget(for: .tiktok, in: defaults, now: now).used == 1, "one post, whatever it took to read")
    }

    // MARK: - Written steps that arrive run together (owner pick 2026-12-02)

    @Test func dashBulletedStepsAreOneStepEach() throws {
        // Made up, in the shape of a phone-page caption: dashes for bullets, "Method" with no colon.
        let caption = "Bean bake for a cold night  Ingredients  2 cans beans  1 onion (chopped)  Salt & Pepper Method -fry the onion in some oil until soft (about 5 mins) -add the beans and a splash of water  -cover and simmer for 15 - 20 mins, stirring now and then -season to taste"
        let draft = try #require(PastedRecipeReader.readLineByLine(RecipePostCaption.lines(fromRunOn: caption)))
        #expect(draft.steps == [
            "fry the onion in some oil until soft (about 5 mins)", "add the beans and a splash of water",
            "cover and simmer for 15 - 20 mins, stirring now and then", "season to taste"
        ], "four steps, and the dash of a range stays in its step")
        // "Salt & Pepper" is two ingredients (2026-12-03).
        #expect(draft.ingredients.map(\.original) == ["2 cans beans", "1 onion (chopped)", "Salt", "Pepper"],
                "the last ingredient is not glued to the heading")
    }

    @Test func aStepsHeadingFollowedByAnEmojiIsAHeading() throws {
        let caption = "Bean bake  Ingredients👇 2 cans beans 1 onion  Method👇 Fry the onion until soft. Add the beans.  Simmer for 15 minutes and serve."
        let draft = try #require(PastedRecipeReader.readLineByLine(RecipePostCaption.lines(fromRunOn: caption)))
        #expect(draft.steps == ["Fry the onion until soft. Add the beans.", "Simmer for 15 minutes and serve."],
                "the heading is not the first words of step 1, and the writer's own grouping of sentences stays")
        #expect(draft.ingredients.count == 2)
    }

    @Test func aDashAmongTheIngredientsOrInAWordIsLeftAlone() {
        #expect(RecipePostCaption.dashSteps("Cook on a low-medium heat until soft") == ["Cook on a low-medium heat until soft"])
        #expect(RecipePostCaption.dashSteps("Simmer for 15 - 20 minutes") == ["Simmer for 15 - 20 minutes"])
        let lined = RecipePostCaption.lines(fromRunOn: "Bean bake\nIngredients:\n2 onions -chopped\n1 can beans\nMethod:\nFry the onions.")
        #expect(lined.contains("2 onions -chopped"), "under the ingredients a dash sets off a note")
    }

    @Test func aRecipeReadInPartsSaysWhyTheHelperDidNotRead() async throws {
        let transport = try Self.tiktokTransport(caption: Self.steplessPartsCaption, spoken: nil)
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])
        guard case .parts(let parts) = reading else {
            Issue.record("a caption with two part headings reads as parts")
            return
        }
        let allSay = parts.reading.parts.allSatisfy { $0.helperMiss == .off }
        #expect(allSay, "each part carries the reader's reason")
        let dish = try #require(parts.reading.plan().dish)
        #expect(dish.draft.helperMiss == .off)
        let note = try #require(PastedReadNote(seed: PastedRecipeSeed(draft: dish.draft, rows: [])))
        #expect(note.sentences.contains("The quiet helper is off."), "the dish's review names the reason, not \"off or resting\"")
    }

    @Test func aPostIsNamedAfterItsDishFromItsTagsAndTheSpeech() async throws {
        // Made up: a first line that is a sentence about the dish, the dish only in a tag and in the speech.
        let caption = "You are not ready for how good this weeknight dinner is going to be\n\nIngredients:\n200 g ramen\n2 cloves garlic\n1 tbsp soy sauce\n\n#ramen #garlicramen #dinner"
        let spoken = try Self.tiktokTransport(caption: caption, spoken: Self.spokenAnswer(Self.webVTT(of: Self.spokenMethod)))
        let named = try #require(Self.seed(await Self.reader(spoken, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(named.name == "Garlic Ramen", "the tag #garlicramen, found as words in what is said first")
        let silent = try Self.tiktokTransport(caption: caption, spoken: nil)
        let tagged = try #require(Self.seed(await Self.reader(silent, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(tagged.name == "Ramen", "without the speech, the one tag that is a dish by itself")
        let untagged = caption.replacingOccurrences(of: "#ramen #garlicramen #dinner", with: "#dinner #easymeals")
        let nameless = try Self.tiktokTransport(caption: untagged, spoken: nil)
        let unnamed = try #require(Self.seed(await Self.reader(nameless, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(unnamed.name.isEmpty, "a sentence about the dish is not its name")
        #expect(SharedRecipeReviewSheet.needsName(unnamed), "so the review asks for one")
    }

    @Test func aCaptionWhoseOnlyStepAsksToBeFollowedStillTakesItsStepsFromTheSpokenWords() async throws {
        // Made up: the caption's last line is not a step, and the line-by-line reader reads it as one.
        let caption = "Garlic Ramen\n\nIngredients:\n200 g ramen\n2 cloves garlic\n1 tbsp soy sauce\n\nNow all that is left is to tag me when you try it\n\n#ramen"
        let transport = try Self.tiktokTransport(caption: caption, spoken: Self.spokenAnswer(Self.webVTT(of: Self.spokenMethod)))
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(transport.addresses == [Self.tiktokVideo, Self.spokenFile], "the spoken words are asked for")
        #expect(seed.steps.count == 4 && seed.shared?.stepsAreSpokenWords == true, "and their steps replace the leftover line")
    }

    @Test func aWrittenMethodInALanguageTheStepWordsDoNotCoverIsNeverReplacedByTheSpeech() async throws {
        // Made up, in French: three written steps with no number, none of which the step words know.
        let caption = "Soupe de ramen\n\nIngrédients:\n200 g ramen\n2 gousses d'ail\n1 cuillère de sauce soja\n\nPréparation:\nMettre les nouilles dans une casserole.\nMélanger délicatement avec un fouet.\nVerser dans un bol et déguster.\n\n#ramen"
        let transport = try Self.tiktokTransport(caption: caption, spoken: Self.spokenAnswer(Self.webVTT(of: Self.spokenMethod)))
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(transport.addresses == [Self.tiktokVideo], "the spoken words are not asked for")
        #expect(seed.steps.map(\.text) == [
            "Mettre les nouilles dans une casserole.", "Mélanger délicatement avec un fouet.", "Verser dans un bol et déguster."
        ], "the written method stays")
        #expect(seed.shared?.stepsAreSpokenWords == false)
    }

    @Test func partsWithNoStepsGetTheSpokenMethodAsTheDishsSteps() async throws {
        let transport = try Self.tiktokTransport(caption: Self.steplessPartsCaption, spoken: Self.spokenAnswer(Self.webVTT(of: Self.spokenMethod)))
        let reading = await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.tiktokVideo), photos: [])
        guard case .parts(let parts) = reading else {
            Issue.record("a caption with two part headings reads as parts")
            return
        }
        #expect(transport.addresses == [Self.tiktokVideo, Self.spokenFile])
        #expect(parts.reading.parts.count == 2)
        #expect(parts.reading.dishSteps.count == 4 && parts.reading.parts.allSatisfy(\.steps.isEmpty))
        #expect(parts.source?.stepsAreSpokenWords == true)
        #expect(parts.reading.plan().dish?.draft.steps.count == 4, "the dish's editor opens with them")
    }

    @Test func aRefusedSpokenWordsFileKeepsTheCaptionsRecipeAndStartsTheRest() async throws {
        let transport = try Self.tiktokTransport(caption: Self.steplessCaption, spoken: Self.spokenAnswer("", status: 403))
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.tiktokVideo), photos: [])))
        #expect(seed.ingredients.count == 3 && seed.steps.isEmpty, "the caption's recipe still opens")
        #expect(seed.shared?.stepsAreSpokenWords == false)
        #expect(PastedReadNote(seed: seed)?.stepsAreSpokenWords == false)
        #expect(transport.requests.count == 2, "never retried")
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .resting, "a refusal is a refusal")
    }

    @Test func spokenWordsThatDoNotArriveOrHoldNoMethodLeaveTheRecipeAsTheCaptionGaveIt() async throws {
        let chatter = Self.webVTT(of: ["Hey everyone, welcome back to my kitchen.", "This one is my favourite dinner.", "See you next time."])
        let notWords = RecipePostAnswer(statusCode: 200, finalURL: URL(string: Self.spokenFile), mimeType: "video/mp4", body: Data([0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]))
        // R2: three answers.
        for spoken in [nil, Self.spokenAnswer(chatter), notWords] {
            let transport = try Self.tiktokTransport(caption: Self.steplessCaption, spoken: spoken)
            let defaults = try Self.scratchDefaults()
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let seed = try #require(Self.seed(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.tiktokVideo), photos: [])))
            #expect(seed.ingredients.count == 3 && seed.steps.isEmpty)
            #expect(seed.shared?.stepsAreSpokenWords == false)
            #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .open, "not a refusal: no rest")
        }
    }

    @Test func anInstagramCaptionWithNoStepsAsksForNothingMore() async throws {
        let transport = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page(Self.instagramPage(caption: Self.steplessCaption), at: Self.instagramReel)
        ])
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.record(Self.instagramReel), photos: [])))
        #expect(transport.addresses == [Self.instagramReel], "Instagram serves no spoken words")
        #expect(seed.steps.isEmpty && seed.shared?.stepsAreSpokenWords == false)
    }

    // MARK: - A post shared from Safari (owner pick 2026-12-02)

    @Test func aPostSharedFromSafariIsReadByThePostReader() async throws {
        let transport = try Self.tiktokTransport(caption: Self.linedCaption, spoken: nil)
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reading = await Self.reader(transport, defaults: defaults, now: now).read(
            Self.safariRecord("https://www.tiktok.com/@made.up.cook/video/7700000000000000001?is_from_webapp=1&sender_device=pc"), photos: [])
        let seed = try #require(Self.seed(reading))
        #expect(transport.addresses == [Self.tiktokVideo], "one request, to the post's address with its query cut")
        #expect(seed.name == "Garlic Ramen" && seed.ingredients.count == 3 && seed.steps.count == 2)
        #expect(seed.shared?.url?.absoluteString == Self.tiktokVideo)
        #expect(RecipePostTally.budget(for: .tiktok, in: defaults, now: now).used == 1, "counted as any post is")

        let instagram = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page(Self.instagramPage(caption: Self.linedCaption), at: Self.instagramReel)
        ])
        let reel = await Self.reader(instagram, defaults: try Self.scratchDefaults()).read(Self.safariRecord(Self.instagramReel), photos: [])
        #expect(Self.seed(reel)?.ingredients.count == 3)
        #expect(instagram.addresses == [Self.instagramReel])
    }

    @Test func aSafariShareOfAPostTakesItsStepsFromTheSpokenWordsToo() async throws {
        let transport = try Self.tiktokTransport(caption: Self.steplessCaption, spoken: Self.spokenAnswer(Self.webVTT(of: Self.spokenMethod)))
        let seed = try #require(Self.seed(await Self.reader(transport, defaults: try Self.scratchDefaults()).read(Self.safariRecord(Self.tiktokVideo), photos: [])))
        #expect(transport.addresses == [Self.tiktokVideo, Self.spokenFile])
        #expect(seed.steps.count == 4 && seed.shared?.stepsAreSpokenWords == true)
    }

    @Test func aSafariShareOfAPostThatCannotBeReadFallsBackToThePageSafariLoaded() async throws {
        let wall = "<html><head><title>TikTok</title></head><body>Verify to continue</body></html>"
        let refusing = CannedRecipePostTransport([Self.tiktokVideo: CannedRecipePostTransport.page(wall, at: Self.tiktokVideo)])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reader = Self.reader(refusing, defaults: defaults, now: now)
        #expect(Self.gap(await reader.read(Self.safariRecord(Self.tiktokVideo, pageText: Self.safariChatterText), photos: [])) == .postRefused(.tiktok),
                "nothing in the page either: the gap says the site refused, not that the page held no recipe")
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .resting)
        // During the rest nothing is asked, and a page that does hold a recipe is still read.
        let withData = Self.safariRecord(Self.tiktokVideo, jsonLD: [Self.recipeJSONLD])
        let seed = try #require(Self.seed(await reader.read(withData, photos: [])))
        #expect(seed.name == "Garlic Ramen" && seed.ingredients.count == 2)
        #expect(refusing.requests.count == 1, "no request during the rest")
    }

    @Test func aSafariShareOfAPageThatIsNotAPostAsksTheSitesForNothing() async throws {
        let transport = CannedRecipePostTransport()
        let reader = Self.reader(transport, defaults: try Self.scratchDefaults())
        // R2: three addresses.
        for address in ["https://www.tiktok.com/@made.up.cook", "https://www.instagram.com/a.made.up.cook/", "https://noodles.example.com/garlic-ramen"] {
            #expect(Self.gap(await reader.read(Self.safariRecord(address, pageText: Self.safariChatterText), photos: [])) == .noRecipeOnPage, "\(address)")
        }
        #expect(transport.requests.isEmpty)
        let page = Self.safariRecord("https://noodles.example.com/garlic-ramen", jsonLD: [Self.recipeJSONLD])
        #expect(Self.seed(await reader.read(page, photos: []))?.name == "Garlic Ramen", "any other page Safari loaded is read as before")
    }

    /// The caption Safari had loaded holds the whole recipe, so it is read from there (2026-12-03): the site's
    /// own lines around it are none of it, and the site is asked for nothing.
    @Test func aPageSafariLoadedIsReadForTheRecipeInItsCaption() async throws {
        let transport = CannedRecipePostTransport()
        let reader = Self.reader(transport, defaults: try Self.scratchDefaults())
        let seed = try #require(Self.seed(await reader.read(Self.safariRecord("https://www.tiktok.com/@made.up.cook"), photos: [])))
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.ingredients.map(\.quantity) == [200, 2, 1], "the caption's three lines and nothing of the site's")
        #expect(seed.steps.isEmpty)
        let quoted = Set(seed.rowNotes.values.map(\.original))
        #expect(quoted.isSubset(of: ["200 g ramen", "2 cloves garlic", "1 tbsp soy sauce"]), "\(quoted)")
        #expect(transport.requests.isEmpty)
    }

    // MARK: - Refusals and limits

    @Test func aRefusalShowsTheFallbackAndTheSiteIsLeftAloneForAnHour() async throws {
        let transport = CannedRecipePostTransport([
            Self.instagramReel: CannedRecipePostTransport.page("<html>log in</html>", at: Self.instagramReel, final: "https://www.instagram.com/accounts/login/")
        ])
        let defaults = try Self.scratchDefaults()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: start).read(Self.record(Self.instagramReel), photos: [])) == .postRefused(.instagram))
        #expect(transport.requests.count == 1, "never retried")
        let soon = start.addingTimeInterval(1_800)
        #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: soon).read(Self.record(Self.instagramPost), photos: [])) == .postResting(.instagram))
        #expect(transport.requests.count == 1, "no request during the rest")
        let later = start.addingTimeInterval(3_700)
        _ = await Self.reader(transport, defaults: defaults, now: later).read(Self.record(Self.instagramReel), photos: [])
        #expect(transport.requests.count == 2, "after the hour it asks again")
    }

    @Test func aPageWithoutThePostsDataIsARefusalToo() async throws {
        let wall = "<html><head><title>TikTok</title></head><body>Verify to continue</body></html>"
        let transport = CannedRecipePostTransport([Self.tiktokVideo: CannedRecipePostTransport.page(wall, at: Self.tiktokVideo)])
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.tiktokVideo), photos: [])) == .postRefused(.tiktok))
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .resting)
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: now) == .open, "the other site is not rested")
    }

    @Test func noAnswerIsNotARefusalAndStartsNoRest() async throws {
        let transport = CannedRecipePostTransport()
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.tiktokVideo), photos: [])) == .pageUnreadable)
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: now) == .open)
        #expect(transport.requests.count == 1)
    }

    @Test func theDaysLimitIsSaidWithoutARequest() async throws {
        let transport = CannedRecipePostTransport()
        let defaults = try Self.scratchDefaults()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for _ in 0..<RecipePostBudget.dailyCap { RecipePostTally.recordPost(for: .tiktok, in: defaults, now: now) }
        #expect(Self.gap(await Self.reader(transport, defaults: defaults, now: now).read(Self.record(Self.tiktokVideo), photos: [])) == .postLimit(.tiktok))
        #expect(transport.requests.isEmpty)
    }

    // MARK: - Asking for a name

    @Test func aRecipeWithNoNameIsAskedForOne() async throws {
        let transport = CannedRecipePostTransport()
        let reader = Self.reader(transport, defaults: try Self.scratchDefaults())
        let named = try #require(Self.seed(await reader.read(text: Self.linedCaption, source: SharedRecipeSource())))
        #expect(!SharedRecipeReviewSheet.needsName(named))
        let nameless = try #require(Self.seed(await reader.read(text: "Ingredients:\n200 g ramen\n2 cloves garlic", source: SharedRecipeSource())))
        #expect(SharedRecipeReviewSheet.needsName(nameless))
        #expect(SharedRecipeReviewSheet.named(nameless, "  Garlic Ramen \n").name == "Garlic Ramen")
        #expect(SharedRecipeReviewSheet.named(nameless, "   ").name.isEmpty, "an empty answer leaves the editor's name field for later")
        #expect(SharedRecipeReviewSheet.named(nameless, String(repeating: "a", count: 5_000)).name.count == RecipeWebImporter.maxImportedNameCharacters)
    }
}
