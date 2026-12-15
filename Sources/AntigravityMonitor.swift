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
        return isRunning ? "正在处理任务…" : (isBackgroundActive ? "后台任务运行中…" : "等待新指令")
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
        Task.detached(priority: .utility) {
            guard let fetched = Self.fetchFromSQLite() else { return }
            await MainActor.run { [weak self] in
                if let self, self.tasks != fetched {
                    self.tasks = fetched
                }
            }
        }
    }

    func focusAntigravityApp() {
        if let app = NSWorkspace.shared.runningApplications.first(where: {
            ($0.localizedName ?? "").lowercased().contains("antigravity")
        }) {
            app.activate(options: [.activateAllWindows])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Antigravity.app"))
        }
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
        let firstAction = recentActions.first.map { "执行：\($0)" } ?? ""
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

    nonisolated private static func colText(_ stmt: OpaquePointer, _ idx: Int32) -> String {
        guard let cstr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cstr)
    }

    nonisolated private static func parseProjectName(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = arr.first,
              let url = URL(string: first) else {
            return "工作区"
        }
        let name = url.lastPathComponent
        return name.isEmpty ? "工作区" : name
    }
}
