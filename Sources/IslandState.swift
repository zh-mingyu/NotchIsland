import Foundation
import AppKit
import SwiftUI

enum IslandTab: String, CaseIterable, Identifiable {
    case shelf = "Shelf"
    case tasks = "Live"
    case rooms = "Rooms"
    case calendar = "Cal"
    case network = "Net"
    case clipboard = "Clip"
    case prompts = "Prompt"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .shelf: return "tray.and.arrow.down"
        case .tasks: return "waveform.path.ecg"
        case .rooms: return "square.grid.2x2"
        case .calendar: return "calendar"
        case .network: return "gauge.with.dots.needle.67percent"
        case .clipboard: return "doc.on.clipboard"
        case .prompts: return "text.quote"
        }
    }
}

enum ClipPayload: Equatable {
    case text(String)
    case image(Data)
    case file(URL)
}

struct ClipItem: Identifiable, Equatable {
    let id = UUID()
    let payload: ClipPayload
    let time: Date

    var previewText: String {
        switch payload {
        case .text(let s):
            return s.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
        case .image(let data):
            if let img = NSImage(data: data) {
                let w = Int(img.size.width)
                let h = Int(img.size.height)
                return w > 0 && h > 0 ? "Image (\(w)×\(h))" : "Image"
            }
            return "Image"
        case .file(let u):
            return u.lastPathComponent
        }
    }

    var previewImage: NSImage? {
        switch payload {
        case .image(let data):
            return NSImage(data: data)
        case .file(let u):
            return NSWorkspace.shared.icon(forFile: u.path)
        case .text:
            return nil
        }
    }
}

@MainActor
final class IslandState: ObservableObject {
    @Published var isExpanded: Bool = false
    @Published var instantExpand: Bool = false
    @Published var isRoomExpanded: Bool = false
    @Published var selectedRoomId: String? = nil
    @Published var isPinned: Bool = false
    var onPopOutRoom: ((String?) -> Void)? = nil
    var onExpandCalendar: (() -> Void)? = nil
    var onExpandSmartFiles: (() -> Void)? = nil
    var onExpandPrompts: (() -> Void)? = nil
    @Published var isDropTargeted: Bool = false
    @Published var activeTab: IslandTab = .shelf
    @Published var stashedFiles: [StashedFile] = []
    @Published var clipHistory: [ClipItem] = []
    @Published var toastText: String? = nil
    @Published var hoveredPreviewImage: NSImage? = nil
    @Published var hoveredPreviewTitle: String = ""
    @Published var hoveredTask: AgyTask? = nil

    func showPreview(image: NSImage?, title: String = "") {
        hoveredTask = nil
        hoveredPreviewImage = image
        hoveredPreviewTitle = title
    }

    func showTaskPreview(_ task: AgyTask) {
        hoveredPreviewImage = nil
        hoveredPreviewTitle = ""
        hoveredTask = task
    }

    func clearPreview() {
        hoveredPreviewImage = nil
        hoveredPreviewTitle = ""
        hoveredTask = nil
    }

    // Physical notch metrics
    @Published var hasPhysicalNotch: Bool = false
    @Published var notchWidth: CGFloat = 186
    @Published var notchHeight: CGFloat = 34

    private var clipTimer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount

