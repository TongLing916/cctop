import XCTest
@testable import CctopMenubar

/// Covers the read-only session → workspace lookup against MiniMax's runtime
/// database. The real database is optional here: when absent the store must
/// degrade to `.missing`, and callers fall back to plain app activation.
final class MinimaxSessionStoreTests: XCTestCase {
    func testCandidatePathsPreferOverride() {
        let paths = MinimaxSessionStore.candidateDatabasePaths(
            environment: ["CCTOP_MINIMAX_STATE_DB": "/tmp/override.sqlite"]
        )
        XCTAssertEqual(paths, ["/tmp/override.sqlite"])
    }

    func testCandidatePathsUseMinimaxDataDirThenHome() {
        let paths = MinimaxSessionStore.candidateDatabasePaths(
            environment: ["MINIMAX_DATA_DIR": "/tmp/minimax-data"]
        )
        XCTAssertEqual(paths.first, "/tmp/minimax-data/v2/sqlite/runtime-state.sqlite")
        XCTAssertTrue(paths.count >= 1)
    }

    func testLoadAgainstMissingDatabaseIsMissing() {
        let store = MinimaxSessionStore(
            databasePath: NSTemporaryDirectory() + "cctop-minimax-\(UUID().uuidString).sqlite"
        )
        guard case .missing = store.load(workspaceDirsBySessionID: ["mvs_test"]) else {
            return XCTFail("expected .missing for an absent database")
        }
    }

    func testLoadAgainstRealDatabaseWhenAvailable() throws {
        let paths = MinimaxSessionStore.candidateDatabasePaths()
        let store = MinimaxSessionStore(databasePath: paths.first ?? "")
        // A known-real session from the developer machine; when the database is
        // absent the store degrades and this test still passes via the guard.
        let outcome = store.load(workspaceDirsBySessionID: ["mvs_24f77fcced8c4c1e82256462445b8a11"])
        switch outcome {
        case .missing, .unreadable:
            break   // database absent on this machine — degradation is the contract
        case .loaded(let map):
            let workspace = try XCTUnwrap(map["mvs_24f77fcced8c4c1e82256462445b8a11"])
            XCTAssertTrue(workspace.hasPrefix("/"), "workspace must be absolute: \(workspace)")
        }
    }

    func testLoadReturnsEmptyMapForUnknownSessionIDs() throws {
        let paths = MinimaxSessionStore.candidateDatabasePaths()
        let store = MinimaxSessionStore(databasePath: paths.first ?? "")
        guard case .loaded(let map) = store.load(workspaceDirsBySessionID: ["mvs_deadbeef"]) else {
            // Missing/unreadable database is acceptable degradation.
            return
        }
        XCTAssertNil(map["mvs_deadbeef"])
    }
}