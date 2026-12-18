import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let islandState = IslandState()
    private let agyMonitor = AntigravityMonitor()
    private let workrooms = WorkroomManager()
    private let calendarManager = CalendarManager()
    private let networkMonitor = NetworkMonitor()
    private let pieState = PieState()
    private let veilState = VeilState()
    private var controller: NotchWindowController?
    private var workroomController: WorkroomWindowController?
    private var calendarController: CalendarWindowController?
    private var pieController: PieWindowController?
    private var veilController: VeilWindowController?
    private var pieMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory app: no Dock icon, lives seamlessly in Notch + Menu Bar
        NSApp.setActivationPolicy(.accessory)

        workroomController = WorkroomWindowController(state: islandState, manager: workrooms)
        workroomController?.onReturnToIsland = { [weak self] in
            guard let self else { return }
            self.islandState.instantExpand = true
            self.islandState.activeTab = .rooms
            self.islandState.isExpanded = true
            self.controller?.panel.ignoresMouseEvents = false
            DispatchQueue.main.async { [weak self] in
                self?.islandState.instantExpand = false
            }
        }
        islandState.onPopOutRoom = { [weak self] fid in
            guard let self else { return }
            self.islandState.isExpanded = false
            self.controller?.panel.ignoresMouseEvents = true
            self.workroomController?.show(floorId: fid)
        }
        calendarController = CalendarWindowController(state: islandState, calendarManager: calendarManager)
        calendarController?.onReturnToIsland = { [weak self] in
            guard let self else { return }
            self.islandState.instantExpand = true
            self.islandState.activeTab = .calendar
            self.islandState.isExpanded = true
            self.controller?.panel.ignoresMouseEvents = false
            DispatchQueue.main.async { [weak self] in
                self?.islandState.instantExpand = false
            }
        }
        islandState.onExpandCalendar = { [weak self] in
            guard let self else { return }
            self.islandState.isExpanded = false
            self.controller?.panel.ignoresMouseEvents = true
            self.calendarController?.show()
        }
        controller = NotchWindowController(state: islandState, monitor: agyMonitor, workrooms: workrooms, calendar: calendarManager, network: networkMonitor)
        veilController = VeilWindowController(state: veilState)
        pieState.onVeilLock = { [weak self] in
            self?.veilController?.present()
        }
        pieController = PieWindowController(state: pieState)
        setupMenuBar()

        // Pre-warm Workroom & Full Calendar silently after launch so first open is 120Hz instant
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.workroomController?.prewarm()
            self?.calendarController?.prewarm()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        islandState.cleanup()
        workrooms.cleanup()
        calendarManager.cleanup()
        networkMonitor.cleanup()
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
        menu.addItem(NSMenuItem(title: "Copy Room Builder Prompt", action: #selector(copyRoomPrompt), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Pin / Unpin", action: #selector(togglePin), keyEquivalent: "p"))
        menu.addItem(NSMenuItem.separator())
        let pieToggle = NSMenuItem(title: "Radial Pie Menu (Right ⌘ / Middle Click)", action: #selector(togglePieMenu), keyEquivalent: "")
        pieToggle.state = pieState.isEnabled ? .on : .off
        menu.addItem(pieToggle)
        pieMenuItem = pieToggle
        menu.addItem(NSMenuItem(title: "Privacy Veil Lock (⌃⌥Space)", action: #selector(triggerVeilLock), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit NotchIsland", action: #selector(quitApp), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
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
