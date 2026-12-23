import Foundation
import AppKit
import SwiftUI
import SQLite3
import CoreServices

struct PredictedFolder: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let name: String
    let parentLabel: String
    let subtitle: String       // quiet concise cue e.g. "刚刚更新 · 2m前" or "下载"
    let latestFileName: String
    let score: Double
    let modifiedDate: Date
    let isPinned: Bool

    static func == (lhs: PredictedFolder, rhs: PredictedFolder) -> Bool {
        lhs.url == rhs.url &&
        lhs.subtitle == rhs.subtitle &&
        lhs.isPinned == rhs.isPinned &&
        abs(lhs.score - rhs.score) < 0.05
    }
}

private struct FolderClickRecord {
    let path: String
    let ts: Double
    let appBundle: String
    let hourBucket: Int
    let prevPath: String
}

/// 6-Signal Context-Aware Predictive Folder Engine (100% local, <5ms ranking):
/// 1. Dual-Half-Life Decay Frecency (6h short + 7d medium + Spotlight useCount)
/// 2. Freshness Activity Burst (folders with newly landed / modified files float up)
/// 3. Silent Frontmost-App Affinity (WeChat/Browser -> Downloads/Desktop; IDE -> workspaces)
/// 4. Active AI Workspace Boost (currently active Antigravity project roots)
/// 5. Circadian Time-of-Day Prior (4-hour bucket habit affinity)
/// 6. Markov Co-Open Transition (opening Folder A predicts Folder B)
@MainActor
final class SmartFileManager: ObservableObject {
    @Published var folders: [PredictedFolder] = []
    @Published var isStagePinned: Bool = false
    @Published var isScanning: Bool = false

    private let dbPath: String
    private let scanQueue = DispatchQueue(label: "com.notchisland.smartfolders.scan", qos: .utility)
    private var scanTimer: Timer?
    private var appObserver: NSObjectProtocol?
    private var frontAppBundle: String = ""
    private var lastOpenedPath: String = ""
    private var lastOpenedTime: Double = 0
    private var activeWorkspacesProvider: (() -> [String])?
    private var iconCache: [String: NSImage] = [:]

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = support.appendingPathComponent("NotchIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.dbPath = dir.appendingPathComponent("smart_folders.sqlite3").path

        if let front = NSWorkspace.shared.frontmostApplication {
            frontAppBundle = front.bundleIdentifier ?? ""
        }

        ensureSchema()

        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let bundle = app.bundleIdentifier ?? ""
            if bundle == Bundle.main.bundleIdentifier { return }
            Task { @MainActor in
                guard let self else { return }
                if self.frontAppBundle != bundle {
                    self.frontAppBundle = bundle
                    self.refreshPredictions()
                }
            }
        }

