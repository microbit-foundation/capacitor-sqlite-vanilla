/**
 * (c) 2026, Micro:bit Educational Foundation and contributors
 *
 * SPDX-License-Identifier: MIT
 */
import XCTest
@testable import SQLiteVanillaPlugin

class SQLiteVanillaPluginTests: XCTestCase {
    // An expression that fails at step time rather than at prepare time: there is no positive
    // 64-bit value for abs(Int64.min), so SQLite raises "integer overflow" as the row is produced.
    // The literal is written as a subtraction because 9223372036854775808 on its own parses as a
    // float.
    private let overflowingExpression = "abs(-9223372036854775807 - 1)"

    private var db: Database?

    override func setUpWithError() throws {
        let database = try Database(name: "sqlite-vanilla-tests-\(UUID().uuidString)")
        _ = try database.execute(statements: "CREATE TABLE t (id INTEGER PRIMARY KEY, label TEXT);")
        for id in 1...3 {
            _ = try database.run(statement: "INSERT INTO t (id, label) VALUES (?, ?);", values: [id, "row \(id)"])
        }
        db = database
    }

    override func tearDownWithError() throws {
        try db?.delete()
        db = nil
    }

    func testQueryReturnsRows() throws {
        let db = try XCTUnwrap(self.db)
        let rows = try db.query(statement: "SELECT id, label FROM t ORDER BY id;", values: nil)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.first?["label"] as? String, "row 1")
    }

    func testQueryReturnsEmptyWhenThereIsGenuinelyNothing() throws {
        let db = try XCTUnwrap(self.db)
        let rows = try db.query(statement: "SELECT id FROM t WHERE id = ?;", values: [99])
        XCTAssertEqual(rows.count, 0)
    }

    /// A read that fails must throw, not come back as an empty result set.
    func testQueryThrowsWhenStepFails() throws {
        let db = try XCTUnwrap(self.db)
        XCTAssertThrowsError(try db.query(statement: "SELECT \(overflowingExpression) AS v;", values: nil)) { error in
            guard case DatabaseError.queryFailed = error else {
                XCTFail("Expected DatabaseError.queryFailed, got \(error)")
                return
            }
        }
    }

    /// The more dangerous case: the error happens part-way through iteration, so the caller would
    /// otherwise receive a short list that looks like complete data.
    func testQueryThrowsRatherThanTruncating() throws {
        let db = try XCTUnwrap(self.db)
        let statement = """
            SELECT CASE WHEN id = 3 THEN \(overflowingExpression) ELSE id END AS v
            FROM t ORDER BY id;
            """
        XCTAssertThrowsError(try db.query(statement: statement, values: nil)) { error in
            guard case DatabaseError.queryFailed = error else {
                XCTFail("Expected DatabaseError.queryFailed, got \(error)")
                return
            }
        }
    }

    /// A bind that fails leaves the parameter as NULL, which would silently run a different query.
    func testQueryThrowsWhenBindFails() throws {
        let db = try XCTUnwrap(self.db)
        XCTAssertThrowsError(try db.query(statement: "SELECT id FROM t WHERE id = ?;", values: [1, 2])) { error in
            guard case DatabaseError.bindFailed = error else {
                XCTFail("Expected DatabaseError.bindFailed, got \(error)")
                return
            }
        }
    }

    /// SQLite reports a zero-length blob as a null pointer, which must not be confused with a read
    /// that failed, nor with SQL NULL.
    func testEmptyValuesAreNotMistakenForFailures() throws {
        let db = try XCTUnwrap(self.db)
        _ = try db.execute(statements: """
            CREATE TABLE e (t TEXT, b BLOB, n TEXT);
            INSERT INTO e (t, b, n) VALUES ('', x'', NULL);
            """)
        let rows = try db.query(statement: "SELECT t, b, n FROM e;", values: nil)
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row["t"] as? String, "")
        XCTAssertEqual(row["b"] as? [UInt8], [])
        XCTAssertTrue(row["n"] is NSNull)
    }

    func testGetVersion() throws {
        let db = try XCTUnwrap(self.db)
        XCTAssertEqual(try db.getVersion(), 0)
        _ = try db.execute(statements: "PRAGMA user_version = 4;")
        XCTAssertEqual(try db.getVersion(), 4)
    }
}
