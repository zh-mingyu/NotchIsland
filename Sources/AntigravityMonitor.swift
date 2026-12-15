import Foundation
import AppKit
import ImageIO
import PDFKit
import SQLite3

struct StashedFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let thumbnail: NSImage
    let isPreviewImage: Bool

    var name: String { url.lastPathComponent }

    init(url: URL) {
        self.url = url
        if let thumb = Self.makeImageThumbnail(url: url, maxPixel: 180) {
            self.thumbnail = thumb
            self.isPreviewImage = true
        } else if let pdfThumb = Self.makePDFThumbnail(url: url, size: NSSize(width: 140, height: 140)) {
            self.thumbnail = pdfThumb
            self.isPreviewImage = true
        } else {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 64, height: 64)
            self.thumbnail = icon
            self.isPreviewImage = false
        }
    }

    static func == (lhs: StashedFile, rhs: StashedFile) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url
    }

    private static func makeImageThumbnail(url: URL, maxPixel: Int) -> NSImage? {
        let ext = url.pathExtension.lowercased()
        let imgExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "gif", "bmp", "tiff", "tif"]
        guard imgExts.contains(ext),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
    }

    private static func makePDFThumbnail(url: URL, size: NSSize) -> NSImage? {
        guard url.pathExtension.lowercased() == "pdf",
              let doc = PDFDocument(url: url),
              let page = doc.page(at: 0) else { return nil }
        return page.thumbnail(of: size, for: .cropBox)
    }
}

struct AgyTask: Identifiable, Equatable, Sendable {
    let id: String
    let source: String // "AGY", "Claude", "Codex"
    let title: String
    let project: String
    let isRunning: Bool
    let isBackgroundActive: Bool
    let liveThought: String
    let liveAction: String
    let detailThinking: String
    let recentActions: [String]

    var isActive: Bool { isRunning || isBackgroundActive }

    var tickerText: String {
        if !liveAction.isEmpty { return liveAction }
        if !liveThought.isEmpty { return liveThought }
        return isRunning ? "Working…" : (isBackgroundActive ? "Running in background…" : "Idle")
    }
}

@MainActor
final class AntigravityMonitor: ObservableObject {
    @Published var tasks: [AgyTask] = []

    var activeTasks: [AgyTask] {
        tasks.filter { $0.isActive }
    }

    var primaryTask: AgyTask? {
        activeTasks.first ?? tasks.first
    }

    private var timer: Timer?

    init() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func poll() {
        let runningNames = Set(
            NSWorkspace.shared.runningApplications.compactMap { $0.localizedName?.lowercased() }
        )
        let hasClaudeApp = runningNames.contains { $0.contains("claude") }
        let hasCodexApp = runningNames.contains { $0.contains("codex") || $0.contains("chatgpt") }
        let hasDshApp = runningNames.contains { $0.contains("deepseek harness") || $0 == "dsh" }

        Task.detached(priority: .utility) {
            let agyTasks = Self.fetchFromSQLite()
            let claudeTasks = Self.fetchClaudeCodeTasks(desktopRunning: hasClaudeApp)
            let codexTasks = Self.fetchCodexTasks(desktopRunning: hasCodexApp)
            let dshTasks = hasDshApp ? Self.fetchDshTasks() : []
            await MainActor.run { [weak self] in
                guard let self else { return }
                // Keep existing AGY tasks if SQLite hit a transient lock
                let existingAgy = self.tasks.filter { $0.source == "AGY" }
                let combined = (agyTasks ?? existingAgy) + claudeTasks + codexTasks + dshTasks
                if self.tasks != combined {
                    self.tasks = combined
                }
            }
        }
    }

    func focusApp(for source: String = "AGY") {
        let keywords: [String]
        switch source {
        case "Claude": keywords = ["claude"]
        case "DSH": keywords = ["deepseek harness", "dsh"]
        case "Codex": keywords = ["chatgpt", "codex", "terminal"]
        default: keywords = ["antigravity"]
        }
        if let app = NSWorkspace.shared.runningApplications.first(where: { app in
            let name = (app.localizedName ?? "").lowercased()
            return keywords.contains { name.contains($0) }
        }) {
            app.activate(options: [.activateAllWindows])
        } else if source == "AGY" {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Antigravity.app"))
        }
    }

