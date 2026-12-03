// RecipePostClient.swift
// Fernlet
//
// Instagram / TikTok post reading (owner picks 2026-11-30; Docs/No-Tracking-Wall.md §3 and §4b): the
// one file that asks those two sites for anything. It is one of the pinned HTTP-client files
// (`NoTrackingBoundaryTests.pinnedWebImporterFiles`) and hardcodes exactly one host, the Instagram
// embed page's.
//
// What a request carries, and nothing else:
// - the post's address with every share parameter cut (`igsh`, `utm_…`, `_r`, `_t`: the whole query);
// - `User-Agent`: the iPhone Safari name the product importer already sends (the owner's explicit
//   call, `f5-client-name` = B), for both sites; a TikTok video's page is asked for under the Mac
//   Safari name an iPhone sends with "Request Desktop Website" (the owner's pick, 2026-12-02), because
//   only that page keeps the caption's lines. A short link that leads to a photo post changes to the
//   iPhone's name as it is followed, so a post is asked for once;
// - `Accept-Language: en`, fixed, so the phone's language list is not sent;
// - `Accept`.
// No cookie is sent or kept and no referrer is sent: every request goes through
// `EphemeralWebSession.shared`. No login, no token of the sites' web apps, no script is run, and a
// refusal is never retried or worked round.
//
// What counts as a refusal (the caller then leaves the site alone for an hour): any status but 200,
// a redirect to a login or challenge page or off the site, or a page without the post's data.

import Foundation
import AIProviders
import WebScrapingKit

/// One answer from Instagram, TikTok or one of their file hosts, reduced to what is read.
nonisolated struct RecipePostAnswer: Equatable, Sendable {
    /// The HTTP status code.
    let statusCode: Int
    /// The address that answered, after any redirect.
    let finalURL: URL?
    /// The declared media type, lowercased, without parameters.
    let mimeType: String?
    /// The body, at most the request's byte cap long.
    let body: Data
}

/// Why the transport produced no answer. None of these is a refusal by the site.
nonisolated enum RecipePostTransportError: Error, Equatable, Sendable {
    /// Connection, DNS, TLS or stream failure.
    case network
    /// The idle timeout or the whole-fetch deadline passed.
    case timedOut
    /// The body (declared or streamed) passed the cap.
    case oversize
    /// The answer was not HTTP.
    case notHTTP
}

/// Why a post's page could not be had.
nonisolated enum RecipePostFailure: Error, Equatable, Sendable {
    /// The site answered and would not serve the post (see the file header).
    case refused
    /// No answer arrived (offline, a timeout, an oversize body). Not the site's doing.
    case unreachable
}

/// The seam between the client and the network, so every case is testable offline.
///
/// Production uses ``EphemeralRecipePostTransport``; tests substitute a canned one.
nonisolated protocol RecipePostTransporting: Sendable {
    /// Performs `request`, returning at most `maxBytes` of body, or throws ``RecipePostTransportError``.
    ///
    /// With a `site`, redirects are followed only while they stay on that site, away from its login and
    /// challenge pages, with share parameters cut from each hop. With none, every redirect is refused.
    func answer(for request: URLRequest, maxBytes: Int, stayingOn site: RecipePostSite?) async throws -> RecipePostAnswer
}

/// A post's page as fetched: its markup and the address that answered (a short link's long address).
nonisolated struct RecipePostPageAnswer: Equatable, Sendable {
    let html: String
    let finalURL: URL
}

/// Which Safari a post's page is asked for as. See the file header.
nonisolated enum RecipePostClientName: Equatable, Sendable {
    /// iPhone Safari.
    case phone
    /// Mac Safari, as an iPhone asks with "Request Desktop Website".
    case desktop

    /// The `User-Agent` sent.
    var userAgent: String {
        switch self {
        case .phone: FoodProductWebImporter.safariUserAgent
        case .desktop: FoodProductWebImporter.desktopSafariUserAgent
        }
    }
}

