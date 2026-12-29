import CryptoKit
import Foundation
import Synchronization
import Testing
import WorldMapStore
@testable import Fernlet

/// An edition made up for a test, sealed the way `Scripts/map-store/build_edition.py` seals one. Its key is made up too.
struct MapStoreTestEdition {
    static let partBytes = 100
    let key: SymmetricKey
    let number: UInt32
    var squares: [(square: MapStoreSquare, data: Data)]

    init(number: UInt32 = 3, key: SymmetricKey = SymmetricKey(size: .bits256), squares: [(MapStoreSquare, Data)]) {
        self.number = number
        self.key = key
        self.squares = squares.map { (square: $0.0, data: $0.1) }
    }

    static func little(_ value: Int, _ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }

    /// The bytes of the edition file.
    var file: Data {
        var bytes = Data(MapStoreEdition.magic) + Self.little(Int(number), 4) + Self.little(Self.partBytes, 4)
        bytes += Data(repeating: 0xAB, count: 16) + key.withUnsafeBytes { Data($0) } + Self.little(squares.count, 4)
        for (square, data) in squares { bytes += Self.row(square, data) }
        return bytes
    }

    static func row(_ square: MapStoreSquare, _ data: Data) -> Data {
        Data([square.layer.rawValue]) + little(square.south, 2) + little(square.west, 2) + Data([UInt8(square.side)])
            + little(data.count, 4) + MapStoreEdition.checksum(of: data)
    }

    /// Every file on the host, by name.
    func hosted() throws -> [String: Data] {
        let edition = try MapStoreEdition(data: file)
        var files: [String: Data] = [:]
        for (square, data) in squares {
            let parts = (data.count + Self.partBytes - 1) / Self.partBytes
            for part in 0..<parts {
                var body = Data(data.dropFirst(part * Self.partBytes).prefix(Self.partBytes))
                body += Data(repeating: 0, count: Self.partBytes - body.count)
                let id = "\(square.layer.rawValue)/\(square.south)/\(square.west)/\(square.side)"
                let purpose = Data("fernlet.world.map-store.file-key.v1|\(id)|\(part)".utf8)
                let fileKey = SymmetricKey(data: Data(HMAC<SHA256>.authenticationCode(for: purpose, using: key)))
                let bound = Data("fernlet.world.map-store.file.v1|\(number)|\(id)|\(part)|\(parts)".utf8)
                let sealed = try AES.GCM.seal(body, using: fileKey, authenticating: bound)
                files[edition.fileName(of: square, part: part)] = sealed.combined
            }
        }
        return files
    }
}

/// A stand-in for the map host: hands out files by name, or an error, and remembers what it was asked.
final class MapStoreTestHost: MapStoreTransporting {
    private let files: [String: Data]
    private let failures: Mutex<[MapStoreError]>
    private let seen = Mutex<[URLRequest]>([])
    private let times = Mutex<[Duration]>([])
    private let clock: MapStoreTestClock?

    /// `failures` are thrown first, one a request. With a `clock`, it notes when each request came.
    init(_ files: [String: Data], failures: [MapStoreError] = [], clock: MapStoreTestClock? = nil) {
        self.clock = clock
        self.files = files
        self.failures = Mutex(failures)
    }

    var requests: [URLRequest] { seen.withLock { $0 } }
    var requestTimes: [Duration] { times.withLock { $0 } }

    func file(for request: URLRequest, bytes: Int) async throws -> Data {
        seen.withLock { $0.append(request) }
        if let clock { times.withLock { $0.append(clock.now) } }
        if let failure = failures.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { throw failure }
        guard let file = request.url.flatMap({ files[$0.lastPathComponent] }) else { throw MapStoreError.retired }
        guard file.count == bytes else { throw MapStoreError.wrongSize }
        return file
    }
}

/// A clock that moves only when something waits on it. Two waits for the same moment move it once.
final class MapStoreTestClock: Sendable {
    private let time = Mutex<Duration>(.zero)

    var now: Duration { time.withLock { $0 } }
    var clock: MapStoreClock {
        MapStoreClock(now: { self.now }, sleepUntil: { end in
            try Task.checkCancellation()
            await Task.yield()
            self.time.withLock { $0 = max($0, end) }
        })
    }
}

