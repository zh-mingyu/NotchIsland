import AppKit
import Foundation
import SwiftUI

struct SavedPrompt: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var content: String
    var tag: String = ""
    var isPinned: Bool = false
    var useCount: Int = 0
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var previewLine: String {
        let cleaned = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty }) ?? ""
        return cleaned
    }

    var charCount: Int {
        content.count
    }
}

@MainActor
final class PromptVaultManager: ObservableObject {
    @Published var prompts: [SavedPrompt] = []
    @Published var isVaultPinned: Bool = false
    @Published var selectedPromptId: UUID? = nil
    @Published var recentlyCopiedId: UUID? = nil

    static let quickTags: [String] = ["科研", "代码", "写作", "翻译", "Agent", "通用"]

    private let storeURL: URL
    private let ioQueue = DispatchQueue(label: "com.notchisland.prompts.io", qos: .userInitiated)
    private var copiedResetWork: DispatchWorkItem?

    init() {
        let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSup.appendingPathComponent("NotchIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.storeURL = dir.appendingPathComponent("prompts.json")
        loadFromDisk()
    }

    var sortedPrompts: [SavedPrompt] {
        prompts.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.updatedAt > b.updatedAt
        }
    }

    func filteredPrompts(query: String, tag: String?) -> [SavedPrompt] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return sortedPrompts.filter { p in
            if let t = tag, !t.isEmpty, p.tag != t {
                return false
            }
            if q.isEmpty { return true }
            return p.title.lowercased().contains(q)
                || p.content.lowercased().contains(q)
                || p.tag.lowercased().contains(q)
        }
    }

    // MARK: - CRUD & Copy

    @discardableResult
    func addPrompt(title: String, content: String, tag: String = "") -> SavedPrompt? {
        let body = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        let finalTitle = Self.resolveTitle(title, fallbackContent: body)
        let item = SavedPrompt(
            title: finalTitle,
            content: body,
            tag: tag.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            prompts.insert(item, at: 0)
            selectedPromptId = item.id
        }
        persist()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        return item
    }

    @discardableResult
    func createBlankPrompt() -> SavedPrompt {
        let item = SavedPrompt(title: "未命名 Prompt", content: "", tag: "")
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            prompts.insert(item, at: 0)
            selectedPromptId = item.id
        }
        persist()
        return item
    }

    @discardableResult
    func saveFromClipboard(state: IslandState? = nil) -> SavedPrompt? {
        guard let raw = NSPasteboard.general.string(forType: .string) else {
            state?.showToast("剪贴板里暂无文本")
            return nil
        }
        let body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else {
            state?.showToast("剪贴板文本为空")
            return nil
        }
        // Avoid accidental duplicate back-to-back save of identical content
        if let existing = prompts.first(where: { $0.content == body }) {
            selectedPromptId = existing.id
            state?.showToast("该 Prompt 已存在 · \(existing.title)")
            return existing
        }
        let item = addPrompt(title: "", content: body)
        if let item {
            state?.showToast("已存入 Prompt · \(item.title)")
        }
        return item
    }

    func updatePrompt(id: UUID, title: String, content: String, tag: String) {
        guard let idx = prompts.firstIndex(where: { $0.id == id }) else { return }
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTag = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if prompts[idx].title == cleanTitle && prompts[idx].content == content && prompts[idx].tag == cleanTag {
            return
        }
        prompts[idx].title = cleanTitle.isEmpty ? Self.resolveTitle("", fallbackContent: content) : cleanTitle
        prompts[idx].content = content
        prompts[idx].tag = cleanTag
        prompts[idx].updatedAt = Date()
        persist()
    }

    func togglePin(id: UUID) {
        guard let idx = prompts.firstIndex(where: { $0.id == id }) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            prompts[idx].isPinned.toggle()
        }
        persist()
    }

    func deletePrompt(id: UUID) {
        guard let idx = prompts.firstIndex(where: { $0.id == id }) else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            prompts.remove(at: idx)
            if selectedPromptId == id {
                selectedPromptId = sortedPrompts.first?.id
            }
        }
        persist()
    }

    func copyPrompt(_ item: SavedPrompt, state: IslandState? = nil) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.content, forType: .string)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        if let idx = prompts.firstIndex(where: { $0.id == item.id }) {
            prompts[idx].useCount += 1
            persist()
        }

        copiedResetWork?.cancel()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
            recentlyCopiedId = item.id
        }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.recentlyCopiedId == item.id else { return }
                withAnimation(.easeOut(duration: 0.20)) {
                    self.recentlyCopiedId = nil
                }
            }
        }
        copiedResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)

        let short = item.title.count > 16 ? String(item.title.prefix(16)) + "…" : item.title
        state?.showToast("已复制 · \(short)")
    }

    // MARK: - Persistence

    private static func resolveTitle(_ rawTitle: String, fallbackContent: String) -> String {
        let t = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        let firstLine = fallbackContent
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "#*-•> ")) }
            .first(where: { !$0.isEmpty }) ?? "未命名 Prompt"
        return firstLine.count > 22 ? String(firstLine.prefix(22)) + "…" : firstLine
    }

    private func loadFromDisk() {
        guard FileManager.default.fileExists(atPath: storeURL.path),
              let data = try? Data(contentsOf: storeURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode([SavedPrompt].self, from: data) {
            self.prompts = decoded
            self.selectedPromptId = sortedPrompts.first?.id
        }
    }

    private func persist() {
        let snapshot = prompts
        let url = storeURL
        ioQueue.async {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            enc.dateEncodingStrategy = .iso8601
            if let data = try? enc.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