/// Asks Instagram and TikTok for a post's page, pictures and spoken-words file. See the file header.
nonisolated enum RecipePostClient {
    /// The Instagram embed page's address, around a post's code. The one host this file hardcodes.
    static let instagramEmbedPrefix = "https://www.instagram.com/p/"
    static let instagramEmbedSuffix = "/embed/captioned/"

    /// The fixed language header: the phone's own language list is never sent.
    static let acceptLanguage = "en"
    /// Seconds without a byte before a request gives up, and the longest a whole request may take.
    static let idleTimeoutSeconds: TimeInterval = 15
    static let deadlineSeconds: TimeInterval = 30
    /// Byte caps: a post page is under 1 MB, a 1080-wide slide about 150 KB, a spoken-words file a few KB.
    static let maxPageBytes = 3 * 1024 * 1024
    static let maxPictureBytes = 4 * 1024 * 1024
    static let maxSpokenWordsBytes = 256 * 1024

    /// The request for `url`: a plain GET with the three headers in the file header. Nil for an
    /// address that is not public https.
    static func request(for url: URL, accept: String, as name: RecipePostClientName = .phone) -> URLRequest? {
        guard RecipeWebImporter.isSafePublicHTTPSURL(url) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: idleTimeoutSeconds)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue(acceptLanguage, forHTTPHeaderField: "Accept-Language")
        request.setValue(name.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    /// The embed page's address for the Instagram post with `code`, or nil for a code that is not one.
    static func instagramEmbedAddress(code: String) -> URL? {
        guard RecipePostLink.isCode(code) else { return nil }
        return URL(string: instagramEmbedPrefix + code + instagramEmbedSuffix)
    }

    /// Which name the page of `link` is asked for under first: a TikTok video's is the desktop page,
    /// which keeps the caption's lines. The desktop layout carries no photo posts, so one whose address
    /// says it is a photo post is asked for as the phone, as everything on Instagram is. A short link
    /// says neither: ``RecipePostRedirectGuard`` names the hop by where it leads.
    static func name(for link: RecipePostLink) -> RecipePostClientName {
        link.site == .tiktok && !link.isTikTokPhotoPost ? .desktop : .phone
    }

    /// Fetches a post's page on `site` under `name`: one request, redirects followed only within the site.
    ///
    /// - Throws: ``RecipePostFailure/refused`` for any status but 200 or a final address that is off
    ///   the site or one of its login or challenge pages; ``RecipePostFailure/unreachable`` when no
    ///   answer arrived.
    static func page(
        _ url: URL, on site: RecipePostSite, as name: RecipePostClientName = .phone, transport: some RecipePostTransporting
    ) async throws(RecipePostFailure) -> RecipePostPageAnswer {
        guard let request = request(for: url, accept: "text/html,application/xhtml+xml", as: name) else { throw .unreachable }
        let answer: RecipePostAnswer
        do {
            answer = try await withDeadline { try await transport.answer(for: request, maxBytes: maxPageBytes, stayingOn: site) }
        } catch {
            throw .unreachable
        }
        guard answer.statusCode == 200, let final = answer.finalURL,
              RecipePostSite.site(forHost: final.host()) == site, !RecipePostLink.isTurnedAway(final) else { throw .refused }
        guard let html = String(data: answer.body, encoding: .utf8) ?? String(data: answer.body, encoding: .isoLatin1),
              !html.isEmpty else { throw .refused }
        return RecipePostPageAnswer(html: html, finalURL: final)
    }

    /// Fetches one of a post's pictures from the site's file host. Redirects are refused; a failure
    /// is not retried.
    ///
    /// - Throws: ``RecipePostFailure/refused`` for any status but 200; ``RecipePostFailure/unreachable``
    ///   when no answer arrived or the answer is not an image.
    static func picture(_ url: URL, transport: some RecipePostTransporting) async throws(RecipePostFailure) -> Data {
        let body = try await file(url, accept: "image/*", maxBytes: maxPictureBytes, transport: transport)
        guard RecipeWebImporter.looksLikeImageBytes(body) else { throw .unreachable }
        return body
    }

    /// Fetches a video's spoken-words file as text. TikTok labels the file `video/mp4`; it is WEBVTT
    /// text, which `AIProviders/RecipePostCaption/spokenWords(fromWebVTT:)` checks for, so nothing
    /// but that text is ever read from it.
    ///
    /// - Throws: as ``picture(_:transport:)``; ``RecipePostFailure/unreachable`` for bytes that are not text.
    static func spokenWordsFile(_ url: URL, transport: some RecipePostTransporting) async throws(RecipePostFailure) -> String {
        let body = try await file(url, accept: "text/vtt,text/plain,*/*", maxBytes: maxSpokenWordsBytes, transport: transport)
        guard let text = String(data: body, encoding: .utf8) else { throw .unreachable }
        return text
    }

    /// One GET of a page-named file with every redirect refused. Any status but 200 is the site's
    /// refusal, as it is for a page; no answer, or an empty one, is not.
    private static func file(
        _ url: URL, accept: String, maxBytes: Int, transport: some RecipePostTransporting
    ) async throws(RecipePostFailure) -> Data {
        guard let request = request(for: url, accept: accept) else { throw .unreachable }
        let answer: RecipePostAnswer
        do {
            answer = try await withDeadline { try await transport.answer(for: request, maxBytes: maxBytes, stayingOn: nil) }
        } catch {
            throw .unreachable
        }
        guard answer.statusCode == 200 else { throw .refused }
        guard !answer.body.isEmpty else { throw .unreachable }
        return answer.body
    }

    /// Runs `operation`, failing with ``RecipePostTransportError/timedOut`` once ``deadlineSeconds``
    /// pass (the live-planes client's race, which `URLSession`'s cancellation ends promptly).
    static func withDeadline<Value: Sendable>(
        seconds: TimeInterval = deadlineSeconds, _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw RecipePostTransportError.timedOut
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw RecipePostTransportError.timedOut }
            return first
        }
    }
}

