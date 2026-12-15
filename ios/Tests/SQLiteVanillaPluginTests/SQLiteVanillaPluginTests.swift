/**
 * (c) 2026, Micro:bit Educational Foundation and contributors
 *
 * SPDX-License-Identifier: MIT
 */
import XCTest
@testable import SQLiteVanillaPlugin

class DatabaseTests: XCTestCase {
    private var dbName = ""
    private var databases: [Database] = []

    override func setUpWithError() throws {
        dbName = "test-\(UUID().uuidString)"
    }

    override func tearDownWithError() throws {
        for db in databases {
            db.close()
        }
        try openDatabase().delete()
    }

    private func openDatabase() throws -> Database {
        let db = try Database(name: dbName)
        databases.append(db)
        return db
    }

    func testQueryReturnsRows() throws {
        let db = try openDatabase()
        _ = try db.execute(statements: "CREATE TABLE t (id INTEGER PRIMARY KEY, label TEXT);")
        _ = try db.run(statement: "INSERT INTO t (id, label) VALUES (?, ?)", values: [1, "a"])
        _ = try db.run(statement: "INSERT INTO t (id, label) VALUES (?, ?)", values: [2, "b"])

        let rows = try db.query(statement: "SELECT label FROM t ORDER BY id", values: nil)

        XCTAssertEqual(rows.map { $0["label"] as? String }, ["a", "b"])
    }

    func testQueryThrowsWhenStepFailsAfterRows() throws {
        let db = try openDatabase()
        // abs() of the minimum integer overflows, which SQLite reports from
        // sqlite3_step for that row rather than when preparing.
        let statement = "SELECT abs(x) AS v FROM (SELECT 1 AS x UNION ALL SELECT ?)"

        XCTAssertThrowsError(try db.query(statement: statement, values: [Int64.min])) { error in
            XCTAssertEqual(error.localizedDescription, "Execute failed: integer overflow")
        }
    }

    func testBusyTimeoutIsSet() throws {
        let db = try openDatabase()

        let rows = try db.query(statement: "PRAGMA busy_timeout;", values: nil)

        XCTAssertEqual(rows.first?["timeout"] as? Int64, 5000)
    }

    func testWriteWaitsForLockHeldByAnotherConnection() throws {
        let holder = try openDatabase()
        let writer = try openDatabase()
        _ = try holder.execute(statements: "CREATE TABLE t (id INTEGER PRIMARY KEY);")
        _ = try holder.execute(statements: "BEGIN IMMEDIATE;")

        let released = expectation(description: "lock released")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
            _ = try? holder.execute(statements: "COMMIT;")
            released.fulfill()
        }

        _ = try writer.run(statement: "INSERT INTO t (id) VALUES (?)", values: [1])

        wait(for: [released], timeout: 5)
        let rows = try holder.query(statement: "SELECT id FROM t", values: nil)
        XCTAssertEqual(rows.count, 1)
    }
}
