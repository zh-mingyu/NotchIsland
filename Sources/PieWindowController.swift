import AppKit
import ApplicationServices
import QuartzCore
import SwiftUI

final class PiePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PieWindowController {
    let panel: PiePanel
    let state: PieState

    private let panelSize: CGFloat = 310
    private let deadzoneRadius: CGFloat = 36
    private var wheelCenter: NSPoint = .zero
    private weak var hostingView: NSView?

    private var globalMonitors: [Any] = []
    private var localMonitors: [Any] = []
    private var activeTrigger: TriggerKind? = nil
    private var keyHoldTask: DispatchWorkItem?
    private var trustPollTimer: Timer?
    private var wasTrusted: Bool = false

    private enum TriggerKind: Equatable {
        case rightCommand
        case mouseButton(Int)
    }

    init(state: PieState) {
        self.state = state

        panel = PiePanel(
            contentRect: NSRect(x: 0, y: 0, width: panelSize, height: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false

        let hosting = NSHostingView(rootView: PieWheelView(state: state))
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        self.hostingView = hosting

        installMonitors()
        startTrustWatcher()
    }

    private func removeMonitors() {
        for m in globalMonitors { NSEvent.removeMonitor(m) }
        for m in localMonitors { NSEvent.removeMonitor(m) }
        globalMonitors.removeAll()
        localMonitors.removeAll()
    }

    private func startTrustWatcher() {
        wasTrusted = AXIsProcessTrusted() || CGPreflightListenEventAccess()
        if !wasTrusted {
            // Prompt once if neither Accessibility nor Input Monitoring is granted yet
            let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        trustPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let nowTrusted = AXIsProcessTrusted() || CGPreflightListenEventAccess()
                if nowTrusted && !self.wasTrusted {
                    self.wasTrusted = true
                    self.removeMonitors()
                    self.installMonitors()
                    self.trustPollTimer?.invalidate()
                    self.trustPollTimer = nil
                } else if nowTrusted {
                    self.trustPollTimer?.invalidate()
                    self.trustPollTimer = nil
                }
            }
        }
    }

    private func installMonitors() {
        // 1. Right Command (keyCode 54) hold-to-open (zero conflict with double-Option shortcuts)
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { [weak self] ev in
            MainActor.assumeIsolated { self?.handleKeyOrFlags(ev) }
        }) { globalMonitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { [weak self] ev in
            MainActor.assumeIsolated { self?.handleKeyOrFlags(ev) }
            return ev
        }) { localMonitors.append(m) }

        // 2. Middle Mouse (button 2) or Side Mouse buttons (3, 4) instant hold-to-open
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp], handler: { [weak self] ev in
            MainActor.assumeIsolated { self?.handleOtherMouse(ev) }
        }) { globalMonitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp], handler: { [weak self] ev in
            MainActor.assumeIsolated { self?.handleOtherMouse(ev) }
            return ev
        }) { localMonitors.append(m) }

        // 3. Pointer tracking while wheel is open (supports infinite-distance wrist flicks)
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .otherMouseDragged, .leftMouseDragged], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateSelectionFromPointer() }
        }) { globalMonitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .otherMouseDragged, .leftMouseDragged], handler: { [weak self] ev in
            MainActor.assumeIsolated { self?.updateSelectionFromPointer() }
            return ev
        }) { localMonitors.append(m) }
    }

    private func handleKeyOrFlags(_ event: NSEvent) {
        guard state.isEnabled else { return }

        // If any normal key is pressed while holding Right Command (e.g. Right Cmd + C), cancel!
        if event.type == .keyDown {
            keyHoldTask?.cancel()
            keyHoldTask = nil
            if state.isVisible && activeTrigger == .rightCommand {
                activeTrigger = nil
                state.selectedIndex = nil
                dismissAndExecute()
            }
            return
        }

        // keyCode 54 == Right Command key
        guard event.keyCode == 54 else { return }
        let cmdDown = event.modifierFlags.contains(.command)
        if cmdDown && !state.isVisible && keyHoldTask == nil {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.state.isEnabled else { return }
                    self.keyHoldTask = nil
                    self.activeTrigger = .rightCommand
                    self.showAtCursor()
                }
            }
            keyHoldTask = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
        } else if !cmdDown {
            keyHoldTask?.cancel()
            keyHoldTask = nil
            if state.isVisible && activeTrigger == .rightCommand {
                activeTrigger = nil
                dismissAndExecute()
            }
        }
    }

    private func handleOtherMouse(_ event: NSEvent) {
        guard state.isEnabled else { return }

        let btn = event.buttonNumber
        guard btn >= 2 && btn <= 4 else { return }
        if event.type == .otherMouseDown && !state.isVisible {
            activeTrigger = .mouseButton(btn)
            showAtCursor()
        } else if event.type == .otherMouseUp && state.isVisible && activeTrigger == .mouseButton(btn) {
            activeTrigger = nil
            dismissAndExecute()
        }
    }

    func showAtCursor() {
        let cursor = NSEvent.mouseLocation
        wheelCenter = cursor
        state.selectedIndex = nil

        // Clamp lightly so the wheel stays inside the active screen
        var x = cursor.x - panelSize / 2
        var y = cursor.y - panelSize / 2
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            x = max(vf.minX + 6, min(vf.maxX - panelSize - 6, x))
            y = max(vf.minY + 6, min(vf.maxY - panelSize - 6, y))
            wheelCenter = NSPoint(x: x + panelSize / 2, y: y + panelSize / 2)
        }

        panel.setFrame(NSRect(x: x, y: y, width: panelSize, height: panelSize), display: true)
        panel.orderFrontRegardless()
        state.isVisible = true

        // Crisp 70% Q-tan radial bloom from exact center (0.5, 0.5)
        if let layer = hostingView?.layer {
            let b = layer.bounds
            if b.width > 0 && layer.anchorPoint != CGPoint(x: 0.5, y: 0.5) {
                layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                layer.position = CGPoint(x: b.midX, y: b.midY)
            }
            layer.removeAnimation(forKey: "pieBloom")
            let spring = CASpringAnimation(keyPath: "transform")
            spring.mass = 0.65
            spring.stiffness = 380
            spring.damping = 21
            spring.initialVelocity = 3.0
            spring.duration = spring.settlingDuration
            spring.fromValue = CATransform3DMakeScale(0.72, 0.72, 1.0)
            spring.toValue = CATransform3DIdentity
            layer.add(spring, forKey: "pieBloom")
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func updateSelectionFromPointer() {
        guard state.isVisible else { return }
        let pt = NSEvent.mouseLocation
        let dx = pt.x - wheelCenter.x
        // AppKit Y increases upward; invert dy for standard screen-clockwise angles
        let dy = wheelCenter.y - pt.y
        let dist = hypot(dx, dy)

        let nextIndex: Int?
        if dist < deadzoneRadius {
            nextIndex = nil
        } else {
            // 0° = 12 o'clock (straight up), increasing clockwise
            var angleDeg = atan2(dx, -dy) * 180.0 / .pi
            if angleDeg < 0 { angleDeg += 360.0 }
            let count = state.items.count
            let sliceDeg = 360.0 / Double(count)
            let shifted = (angleDeg + sliceDeg / 2.0).truncatingRemainder(dividingBy: 360.0)
            nextIndex = Int(shifted / sliceDeg) % count
        }

        if nextIndex != state.selectedIndex {
            state.selectedIndex = nextIndex
            if nextIndex != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        }
    }

    func dismissSilently() {
        keyHoldTask?.cancel()
        keyHoldTask = nil
        activeTrigger = nil
        state.selectedIndex = nil
        state.isVisible = false
        panel.orderOut(nil)
    }

    func dismissAndExecute() {
        guard state.isVisible else { return }
        let hadSelection = state.selectedIndex != nil
        if hadSelection {
            state.executeSelected()
        }
        state.isVisible = false
        state.selectedIndex = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            if self?.state.isVisible == false {
                self?.panel.orderOut(nil)
            }
        }
    }

    deinit {
        trustPollTimer?.invalidate()
        for m in globalMonitors { NSEvent.removeMonitor(m) }
        for m in localMonitors { NSEvent.removeMonitor(m) }
    }
}
