//
//  OpeningPagesTests.swift
//
//  Part of the my-stream fork.
//

import QuranKit
import SQLite3
import WordFramePersistence
import XCTest
@testable import QuranGeometry

/// The published Madinah Colored word table has a box per line piece on pages 1 and 2; the reader shows words there.
final class OpeningPagesTests: XCTestCase {
    // MARK: Internal

    func testTheOpeningPagesHaveABoxPerWord() async throws {
        let persistence = GRDBWordFramePersistence(fileURL: try database(named: "ayahinfo_1000.db"))

        let first = try await persistence.wordFrameCollectionForPage(quran.pages[0])
        let second = try await persistence.wordFrameCollectionForPage(quran.pages[1])

        XCTAssertEqual(first.count, 36)
        XCTAssertEqual(second.count, 44)
        XCTAssertEqual(Set((first + second).map(\.word)).count, 80)
        let firstWord = try XCTUnwrap(first.first)
        XCTAssertEqual([firstWord.minX, firstWord.maxX, firstWord.minY, firstWord.maxY], [716, 918, 302, 405])
        XCTAssertEqual(firstWord.word, Word(verse: quran.firstVerse, wordNumber: 1))
    }

    func testCountsAndRowsAgreeWithTheBoxes() async throws {
        let persistence = GRDBWordFramePersistence(fileURL: try database(named: "ayahinfo_1000.db"))

        let counts = try await persistence.glyphCountsPerPage()
        let rows = try await persistence.pageRows()

        XCTAssertEqual(counts, [1: 36, 2: 44, 3: 1])
        XCTAssertEqual(rows.filter { $0.page == 1 }.sorted { $0.ayah < $1.ayah }.map(\.glyphs), firstPage)
        XCTAssertEqual(rows.filter { $0.page == 1 }.map(\.glyphs).reduce(0, +), 36)
        XCTAssertEqual(rows.filter { $0.page == 2 }.map(\.glyphs).reduce(0, +), 44)
        XCTAssertEqual(rows.filter { $0.page == 3 }.map(\.glyphs), [1])
    }

    func testAnAyahsNumberSitsOnItsEndMarker() async throws {
        let persistence = GRDBWordFramePersistence(fileURL: try database(named: "ayahinfo_1000.db"))

        let numbers = try await persistence.ayahNumbers(quran.pages[0])

        XCTAssertEqual(numbers.count, 7)
        XCTAssertEqual(numbers.first?.x, (96 + 174) / 2)
        XCTAssertEqual(numbers.first?.y, (302 + 405) / 2)
    }

    func testAnotherPrintsTableIsReadAsItIs() async throws {
        let persistence = GRDBWordFramePersistence(fileURL: try database(named: "ayahinfo_1260.db"))

        let first = try await persistence.wordFrameCollectionForPage(quran.pages[0])
        let counts = try await persistence.glyphCountsPerPage()

        XCTAssertEqual(first.count, 10)
        XCTAssertEqual(counts, [1: 10, 2: 10, 3: 1])
    }

    func testATableMendedByItsPublisherIsReadAsItIs() async throws {
        let persistence = GRDBWordFramePersistence(fileURL: try database(named: "ayahinfo_1000.db", extraRowOnPageOne: true))

        let first = try await persistence.wordFrameCollectionForPage(quran.pages[0])
        let rows = try await persistence.pageRows()

        XCTAssertEqual(first.count, 11)
        XCTAssertEqual(rows.filter { $0.page == 1 }.map(\.glyphs).reduce(0, +), 11)
    }

    // MARK: Private

    private let quran = Reading.madinaColored.quran

    /// Glyphs of 1:1 to 1:7, a word apiece plus the end marker.
    private let firstPage = [5, 5, 3, 4, 5, 4, 10]

    // As published: line, sura, ayah, position, min_x, max_x, min_y, max_y.
    private let published = [
        1: "1,1,1,1,96,915,312,397 1,1,2,1,261,926,451,540 1,1,3,1,76,261,451,540 2,1,3,2,627,921,618,686 1,1,4,1,76,627,618,686 "
            + "1,1,5,1,76,918,727,821 1,1,6,1,279,929,876,975 1,1,7,1,81,279,876,975 2,1,7,2,75,925,1022,1127 3,1,7,3,206,752,1187,1287",
        2: "1,2,1,1,160,856,311,400 2,2,1,2,754,931,455,556 1,2,2,1,87,754,455,556 2,2,2,2,683,932,598,700 1,2,3,1,83,683,598,700 "
            + "2,2,3,2,78,934,734,835 1,2,4,1,76,928,881,986 2,2,4,2,303,925,1029,1139 1,2,5,1,75,303,1029,1139 2,2,5,2,75,929,1176,1281",
        3: "1,2,6,1,895,933,30,99",
    ]

    private func database(named name: String, extraRowOnPageOne: Bool = false) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("opening-pages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(name)
        var rows = published
        if extraRowOnPageOne { rows[1]! += " 3,1,7,4,75,205,1187,1287" }
        var sql = """
        CREATE TABLE glyphs (glyph_id INTEGER PRIMARY KEY, page_number INT, line_number INT, sura_number INT,
        ayah_number INT, position INT, min_x INT, max_x INT, min_y INT, max_y INT);
        """
        for (page, boxes) in rows {
            for box in boxes.split(separator: " ") {
                sql += "INSERT INTO glyphs SELECT IFNULL(MAX(glyph_id), 0) + 1, \(page), \(box) FROM glyphs;"
            }
        }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        return url
    }
}
