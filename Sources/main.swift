import AppKit
import ServiceManagement
import SwiftUI

/// Native Launch-at-Login helper: uses macOS SMAppService.mainApp first, with graceful
/// ~/Library/LaunchAgents fallback for unsigned/ad-hoc environments.
enum LaunchAtLogin {
    static let agentLabel = "io.github.zh-mingyu.NotchIsland"
    static var launchAgentPath: String {
        (NSHomeDirectory() as NSString).appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    static var isEnabled: Bool {
        if SMAppService.mainApp.status == .enabled {
            return true
        }
        return FileManager.default.fileExists(atPath: launchAgentPath)
    }

    static func setEnabled(_ enabled: Bool) {
        if enabled {
            do {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .enabled {
                    try? FileManager.default.removeItem(atPath: launchAgentPath)
                    return
                }
            } catch {
                // Fall back to user LaunchAgent below
            }
            writeLaunchAgent()
        } else {
            try? SMAppService.mainApp.unregister()
            try? FileManager.default.removeItem(atPath: launchAgentPath)
        }
    }

    private static func writeLaunchAgent() {
        let dir = (launchAgentPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let bundlePath = Bundle.main.bundlePath
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", bundlePath],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua"
        ]
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: URL(fileURLWithPath: launchAgentPath), options: .atomic)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let islandState = IslandState()
    private let agyMonitor = AntigravityMonitor()
    private let workrooms = WorkroomManager()
    private let calendarManager = CalendarManager()
    private let networkMonitor = NetworkMonitor()
    private let smartFileManager = SmartFileManager()
    private let pieState = PieState()
    private let veilState = VeilState()
    private var controller: NotchWindowController?
    private var workroomController: WorkroomWindowController?
    private var calendarController: CalendarWindowController?
    private var smartFileController: SmartFileWindowController?
    private var pieController: PieWindowController?
    private var veilController: VeilWindowController?
    private var pieMenuItem: NSMenuItem?
    private var launchAtLoginMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory app: no Dock icon, lives seamlessly in Notch + Menu Bar
        NSApp.setActivationPolicy(.accessory)

        workroomController = WorkroomWindowController(state: islandState, manager: workrooms)
        workroomController?.onReturnToIsland = { [weak self] in
            self?.controller?.returnFromExpandedStage(to: .rooms)
        }
        islandState.onPopOutRoom = { [weak self] fid in
            guard let self else { return }
            self.islandState.isExpanded = false
            self.controller?.panel.ignoresMouseEvents = true
            self.workroomController?.show(floorId: fid)
        }
        calendarController = CalendarWindowController(state: islandState, calendarManager: calendarManager)
        calendarController?.onReturnToIsland = { [weak self] in
            self?.controller?.returnFromExpandedStage(to: .calendar)
        }
        islandState.onExpandCalendar = { [weak self] in
            guard let self else { return }
            self.islandState.isExpanded = false
            self.controller?.panel.ignoresMouseEvents = true
            self.calendarController?.show()
        }
        smartFileManager.setActiveWorkspacesProvider { [weak self] in
            self?.workrooms.floors.map { $0.workspace }.filter { !$0.isEmpty } ?? []
        }
        smartFileController = SmartFileWindowController(state: islandState, manager: smartFileManager)
        smartFileController?.onReturnToIsland = { [weak self] in
            self?.controller?.returnFromExpandedStage(to: .shelf)
        }
        islandState.onExpandSmartFiles = { [weak self] in
            guard let self else { return }
            self.islandState.isExpanded = false
            self.controller?.panel.ignoresMouseEvents = true
            self.smartFileController?.show()
        }
        controller = NotchWindowController(state: islandState, monitor: agyMonitor, workrooms: workrooms, calendar: calendarManager, network: networkMonitor, smartFiles: smartFileManager)
        veilController = VeilWindowController(state: veilState)
        pieState.onVeilLock = { [weak self] in
            self?.veilController?.present()
        }
        pieController = PieWindowController(state: pieState)
        if CommandLine.arguments.contains("--enable-login") {
            LaunchAtLogin.setEnabled(true)
        }
        setupMenuBar()

        // Pre-warm Workroom, Full Calendar & Smart Files silently after launch so first open is 120Hz instant
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.workroomController?.prewarm()
            self?.calendarController?.prewarm()
            self?.smartFileController?.prewarm()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        islandState.cleanup()
        workrooms.cleanup()
        calendarManager.cleanup()
        networkMonitor.cleanup()
        smartFileManager.cleanup()
    }

