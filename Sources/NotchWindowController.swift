import AppKit
import Combine
import QuartzCore
import SwiftUI

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleStandardEditKeyEquivalent(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class NotchWindowController {
    let panel: NotchPanel
    let previewPanel: NotchPanel
    let state: IslandState
    let monitor: AntigravityMonitor
    let workrooms: WorkroomManager
    let calendar: CalendarManager
    let network: NetworkMonitor
    let smartFiles: SmartFileManager
    let prompts: PromptVaultManager

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hoverOpenTask: DispatchWorkItem?
    private var hoverCloseTask: DispatchWorkItem?
    private var lastScreenID: CGDirectDisplayID?
    private var lastIgnoresMouse: Bool = false
    private weak var hostingView: NSView?
    private var cancellables = Set<AnyCancellable>()

    // Generous transparent host panel so Liquid Glass shadows never clip at window edges
    private let panelWidth: CGFloat = 640
    private let panelHeight: CGFloat = 340
    private let previewWidth: CGFloat = 330
    private let previewHeight: CGFloat = 266

    init(state: IslandState, monitor: AntigravityMonitor, workrooms: WorkroomManager, calendar: CalendarManager, network: NetworkMonitor, smartFiles: SmartFileManager, prompts: PromptVaultManager) {
        self.state = state
        self.monitor = monitor
        self.workrooms = workrooms
        self.calendar = calendar
        self.network = network
        self.smartFiles = smartFiles
        self.prompts = prompts
        let rect = NSRect(x: 0, y: 0, width: panelWidth, height: panelHeight)
        panel = NotchPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        previewPanel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: previewWidth, height: previewHeight), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        configurePanels(rootView: AnyView(NotchIslandView(state: state, monitor: monitor, workrooms: workrooms, calendar: calendar, network: network, smartFiles: smartFiles, prompts: prompts)))
    }

    private func configurePanels(rootView: AnyView) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Use .floating (NOT statusBar+3 / stationary) so Mission Control never gets blocked!
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = false

        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        self.hostingView = hosting

        // Dedicated left-side Liquid Glass large preview panel (non-interactive so it never steals hover)
        previewPanel.isOpaque = false
        previewPanel.backgroundColor = .clear
        previewPanel.hasShadow = false
        previewPanel.level = .floating
        previewPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        previewPanel.ignoresMouseEvents = true
        previewPanel.alphaValue = 0

        let previewHosting = NSHostingView(rootView: HoverPreviewCard(state: state))
        previewHosting.wantsLayer = true
        previewHosting.layer?.backgroundColor = NSColor.clear.cgColor
        previewPanel.contentView = previewHosting

        repositionToNotch()
        panel.orderFrontRegardless()
        installTracking()
        bindPreviewVisibility()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.repositionToNotch()
            }
        }
    }

    private func screenForPointer() -> NSScreen? {
        let pt = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(pt) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func repositionToNotch(for targetScreen: NSScreen? = nil) {
        guard let screen = targetScreen ?? screenForPointer() else { return }
        let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
        if let sid = screenID, sid == lastScreenID, panel.frame.width == panelWidth {
            return
        }
        lastScreenID = screenID
        let frame = screen.frame

        // Detect real MacBook Pro physical notch vs flat external monitor
        let topInset = screen.safeAreaInsets.top
        if topInset > 0,
           let leftArea = screen.auxiliaryTopLeftArea,
           let rightArea = screen.auxiliaryTopRightArea {
            let gap = rightArea.minX - leftArea.maxX
            state.hasPhysicalNotch = true
            state.notchWidth = max(160, min(260, gap))
            state.notchHeight = max(32, topInset)
        } else {
            state.hasPhysicalNotch = false
            state.notchWidth = 140
            state.notchHeight = 26
        }

        let x = frame.midX - panelWidth / 2
        // Always anchor cleanly right below the menu bar / notch (visibleFrame.maxY) on every display
        let topAnchor = screen.visibleFrame.maxY
        let y = topAnchor - panelHeight
        if panel.frame.origin.x != x || panel.frame.origin.y != y {
            panel.setFrame(NSRect(x: x, y: y, width: panelWidth, height: panelHeight), display: true)
        }
    }

    private func installTracking() {
        // NSEvent monitors already run on MainThread — zero async Task churn per mouse pixel
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                if event.type == .keyDown {
                    self.handleGlobalKeyDown(event)
                } else {
                    self.handlePointer(isDragging: event.type == .leftMouseDragged)
                }
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .keyDown]) { [weak self] event in
            return MainActor.assumeIsolated {
                guard let self else { return event }
                if event.type == .leftMouseDown {
                    if self.state.isExpanded && !self.panel.isKeyWindow {
                        self.panel.makeKey()
                    }
                    return event
                }
                if event.type == .keyDown {
                    if self.handleLocalKeyDown(event) {
                        return nil
                    }
                    return event
                }
                self.handlePointer(isDragging: event.type == .leftMouseDragged)
                return event
            }
        }
    }

    private func isCmdV(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        return mods == .command && event.charactersIgnoringModifiers?.lowercased() == "v"
    }

    private func handleLocalKeyDown(_ event: NSEvent) -> Bool {
        guard state.isExpanded, isCmdV(event) else { return false }
        if state.activeTab == .shelf {
            state.pasteFromClipboardToShelf()
            return true
        }
        if state.activeTab == .prompts, !(panel.firstResponder is NSTextView) {
            prompts.saveFromClipboard(state: state)
            return true
        }
        return false
    }

    private func handleGlobalKeyDown(_ event: NSEvent) {
        guard state.isExpanded, !panel.isKeyWindow, isCmdV(event) else { return }
        guard state.activeTab == .shelf || state.activeTab == .prompts else { return }
        // Only trigger global Cmd+V when pointer is resting inside the expanded NotchIsland card
        let pt = NSEvent.mouseLocation
        let f = panel.frame
        let inCard = abs(pt.x - f.midX) <= 275 && pt.y >= (f.maxY - 275) && pt.y <= (f.maxY + 10)
        if inCard {
            if state.activeTab == .shelf {
                state.pasteFromClipboardToShelf()
            } else if state.activeTab == .prompts {
                prompts.saveFromClipboard(state: state)
            }
        }
    }

    private func bindPreviewVisibility() {
        Publishers.CombineLatest3(state.$hoveredPreviewImage, state.$hoveredTask, state.$isExpanded)
            .receive(on: RunLoop.main)
            .sink { [weak self] img, task, expanded in
                guard let self else { return }
                let hasContent = (img != nil || task != nil) && expanded
                if hasContent {
                    self.positionPreviewPanel()
                    self.previewPanel.orderFrontRegardless()
                    if let pLayer = self.previewPanel.contentView?.layer {
                        let bounds = pLayer.bounds
                        if pLayer.anchorPoint != CGPoint(x: 1.0, y: 0.5) && bounds.width > 0 {
                            pLayer.anchorPoint = CGPoint(x: 1.0, y: 0.5)
                            pLayer.position = CGPoint(x: bounds.maxX, y: bounds.midY)
                        }
                        let pop = CASpringAnimation(keyPath: "transform")
                        pop.mass = 0.65
                        pop.stiffness = 380
                        pop.damping = 21.5
                        pop.initialVelocity = 2.2
                        pop.duration = pop.settlingDuration
                        pop.fromValue = CATransform3DMakeScale(0.88, 0.88, 1.0)
                        pop.toValue = CATransform3DIdentity
                        pLayer.add(pop, forKey: "previewPop")
                    }
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.14
                        self.previewPanel.animator().alphaValue = 1
                    }
                } else {
                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = 0.1
                        self.previewPanel.animator().alphaValue = 0
                    }, completionHandler: { [weak self] in
                        MainActor.assumeIsolated {
                            let stillEmpty = (self?.state.hoveredPreviewImage == nil && self?.state.hoveredTask == nil) || self?.state.isExpanded == false
                            if stillEmpty {
                                self?.previewPanel.orderOut(nil)
                            }
                        }
                    })
                }
            }
            .store(in: &cancellables)
    }

    private func positionPreviewPanel() {
        guard let screen = screenForPointer() else { return }
        let islandLeft = screen.frame.midX - 270
        let topAnchor = screen.visibleFrame.maxY
        let x = max(screen.visibleFrame.minX + 12, islandLeft - previewWidth - 12)
        let y = topAnchor - previewHeight - 4
        previewPanel.setFrame(NSRect(x: x, y: y, width: previewWidth, height: previewHeight), display: true)
    }

    /// Direct 0.7× Q-tan elastic snap-in when returning from expanded Rooms / Full Calendar
    func returnFromExpandedStage(to tab: IslandTab) {
        repositionToNotch()
        state.isRoomExpanded = false
        state.instantExpand = true
        state.activeTab = tab
        state.isExpanded = true
        panel.ignoresMouseEvents = false
        lastIgnoresMouse = false

        if let layer = hostingView?.layer {
            let bounds = layer.bounds
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if bounds.width > 0 && layer.anchorPoint != CGPoint(x: 0.5, y: 1.0) {
                layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
                layer.position = CGPoint(x: bounds.midX, y: bounds.maxY)
            }
            layer.removeAnimation(forKey: "islandSpring")
            layer.removeAnimation(forKey: "islandReturnFade")
            layer.opacity = 1.0
            layer.transform = CATransform3DIdentity
            CATransaction.commit()

            // 0.7× Q-tan inward spring: catches big-stage momentum cleanly & lands with subtle elastic snap
            let spring = CASpringAnimation(keyPath: "transform")
            spring.mass = 0.66
            spring.stiffness = 410
            spring.damping = 24.2
            spring.initialVelocity = 1.6
            spring.duration = spring.settlingDuration
            spring.fromValue = CATransform3DMakeScale(1.16, 1.18, 1.0)
            spring.toValue = CATransform3DIdentity
            layer.add(spring, forKey: "islandSpring")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.0
            fade.toValue = 1.0
            fade.duration = 0.08
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(fade, forKey: "islandReturnFade")
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.state.instantExpand = false
        }
    }

    private func setExpanded(_ expand: Bool, isDragging: Bool = false) {
        guard state.isExpanded != expand else { return }
        if !expand {
            state.clearPreview()
            state.isRoomExpanded = false
        }
        if expand && isDragging {
            state.activeTab = .shelf
        }
        state.isExpanded = expand
        // Juicy Q-tan (bouncy) top-center anchored GPU CASpringAnimation at locked 120Hz
        if let layer = hostingView?.layer {
            let bounds = layer.bounds
            if bounds.width > 0 && layer.anchorPoint != CGPoint(x: 0.5, y: 1.0) {
                layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
                layer.position = CGPoint(x: bounds.midX, y: bounds.maxY)
            }
            layer.removeAnimation(forKey: "islandSpring")
            if expand {
                let spring = CASpringAnimation(keyPath: "transform")
                spring.mass = 0.72
                spring.stiffness = 350
                spring.damping = 20.5
                spring.initialVelocity = 2.8
                spring.duration = spring.settlingDuration
                spring.fromValue = CATransform3DMakeScale(0.80, 0.70, 1.0)
                spring.toValue = CATransform3DIdentity
                layer.add(spring, forKey: "islandSpring")
            }
        }
    }

    private func handlePointer(isDragging: Bool) {
        if state.isRoomExpanded { return }
        guard let screen = screenForPointer() else { return }
        if !state.isExpanded {
            repositionToNotch(for: screen)
        }
        let pt = NSEvent.mouseLocation
        let screenFrame = screen.frame

        let topAnchor = screen.visibleFrame.maxY

        // Trigger zone: top-center notch/menu-bar area on both built-in MacBook screen & external monitors
        let notchHalfW: CGFloat = state.hasPhysicalNotch ? (state.notchWidth / 2 + 24) : 84
        let triggerDepth: CGFloat = 14
        let inNotchZone = abs(pt.x - screenFrame.midX) <= notchHalfW &&
                          pt.y >= (topAnchor - triggerDepth) &&
                          pt.y <= screenFrame.maxY + 2

        // Expanded island bounding rect
        let expandedHalfW: CGFloat = 278
        let expandedH: CGFloat = 276
        let inExpandedZone = abs(pt.x - screenFrame.midX) <= expandedHalfW &&
                             pt.y >= (topAnchor - expandedH) &&
                             pt.y <= screenFrame.maxY + 2

        // Only update ignoresMouseEvents when value actually changes
        let shouldIgnore = !(state.isExpanded ? inExpandedZone : inNotchZone)
        if shouldIgnore != lastIgnoresMouse {
            lastIgnoresMouse = shouldIgnore
            panel.ignoresMouseEvents = shouldIgnore
        }

        if state.isPinned { return }

        if !state.isExpanded {
            if inNotchZone {
                hoverCloseTask?.cancel()
                hoverCloseTask = nil
                if hoverOpenTask == nil {
                    let delay: TimeInterval = isDragging ? 0.01 : 0.14
                    let work = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            self.hoverOpenTask = nil
                            self.setExpanded(true, isDragging: isDragging)
                        }
                    }
                    hoverOpenTask = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
                }
            } else if hoverOpenTask != nil {
                hoverOpenTask?.cancel()
                hoverOpenTask = nil
            }
        } else {
            if !inExpandedZone && !state.isDropTargeted {
                hoverOpenTask?.cancel()
                hoverOpenTask = nil
                if hoverCloseTask == nil {
                    let work = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            self.hoverCloseTask = nil
                            self.setExpanded(false)
                        }
                    }
                    hoverCloseTask = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
                }
            } else if hoverCloseTask != nil {
                hoverCloseTask?.cancel()
                hoverCloseTask = nil
            }
        }
    }

    func toggleExpanded() {
        setExpanded(!state.isExpanded)
        lastIgnoresMouse = !state.isExpanded
        panel.ignoresMouseEvents = !state.isExpanded
    }

    deinit {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
    }
}