    func focusAntigravityApp() {
        focusApp(for: "AGY")
    }

    /// Returns nil on transient SQLite lock/error so UI never flashes blank
    nonisolated private static func fetchFromSQLite() -> [AgyTask]? {
        let home = NSHomeDirectory()
        let dbPath = (home as NSString)
            .appendingPathComponent(".gemini/antigravity/conversation_summaries.db")
        guard FileManager.default.fileExists(atPath: dbPath) else { return nil }

        var db: OpaquePointer?
        let uri = "file:\(dbPath)?mode=ro"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              let handle = db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 800)

        // Only query alive / active windows (running or background-active)
        let sql = """
        SELECT conversation_id, title, status, not_fully_idle, workspace_uris
        FROM conversation_summaries
        WHERE parent_conversation_id = ''
          AND title != ''
          AND (status = 'CASCADE_RUN_STATUS_RUNNING' OR not_fully_idle = 1)
        ORDER BY
          CASE WHEN status = 'CASCADE_RUN_STATUS_RUNNING' THEN 0 ELSE 1 END,
          last_modified_time DESC
        LIMIT 8
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK,
              let statement = stmt else {
            return nil
        }
        defer { sqlite3_finalize(statement) }

        var results: [AgyTask] = []
        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                let cid = colText(statement, 0)
                let title = colText(statement, 1)
                let status = colText(statement, 2)
                let notFullyIdle = sqlite3_column_int(statement, 3) != 0
                let rawUris = colText(statement, 4)

                let project = parseProjectName(rawUris)
                let isRunning = status == "CASCADE_RUN_STATUS_RUNNING"
                let activity = readLatestTranscriptActivity(home: home, conversationId: cid)

                results.append(
                    AgyTask(
                        id: cid,
                        source: "AGY",
                        title: title,
                        project: project,
                        isRunning: isRunning,
                        isBackgroundActive: !isRunning && notFullyIdle,
                        liveThought: activity.thought,
                        liveAction: activity.action,
                        detailThinking: activity.detailThinking,
                        recentActions: activity.recentActions
                    )
                )
            } else if rc == SQLITE_DONE {
                break
            } else {
                // Transient SQLITE_BUSY / lock — keep existing UI instead of blanking
                return nil
            }
        }
        return results
    }

    /// Reads only the tail (~24KB) of transcript.jsonl to extract latest CoT thinking & recent tool actions
    nonisolated private static func readLatestTranscriptActivity(
        home: String,
        conversationId: String
    ) -> (thought: String, action: String, detailThinking: String, recentActions: [String]) {
        let path = (home as NSString)
            .appendingPathComponent(".gemini/antigravity/brain/\(conversationId)/.system_generated/logs/transcript.jsonl")
        guard let fh = FileHandle(forReadingAtPath: path) else { return ("", "", "", []) }
        defer { try? fh.close() }

        let fileSize = fh.seekToEndOfFile()
        let readBytes: UInt64 = min(fileSize, 32_768)
        fh.seek(toFileOffset: fileSize - readBytes)
        let data = fh.readDataToEndOfFile()
        guard let chunk = String(data: data, encoding: .utf8) else { return ("", "", "", []) }

        let lines = chunk.components(separatedBy: "\n").reversed()
        var latestThought = ""
        var detailThinking = ""
        var recentActions: [String] = []

        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("{"), let d = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
                continue
            }
            let type = obj["type"] as? String ?? ""
            if type == "PLANNER_RESPONSE" {
                if recentActions.count < 3, let calls = obj["tool_calls"] as? [[String: Any]] {
                    for call in calls.reversed() {
                        guard recentActions.count < 3 else { break }
                        let name = (call["name"] as? String) ?? ""
                        let args = call["args"] as? [String: Any]
                        let summary = (args?["toolSummary"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                        let pathArg = (args?["Path"] as? String)?.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                        let desc: String
                        if let s = summary, !s.isEmpty {
                            desc = s
                        } else if let p = pathArg, !p.isEmpty {
                            desc = "\(name) · \((p as NSString).lastPathComponent)"
                        } else if !name.isEmpty {
                            desc = name
                        } else {
                            continue
                        }
                        if !recentActions.contains(desc) {
                            recentActions.append(desc)
                        }
                    }
                }
                if detailThinking.isEmpty, let thinking = obj["thinking"] as? String {
                    let cleanedFull = cleanMultiLine(thinking, limit: 340)
                    if !cleanedFull.isEmpty {
                        detailThinking = cleanedFull
                        latestThought = cleanOneLine(thinking)
                    }
                }
                if detailThinking.isEmpty, let content = obj["content"] as? String {
                    let cleanedFull = cleanMultiLine(content, limit: 340)
                    if !cleanedFull.isEmpty {
                        detailThinking = cleanedFull
                        latestThought = cleanOneLine(content)
                    }
                }
                if !detailThinking.isEmpty && recentActions.count >= 3 {
                    break
                }
            }
        }
        let firstAction = recentActions.first.map { "Running: \($0)" } ?? ""
        return (latestThought, firstAction, detailThinking, recentActions)
    }

    nonisolated private static func cleanMultiLine(_ raw: String, limit: Int) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "" }
        if cleaned.count <= limit { return cleaned }
        return "…" + String(cleaned.suffix(limit))
    }

    nonisolated private static func cleanOneLine(_ raw: String) -> String {
        let paragraphs = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("```") && !$0.hasPrefix("---") }
        guard let pick = paragraphs.last ?? paragraphs.first else { return "" }
        let stripped = pick
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "### ", with: "")
            .replacingOccurrences(of: "## ", with: "")
        return stripped.count > 90 ? String(stripped.prefix(90)) + "…" : stripped
    }

    /// Lightweight read-only scanner for Claude Code CLI & Claude Desktop local agent sessions
    nonisolated private static func fetchClaudeCodeTasks(desktopRunning: Bool) -> [AgyTask] {
        let home = NSHomeDirectory() as NSString
        var all: [AgyTask] = []
        // CLI sessions (~/.claude/projects): short 25s window so exited CLI disappears quickly
        all.append(contentsOf: scanRecentJSONLSessions(
            root: home.appendingPathComponent(".claude/projects"),
            source: "Claude",
            maxAgeSeconds: 25
        ))
        // Desktop sessions: only show while Claude.app is actually running
        if desktopRunning {
            let desktopRoots = [
                home.appendingPathComponent("Library/Application Support/Claude/local-agent-mode-sessions"),
                home.appendingPathComponent("Library/Application Support/Claude-3p/local-agent-mode-sessions")
            ]
            for root in desktopRoots {
                all.append(contentsOf: scanRecentJSONLSessions(root: root, source: "Claude", maxAgeSeconds: 60))
            }
        }
        return Array(all.prefix(3))
    }

    /// Lightweight read-only scanner for Codex CLI / App local sessions (~/.codex/sessions)
    nonisolated private static func fetchCodexTasks(desktopRunning: Bool) -> [AgyTask] {
        let root = (NSHomeDirectory() as NSString).appendingPathComponent(".codex/sessions")
        // If Codex/ChatGPT app is closed, use tight 15s window (only catches active CLI)
        let window: TimeInterval = desktopRunning ? 45 : 15
        return scanRecentJSONLSessions(root: root, source: "Codex", maxAgeSeconds: window)
    }

    /// Lightweight read-only scanner for DeepSeek Harness (DSH) local sessions (~/.dsh/sessions)
    nonisolated private static func fetchDshTasks() -> [AgyTask] {
        let root = (NSHomeDirectory() as NSString).appendingPathComponent(".dsh/sessions")
        let fm = FileManager.default
        guard fm.fileExists(atPath: root),
              let enumerator = fm.enumerator(
                  at: URL(fileURLWithPath: root),
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else { return [] }

        let now = Date()
        var recentFiles: [(Date, URL)] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            guard name.hasSuffix(".jsonl") || name.hasSuffix(".jsonl.zstd") else { continue }
            if let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let mtime = vals.contentModificationDate,
               now.timeIntervalSince(mtime) <= 60 {
                recentFiles.append((mtime, url))
            }
        }
        recentFiles.sort { $0.0 > $1.0 }

        var tasks: [AgyTask] = []
        for (mtime, url) in recentFiles.prefix(3) {
            let isHot = now.timeIntervalSince(mtime) <= 20
            let sessionDir = url.deletingLastPathComponent()
            let rawProj = sessionDir.deletingLastPathComponent().lastPathComponent
            let cleanProj = decodeDshProjectName(rawProj)
            let (thought, action) = url.pathExtension == "jsonl" ? readGenericJSONLTail(url: url) : ("", "")
            tasks.append(
                AgyTask(
                    id: "DSH_\(sessionDir.lastPathComponent)",
                    source: "DSH",
                    title: "DeepSeek Harness",
                    project: cleanProj,
                    isRunning: isHot,
                    isBackgroundActive: !isHot,
                    liveThought: thought.isEmpty ? (isHot ? "Active session running…" : "Recently active") : thought,
                    liveAction: action,
                    detailThinking: thought.isEmpty ? "DeepSeek Harness session in \(cleanProj)" : thought,
                    recentActions: action.isEmpty ? [] : [action]
                )
            )
        }
        return tasks
    }

    nonisolated private static func decodeDshProjectName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            .replacingOccurrences(of: "~0020", with: " ")
        if let last = trimmed.split(separator: "-").last, !last.isEmpty {
            return String(last)
        }
        return trimmed.isEmpty ? "Workspace" : trimmed
    }

    nonisolated private static func scanRecentJSONLSessions(root: String, source: String, maxAgeSeconds: TimeInterval) -> [AgyTask] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root),
              let enumerator = fm.enumerator(
                  at: URL(fileURLWithPath: root),
                  includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                  options: [.skipsHiddenFiles]
              ) else { return [] }

        let now = Date()
        var recentFiles: [(Date, URL)] = []
        for case let url as URL in enumerator {
            guard url.pathExtension == "jsonl" else { continue }
            if let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let mtime = vals.contentModificationDate,
               now.timeIntervalSince(mtime) <= maxAgeSeconds {
                recentFiles.append((mtime, url))
            }
        }
        recentFiles.sort { $0.0 > $1.0 }

        var tasks: [AgyTask] = []
        for (mtime, url) in recentFiles.prefix(3) {
            let isHot = now.timeIntervalSince(mtime) <= 20
            let folder = url.deletingLastPathComponent().lastPathComponent
            let (thought, action) = readGenericJSONLTail(url: url)
            tasks.append(
                AgyTask(
                    id: "\(source)_\(url.path)",
                    source: source,
                    title: "\(source) Session",
                    project: folder,
                    isRunning: isHot,
                    isBackgroundActive: !isHot,
                    liveThought: thought,
                    liveAction: action,
                    detailThinking: thought,
                    recentActions: action.isEmpty ? [] : [action]
                )
            )
        }
        return tasks
    }

    nonisolated private static func readGenericJSONLTail(url: URL) -> (String, String) {
        guard let fh = FileHandle(forReadingAtPath: url.path) else { return ("", "") }
        defer { try? fh.close() }
        let sz = fh.seekToEndOfFile()
        fh.seek(toFileOffset: sz - min(sz, 16_384))
        guard let chunk = String(data: fh.readDataToEndOfFile(), encoding: .utf8) else { return ("", "") }

        for raw in chunk.components(separatedBy: "\n").reversed() {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("{"), let d = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            if let msg = obj["message"] as? [String: Any], let content = msg["content"] as? String {
                let c = cleanOneLine(content)
                if !c.isEmpty { return (c, "") }
            }
            if let content = obj["content"] as? String {
                let c = cleanOneLine(content)
                if !c.isEmpty { return (c, "") }
            }
            if let tool = obj["tool_name"] as? String ?? obj["name"] as? String, !tool.isEmpty {
                return ("", "Tool: \(tool)")
            }
        }
        return ("", "")
    }

    nonisolated private static func colText(_ stmt: OpaquePointer, _ idx: Int32) -> String {
        guard let cstr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cstr)
    }

    nonisolated private static func parseProjectName(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = arr.first,
              let url = URL(string: first) else {
            return "Workspace"
        }
        let name = url.lastPathComponent
        return name.isEmpty ? "Workspace" : name
    }
}