    private func makeMinimalIslandIcon() -> NSImage {
        let size = NSSize(width: 20, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()
            // Sleek horizontal Dynamic Island capsule outline
            let pillRect = NSRect(x: 1.5, y: 4.5, width: 17, height: 9)
            let pill = NSBezierPath(roundedRect: pillRect, xRadius: 4.5, yRadius: 4.5)
            pill.lineWidth = 1.5
            pill.stroke()
            // Subtle inner camera/lens dot on right side
            let dot = NSBezierPath(ovalIn: NSRect(x: 12.6, y: 7.3, width: 3.4, height: 3.4))
            dot.fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = item.button {
            btn.image = makeMinimalIslandIcon()
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Toggle NotchIsland", action: #selector(toggleIsland), keyEquivalent: "i"))
        menu.addItem(NSMenuItem(title: "Workroom Studio Window", action: #selector(toggleWorkroomWindow), keyEquivalent: "r"))
        menu.addItem(NSMenuItem(title: "Full Month Calendar", action: #selector(toggleCalendarWindow), keyEquivalent: "c"))
        menu.addItem(NSMenuItem(title: "Smart Predictive Files", action: #selector(toggleSmartFilesWindow), keyEquivalent: "f"))
        menu.addItem(NSMenuItem(title: "Copy Room Builder Prompt", action: #selector(copyRoomPrompt), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Pin / Unpin", action: #selector(togglePin), keyEquivalent: "p"))
        menu.addItem(NSMenuItem.separator())
        let pieToggle = NSMenuItem(title: "Radial Pie Menu (Right ⌘ / Middle Click)", action: #selector(togglePieMenu), keyEquivalent: "")
        pieToggle.state = pieState.isEnabled ? .on : .off
        menu.addItem(pieToggle)
        pieMenuItem = pieToggle
        menu.addItem(NSMenuItem(title: "Privacy Veil Lock (⌃⌥Space)", action: #selector(triggerVeilLock), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        let loginItem = NSMenuItem(title: "开机自动启动 (Launch at Login)", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(loginItem)
        launchAtLoginMenuItem = loginItem
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit NotchIsland", action: #selector(quitApp), keyEquivalent: "q"))
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        launchAtLoginMenuItem?.state = LaunchAtLogin.isEnabled ? .on : .off
        pieMenuItem?.state = pieState.isEnabled ? .on : .off
    }

    @objc private func toggleLaunchAtLogin() {
        let next = !LaunchAtLogin.isEnabled
        LaunchAtLogin.setEnabled(next)
        launchAtLoginMenuItem?.state = LaunchAtLogin.isEnabled ? .on : .off
        islandState.showToast(LaunchAtLogin.isEnabled ? "已开启开机自启" : "已关闭开机自启")
    }

    @objc private func toggleIsland() {
        controller?.toggleExpanded()
    }

    @objc private func toggleWorkroomWindow() {
        workroomController?.toggle()
    }

    @objc private func toggleCalendarWindow() {
        calendarController?.toggle()
    }

    @objc private func toggleSmartFilesWindow() {
        smartFileController?.toggle()
    }

    @objc private func copyRoomPrompt() {
        WorkroomManager.copyRoomBuilderPrompt(state: islandState)
    }

    @objc private func togglePieMenu() {
        pieState.isEnabled.toggle()
        pieMenuItem?.state = pieState.isEnabled ? .on : .off
        if !pieState.isEnabled {
            pieController?.dismissSilently()
        }
    }

    @objc private func triggerVeilLock() {
        veilController?.toggleOrUnlock()
    }

    @objc private func togglePin() {
        islandState.isPinned.toggle()
        if islandState.isPinned {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                islandState.isExpanded = true
            }
            controller?.panel.ignoresMouseEvents = false
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
