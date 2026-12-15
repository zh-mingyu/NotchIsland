import Foundation
import AppKit
import SwiftUI

struct PieSliceItem: Identifiable, Equatable {
    let id: String
    let title: String
    let icon: String
    let tint: Color

    static let defaults: [PieSliceItem] = [
        PieSliceItem(id: "antigravity", title: "Antigravity", icon: "sparkles", tint: .blue),
        PieSliceItem(id: "terminal", title: "Terminal", icon: "terminal", tint: .purple),
        PieSliceItem(id: "screenshot", title: "Screenshot", icon: "camera.viewfinder", tint: .orange),
        PieSliceItem(id: "lock", title: "Lock Mac", icon: "lock.fill", tint: .red),
        PieSliceItem(id: "mute", title: "Mute", icon: "speaker.slash.fill", tint: .pink),
        PieSliceItem(id: "downloads", title: "Downloads", icon: "arrow.down.circle.fill", tint: .green)
    ]
}

@MainActor
final class PieState: ObservableObject {
    @Published var isEnabled: Bool = true
    @Published var isVisible: Bool = false
    @Published var selectedIndex: Int? = nil
    @Published var items: [PieSliceItem] = PieSliceItem.defaults
    var onVeilLock: (() -> Void)?

    func executeSelected() {
        guard let idx = selectedIndex, items.indices.contains(idx) else { return }
        let item = items[idx]
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        performAction(id: item.id)
    }

    private func performAction(id: String) {
        switch id {
        case "antigravity":
            if let app = NSWorkspace.shared.runningApplications.first(where: {
                ($0.localizedName ?? "").lowercased().contains("antigravity")
            }) {
                app.activate(options: [.activateAllWindows])
            } else {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Antigravity.app"))
            }

        case "terminal":
            if let app = NSWorkspace.shared.runningApplications.first(where: {
                let n = ($0.localizedName ?? "").lowercased()
                return n == "terminal" || n == "iterm2" || n == "warp" || n == "ghostty"
            }) {
                app.activate(options: [.activateAllWindows])
            } else {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
            }

        case "screenshot":
            // Wait briefly so the pie wheel fully fades out before the crosshair appears,
            // then capture interactively and write PNG + TIFF directly to macOS general clipboard.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                let tmpPath = NSTemporaryDirectory() + "notchisland-shot-\(UUID().uuidString).png"
                DispatchQueue.global(qos: .userInitiated).async {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    p.arguments = ["-i", "-t", "png", tmpPath]
                    do {
                        try p.run()
                        p.waitUntilExit()
                    } catch {
                        return
                    }

                    guard FileManager.default.fileExists(atPath: tmpPath),
                          let pngData = try? Data(contentsOf: URL(fileURLWithPath: tmpPath)),
                          !pngData.isEmpty else {
                        try? FileManager.default.removeItem(atPath: tmpPath)
                        return
                    }
                    try? FileManager.default.removeItem(atPath: tmpPath)

                    DispatchQueue.main.async {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setData(pngData, forType: .png)
                        if let img = NSImage(data: pngData), let tiff = img.tiffRepresentation {
                            pb.setData(tiff, forType: .tiff)
                        }
                        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                    }
                }
            }

        case "lock":
            // Activate Touch ID Liquid Glass Privacy Veil (keeps display awake)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                self?.onVeilLock?()
            }

        case "mute":
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", "set volume output muted (not (output muted of (get volume settings)))"]
            try? p.run()

        case "downloads":
            let path = ("~/Downloads" as NSString).expandingTildeInPath
            NSWorkspace.shared.open(URL(fileURLWithPath: path))

        default:
            break
        }
    }
}
