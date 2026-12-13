import Foundation
import SQLite3

/// The one way this module opens a food database: read-only, and with no lock on the file.
///
/// An ordinary read-only connection takes a POSIX lock on the file for as long as a query runs. iOS
/// ends an app that is suspended holding a lock on a file outside its own container (`0xdead10cc`),
/// and the branded catalog is such a file: an asset pack lives in the system's own folder, not in
/// the app's. Sharing a recipe and switching away while its ingredients were still being
/// looked up killed the app that way (the owner's crash log of 2026-12-03: suspended inside
/// `sqlite3_step` on the catalog queue). `immutable=1` tells SQLite the file cannot change while it is
/// open, so it takes no lock and looks for no journal.
///
/// Invariant: every file opened here is one nothing writes to. The bundled databases are signed into
/// the app, and a published pack database never changes: a new one has a new file name
/// (`BrandedFoodPack/README.md`). A pack replaced while its file is open goes on being read; a file the
/// system deletes while open fails its reads (``SQLiteBundledFoodSource/stillAnswers()``).
/// Never open a database the app writes through this.
nonisolated enum CatalogDatabaseFile {
    /// A read-only, lock-free connection to the database at `url`, or nil when it cannot be opened.
    ///
    /// - Parameters:
    ///   - url: The database file. A URL that is not a file opens nothing.
    ///   - flags: Further `SQLITE_OPEN_…` flags, for a threading mode.
    static func open(_ url: URL, flags: Int32 = 0) -> OpaquePointer? {
        guard let location = location(of: url) else { return nil }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(location, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | flags, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            return nil
        }
        return handle
    }

    /// `url` as the URI SQLite reads, its path percent-encoded so that a space, a `?` or a `#` in it
    /// stays part of the path.
    private static func location(of url: URL) -> String? {
        guard url.isFileURL,
              var parts = URLComponents(url: url.standardizedFileURL, resolvingAgainstBaseURL: true) else { return nil }
        parts.queryItems = [URLQueryItem(name: "immutable", value: "1")]
        return parts.string
    }
}
