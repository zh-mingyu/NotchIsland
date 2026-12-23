import Foundation
import AppKit
import SwiftUI
import WebKit

struct WorkroomFloor: Identifiable, Equatable {
    let id: String
    let name: String
    let workspace: String
    let title: String
    let subtitle: String
    let badge: String
    let hasCustom: Bool
    let scenePath: String
    let cachedScenePath: String
    let leaderState: String
    let leaderText: String
    let claudeState: String
    let squadCount: Int
    let activeSquads: Int
    let onCount: Int
    let recentActivity: String
    let recentAge: String
}

@MainActor
final class WorkroomManager: ObservableObject {
    @Published var floors: [WorkroomFloor] = []
    @Published var rawStatusJSON: String = ""
    @Published var lastUpdated: String = ""
    @Published var forceRefreshNonce: Int = 0

    var customFloors: [WorkroomFloor] {
        floors.filter { $0.hasCustom }
    }

    private let statusPath = "\(NSHomeDirectory())/Documents/自研小工具/office-deskpet/live/site/status.json"
    private let studioIndexPath = "\(NSHomeDirectory())/Documents/自研小工具/office-deskpet/live/site/index.html"
    private let ioQueue = DispatchQueue(label: "com.notchisland.workroom.io", qos: .utility)

    private var readTimer: Timer?
    private var lastFileModDate: Date?
    private var stableOrder: [String] = []
    private var lastOrderRefresh: Date = .distantPast
    private let orderRefreshInterval: TimeInterval = 60.0

