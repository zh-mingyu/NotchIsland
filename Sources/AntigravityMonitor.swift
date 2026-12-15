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
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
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
        all.append(contentsOf: scanClaudeSessions(root: home.appendingPathComponent(".claude/projects"), maxAgeSeconds: 18))
        if desktopRunning {
            let desktopRoots = [
                home.appendingPathComponent("Library/Application Support/Claude/local-agent-mode-sessions"),
                home.appendingPathComponent("Library/Application Support/Claude-3p/local-agent-mode-sessions")
            ]
            for root in desktopRoots {
                all.append(contentsOf: scanClaudeSessions(root: root, maxAgeSeconds: 18))
            }
        }
        return Array(all.prefix(3))
    }

    nonisolated private static func scanClaudeSessions(root: String, maxAgeSeconds: TimeInterval) -> [AgyTask] {
        let recent = findRecentFiles(root: root, suffixes: [".jsonl"], maxAgeSeconds: maxAgeSeconds)
        let now = Date()
        var tasks: [AgyTask] = []
        for (mtime, url) in recent.prefix(3) {
            let parsed = parseClaudeTail(url: url)
            if parsed.isCompleted && now.timeIntervalSince(mtime) > 3 { continue }
            let isHot = !parsed.isCompleted && now.timeIntervalSince(mtime) <= 8
            let folder = url.deletingLastPathComponent().lastPathComponent
            tasks.append(
                AgyTask(
                    id: "Claude_\(url.path)",
                    source: "Claude",
                    title: parsed.title.isEmpty ? "Claude Session" : parsed.title,
                    project: folder,
                    isRunning: isHot,
                    isBackgroundActive: !isHot,
                    liveThought: parsed.shortThought,
                    liveAction: parsed.firstAction,
                    detailThinking: parsed.detailThinking,
                    recentActions: parsed.recentActions
                )
            )
        }
        return tasks
    }

    /// Lightweight read-only scanner for Codex CLI / App local sessions (~/.codex/sessions)
    nonisolated private static func fetchCodexTasks(desktopRunning: Bool) -> [AgyTask] {
        let root = (NSHomeDirectory() as NSString).appendingPathComponent(".codex/sessions")
        let recent = findRecentFiles(root: root, suffixes: [".jsonl"], maxAgeSeconds: desktopRunning ? 25 : 15)
        let now = Date()
        var tasks: [AgyTask] = []
        for (mtime, url) in recent.prefix(3) {
            let parsed = parseCodexTail(url: url)
            if parsed.isCompleted { continue }
            let isHot = now.timeIntervalSince(mtime) <= 8
            let folder = url.deletingLastPathComponent().lastPathComponent
            tasks.append(
                AgyTask(
                    id: "Codex_\(url.path)",
                    source: "Codex",
                    title: "Codex Session",
                    project: folder,
                    isRunning: isHot,
                    isBackgroundActive: !isHot,
                    liveThought: parsed.shortThought,
                    liveAction: parsed.firstAction,
                    detailThinking: parsed.detailThinking,
                    recentActions: parsed.recentActions
                )
            )
        }
        return tasks
    }

    /// Lightweight read-only scanner for DeepSeek Harness (DSH) local sessions (~/.dsh/sessions)
    nonisolated private static func fetchDshTasks() -> [AgyTask] {
        let root = (NSHomeDirectory() as NSString).appendingPathComponent(".dsh/sessions")
        let recent = findRecentFiles(root: root, suffixes: [".jsonl", ".jsonl.zstd"], maxAgeSeconds: 20)
        let now = Date()
        var tasks: [AgyTask] = []
        for (mtime, url) in recent.prefix(3) {
            let parsed = parseDshTail(url: url)
            if parsed.isCompleted { continue }
            let isHot = now.timeIntervalSince(mtime) <= 6
            let sessionDir = url.deletingLastPathComponent()
            let cleanProj = decodeDshProjectName(sessionDir.deletingLastPathComponent().lastPathComponent)
            tasks.append(
                AgyTask(
                    id: "DSH_\(sessionDir.lastPathComponent)",
                    source: "DSH",
                    title: parsed.title.isEmpty ? "DeepSeek Harness" : parsed.title,
                    project: cleanProj,
                    isRunning: isHot,
                    isBackgroundActive: !isHot,
                    liveThought: parsed.shortThought.isEmpty ? "Working…" : parsed.shortThought,
                    liveAction: parsed.firstAction,
                    detailThinking: parsed.detailThinking.isEmpty ? "DeepSeek Harness active in \(cleanProj)" : parsed.detailThinking,
                    recentActions: parsed.recentActions
                )
            )
        }
        return tasks
    }

    private struct ParsedTail {
        var isCompleted: Bool = false
        var title: String = ""
        var shortThought: String = ""
        var detailThinking: String = ""
        var recentActions: [String] = []
        var firstAction: String { recentActions.first.map { "Running: \($0)" } ?? "" }
    }

    nonisolated private static func findRecentFiles(root: String, suffixes: [String], maxAgeSeconds: TimeInterval) -> [(Date, URL)] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root),
              let enumerator = fm.enumerator(
                  at: URL(fileURLWithPath: root),
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else { return [] }
        let now = Date()
        var found: [(Date, URL)] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            guard suffixes.contains(where: { name.hasSuffix($0) }) else { continue }
            if let vals = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
               let mtime = vals.contentModificationDate,
               now.timeIntervalSince(mtime) <= maxAgeSeconds {
                found.append((mtime, url))
            }
        }
        found.sort { $0.0 > $1.0 }
        return found
    }

    nonisolated private static func readTailText(url: URL, maxBytes: UInt64 = 32_768) -> String? {
        guard let fh = FileHandle(forReadingAtPath: url.path) else { return nil }
        defer { try? fh.close() }
        let sz = fh.seekToEndOfFile()
        fh.seek(toFileOffset: sz - min(sz, maxBytes))
        return String(data: fh.readDataToEndOfFile(), encoding: .utf8)
    }

    nonisolated private static func parseClaudeTail(url: URL) -> ParsedTail {
        var res = ParsedTail()
        guard let chunk = readTailText(url: url, maxBytes: 48_000) else { return res }
        let lines = chunk.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("{") }
        guard !lines.isEmpty else { return res }

        // Check if last event signals turn completion
        if let lastData = lines.last?.data(using: .utf8),
           let lastObj = try? JSONSerialization.jsonObject(with: lastData) as? [String: Any] {
            let t = lastObj["type"] as? String ?? ""
            let sub = lastObj["subtype"] as? String ?? ""
            if t == "result" || sub == "turn_duration" {
                res.isCompleted = true
            }
        }

        for raw in lines.reversed() {
            guard let d = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let t = obj["type"] as? String ?? ""
            if t == "assistant", let msg = obj["message"] as? [String: Any], let blocks = msg["content"] as? [[String: Any]] {
                for b in blocks.reversed() {
                    let bt = b["type"] as? String ?? ""
                    if bt == "thinking", let th = b["thinking"] as? String, res.detailThinking.isEmpty {
                        let cleaned = cleanMultiLine(th, limit: 340)
                        if !cleaned.isEmpty {
                            res.detailThinking = cleaned
                            res.shortThought = cleanOneLine(th)
                        }
                    } else if bt == "tool_use", let name = b["name"] as? String, res.recentActions.count < 3 {
                        if !res.recentActions.contains(name) { res.recentActions.append(name) }
                    } else if bt == "text", let txt = b["text"] as? String, res.detailThinking.isEmpty {
                        let cleaned = cleanMultiLine(txt, limit: 340)
                        if !cleaned.isEmpty {
                            res.detailThinking = cleaned
                            res.shortThought = cleanOneLine(txt)
                        }
                    }
                }
            } else if t == "user", res.title.isEmpty, let msg = obj["message"] as? [String: Any] {
                if let s = msg["content"] as? String {
                    let c = cleanOneLine(s)
                    if !c.isEmpty { res.title = String(c.prefix(28)) }
                }
            }
            if !res.detailThinking.isEmpty && res.recentActions.count >= 3 && !res.title.isEmpty { break }
        }
        return res
    }

    nonisolated private static func parseCodexTail(url: URL) -> ParsedTail {
        var res = ParsedTail()
        guard let chunk = readTailText(url: url, maxBytes: 48_000) else { return res }
        let lines = chunk.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("{") }
        guard !lines.isEmpty else { return res }

        if let lastData = lines.last?.data(using: .utf8),
           let lastObj = try? JSONSerialization.jsonObject(with: lastData) as? [String: Any],
           let payload = lastObj["payload"] as? [String: Any],
           (payload["type"] as? String) == "task_complete" {
            res.isCompleted = true
            return res
        }

        for raw in lines.reversed() {
            guard let d = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let payload = obj["payload"] as? [String: Any] else { continue }
            let ptype = payload["type"] as? String ?? ""
            if ptype == "reasoning", res.detailThinking.isEmpty, let summary = payload["summary"] as? [[String: Any]] {
                let joined = summary.compactMap { $0["text"] as? String }.joined(separator: "\n")
                let cleaned = cleanMultiLine(joined, limit: 340)
                if !cleaned.isEmpty {
                    res.detailThinking = cleaned
                    res.shortThought = cleanOneLine(joined)
                }
            } else if (ptype == "function_call" || ptype == "custom_tool_call"),
                      let name = payload["name"] as? String, res.recentActions.count < 3 {
                if !res.recentActions.contains(name) { res.recentActions.append(name) }
            } else if ptype == "message", (payload["role"] as? String) == "assistant",
                      res.detailThinking.isEmpty, let content = payload["content"] as? [[String: Any]] {
                let joined = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                let cleaned = cleanMultiLine(joined, limit: 340)
                if !cleaned.isEmpty {
                    res.detailThinking = cleaned
                    res.shortThought = cleanOneLine(joined)
                }
            }
            if !res.detailThinking.isEmpty && res.recentActions.count >= 3 { break }
        }
        return res
    }

    nonisolated private static func parseDshTail(url: URL) -> ParsedTail {
        var res = ParsedTail()
        let fullText: String?
        if url.lastPathComponent.hasSuffix(".zstd") {
            let zstdPath = FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/zstd")
                ? "/opt/homebrew/bin/zstd"
                : "/usr/local/bin/zstd"
            guard FileManager.default.isExecutableFile(atPath: zstdPath) else { return res }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: zstdPath)
            proc.arguments = ["-dc", url.path]
            let pipe = Pipe()
            proc.standardOutput = pipe
            proc.standardError = Pipe()
            do {
                try proc.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                fullText = String(data: data, encoding: .utf8)
            } catch {
                fullText = nil
            }
        } else {
            fullText = try? String(contentsOf: url, encoding: .utf8)
        }

        guard let allText = fullText else { return res }
        let allLines = allText.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("{") }
        guard !allLines.isEmpty else { return res }

        // Exact DSH completion check: last event is turn/end
        if let lastData = allLines.last?.data(using: .utf8),
           let lastObj = try? JSONSerialization.jsonObject(with: lastData) as? [String: Any],
           (lastObj["type"] as? String) == "turn/end" {
            res.isCompleted = true
            return res
        }

        // Extract latest real window title from `session/title` events
        for raw in allLines.reversed() {
            if raw.contains("\"session/title\""),
               let d = raw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               (obj["type"] as? String) == "session/title",
               let dataObj = obj["data"] as? [String: Any],
               let title = dataObj["title"] as? String, !title.isEmpty {
                res.title = title
                break
            }
        }

        for raw in allLines.suffix(60).reversed() {
            guard let d = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let evType = obj["type"] as? String ?? ""
            if evType == "assistant/message",
               let dataObj = obj["data"] as? [String: Any],
               let msg = dataObj["message"] as? [String: Any],
               let blocks = msg["content"] as? [[String: Any]] {
                for b in blocks.reversed() {
                    let bt = b["type"] as? String ?? ""
                    if bt == "reasoning", let th = b["text"] as? String, !th.isEmpty, res.detailThinking.isEmpty {
                        res.detailThinking = cleanMultiLine(th, limit: 340)
                        res.shortThought = cleanOneLine(th)
                    } else if (bt == "tool_use" || bt == "tool-call" || bt == "tool_call"),
                              let name = b["name"] as? String, res.recentActions.count < 3 {
                        if !res.recentActions.contains(name) { res.recentActions.append(name) }
                    } else if bt == "text", let txt = b["text"] as? String, !txt.isEmpty, res.detailThinking.isEmpty {
                        res.detailThinking = cleanMultiLine(txt, limit: 340)
                        res.shortThought = cleanOneLine(txt)
                    }
                }
            }
            if !res.detailThinking.isEmpty && res.recentActions.count >= 3 { break }
        }
        return res
    }

    nonisolated private static func decodeDshProjectName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            .replacingOccurrences(of: "~0020", with: " ")
        if let last = trimmed.split(separator: "-").last, !last.isEmpty {
            return String(last)
        }
        return trimmed.isEmpty ? "Workspace" : trimmed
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
