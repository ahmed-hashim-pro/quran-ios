//
//  AudioFiles.swift
//  QuranEngine
//

import Foundation
import SQLite3
import SystemDependencies

/// Whether a downloaded audio file can be played. A download that was cut short, or came back empty, can leave a
/// file that exists but holds nothing, and "exists" then keeps every later play from downloading it again.
public struct AudioFiles: Sendable {
    // MARK: Lifecycle

    public init(fileSystem: FileSystem = DefaultFileSystem()) {
        self.fileSystem = fileSystem
    }

    // MARK: Public

    /// A recitation file or database archive: there, and not empty. A file system that cannot say its size counts
    /// what is there.
    public func isUsable(_ url: URL) -> Bool {
        guard fileSystem.fileExists(at: url) else {
            return false
        }
        guard let size = try? fileSystem.resourceValues(at: url, forKeys: [.fileSizeKey]).fileSize else {
            return true
        }
        return size > 0
    }

    /// `isUsable`, and an unusable file that is there is deleted, so the download runs again.
    public func usableOrDelete(_ url: URL) -> Bool {
        if isUsable(url) {
            return true
        }
        if fileSystem.fileExists(at: url) {
            try? fileSystem.removeItem(at: url)
        }
        return false
    }

    /// A gapless timing database: not empty and with the `timings` table.
    public func isTimingDatabaseUsable(_ url: URL) -> Bool {
        isUsable(url) && Self.hasTimingsTable(at: url)
    }

    /// `isTimingDatabaseUsable`, and an unusable database that is there goes with the archive it came from, so the
    /// next play downloads and unzips both again.
    public func timingDatabaseUsableOrDelete(_ url: URL, archive: URL?) -> Bool {
        if isTimingDatabaseUsable(url) {
            return true
        }
        if fileSystem.fileExists(at: url) {
            try? fileSystem.removeItem(at: url)
            if let archive, fileSystem.fileExists(at: archive) {
                try? fileSystem.removeItem(at: archive)
            }
        }
        return false
    }

    // MARK: Internal

    static func hasTimingsTable(at url: URL) -> Bool {
        var database: OpaquePointer?
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            sqlite3_close(database)
            return false
        }
        defer { sqlite3_close(database) }
        var statement: OpaquePointer?
        let query = "SELECT 1 FROM sqlite_master WHERE type='table' AND name='timings'"
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    // MARK: Private

    private let fileSystem: FileSystem
}
