//
//  PageRowsTests.swift
//
//  Part of the my-stream fork.
//

import SQLite3
import WordFramePersistence
import XCTest

/// My Stream's voice follow reads each ayah's glyphs per page, as its Android app's AyahInfoDatabaseHandler does.
final class PageRowsTests: XCTestCase {
    func testAnAyahOverTwoPagesHasARowForEach() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("page-rows-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        let glyphs = [
            (1, 1, 1), (1, 1, 1), (1, 1, 2),
            (1, 2, 1), (2, 2, 1), (2, 2, 1), (2, 2, 2),
        ]
        var sql = """
        CREATE TABLE glyphs (glyph_id INTEGER PRIMARY KEY, page_number INT, line_number INT, sura_number INT,
        ayah_number INT, position INT, min_x INT, max_x INT, min_y INT, max_y INT);
        """
        for (i, glyph) in glyphs.enumerated() {
            sql += "INSERT INTO glyphs VALUES (\(i + 1), \(glyph.0), 1, \(glyph.1), \(glyph.2), \(i + 1), 0, 1, 0, 1);"
        }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)

        let rows = try await GRDBWordFramePersistence(fileURL: url).pageRows()

        let sorted = rows.map { [$0.page, $0.sura, $0.ayah, $0.glyphs] }.sorted { $0.lexicographicallyPrecedes($1) }
        XCTAssertEqual(sorted, [[1, 1, 1, 2], [1, 1, 2, 1], [1, 2, 1, 1], [2, 2, 1, 2], [2, 2, 2, 1]])
    }
}
