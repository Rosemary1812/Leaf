// Use a clean macOS VM. Exercise the app through Launch Services, with no
// command-line file arguments, injected modules or accessibility permissions.
import AppKit
import SQLite3

func hasRow(_ db: URL, _ sql: String) -> Bool {
    var handle: OpaquePointer?
    defer { sqlite3_close(handle) }
    guard sqlite3_open_v2(db.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }
    var query: OpaquePointer?
    defer { sqlite3_finalize(query) }
    return sqlite3_prepare_v2(handle, sql, -1, &query, nil) == SQLITE_OK && sqlite3_step(query) == SQLITE_ROW
}

@main struct CheckLaunch {
    @MainActor static func main() async throws {
        let bundle = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let doc = root.appendingPathComponent("中文 笔记.markdown")
        let db = root.appendingPathComponent("leaf/library.sqlite3")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.createsNewApplicationInstance = true
        config.environment = ["XDG_STATE_HOME": root.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        try "# First\n\ninitialtoken".write(to: doc, atomically: true, encoding: .utf8)
        let app = try await NSWorkspace.shared.open([doc], withApplicationAt: bundle, configuration: config)
        defer { if !app.isTerminated { app.forceTerminate() } }
        func wait(_ message: String, until ready: () -> Bool) async throws {
            for _ in 0..<150 {
                if ready() { print("PASS \(message)"); return }
                if app.isTerminated { break }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw NSError(domain: "Bloodslide", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
        }
        try await wait("Open With delivered a Markdown document") {
            hasRow(db, "SELECT 1 FROM pages WHERE body LIKE '%initialtoken%'")
        }
        let changed = "# 第二篇\n\nupdatedtoken"
        try changed.write(to: doc, atomically: true, encoding: .utf8)
        try await wait("read changes after atomic replacement") {
            hasRow(db, "SELECT 1 FROM pages WHERE body LIKE '%updatedtoken%'")
        }
        // Finder should target the existing window on the second Open With.
        let second = root.appendingPathComponent("下一篇 🍃.md")
        let next = "# 下一篇\n\nsecondtoken"
        try next.write(to: second, atomically: true, encoding: .utf8)
        config.createsNewApplicationInstance = false
        let reopened = try await NSWorkspace.shared.open([second], withApplicationAt: bundle, configuration: config)
        guard reopened.processIdentifier == app.processIdentifier else {
            throw NSError(domain: "Bloodslide", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Open With started an unexpected process"])
        }
        try await wait("Open With delivered another document to the running app") {
            hasRow(db, "SELECT 1 FROM pages WHERE body LIKE '%secondtoken%'")
        }
        app.terminate()
        try await wait("normal application termination") { app.isTerminated }
        precondition(hasRow(db, "SELECT 1 FROM history WHERE path='中文 笔记.markdown' AND seen>0"))
        precondition(hasRow(db, "SELECT 1 FROM history WHERE path='下一篇 🍃.md' AND seen>0"))
        let content = try String(contentsOf: doc, encoding: .utf8)
        let other = try String(contentsOf: second, encoding: .utf8)
        precondition(content == changed && other == next)
        print("PASS saved both reading histories and preserved both originals")
    }
}
