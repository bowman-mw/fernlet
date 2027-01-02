import Foundation
import WebScrapingKit
import WorldMapStore

// The one network seam of downloaded maps, and the only file that names the map host. It is pinned by name in the
// no-tracking wall's HTTP-client permit set (`NoTrackingBoundaryTests.pinnedWebImporterFiles`), and the wall also pins
// that the ONLY host hardcoded here is `maps.fernlet.com` — see Docs/No-Tracking-Wall.md §3.
//
// What a file means, and whether it is genuine, is `MapStoreEdition`'s (WorldMapStore), which opens no connection.

/// Fetches encrypted map squares (World regions, land files where heights are on, and the watch's topographic squares where
/// those are) from Fernlet's map host (owner, 2026-12-27: Cloudflare R2 alone).
///
/// **What leaves the device, exhaustively:** `GET`s to `maps.fernlet.com` whose path is the edition's folder and a file
/// name, both meaningless without the edition's key, and four headers that are the same on every phone. No place,
/// key, account, identifier, app version, language, query string or body. Plus what any HTTPS request carries: the
/// device's internet address and TLS metadata. No cookie can be sent or stored (the private-tab `EphemeralWebSession`,
/// Docs/No-Tracking-Wall.md §2a).
///
/// **What it can't promise.** The key is in every phone that has the edition, so the host could take it from there and
/// work out which area a file belongs to. Copy says the host "isn't told", never that nobody can know.
///
/// **Bounds:** every file is one fixed size, and an answer of any other size is refused; a 15 s idle timeout; at most
/// ``filesAtOnce`` files at a time, ``maxFilesPerFetch`` a fetch and ``tries`` tries a file, only for a busy host or a
/// dropped connection; redirects refused outright. ``MapStorePace`` keeps the files under the host's rate limit, and holds
/// them all back when the host answers 429.
///
/// **Gate:** both initialisers are nil unless the person chose "Download maps".
nonisolated struct MapStoreClient: Sendable {
    /// Where the files are. The bucket hands out files and runs no code of ours.
    static let base = "https://maps.fernlet.com/"
    /// The host every request must resolve to, checked on the built URL as a last guard.
    static let host = "maps.fernlet.com"
    /// Idle timeout for one file (seconds without a byte).
    static let idleTimeoutSeconds: TimeInterval = 15
    /// Files under way at once.
    static let filesAtOnce = 4
    /// The most files one fetch may ask for.
    static let maxFilesPerFetch = 256
    /// The most times one file is asked for.
    static let tries = 3
    /// The headers, the same on every phone: no version, and never the person's language.
    static let headers = ["User-Agent": "Fernlet", "Accept": "*/*", "Accept-Language": "en", "Accept-Encoding": "identity"]

    /// The edition the files belong to.
    let edition: MapStoreEdition
    /// The topographic edition whose groups ``edition`` is, or nil for the World map's.
    private let topo: MapStoreTopoEdition?
    private let transport: any MapStoreTransporting
    private let pace: MapStorePace

    /// The client, or nil when the person has not chosen "Download maps".
    init?(choice: MapsChoice, edition: MapStoreEdition, transport: any MapStoreTransporting = EphemeralMapStoreTransport(),
          pace: MapStorePace = .shared) {
        guard choice == .download else { return nil }
        self.edition = edition
        self.topo = nil
        self.transport = transport
        self.pace = pace
    }

    /// The client for the watch's topographic squares (``fetchTopo(_:progress:)``), or nil when the person has not chosen
    /// "Download maps".
    init?(choice: MapsChoice, topo: MapStoreTopoEdition, transport: any MapStoreTransporting = EphemeralMapStoreTransport(),
          pace: MapStorePace = .shared) {
        guard choice == .download else { return nil }
        self.edition = topo.files
        self.topo = topo
        self.transport = transport
        self.pace = pace
    }

    /// Fetches whole squares, all their files mixed together in a random order. The first failure stops the rest;
    /// squares already whole by then are handed back with it.
    func fetch(_ wanted: Set<MapStoreSquare>) async -> MapStoreFetch {
        var jobs: [Job] = []
        // Bounded: maxFilesPerFetch, checked as the jobs are listed.
        for square in wanted {
            guard let entry = edition.squares[square] else { return MapStoreFetch(failure: .notOffered) }
            let parts = edition.parts(of: entry)
            guard jobs.count + parts <= Self.maxFilesPerFetch else { return MapStoreFetch(failure: .tooMany) }
            jobs += (0..<parts).map { Job(square: square, part: $0, parts: parts) }
        }
        jobs.shuffle()
        var opened: [MapStoreSquare: [Int: Data]] = [:]
        let failure = await run(jobs) { job, data in opened[job.square, default: [:]][job.part] = data }
        return assembled(opened, wanted: wanted, failure: failure)
    }

    /// Fetches single topographic squares, each held to its own checksum: only the files they lie in, a file two of them share
    /// once, all in a random order. Fails as ``fetch(_:)`` does. `progress` hears of each file as it arrives: how many have,
    /// and how many this fetch asks for in all. It is called off the main actor.
    func fetchTopo(_ wanted: Set<MapStoreSquare>, progress: (@Sendable (Int, Int) -> Void)? = nil) async -> MapStoreFetch {
        guard let topo else { return MapStoreFetch(failure: .notOffered) }
        var jobs: Set<Job> = [], places: [MapStoreSquare: MapStoreTopoEdition.Place] = [:]
        // Bounded: maxFilesPerFetch, checked as the jobs are listed.
        for square in wanted {
            guard let place = topo.place(of: square), let group = edition.squares[place.group] else { return MapStoreFetch(failure: .notOffered) }
            let parts = edition.parts(of: group)
            jobs.formUnion(place.parts.map { Job(square: place.group, part: $0, parts: parts) })
            guard jobs.count <= Self.maxFilesPerFetch else { return MapStoreFetch(failure: .tooMany) }
            places[square] = place
        }
        var opened: [MapStoreSquare: [Int: Data]] = [:]
        var fetch = MapStoreFetch(), arrived = 0
        let files = jobs.count
        fetch.failure = await run(jobs.shuffled()) { job, data in
            opened[job.square, default: [:]][job.part] = data
            arrived += 1
            progress?(arrived, files)
        }
        // Bounded: the wanted squares.
        for (square, place) in places {
            let parts = place.parts.compactMap { opened[place.group]?[$0] }
            guard parts.count == place.parts.count else { continue }
            do {
                fetch.squares[square] = try topo.assemble(parts, at: place)
            } catch {
                fetch.failure = fetch.failure ?? .notGenuine
            }
        }
        return fetch
    }

    /// One file to fetch.
    private struct Job: Hashable, Sendable {
        let square: MapStoreSquare
        let part: Int
        let parts: Int
    }

    /// Runs `jobs`, ``filesAtOnce`` at a time, handing each opened file to `keep`; the first failure, if any.
    private func run(_ jobs: [Job], keep: (Job, Data) -> Void) async -> MapStoreError? {
        await withTaskGroup(of: (Job, Result<Data, MapStoreError>).self) { group in
            var waiting = jobs.makeIterator()
            // Bounded: filesAtOnce.
            for _ in 0..<Self.filesAtOnce {
                guard let job = waiting.next() else { break }
                group.addTask { (job, await file(job)) }
            }
            var failure: MapStoreError?
            // Bounded: one result a job.
            for await (job, result) in group {
                switch result {
                case .success(let data):
                    keep(job, data)
                    guard failure == nil, let next = waiting.next() else { continue }
                    group.addTask { (next, await file(next)) }
                case .failure(let error):
                    if failure == nil { failure = error }
                    group.cancelAll()
                }
            }
            return failure
        }
    }

    /// The wanted squares that are whole, held to the edition's checksums.
    private func assembled(_ opened: [MapStoreSquare: [Int: Data]], wanted: Set<MapStoreSquare>,
                           failure: MapStoreError?) -> MapStoreFetch {
        var fetch = MapStoreFetch(failure: failure)
        // Bounded: the wanted squares.
        for square in wanted {
            guard let entry = edition.squares[square], let files = opened[square] else { continue }
            let parts = (0..<edition.parts(of: entry)).compactMap { files[$0] }
            guard parts.count == edition.parts(of: entry) else { continue }
            do {
                fetch.squares[square] = try edition.assemble(parts, entry: entry)
            } catch {
                fetch.failure = fetch.failure ?? .notGenuine
            }
        }
        return fetch
    }

    /// One file, opened, once its turn comes; asked for again only when the host was busy or the connection dropped.
    private func file(_ job: Job) async -> Result<Data, MapStoreError> {
        guard let request = Self.request(folder: edition.folder, name: edition.fileName(of: job.square, part: job.part)) else {
            return .failure(.unreachable)
        }
        var last = MapStoreError.unreachable
        // Bounded: tries.
        for attempt in 1...Self.tries {
            do {
                try await pace.turn()
            } catch {
                return .failure(.unreachable)
            }
            do {
                let sealed = try await transport.file(for: request, bytes: edition.fileBytes)
                return .success(try edition.open(sealed, as: job.square, part: job.part, of: job.parts))
            } catch let error as MapStoreError {
                last = error
            } catch {
                return .failure(.notGenuine)
            }
            if case .slowDown(let seconds) = last {
                // The next turn waits this out, and so does every other file's.
                await pace.pause(seconds: seconds)
                continue
            }
            guard last.isWorthRetrying, attempt < Self.tries else { break }
            do {
                try await pace.rest(.milliseconds(200 * attempt))
            } catch {
                return .failure(.unreachable)
            }
        }
        return .failure(last)
    }

    /// The request for one file, or nil when a name is not plain hex (unreachable: the edition makes them).
    static func request(folder: String, name: String) -> URLRequest? {
        let isHex = { (text: String) in text.count == 32 && text.allSatisfy { $0.isASCII && $0.isHexDigit } }
        guard isHex(folder), isHex(name), let url = URL(string: base + folder + "/" + name),
              url.host() == host, url.scheme == "https", url.query == nil else { return nil }
        var request = URLRequest(url: url, timeoutInterval: idleTimeoutSeconds)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        // Bounded: the four headers.
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        return request
    }
}

