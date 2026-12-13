//
//  Reciter+TimingDatabase.swift
//  QuranEngine
//

import Foundation
import QuranAudio
import SQLite3

public struct TimingDatabaseRow {
    public init(sura: Int, ayah: Int, time: Int, words: String? = nil) {
        self.sura = sura
        self.ayah = ayah
        self.time = time
        self.words = words
    }

    public let sura: Int
    public let ayah: Int
    public let time: Int
    public let words: String?
}

extension Reciter {
    /// Writes this gapless reciter's timing database with `rows`. Without `wordsColumn` the table is the older one.
    public func writeTimingDatabase(_ rows: [TimingDatabaseRow], wordsColumn: Bool = true) throws {
        let directory = localFolder().url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = try requiredDatabaseURL(localDatabasePath?.url)
        try? FileManager.default.removeItem(at: file)
        var database: OpaquePointer?
        guard sqlite3_open(file.path, &database) == SQLITE_OK else {
            throw TimingDatabaseError.cannotWrite
        }
        defer { sqlite3_close(database) }
        let columns = wordsColumn ? "sura INTEGER, ayah INTEGER, time INTEGER, words TEXT" : "sura INTEGER, ayah INTEGER, time INTEGER"
        try execute(database, "CREATE TABLE timings (\(columns))")
        try execute(database, "CREATE TABLE properties (property TEXT, value TEXT, PRIMARY KEY (property))")
        try execute(database, "INSERT INTO properties VALUES ('version', '1')")
        for row in rows {
            if wordsColumn {
                let words = row.words.map { "'\($0)'" } ?? "NULL"
                try execute(database, "INSERT INTO timings VALUES (\(row.sura), \(row.ayah), \(row.time), \(words))")
            } else {
                try execute(database, "INSERT INTO timings VALUES (\(row.sura), \(row.ayah), \(row.time))")
            }
        }
    }

    private func execute(_ database: OpaquePointer?, _ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else {
            throw TimingDatabaseError.cannotWrite
        }
    }

    private func requiredDatabaseURL(_ url: URL?) throws -> URL {
        guard let url else {
            throw TimingDatabaseError.notGapless
        }
        return url
    }
}

enum TimingDatabaseError: Error {
    case cannotWrite
    case notGapless
}