/// The production transport: `WebScrapingKit`'s private-tab `EphemeralWebSession` (no cookie jar, no
/// cache, no credential store), the body capped while it streams.
nonisolated struct EphemeralRecipePostTransport: RecipePostTransporting {
    /// Creates the stateless transport.
    init() {}

    /// Fetches `request`; see ``RecipePostTransporting/answer(for:maxBytes:stayingOn:)``.
    func answer(for request: URLRequest, maxBytes: Int, stayingOn site: RecipePostSite?) async throws -> RecipePostAnswer {
        guard maxBytes > 0 else { throw RecipePostTransportError.oversize }
        let (bytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            (bytes, response) = try await EphemeralWebSession.shared.bytes(for: request, delegate: RecipePostRedirectGuard(site: site))
        } catch {
            throw Self.transportError(for: error)
        }
        guard let http = response as? HTTPURLResponse else { throw RecipePostTransportError.notHTTP }
        guard http.expectedContentLength <= Int64(maxBytes) else { throw RecipePostTransportError.oversize }
        var body = Data()
        body.reserveCapacity(min(maxBytes, 256 * 1024))
        do {
            // Bounded: at most `maxBytes` bytes, then the stream is abandoned.
            for try await byte in bytes {
                guard body.count < maxBytes else { throw RecipePostTransportError.oversize }
                body.append(byte)
            }
        } catch let error as RecipePostTransportError {
            throw error
        } catch {
            throw Self.transportError(for: error)
        }
        return RecipePostAnswer(
            statusCode: http.statusCode, finalURL: http.url, mimeType: http.mimeType?.lowercased(), body: body)
    }

    /// A URL-loading error as a transport error: a timeout stays a timeout, anything else is "network".
    static func transportError(for error: any Error) -> RecipePostTransportError {
        (error as? URLError)?.code == .timedOut ? .timedOut : .network
    }
}

/// A per-task delegate that decides each redirect. For a post's page it follows a hop only while it
/// stays on the same site, on public https, away from the site's login and challenge pages, and it
/// cuts the share parameters the site put on the hop (a short link's long address arrives with
/// them). The hop goes out under the name its own address is asked for as
/// (``RecipePostClient/name(for:)``), so a short link to a photo post needs no second request. For a file it refuses every redirect. A refused hop leaves the 3xx as the final answer,
/// which the client counts as a refusal.
///
/// One per task. The hop count is the only state, guarded by a lock, which is why `@unchecked
/// Sendable` is sound.
nonisolated final class RecipePostRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    /// The most redirects followed for one request: a short link needs one or two.
    static let maxHops = 3

    private let site: RecipePostSite?
    private let lock = NSLock()
    private var hops = 0

    /// A guard that stays on `site`, or refuses every redirect when `site` is nil.
    init(site: RecipePostSite?) {
        self.site = site
        super.init()
    }

    /// The request to follow `proposed` with, or nil to refuse the redirect.
    static func next(after proposed: URLRequest, stayingOn site: RecipePostSite?, hop: Int) -> URLRequest? {
        guard let site, hop <= maxHops, let url = proposed.url, RecipeWebImporter.isSafePublicHTTPSURL(url),
              RecipePostSite.site(forHost: url.host()) == site, !RecipePostLink.isTurnedAway(url) else { return nil }
        var next = proposed
        next.url = RecipePostLink.withoutShareParameters(url)
        if let link = RecipePostLink(url) {
            next.setValue(RecipePostClient.name(for: link).userAgent, forHTTPHeaderField: "User-Agent")
        }
        return next
    }

    /// Follows or refuses the redirect; see ``next(after:stayingOn:hop:)``.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let hop = lock.withLock {
            hops += 1
            return hops
        }
        completionHandler(Self.next(after: request, stayingOn: site, hop: hop))
    }
}
