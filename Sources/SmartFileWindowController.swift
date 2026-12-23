import AppKit
import QuartzCore
import SwiftUI

final class SmartFilePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 120Hz Dynamic Island Expanded Stage for "Most Likely to Click" Predictive Files
@MainActor
final class SmartFileWindowController: NSObject, NSWindowDelegate {
    var onReturnToIsland: (() -> Void)?

    private var panel: SmartFilePanel?
    private var cardView: NSView?
    private weak var hostingView: NSView?
    private let manager: SmartFileManager
    private let state: IslandState

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hoverCloseTask: DispatchWorkItem?
    private var activeScreen: NSScreen?

    private var cardW: CGFloat = 780
    private var cardH: CGFloat = 450
    private let padX: CGFloat = 24
    private let padBottom: CGFloat = 28
    private let padTop: CGFloat = 4

    private var panelW: CGFloat { cardW + padX * 2 }
    private var panelH: CGFloat { cardH + padTop + padBottom }

    init(state: IslandState, manager: SmartFileManager) {
        self.state = state
        self.manager = manager
        super.init()
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func prewarm() {
        if panel == nil {
            buildPanel()
            positionUnderNotch()
            panel?.contentView?.layoutSubtreeIfNeeded()
        }
    }

    func toggle() {
        if isVisible {
            dismiss(returnToIsland: false)
        } else {
            show()
        }
    }

    func show() {
        if panel == nil {
            buildPanel()
        }
        hoverCloseTask?.cancel()
        hoverCloseTask = nil
        manager.refreshPredictions()
        positionUnderNotch()

        guard let p = panel else { return }
        state.isRoomExpanded = true
        p.ignoresMouseEvents = false
        p.alphaValue = 1.0
        p.orderFrontRegardless()
        p.makeKey()
        animateExpand()
        startHoverTracking()
    }

    func dismiss(returnToIsland: Bool) {
        stopHoverTracking()
        hoverCloseTask?.cancel()
        hoverCloseTask = nil
        guard let p = panel, p.isVisible else {
            state.isRoomExpanded = false
            if returnToIsland { onReturnToIsland?() }
            return
        }

        p.ignoresMouseEvents = true
        if returnToIsland, let layer = cardView?.layer {
            let b = layer.bounds
            if b.width > 0 && layer.anchorPoint != CGPoint(x: 0.5, y: 1.0) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
                layer.position = CGPoint(x: padX + b.width / 2, y: padBottom + b.height)
                CATransaction.commit()
            }

            state.isRoomExpanded = false
            onReturnToIsland?()

            let dur: CFTimeInterval = 0.09
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    self?.panel?.orderOut(nil)
                    self?.panel?.ignoresMouseEvents = false
                    self?.cardView?.layer?.removeAllAnimations()
                    self?.cardView?.layer?.opacity = 1.0
                    self?.cardView?.layer?.transform = CATransform3DIdentity
                }
            }
            let zip = CABasicAnimation(keyPath: "transform")
            zip.fromValue = CATransform3DIdentity
            zip.toValue = CATransform3DMakeScale(0.84, 0.78, 1.0)
            zip.duration = dur
            zip.timingFunction = CAMediaTimingFunction(name: .easeOut)
            zip.fillMode = .forwards
            zip.isRemovedOnCompletion = false
            layer.add(zip, forKey: "smartZipOut")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1.0
            fade.toValue = 0.0
            fade.duration = dur
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "smartFadeOut")
            CATransaction.commit()
            return
        }

        if let layer = cardView?.layer {
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    self?.panel?.orderOut(nil)
                    self?.panel?.ignoresMouseEvents = false
                    self?.cardView?.layer?.removeAllAnimations()
                    self?.cardView?.layer?.opacity = 1.0
                    self?.cardView?.layer?.transform = CATransform3DIdentity
                    self?.state.isRoomExpanded = false
                }
            }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1.0
            fade.toValue = 0.0
            fade.duration = 0.12
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "smartCloseFade")
            CATransaction.commit()
        } else {
            p.orderOut(nil)
            p.ignoresMouseEvents = false
            state.isRoomExpanded = false
        }
    }

    private func positionUnderNotch() {
        guard let p = panel else { return }
        let pt = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pt) } ?? NSScreen.main ?? NSScreen.screens[0]
        activeScreen = screen
        cardW = max(720, min(800, screen.visibleFrame.width - 100))
        cardH = max(420, min(468, screen.visibleFrame.height - 100))
        let x = screen.frame.midX - panelW / 2
        let topAnchor = screen.visibleFrame.maxY
        let y = topAnchor - panelH
        p.setFrame(NSRect(x: x, y: y, width: panelW, height: panelH), display: true)
    }

    private func buildPanel() {
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        let p = SmartFilePanel(
            contentRect: NSRect(x: 0, y: 0, width: panelW, height: panelH),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovable = false
        p.hasShadow = false
        p.backgroundColor = .clear
        p.isOpaque = false
        p.level = .floating
        p.delegate = self

        let root = NSView(frame: NSRect(x: 0, y: 0, width: panelW, height: panelH))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor

        let card = NSView(frame: NSRect(x: padX, y: padBottom, width: cardW, height: cardH))
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.clear.cgColor
        card.layer?.cornerRadius = 28
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 0.8
        card.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        card.autoresizingMask = [.width, .height]

        let vfx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: cardW, height: cardH))
        vfx.material = .popover
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.autoresizingMask = [.width, .height]
        card.addSubview(vfx)

        let swiftView = SmartFileStageView(
            mgr: manager,
            state: state,
            onBack: { [weak self] in self?.dismiss(returnToIsland: true) },
            onTogglePin: { [weak self] in
                guard let self else { return }
                self.manager.isStagePinned.toggle()
                if self.manager.isStagePinned {
                    self.hoverCloseTask?.cancel()
                    self.hoverCloseTask = nil
                }
            }
        )
        let host = NSHostingView(rootView: swiftView)
        host.frame = NSRect(x: 0, y: 0, width: cardW, height: cardH)
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        card.addSubview(host)

        root.addSubview(card)
        p.contentView = root
        self.cardView = card
        self.hostingView = host
        self.panel = p
    }

    private func animateExpand() {
        guard let layer = cardView?.layer else { return }
        let b = layer.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if b.width > 0 {
            layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            layer.position = CGPoint(x: padX + b.width / 2, y: padBottom + b.height)
        }
        layer.removeAllAnimations()
        layer.opacity = 1.0
        layer.transform = CATransform3DIdentity
        CATransaction.commit()

        let spring = CASpringAnimation(keyPath: "transform")
        spring.mass = 0.68
        spring.stiffness = 340
        spring.damping = 24
        spring.initialVelocity = 2.0
        spring.duration = spring.settlingDuration
        spring.fromValue = CATransform3DMakeScale(540.0 / cardW, 262.0 / cardH, 1.0)
        spring.toValue = CATransform3DIdentity
        layer.add(spring, forKey: "smartMorphIn")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.12
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "smartFadeIn")
    }

    private func startHoverTracking() {
        stopHoverTracking()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHoverBounds() }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown]) { [weak self] ev in
            MainActor.assumeIsolated {
                if ev.type == .keyDown && ev.keyCode == 53 {
                    self?.dismiss(returnToIsland: false)
                } else {
                    self?.checkHoverBounds()
                }
            }
            return ev
        }
    }

    private func stopHoverTracking() {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
    }

    private func checkHoverBounds() {
        guard isVisible, !manager.isStagePinned, let screen = activeScreen ?? NSScreen.main else { return }
        let pt = NSEvent.mouseLocation
        let topAnchor = screen.visibleFrame.maxY
        let inZone = abs(pt.x - screen.frame.midX) <= (cardW / 2 + 12) &&
                     pt.y >= (topAnchor - cardH - 14) &&
                     pt.y <= screen.frame.maxY + 2
        if !inZone {
            if hoverCloseTask == nil {
                let task = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.isVisible, !self.manager.isStagePinned else { return }
                        self.hoverCloseTask = nil
                        self.dismiss(returnToIsland: false)
                    }
                }
                hoverCloseTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20, execute: task)
            }
        } else {
            hoverCloseTask?.cancel()
            hoverCloseTask = nil
        }
    }
}
