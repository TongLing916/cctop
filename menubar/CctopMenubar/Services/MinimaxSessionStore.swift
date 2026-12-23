import Foundation
import SQLite3

/// Read-only lookup of MiniMax Code's session → project workspace mapping from
/// `~/.minimax/v2/sqlite/runtime-state.sqlite` (`local_runtime_sessions`).
///
/// MiniMax Code exposes no per-session deep link: its `minimax-cn://` handler
/// accepts only `workspace/open`, `plugin/*`, `share`, `bunny/open`, and
/// settings/connection actions — the `sessionId` URL parameter is consumed
/// exclusively by internally-opened session windows. This store lets cctop jump
/// to the project workspace a session actually belongs to (the best external
/// approximation of "open that session"), instead of blindly activating the app.
///
/// Reads are `SQLITE_OPEN_READONLY` with a busy timeout so a write from the
/// running MiniMax host can never block or corrupt anything. A missing or
/// unreadable database degrades to `nil` — callers fall back to app activation.
struct MinimaxSessionStore {
    enum LoadOutcome: Equatable {
        case missing
        case unreadable
        case loaded(Map)
    }

    typealias Map = [String: String]

    private let databasePath: String

    init(databasePath: String) {
        self.databasePath = databasePath
    }

    /// Candidate database locations, mirroring the Codex probe's env-then-home chain.
    /// `MINIMAX_DATA_DIR` is what MiniMax's utility processes pin to relocate the
    /// data dir; otherwise the default `~/.minimax` applies.
    static func candidateDatabasePaths(environment: [String: String] = ProcessInfo.processInfo.environment) -> [String] {
        if let override = environment["CCTOP_MINIMAX_STATE_DB"], !override.isEmpty {
            return [Config.standardizedPath(override)]
        }
        var roots: [String] = []
        if let dataDir = environment["MINIMAX_DATA_DIR"].flatMap(Config.nonEmpty) {
            roots.append(Config.standardizedPath(dataDir))
        }
        roots.append(Config.standardizedPath(FileManager.default.homeDirectoryForCurrentUser.path))
        var seen = Set<String>()
        return roots.compactMap { root in
            let path = (root as NSString).appendingPathComponent("v2/sqlite/runtime-state.sqlite")
            if seen.contains(path) { return nil }
            seen.insert(path)
            return path
        }
    }

    func load(workspaceDirsBySessionID sessionIDs: Set<String>) -> LoadOutcome {
        guard !sessionIDs.isEmpty else { return .loaded([:]) }
        guard FileManager.default.fileExists(atPath: databasePath) else { return .missing }

        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(databasePath, &database, flags, nil) == SQLITE_OK,
              let database else {
            if database != nil { sqlite3_close(database) }
            return .unreadable
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 50)

        let sortedIDs = sessionIDs.sorted()
        let placeholders = Array(repeating: "?", count: sortedIDs.count).joined(separator: ",")
        let sql = "SELECT session_id, project_workspace_dir, workspace_dir FROM local_runtime_sessions WHERE session_id IN (\(placeholders));"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            return .unreadable
        }
        defer { sqlite3_finalize(statement) }

        for (index, sessionID) in sortedIDs.enumerated() {
            sqlite3_bind_text(statement, Int32(index + 1), sessionID, -1, sqliteTransient)
        }

        var result: Map = [:]
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let idText = sqlite3_column_text(statement, 0) else { continue }
                let sessionID = String(cString: idText)
                let directory = columnText(statement, 1) ?? columnText(statement, 2)
                if let directory, !directory.isEmpty {
                    result[sessionID] = directory
                }
            case SQLITE_DONE:
                return .loaded(result)
            default:
                return .unreadable   // SQLITE_BUSY / locked / corrupt — degrade safely
            }
        }
    }

    private func columnText(_ statement: OpaquePointer, _ index: Int32) -> String? {
        guard let text = sqlite3_column_text(statement, index) else { return nil }
        return String(cString: text)
    }
}