/// What a fetch brought: the whole squares, and the first thing that went wrong.
nonisolated struct MapStoreFetch: Sendable {
    /// The squares that arrived whole and genuine.
    var squares: [MapStoreSquare: Data] = [:]
    /// Why the rest did not, or nil when everything arrived.
    var failure: MapStoreError?
}

/// Why a map file did not arrive.
nonisolated enum MapStoreError: Error, Equatable, Sendable {
    /// The edition does not list the square.
    case notOffered
    /// More files than one fetch may ask for.
    case tooMany
    /// The host no longer has the edition (404): ask Apple for the newest list.
    case retired
    /// The host's rate limit (429), and the wait it asks for in seconds, if it said.
    case slowDown(seconds: Int?)
    /// Any other answer that is not a file.
    case refused(status: Int)
    /// The answer is not exactly one file long.
    case wrongSize
    /// The bytes are not the file or square the edition lists.
    case notGenuine
    /// Connection, DNS, TLS or stream failure, or a cancelled fetch.
    case unreachable

    /// Whether asking again may help: a busy host or a dropped connection, never a file that is wrong.
    var isWorthRetrying: Bool {
        switch self {
        case .unreachable, .slowDown: true
        case .refused(let status): status >= 500
        case .notOffered, .tooMany, .retired, .wrongSize, .notGenuine: false
        }
    }
}