private let oregon = MapStoreSquare(layer: .world, south: 80, west: -250, side: 10)
private let alps = MapStoreSquare(layer: .world, south: 90, west: 10, side: 10)

/// The edition's reader: what it opens and what it refuses.
struct MapStoreEditionTests {
    private func hex(_ text: String) throws -> Data {
        let digits = Array(text)
        return Data(try stride(from: 0, to: digits.count, by: 2).map { try #require(UInt8(String(digits[$0...($0 + 1)]), radix: 16)) })
    }

    /// Bytes the build script wrote, with a made-up key: the script and the reader agree on names, keys and layout.
    @Test func readsWhatTheBuildScriptWrites() throws {
        let edition = try MapStoreEdition(data: hex("""
        464d45310700000020000000202122232425262728292a2b2c2d2e2f101112131415161718191a1b1c1d1e1f\
        202122232425262728292a2b2c2d2e2f0100000002500006ff0a3100000014336bcd97b9f973c4c400565b3da641
        """))
        #expect(edition.number == 7 && edition.partBytes == 32 && edition.folder == "202122232425262728292a2b2c2d2e2f")
        let entry = try #require(edition.squares[oregon])
        let files = [
            "938ba7523628b38bc68a087cc3d1b7bc":
                "303132333435363738393a3b4d626feb701b9e15fd542b0caa5c19e4f373ab83397d8f23bfcdbb0ac1ace4e78e6282ac7d8a320651bf3f61b627f1b2",
            "6331810e72195cde8efd1b1bf5c1d74b":
                "404142434445464748494a4bcc1343f9fc3c69c7bed69cc6e5336c4d8ae786d2f41c240c16b57e1cf2504f2ff3f7ef2fab3623d65b084e1dffb5f038"
        ]
        let parts = try (0..<edition.parts(of: entry)).map { part in
            try edition.open(hex(try #require(files[edition.fileName(of: oregon, part: part)])), as: oregon, part: part, of: 2)
        }
        #expect(try edition.assemble(parts, entry: entry) == Data("Fernlet map store test square, forty-eight bytes!".utf8))
    }

    /// The two lists the build script wrote in one run (`edition_selftest.py --write`, a made-up key): the second has the
    /// land files, and without them it is, byte for byte, the first, which every app from before land files reads.
    @Test func theSecondListIsTheFirstAndTheLandFiles() throws {
        let bytes = try hex("""
        464d453107000000e803000060318a94fb763c8a578c8b137a7243fda8289da979fb4a4d957d5403b0fbb588ba858d84782e618603f7238bf6273430\
        0500000002500006ff0a00090000a8b2beedb2cb53792d92eb492452bf39025a000a000abc020000d95a28d895676e6754d1207a9f03a85b02d8ff98\
        fe0ae8030000353c38352a855c80f4ecb0793a76493203460038ff0a3c00000003569f40c56af44a1ed949ab16fdcb9503500006ff0af00a00001780\
        ccaf124b19630d7f4e04614505f9
        """)
        let second = try MapStoreEdition(data: bytes)
        let land = MapStoreSquare(layer: .land, south: 80, west: -250, side: 10), wichita = MapStoreSquare(layer: .land, south: 70, west: -200, side: 10)
        #expect(second.number == 7 && second.partBytes == 1_000 && second.squares.count == 5)
        #expect(Set(second.squares.keys.filter { $0.layer == .land }) == [land, wichita])
        #expect(second.squares[land]?.length == 2_800 && second.squares[wichita]?.length == 60)
        #expect(second.fileName(of: land, part: 2) == "bd1d8c326ab1e1c5ec4feb0cca7ddb1a")
        #expect(second.fileName(of: wichita, part: 0) == "18b27a3c7a8e3ecbc4f3453ba447e1da")

        let firstBytes = bytes[..<60] + MapStoreTestEdition.little(3, 4) + bytes[64..<(64 + 3 * 26)]
        // V1_SHA256 of edition_selftest.py: what the script wrote before there were land files.
        #expect(SHA256.hash(data: firstBytes).map { String(format: "%02x", $0) }.joined()
                == "e7f070145632bb23585700082d0f6a618b4030df9b66639ed0dc2ea00687528e")
        let first = try MapStoreEdition(data: Data(firstBytes))
        #expect(first.squares == second.squares.filter { $0.key.layer == .world })
        #expect(first.folder == second.folder && first.fileName(of: oregon, part: 1) == second.fileName(of: oregon, part: 1))
        #expect(first.fileName(of: oregon, part: 0) == "1eb790fdb9c62306a95b3420090dadd5")
        #expect(first.fileName(of: oregon, part: 0) != second.fileName(of: land, part: 0), "a region and its land file share no name")
    }

    /// A list that names a layer this reader doesn't know, or the topographic one (4), which has a list of its own, is
    /// refused whole. The layers' numbers are the format's, frozen.
    @Test func aLayerNotKnownRefusesTheWholeList() throws {
        #expect(MapStoreSquare.Layer.allCases.map(\.rawValue) == [1, 2, 3, 4])
        let good = MapStoreTestEdition(squares: [(oregon, Data([1])), (alps, Data([2]))]).file
        for layer in [0, 4, 9, 255] as [UInt8] {
            var bytes = good
            bytes[64 + 26] = layer
            #expect(throws: MapStoreFormatError.badEdition, "layer \(layer)") { try MapStoreEdition(data: bytes) }
        }
    }

    @Test func refusesADamagedList() throws {
        let good = MapStoreTestEdition(squares: [(oregon, Data([1, 2, 3]))]).file
        #expect(throws: Never.self) { try MapStoreEdition(data: good) }
        var magic = good, layer = good, zeroLength = good, hugeCount = good, noPart = good
        magic[0] = 0
        layer[64] = 9
        zeroLength.replaceSubrange(70..<74, with: Data(count: 4))
        hugeCount.replaceSubrange(60..<64, with: Data(repeating: 0xFF, count: 4))
        noPart.replaceSubrange(8..<12, with: Data(count: 4))
        let offGlobe = MapStoreTestEdition(squares: [(MapStoreSquare(layer: .world, south: 175, west: 0, side: 10), Data([1]))]).file
        let twice = MapStoreTestEdition(squares: [(oregon, Data([1])), (oregon, Data([2]))]).file
        for (name, bytes) in [("empty", Data()), ("magic", magic), ("layer", layer), ("no length", zeroLength), ("count", hugeCount),
                              ("part size", noPart), ("short", good.dropLast()), ("long", good + Data([0])),
                              ("off the globe", offGlobe), ("listed twice", twice)] {
            #expect(throws: MapStoreFormatError.badEdition, "\(name)") { try MapStoreEdition(data: Data(bytes)) }
        }
    }

    /// Two editions of the same map share no file name, and neither opens the other's files.
    @Test func aNewEditionChangesEveryNameAndByte() throws {
        let data = Data(repeating: 7, count: 250)
        let first = MapStoreTestEdition(number: 1, squares: [(oregon, data)]), second = MapStoreTestEdition(number: 2, squares: [(oregon, data)])
        let old = try first.hosted(), new = try second.hosted()
        #expect(old.count == 3 && Set(old.keys).isDisjoint(with: new.keys))
        #expect(Set(old.values.map(\.count)) == [MapStoreTestEdition.partBytes + 28], "every file is the same size")
        let edition = try MapStoreEdition(data: first.file)
        #expect(throws: MapStoreFormatError.notGenuine) { try edition.open(try #require(new.values.first), as: oregon, part: 0, of: 3) }
    }
}

/// The client: when it exists, what it sends, and what it accepts.
struct MapStoreClientTests {
    private let map = MapStoreTestEdition(squares: [(oregon, Data((0..<250).map { UInt8($0) })), (alps, Data(repeating: 5, count: 40))])

    private func client(_ host: MapStoreTestHost, clock: MapStoreTestClock = MapStoreTestClock()) throws -> MapStoreClient {
        try #require(MapStoreClient(choice: .download, edition: MapStoreEdition(data: map.file), transport: host,
                                    pace: MapStorePace(clock: clock.clock)))
    }

    /// Unanswered and "Use standard maps" make no client, so nothing can be asked for.
    @Test func onlyDownloadMapsMakesAClient() throws {
        let edition = try MapStoreEdition(data: map.file)
        for choice in MapsChoice.allCases {
            #expect((MapStoreClient(choice: choice, edition: edition) != nil) == (choice == .download))
        }
    }

    @Test func bringsWholeSquares() async throws {
        let host = MapStoreTestHost(try map.hosted())
        let fetch = try await client(host).fetch([oregon, alps])
        #expect(fetch.failure == nil)
        #expect(fetch.squares == Dictionary(uniqueKeysWithValues: map.squares.map { ($0.square, $0.data) }))
        #expect(host.requests.count == 4)
    }

    /// Every request is a bare GET for a meaningless name at the one host, with the same headers.
    @Test func sendsOnlyTheNameAndTheFixedHeaders() async throws {
        let host = MapStoreTestHost(try map.hosted())
        _ = try await client(host).fetch([oregon, alps])
        for request in host.requests {
            let url = try #require(request.url)
            #expect(url.absoluteString.wholeMatch(of: /https:\/\/maps\.fernlet\.com\/[0-9a-f]{32}\/[0-9a-f]{32}/) != nil)
            #expect(request.httpMethod == "GET" && request.httpBody == nil && !request.httpShouldHandleCookies)
            #expect(request.allHTTPHeaderFields == ["User-Agent": "Fernlet", "Accept": "*/*", "Accept-Language": "en",
                                                    "Accept-Encoding": "identity"])
        }
        #expect(MapStoreClient.request(folder: "../elsewhere", name: String(repeating: "a", count: 32)) == nil)
    }

    @Test func refusesFilesThatAreNotTheEditions() async throws {
        var altered = try map.hosted()
        for name in altered.keys { altered[name]?[20] ^= 1 }
        #expect(try await client(MapStoreTestHost(altered)).fetch([alps]).failure == .notGenuine)
        let short = try map.hosted().mapValues { Data($0.dropLast()) }
        #expect(try await client(MapStoreTestHost(short)).fetch([alps]).failure == .wrongSize)
        // Sealed with the right key, but not the content the list names.
        let edition = try MapStoreEdition(data: map.file)
        let other = try MapStoreTestEdition(number: map.number, key: map.key, squares: [(alps, Data(repeating: 6, count: 40))]).hosted()
        let swapped = await MapStoreClient(choice: .download, edition: edition, transport: MapStoreTestHost(other),
                                           pace: MapStorePace())?.fetch([alps])
        #expect(swapped?.failure == .notGenuine && swapped?.squares.isEmpty == true)
    }

    /// A busy host is asked again; a retired edition is not.
    @Test func triesAgainOnlyWhenThatMayHelp() async throws {
        let busy = MapStoreTestHost(try map.hosted(), failures: [.refused(status: 503), .unreachable])
        #expect(try await client(busy).fetch([alps]).failure == nil)
        #expect(busy.requests.count == 3)
        let retired = MapStoreTestHost([:])
        #expect(try await client(retired).fetch([alps]).failure == .retired)
        #expect(retired.requests.count == 1)
        let blocked = MapStoreTestHost(try map.hosted(), failures: [.refused(status: 403)])
        #expect(try await client(blocked).fetch([alps]).failure == .refused(status: 403))
        #expect(blocked.requests.count == 1)
    }

    /// The host's rate limit holds the whole fetch back for as long as it asks, 10 seconds when it doesn't say, and never
    /// more than a minute.
    @Test(arguments: [(10, 10), (nil, 10), (3, 3), (0, 1), (-5, 1), (86_400, 60)] as [(Int?, Int)])
    func waitsOutTheRateLimit(asked: Int?, waited: Int) async throws {
        let clock = MapStoreTestClock(), host = MapStoreTestHost(try map.hosted(), failures: [.slowDown(seconds: asked)], clock: clock)
        let fetch = try await client(host, clock: clock).fetch([oregon, alps])
        #expect(fetch.failure == nil && fetch.squares.count == 2 && host.requests.count == 5)
        let later = host.requestTimes.filter { $0 > .zero }
        #expect(!later.isEmpty, "the refused file is asked for again")
        #expect(later.allSatisfy { $0 >= .seconds(waited) && $0 <= .seconds(waited + 1) }, "\(later)")
    }

    /// A host that never stops refusing ends the fetch, after a file's three tries.
    @Test func givesUpWhenTheLimitNeverLifts() async throws {
        let clock = MapStoreTestClock()
        let host = MapStoreTestHost(try map.hosted(), failures: Array(repeating: .slowDown(seconds: 10), count: 50), clock: clock)
        #expect(try await client(host, clock: clock).fetch([alps]).failure == .slowDown(seconds: 10))
        #expect(host.requests.count == MapStoreClient.tries && clock.now >= .seconds(20) && clock.now <= .seconds(22))
    }

    /// 200 files arrive, with never more than 80 started in any 10 seconds, also when two fetches share the pace.
    @Test func staysUnderTheRateLimit() async throws {
        let squares = [oregon, alps, MapStoreSquare(layer: .world, south: 0, west: 0, side: 10),
                       MapStoreSquare(layer: .world, south: 10, west: 0, side: 10)]
        let big = MapStoreTestEdition(squares: squares.map { ($0, Data(repeating: 1, count: 5_000)) })
        let clock = MapStoreTestClock(), host = MapStoreTestHost(try big.hosted(), clock: clock)
        let client = try #require(MapStoreClient(choice: .download, edition: MapStoreEdition(data: big.file), transport: host,
                                                 pace: MapStorePace(clock: clock.clock)))
        async let first = client.fetch(Set(squares[..<2]))
        async let second = client.fetch(Set(squares[2...]))
        let fetches = await [first, second]
        #expect(fetches.allSatisfy { $0.failure == nil && $0.squares.count == 2 })
        let times = host.requestTimes.sorted()
        #expect(times.count == 200)
        for (index, start) in times.enumerated().dropFirst(MapStorePace.startsPerWindow) {
            #expect(start - times[index - MapStorePace.startsPerWindow] >= MapStorePace.window, "file \(index)")
        }
        #expect(clock.now >= .seconds(20) && clock.now < .seconds(30))
    }

    /// Cancelling ends a fetch that is waiting out the limit, and nothing more is asked for.
    @Test func cancellingEndsTheWait() async throws {
        let (waiting, isWaiting) = AsyncStream.makeStream(of: Void.self)
        let clock = MapStoreClock(now: { .zero }, sleepUntil: { _ in
            isWaiting.yield()
            try await Task.sleep(for: .seconds(600))
        })
        let host = MapStoreTestHost(try map.hosted(), failures: [.slowDown(seconds: 10)])
        let client = try #require(MapStoreClient(choice: .download, edition: MapStoreEdition(data: map.file), transport: host,
                                                 pace: MapStorePace(clock: clock)))
        let fetch = Task { await client.fetch([alps]) }
        for await _ in waiting { break }
        fetch.cancel()
        let ended = await fetch.value
        #expect(ended.failure == .unreachable && ended.squares.isEmpty && host.requests.count == 1)
    }

    /// The wait is read from the answer's `Retry-After`; a date or nonsense counts as no answer.
    @Test func readsHowLongToWait() throws {
        let url = try #require(URL(string: MapStoreClient.base))
        let cases: [(status: Int, wait: String?, error: MapStoreError)] = [
            (429, "10", .slowDown(seconds: 10)), (429, nil, .slowDown(seconds: nil)),
            (429, "Sun, 27 Dec 2026 22:00:00 GMT", .slowDown(seconds: nil)), (404, nil, .retired),
            (503, "10", .refused(status: 503)), (403, nil, .refused(status: 403))
        ]
        for (status, wait, error) in cases {
            let answer = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                      headerFields: wait.map { ["Retry-After": $0] }))
            #expect(EphemeralMapStoreTransport.error(for: answer) == error, "\(status) \(wait ?? "none")")
        }
    }

    @Test func asksForNothingItCannotUse() async throws {
        let host = MapStoreTestHost(try map.hosted())
        let nowhere = MapStoreSquare(layer: .world, south: 0, west: 0, side: 10)
        #expect(try await client(host).fetch([nowhere]).failure == .notOffered)
        #expect(try await client(host).fetch([]).failure == nil)
        #expect(host.requests.isEmpty)
    }
}