    init() {
        loadStatusFromDisk(force: true)
        readTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.loadStatusFromDisk(force: false)
            }
        }
    }

    func triggerCollect() {
        // Pure disk reload; background Antigravity hooks refresh status.json cleanly without child-process TCC stalls.
        loadStatusFromDisk(force: true)
    }

    func refreshAll(state: IslandState? = nil) {
        lastOrderRefresh = .distantPast
        lastFileModDate = nil
        loadStatusFromDisk(force: true)
        forceRefreshNonce &+= 1
        state?.showToast("已刷新全部房间")
    }

    func sceneModificationDate(for floorId: String?) -> Date? {
        guard let fid = floorId,
              let fl = floors.first(where: { $0.id == fid }),
              fl.hasCustom else { return nil }
        if !fl.cachedScenePath.isEmpty,
           let attrs = try? FileManager.default.attributesOfItem(atPath: fl.cachedScenePath),
           let m = attrs[.modificationDate] as? Date {
            return m
        }
        if !fl.scenePath.isEmpty,
           let attrs = try? FileManager.default.attributesOfItem(atPath: fl.scenePath),
           let m = attrs[.modificationDate] as? Date {
            return m
        }
        return nil
    }

    func loadSceneHTML(for floorId: String?) -> String {
        if let fid = floorId,
           let fl = floors.first(where: { $0.id == fid }),
           fl.hasCustom {
            if !fl.cachedScenePath.isEmpty,
               let html = try? String(contentsOfFile: fl.cachedScenePath, encoding: .utf8) {
                return html
            }
            if !fl.scenePath.isEmpty,
               let html = try? String(contentsOfFile: fl.scenePath, encoding: .utf8) {
                return html
            }
        }
        return "<!doctype html><html><body style='margin:0;height:100vh;display:grid;place-items:center;background:transparent;font-family:-apple-system,sans-serif;color:rgba(128,128,128,0.9);font-size:13px;'>房间场景加载中…</body></html>"
    }

    func loadStatusFromDisk(force: Bool) {
        let path = statusPath
        let prevDate = lastFileModDate
        ioQueue.async { [weak self] in
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let mdate = attrs[.modificationDate] as? Date else { return }
            if !force, let prev = prevDate, prev == mdate { return }

            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  let rawStr = String(data: data, encoding: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rawFloors = obj["floors"] as? [[String: Any]] else { return }

            var parsed: [WorkroomFloor] = []
            for f in rawFloors {
                let id = f["id"] as? String ?? ""
                let name = f["name"] as? String ?? id
                let ws = f["workspace"] as? String ?? ""
                let room = f["room"] as? [String: Any] ?? [:]
                let leader = f["leader"] as? [String: Any] ?? [:]
                let reviewer = f["reviewer"] as? [String: Any]
                let counts = f["counts"] as? [String: Any] ?? [:]
                let pulse = f["pulse"] as? [String: Any]

                var recentAct = ""
                var recentAge = ""
                if let files = pulse?["recent_files"] as? [[String: Any]], let first = files.first {
                    let path = first["path"] as? String ?? ""
                    let fname = (path as NSString).lastPathComponent
                    if !fname.isEmpty {
                        recentAct = "最近改动 · \(fname)"
                    }
                    if let ageSec = first["age_sec"] as? Int {
                        if ageSec < 60 { recentAge = "刚刚" }
                        else if ageSec < 3600 { recentAge = "\(ageSec / 60)m前" }
                        else if ageSec < 86400 { recentAge = "\(ageSec / 3600)h前" }
                        else { recentAge = "\(ageSec / 86400)d前" }
                    }
                }
                if recentAct.isEmpty, let commits = pulse?["git_commits"] as? [[String: Any]], let c0 = commits.first {
                    let msg = c0["msg"] as? String ?? ""
                    if !msg.isEmpty { recentAct = msg }
                }

                parsed.append(WorkroomFloor(
                    id: id,
                    name: name,
                    workspace: ws,
                    title: room["title"] as? String ?? name,
                    subtitle: room["subtitle"] as? String ?? "",
                    badge: room["badge"] as? String ?? "自建房间",
                    hasCustom: (room["hasCustom"] as? Bool) ?? false,
                    scenePath: room["scenePath"] as? String ?? "",
                    cachedScenePath: room["cachedScenePath"] as? String ?? "",
                    leaderState: leader["state"] as? String ?? "away",
                    leaderText: leader["text"] as? String ?? "",
                    claudeState: reviewer?["state"] as? String ?? "away",
                    squadCount: f["squad_count"] as? Int ?? 0,
                    activeSquads: f["active_squads"] as? Int ?? 0,
                    onCount: counts["on"] as? Int ?? 0,
                    recentActivity: recentAct,
                    recentAge: recentAge
                ))
            }
            let updatedAt = obj["generated_at"] as? String ?? ""

            DispatchQueue.main.async {
                guard let self else { return }
                self.lastFileModDate = mdate
                let now = Date()
                if self.stableOrder.isEmpty || now.timeIntervalSince(self.lastOrderRefresh) >= self.orderRefreshInterval {
                    self.stableOrder = parsed.map { $0.id }
                    self.lastOrderRefresh = now
                } else {
                    // Keep existing card order rock-steady for 60s; append newly discovered rooms at the end
                    let existing = Set(self.stableOrder)
                    for fl in parsed where !existing.contains(fl.id) {
                        self.stableOrder.append(fl.id)
                    }
                }
                let rank = Dictionary(uniqueKeysWithValues: self.stableOrder.enumerated().map { ($1, $0) })
                let ordered = parsed.sorted { (rank[$0.id] ?? Int.max) < (rank[$1.id] ?? Int.max) }
                if ordered != self.floors {
                    self.floors = ordered
                }
                if rawStr != self.rawStatusJSON {
                    self.rawStatusJSON = rawStr
                }
                self.lastUpdated = updatedAt
            }
        }
    }

    func cleanup() {
        readTimer?.invalidate()
    }

    static let roomBuilderPrompt: String = #"""
请为当前工作区自由搭建一个专属的「工作场景房间」，它会直接展示在我的 macOS 灵动岛（NotchIsland）放大舞台里。

### 一、完全自由发挥（不限风格与形式）
- **风格、布局、表现形式完全由你决定**：你可以根据当前工作区的真实任务与氛围自由创作——
  - 可以是多人小工位 / 办公室场景（小人坐在工位干活、摸鱼、开会、走动，或者 Gemini Leader 带着 N 个 Gemini+Claude 小组协作）；
  - 也可以是实验室、论文作战室、赛马围场、终端监控台、动态 Canvas / SVG 互动插画、数据看板，或任何你觉得最酷、最贴合本项目的空间。
- **唯一视觉小建议**：页面会嵌在约 `796×412`（圆角 `18px`）的灵动岛液态玻璃卡片内，建议根背景透明（`background: transparent`）并兼顾浅色/深色系统观感，或者自带完整精致的独立画布背景；整体干净耐看、能一眼看出当前项目在干什么即可。

### 二、只需满足以下极简接入协议
在当前工作区根目录下创建 `.deskpet/` 文件夹，写入两个文件（无需修改外部任何项目）：

1. **`.deskpet/scene.json`**（灵动岛列表名片）：
```json
{
  "title": "本工作区的房间名称",
  "subtitle": "一句话介绍这个房间",
  "badge": "2~5字标签（如 论文作战室 / 工位室 / 实验室）"
}
```

2. **`.deskpet/scene.html`**（单文件自包含 HTML，不依赖外部 CDN）：
   - 通过下面接口接收灵动岛实时推送的本工作区状态（包含不设人数上限的 `squads`）：
```js
window.addEventListener('message', (ev) => {
  if (ev.data && ev.data.type === 'deskpet:floor') renderScene(ev.data.floor);
});
window.__DESKPET_RECEIVE__ = (floor) => renderScene(floor);
try { window.parent.postMessage({ type: 'deskpet:ready' }, '*'); } catch {}
```
   - `floor` 字段参考：
     - `floor.leader`：`{ name, model, state ('work'|'done'|'idle'|'err'|'away'), text, detail }`
     - `floor.reviewer`：配对的 Claude 搭档（可能为 `null`）
     - `floor.squads`：全部子代理小组数组（长度 `N` 无上限），每项 `{ id, name, role, state, gemini, claude }`
     - `floor.meeting`：`{ active, topic, detail }`
     - `floor.counts`：`{ on, away }`
     - `floor.pulse`（**自动采集，无需你维护**）：`{ recent_files: [{path, mtime, age_sec}], git_branch, git_dirty, git_commits: [{hash, ago, msg}] }`
     - `floor.custom`（**自动保活扩展**）：如果你还想展示本项目的业务指标（如训练进度、实验榜单、论文进展），只需在 `.deskpet/` 里放一个纯只读、耗时 `<0.2s`、向 stdout 打印 JSON 的 **`probe.py`**（或由脚本写入 `.deskpet/telemetry.json`），系统每 15 秒自动静默运行并把结果塞进 `floor.custom` 推给页面——哪怕你忙到顾不上管房间，画面也能自己实时活起来！
   - 刷新状态时尽量原地更新节点（如果有滚动区，保留滚动条位置即可）。

### 三、完成后同步到灵动岛
1. 用 `node --check` 检查内嵌 JS 无语法错误。
2. 运行 `/usr/bin/python3 "$HOME/Documents/自研小工具/office-deskpet/live/update.py"` 刷新索引与缓存，之后本房间会自动出现在灵动岛 `Rooms` 中。
"""#

    static func copyRoomBuilderPrompt(state: IslandState? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(roomBuilderPrompt, forType: .string)
        state?.showToast("Prompt Copied")
    }
}

/// Pure in-memory `loadHTMLString` WebView — completely avoids `loadFileURL` sandbox-extension kernel stalls!
struct WorkroomWebView: NSViewRepresentable {
    @ObservedObject var manager: WorkroomManager
    var floorId: String?

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WorkroomWebView
        var loadedKey: String = ""
        var lastPushedJSON: String = ""
        var isLoaded: Bool = false

        init(_ parent: WorkroomWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            pushState(to: webView, force: true)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoaded = false
        }

        func currentKey() -> String {
            let sp = parent.manager.floors.first(where: { $0.id == parent.floorId })?.scenePath ?? ""
            return "\(parent.floorId ?? "")|\(sp)"
        }

        func pushState(to webView: WKWebView, force: Bool = false) {
            guard isLoaded else { return }
            let json = parent.manager.rawStatusJSON
            guard !json.isEmpty else { return }
            if !force && json == lastPushedJSON { return }
            lastPushedJSON = json

            let jsonB64 = Data(json.utf8).base64EncodedString()
            let fidB64 = Data((parent.floorId ?? "").utf8).base64EncodedString()
            let js = """
            try {
              const dec = b => new TextDecoder().decode(Uint8Array.from(atob(b), c => c.charCodeAt(0)));
              const data = JSON.parse(dec('\(jsonB64)'));
              const fid = dec('\(fidB64)');
              const fl = (data.floors || []).find(f => f.id === fid) || (data.floors || [])[0] || null;
              if (typeof window.__DESKPET_RECEIVE__ === 'function' && fl) {
                window.__DESKPET_RECEIVE__(fl, data);
              } else if (typeof window.__DESKPET_APPLY__ === 'function') {
                window.__DESKPET_APPLY__(data, null);
              }
            } catch(e) {}
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")

        context.coordinator.loadedKey = context.coordinator.currentKey()
        let html = manager.loadSceneHTML(for: floorId)
        web.loadHTMLString(html, baseURL: nil)
        return web
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        let desiredKey = context.coordinator.currentKey()
        if desiredKey != context.coordinator.loadedKey {
            context.coordinator.isLoaded = false
            context.coordinator.loadedKey = desiredKey
            let html = manager.loadSceneHTML(for: floorId)
            webView.loadHTMLString(html, baseURL: nil)
        } else {
            context.coordinator.pushState(to: webView, force: false)
        }
    }
}