/// The seam between the client and the network, so every failure is testable offline.
nonisolated protocol MapStoreTransporting: Sendable {
    /// The body of `request`'s answer when it is exactly `bytes` long, or throws ``MapStoreError``.
    func file(for request: URLRequest, bytes: Int) async throws -> Data
}

/// The production transport: `WebScrapingKit`'s private-tab `EphemeralWebSession`, every redirect refused, and the size
/// checked before any of the body is read.
nonisolated struct EphemeralMapStoreTransport: MapStoreTransporting {
    /// Creates the stateless transport.
    init() {}

    /// Fetches `request`; see ``MapStoreTransporting/file(for:bytes:)``.
    func file(for request: URLRequest, bytes size: Int) async throws -> Data {
        do {
            let (stream, response) = try await EphemeralWebSession.shared.bytes(for: request, delegate: MapStoreRedirectRefusal())
            guard let http = response as? HTTPURLResponse else { throw MapStoreError.unreachable }
            guard http.statusCode == 200 else {
                stream.task.cancel()
                throw Self.error(for: http)
            }
            guard http.expectedContentLength == Int64(size) else {
                stream.task.cancel()
                throw MapStoreError.wrongSize
            }
            var body = Data(capacity: size)
            // Bounded: at most `size` bytes, then the stream is abandoned.
            for try await byte in stream {
                guard body.count < size else { throw MapStoreError.wrongSize }
                body.append(byte)
            }
            guard body.count == size else { throw MapStoreError.unreachable }
            return body
        } catch let error as MapStoreError {
            throw error
        } catch {
            throw MapStoreError.unreachable
        }
    }
}

nonisolated extension EphemeralMapStoreTransport {
    /// What an answer other than 200 means. A `Retry-After` that is not whole seconds counts as none.
    static func error(for answer: HTTPURLResponse) -> MapStoreError {
        switch answer.statusCode {
        case 404: .retired
        case 429: .slowDown(seconds: answer.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })
        default: .refused(status: answer.statusCode)
        }
    }
}

/// A per-task delegate that refuses every redirect, so a fetch can never reach a second host. Stateless, which is why
/// `@unchecked Sendable` is sound (the live-planes client's `LiveAircraftRedirectRefusal` shape).
nonisolated final class MapStoreRedirectRefusal: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    /// Creates the stateless delegate; one per task.
    override init() { super.init() }

    /// Refuses the redirect.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