    init() {
        // Seed with current clipboard content if present
        captureClipboard(force: true)
        clipTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.captureClipboard(force: false)
            }
        }
    }

    private func captureClipboard(force: Bool) {
        let pb = NSPasteboard.general
        if !force && pb.changeCount == lastChangeCount { return }
        lastChangeCount = pb.changeCount

        var newPayload: ClipPayload? = nil

        // 1. Check copied file URLs (e.g., Finder right-click Copy)
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first {
            newPayload = .file(first)
        }
        // 2. Check plain text or URL string (handles Cmd+C, right-click Copy Link / Copy Text)
        else if let str = pb.string(forType: .string) ?? pb.string(forType: .URL) {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                newPayload = .text(str)
            }
        }
        // 3. Fallback: RTF / HTML copied via right-click in browsers or editors
        else if let rtf = pb.data(forType: .rtf),
                let attr = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            let trimmed = attr.string.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                newPayload = .text(attr.string)
            }
        }
        // 4. Check copied image (e.g., right-click "Copy Image" in browser/WeChat or screenshot to clipboard)
        else if let imgData = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
            newPayload = .image(imgData)
        }

        guard let payload = newPayload else { return }
        if clipHistory.first?.payload == payload { return }
        clipHistory.removeAll { $0.payload == payload }
        clipHistory.insert(ClipItem(payload: payload, time: Date()), at: 0)
        if clipHistory.count > 20 {
            clipHistory.removeLast(clipHistory.count - 20)
        }
    }

    func showToast(_ text: String) {
        toastText = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.toastText == text {
                self?.toastText = nil
            }
        }
    }

    func copyClip(_ item: ClipItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch item.payload {
        case .text(let s):
            pb.setString(s, forType: .string)
        case .image(let data):
            pb.setData(data, forType: .png)
            if let img = NSImage(data: data), let tiff = img.tiffRepresentation {
                pb.setData(tiff, forType: .tiff)
            }
        case .file(let url):
            pb.writeObjects([url as NSURL])
        }
        lastChangeCount = pb.changeCount
        showToast("Copied")
    }

    func clearClips() {
        clipHistory.removeAll()
        showToast("Clipboard cleared")
    }

    func addFiles(_ urls: [URL]) {
        var added = 0
        for u in urls {
            if !stashedFiles.contains(where: { $0.url == u }) {
                stashedFiles.insert(StashedFile(url: u), at: 0)
                added += 1
            }
        }
        if added > 0 {
            activeTab = .shelf
            showToast("Stashed \(added) file\(added > 1 ? "s" : "")")
        }
    }

    func pasteFromClipboardToShelf() {
        let pb = NSPasteboard.general

        // 1. Copied files from Finder (Cmd+C on file(s))
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            addFiles(urls)
            return
        }

        let cacheDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("NotchIslandShelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let stampFormatter = DateFormatter()
        stampFormatter.dateFormat = "HHmmss"
        let stamp = stampFormatter.string(from: Date())

        // 2. Copied image / screenshot
        if let pngData = pb.data(forType: .png) {
            let dest = cacheDir.appendingPathComponent("Image_\(stamp).png")
            if (try? pngData.write(to: dest)) != nil {
                addFiles([dest])
                return
            }
        } else if let tiffData = pb.data(forType: .tiff),
                  let rep = NSBitmapImageRep(data: tiffData),
                  let pngData = rep.representation(using: .png, properties: [:]) {
            let dest = cacheDir.appendingPathComponent("Image_\(stamp).png")
            if (try? pngData.write(to: dest)) != nil {
                addFiles([dest])
                return
            }
        }

        // 3. Copied text / link
        if let text = pb.string(forType: .string) ?? pb.string(forType: .URL) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let firstLine = trimmed.components(separatedBy: .newlines).first ?? "Snippet"
                let safePrefix = String(firstLine.prefix(16))
                    .replacingOccurrences(of: "/", with: "_")
                    .replacingOccurrences(of: ":", with: "_")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let base = safePrefix.isEmpty ? "Clip_\(stamp)" : "\(safePrefix)_\(stamp)"
                let dest = cacheDir.appendingPathComponent("\(base).txt")
                if (try? text.write(to: dest, atomically: true, encoding: .utf8)) != nil {
                    addFiles([dest])
                    return
                }
            }
        }

        showToast("剪贴板为空")
    }

    func removeFile(_ file: StashedFile) {
        stashedFiles.removeAll { $0.id == file.id }
    }

    func clearFiles() {
        stashedFiles.removeAll()
        showToast("Shelf cleared")
    }

    func copyPath(_ file: StashedFile) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(file.url.path, forType: .string)
        lastChangeCount = pb.changeCount
        showToast("Path copied")
    }

    func revealInFinder(_ file: StashedFile) {
        NSWorkspace.shared.activateFileViewerSelecting([file.url])
    }

    func cleanup() {
        clipTimer?.invalidate()
    }
}