        refreshPredictions()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPredictions()
            }
        }
    }

    func setActiveWorkspacesProvider(_ provider: @escaping () -> [String]) {
        self.activeWorkspacesProvider = provider
    }

    func cleanup() {
        scanTimer?.invalidate()
        if let obs = appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
            appObserver = nil
        }
    }

    func folderIcon(for url: URL) -> NSImage {
        if let cached = iconCache[url.path] {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)
        iconCache[url.path] = icon
        return icon
    }

    // MARK: - Actions & Online Learning

    func openFolder(_ folder: PredictedFolder) {
        recordInteraction(path: folder.url.path)
        NSWorkspace.shared.open(folder.url)
    }

    func openInTerminal(_ folder: PredictedFolder) {
        recordInteraction(path: folder.url.path)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = ["-a", "Terminal", folder.url.path]
        try? proc.run()
    }

    func copyPath(_ folder: PredictedFolder, state: IslandState?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(folder.url.path, forType: .string)
        state?.showToast("已复制路径")
    }

    func togglePin(_ folder: PredictedFolder) {
        let newPin = !folder.isPinned
        let p = folder.url.path
        let dbp = dbPath
        scanQueue.async { [weak self] in
            Self.upsertPref(dbPath: dbp, path: p, pinned: newPin ? 1 : 0, muted: 0)
            Task { @MainActor in self?.refreshPredictions() }
        }
    }

    func muteFolder(_ folder: PredictedFolder) {
        let p = folder.url.path
        let dbp = dbPath
        folders.removeAll { $0.url.path == p }
        scanQueue.async { [weak self] in
            Self.upsertPref(dbPath: dbp, path: p, pinned: 0, muted: 1)
            Task { @MainActor in self?.refreshPredictions() }
        }
    }

    func recordInteraction(path: String) {
        let now = Date().timeIntervalSince1970
        let hour = Calendar.current.component(.hour, from: Date()) / 4
        let prev = (now - lastOpenedTime <= 20 * 60 && lastOpenedPath != path) ? lastOpenedPath : ""
        let bundle = frontAppBundle
        lastOpenedPath = path
        lastOpenedTime = now

        let dbp = dbPath
        scanQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(dbp, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 800)
            let sql = "INSERT INTO clicks (path, ts, app_bundle, hour_bucket, prev_path) VALUES (?, ?, ?, ?, ?)"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                let tr = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(s, 1, path, -1, tr)
                sqlite3_bind_double(s, 2, now)
                sqlite3_bind_text(s, 3, bundle, -1, tr)
                sqlite3_bind_int(s, 4, Int32(hour))
                sqlite3_bind_text(s, 5, prev, -1, tr)
                sqlite3_step(s)
            }
            Task { @MainActor in self?.refreshPredictions() }
        }
    }

    // MARK: - Predictive Folder Ranking Core

    func refreshPredictions() {
        let bundle = frontAppBundle
        let prevPath = (Date().timeIntervalSince1970 - lastOpenedTime <= 20 * 60) ? lastOpenedPath : ""
        let workspaces = activeWorkspacesProvider?() ?? []
        let dbp = dbPath
        isScanning = true

        scanQueue.async { [weak self] in
            let ranked = Self.computeRankings(
                dbPath: dbp,
                frontBundle: bundle,
                prevOpenedPath: prevPath,
                activeWorkspaces: workspaces
            )
            DispatchQueue.main.async {
                guard let self else { return }
                self.isScanning = false
                if ranked != self.folders {
                    self.folders = ranked
                }
            }
        }
    }

    private nonisolated static func computeRankings(
        dbPath: String,
        frontBundle: String,
        prevOpenedPath: String,
        activeWorkspaces: [String]
    ) -> [PredictedFolder] {
        let now = Date().timeIntervalSince1970
        let nowHourBucket = Calendar.current.component(.hour, from: Date()) / 4
        let (clicks, pinnedSet, mutedSet) = loadLearningData(dbPath: dbPath)
        let wsSet = Set(activeWorkspaces.map { URL(fileURLWithPath: $0).standardizedFileURL.path })

        struct FolderCand {
            let url: URL
            let name: String
            let parentLabel: String
            let latestMtime: Double
            let latestFile: String
            let isSpecialHome: Bool  // Downloads / Desktop / Documents
            let isAgentWs: Bool
        }

        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let skipDirs: Set<String> = [
            ".git", "node_modules", ".venv", "venv", "__pycache__", ".next", "dist", "build",
            "DerivedData", ".build", "Pods", ".cache", "site-packages", "Sources", "assets",
            "Private", "Contents", "MacOS", "Resources", "logs", "tmp", "cache", "live", "site"
        ]
        let dirKeys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .contentModificationDateKey]

        var candidateURLs: [String: (URL, String, Bool)] = [:]

        // 1. Core user folders (Downloads, Desktop, Documents)
        let coreFolders: [(URL, String)] = [
            (home.appendingPathComponent("Downloads"), "下载"),
            (home.appendingPathComponent("Desktop"), "桌面"),
            (home.appendingPathComponent("Documents"), "文稿")
        ]
        for (u, displayName) in coreFolders where fm.fileExists(atPath: u.path) {
            let std = u.standardizedFileURL.path
            if !mutedSet.contains(std) {
                candidateURLs[std] = (u.standardizedFileURL, displayName, true)
            }
        }

        // 2. Active AI workspaces
        for ws in activeWorkspaces {
            let u = URL(fileURLWithPath: ws).standardizedFileURL
            if fm.fileExists(atPath: u.path), !mutedSet.contains(u.path) {
                candidateURLs[u.path] = (u, u.lastPathComponent, false)
            }
        }

        // 3. Depth 1–2 subfolders inside Documents / Desktop / Downloads
        for (rootURL, _) in coreFolders {
            guard let level1 = try? fm.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: Array(dirKeys), options: [.skipsHiddenFiles]) else { continue }
            for sub1 in level1 {
                guard let rv1 = try? sub1.resourceValues(forKeys: dirKeys),
                      rv1.isDirectory == true, rv1.isPackage != true else { continue }
                let n1 = sub1.lastPathComponent
                if skipDirs.contains(n1) { continue }
                let p1 = sub1.standardizedFileURL.path
                if !mutedSet.contains(p1) {
                    candidateURLs[p1] = (sub1.standardizedFileURL, n1, false)
                }
                // Level 2 inside Documents (where project folders live!)
                if rootURL.lastPathComponent == "Documents" {
                    if let level2 = try? fm.contentsOfDirectory(at: sub1, includingPropertiesForKeys: Array(dirKeys), options: [.skipsHiddenFiles]) {
                        for sub2 in level2.prefix(40) {
                            guard let rv2 = try? sub2.resourceValues(forKeys: dirKeys),
                                  rv2.isDirectory == true, rv2.isPackage != true else { continue }
                            let n2 = sub2.lastPathComponent
                            if skipDirs.contains(n2) { continue }
                            let p2 = sub2.standardizedFileURL.path
                            if !mutedSet.contains(p2) {
                                candidateURLs[p2] = (sub2.standardizedFileURL, n2, false)
                            }
                        }
                    }
                }
            }
        }

        // 4. Pinned or previously clicked folders
        for p in pinnedSet.union(clicks.map { $0.path }) {
            if mutedSet.contains(p) || candidateURLs[p] != nil { continue }
            let u = URL(fileURLWithPath: p).standardizedFileURL
            if let rv = try? u.resourceValues(forKeys: dirKeys), rv.isDirectory == true {
                candidateURLs[p] = (u, u.lastPathComponent, false)
            }
        }

        // Gather fresh activity (most recent child modification time) for each folder
        var cands: [FolderCand] = []
        cands.reserveCapacity(candidateURLs.count)

        for (stdPath, (url, displayName, isSpecial)) in candidateURLs {
            let folderMtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
            var freshest = folderMtime
            var latestFile = ""

            if let kids = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey, .addedToDirectoryDateKey, .isRegularFileKey], options: [.skipsHiddenFiles]) {
                for k in kids.prefix(60) {
                    if let rv = try? k.resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey, .isRegularFileKey]) {
                        let t = max(rv.contentModificationDate?.timeIntervalSince1970 ?? 0, rv.addedToDirectoryDate?.timeIntervalSince1970 ?? 0)
                        if t > freshest {
                            freshest = t
                            if rv.isRegularFile == true {
                                latestFile = k.lastPathComponent
                            }
                        }
                    }
                }
            }

            let parentName: String = {
                if isSpecial { return "常用目录" }
                let par = url.deletingLastPathComponent().lastPathComponent
                if par == "Documents" { return "文稿" }
                if par == "Desktop" { return "桌面" }
                if par == "Downloads" { return "下载" }
                return par
            }()

            cands.append(FolderCand(
                url: url,
                name: displayName,
                parentLabel: parentName,
                latestMtime: freshest,
                latestFile: latestFile,
                isSpecialHome: isSpecial,
                isAgentWs: wsSet.contains(stdPath)
            ))
        }

        var clicksByPath: [String: [FolderClickRecord]] = [:]
        for c in clicks {
            clicksByPath[c.path, default: []].append(c)
        }

        let appKind = classifyApp(frontBundle)
        var scored: [PredictedFolder] = []
        scored.reserveCapacity(cands.count)

        for cand in cands {
            let p = cand.url.path
            let isPinned = pinnedSet.contains(p)
            let history = clicksByPath[p] ?? []

            // 1. Dual-Half-Life Frecency (6h short + 7d medium + Spotlight MDItemUseCount)
            var shortFreq = 0.0
            var medFreq = 0.0
            var appLearned = 0.0
            var hourHits = 0.0
            var coOpenHits = 0.0

            for rec in history {
                let age = max(0, now - rec.ts)
                shortFreq += exp(-age / (6.0 * 3600.0))
                medFreq += exp(-age / (7.0 * 86400.0))
                if !frontBundle.isEmpty && rec.appBundle == frontBundle {
                    appLearned += exp(-age / (14.0 * 86400.0))
                }
                let hDiff = min(abs(rec.hourBucket - nowHourBucket), 6 - abs(rec.hourBucket - nowHourBucket))
                if hDiff == 0 { hourHits += 1.0 }
                else if hDiff == 1 { hourHits += 0.35 }
                if !prevOpenedPath.isEmpty && rec.prevPath == prevOpenedPath {
                    coOpenHits += exp(-age / (30.0 * 86400.0))
                }
            }

            var mdBoost = 0.0
            if let md = MDItemCreateWithURL(kCFAllocatorDefault, cand.url as CFURL) {
                let useCount = (MDItemCopyAttribute(md, "kMDItemUseCount" as CFString) as? NSNumber)?.doubleValue ?? 0
                let lastUsed = (MDItemCopyAttribute(md, kMDItemLastUsedDate) as? Date)?.timeIntervalSince1970 ?? 0
                if useCount > 0 {
                    let usedAge = lastUsed > 0 ? max(0, now - lastUsed) : 14 * 86400
                    mdBoost = log1p(useCount) * exp(-usedAge / (10.0 * 86400.0)) * 0.9
                }
            }
            let s1 = log1p(shortFreq * 2.2 + medFreq * 0.9) * 1.9 + mdBoost

            // 2. Freshness Burst
            let age = max(0, now - cand.latestMtime)
            let s2 = (cand.isSpecialHome ? 2.4 : 2.8) * exp(-age / 2400.0) + 1.2 * exp(-age / (24.0 * 3600.0))

            // 3. Silent App Context Affinity
            let s3Semantic: Double = {
                switch appKind {
                case .comm:
                    return (cand.name == "下载" || cand.name == "桌面") ? 1.6 : 0.0
                case .dev:
                    return cand.isAgentWs ? 1.3 : 0.0
                case .other:
                    return cand.isSpecialHome ? 0.5 : 0.0
                }
            }()
            let s3 = s3Semantic + min(2.4, log1p(appLearned) * 1.5)

            // 4. Active AI Workspace Hot Boost
            let s4 = cand.isAgentWs ? (1.8 + 1.4 * exp(-age / 3600.0)) : 0.0

            // 5. Circadian Time Prior
            let s5 = min(0.9, log1p(hourHits) * 0.45)

            // 6. Markov Co-Open Transition
            let s6 = min(3.0, log1p(coOpenHits) * 2.2)

            let total = (isPinned ? 100.0 : 0.0) + s1 + s2 + s3 + s4 + s5 + s6

            let subtitle: String = {
                if isPinned { return "已置顶" }
                if age < 3600 { return "\(cand.parentLabel) · \(Self.ageShort(age))" }
                if cand.isAgentWs { return "活跃项目" }
                return "\(cand.parentLabel) · \(Self.ageShort(age))"
            }()

            scored.append(PredictedFolder(
                url: cand.url,
                name: cand.name,
                parentLabel: cand.parentLabel,
                subtitle: subtitle,
                latestFileName: cand.latestFile,
                score: total,
                modifiedDate: Date(timeIntervalSince1970: cand.latestMtime),
                isPinned: isPinned
            ))
        }

        scored.sort { a, b in
            if abs(a.score - b.score) > 0.001 { return a.score > b.score }
            return a.modifiedDate > b.modifiedDate
        }
        return Array(scored.prefix(16))
    }

    private nonisolated static func ageShort(_ sec: Double) -> String {
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(Int(sec / 60))m前" }
        if sec < 86400 { return "\(Int(sec / 3600))h前" }
        return "\(Int(sec / 86400))d前"
    }

    private enum AppKind { case comm, dev, other }

    private nonisolated static func classifyApp(_ bundle: String) -> AppKind {
        let b = bundle.lowercased()
        if ["wechat", "xinwechat", "tencent.qq", "mail", "safari", "chrome", "arc", "edge", "slack", "lark", "feishu"].contains(where: { b.contains($0) }) {
            return .comm
        }
        if ["antigravity", "cursor", "vscode", "xcode", "terminal", "iterm", "warp", "ghostty", "zed"].contains(where: { b.contains($0) }) {
            return .dev
        }
        return .other
    }

    // MARK: - SQLite Learning Store

    private func ensureSchema() {
        let dbp = dbPath
        scanQueue.async {
            var db: OpaquePointer?
            guard sqlite3_open(dbp, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            let sql = """
            CREATE TABLE IF NOT EXISTS clicks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                path TEXT NOT NULL,
                ts REAL NOT NULL,
                app_bundle TEXT DEFAULT '',
                hour_bucket INTEGER DEFAULT 0,
                prev_path TEXT DEFAULT ''
            );
            CREATE TABLE IF NOT EXISTS prefs (
                path TEXT PRIMARY KEY,
                pinned INTEGER DEFAULT 0,
                muted INTEGER DEFAULT 0
            );
            """
            sqlite3_exec(handle, sql, nil, nil, nil)
        }
    }

    private nonisolated static func upsertPref(dbPath: String, path: String, pinned: Int, muted: Int) {
        var db: OpaquePointer?
        guard sqlite3_open(dbPath, &db) == SQLITE_OK, let handle = db else {
            if let db { sqlite3_close(db) }
            return
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 800)
        let sql = "INSERT INTO prefs (path, pinned, muted) VALUES (?, ?, ?) ON CONFLICT(path) DO UPDATE SET pinned=excluded.pinned, muted=excluded.muted"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
            defer { sqlite3_finalize(s) }
            let tr = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            sqlite3_bind_text(s, 1, path, -1, tr)
            sqlite3_bind_int(s, 2, Int32(pinned))
            sqlite3_bind_int(s, 3, Int32(muted))
            sqlite3_step(s)
        }
    }

    private nonisolated static func loadLearningData(dbPath: String) -> ([FolderClickRecord], Set<String>, Set<String>) {
        var clicks: [FolderClickRecord] = []
        var pinned = Set<String>()
        var muted = Set<String>()
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let handle = db else {
            if let db { sqlite3_close(db) }
            return (clicks, pinned, muted)
        }
        defer { sqlite3_close(handle) }
        sqlite3_busy_timeout(handle, 500)

        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT path, ts, app_bundle, hour_bucket, prev_path FROM clicks ORDER BY ts DESC LIMIT 500", -1, &stmt, nil) == SQLITE_OK, let s = stmt {
            defer { sqlite3_finalize(s) }
            while sqlite3_step(s) == SQLITE_ROW {
                let p = sqlite3_column_text(s, 0).map { String(cString: $0) } ?? ""
                let ts = sqlite3_column_double(s, 1)
                let ab = sqlite3_column_text(s, 2).map { String(cString: $0) } ?? ""
                let hb = Int(sqlite3_column_int(s, 3))
                let prev = sqlite3_column_text(s, 4).map { String(cString: $0) } ?? ""
                clicks.append(FolderClickRecord(path: p, ts: ts, appBundle: ab, hourBucket: hb, prevPath: prev))
            }
        }

        var stmt2: OpaquePointer?
        if sqlite3_prepare_v2(handle, "SELECT path, pinned, muted FROM prefs", -1, &stmt2, nil) == SQLITE_OK, let s2 = stmt2 {
            defer { sqlite3_finalize(s2) }
            while sqlite3_step(s2) == SQLITE_ROW {
                let p = sqlite3_column_text(s2, 0).map { String(cString: $0) } ?? ""
                if sqlite3_column_int(s2, 1) != 0 { pinned.insert(p) }
                if sqlite3_column_int(s2, 2) != 0 { muted.insert(p) }
            }
        }
        return (clicks, pinned, muted)
    }
}
