import AppKit
import QuartzCore
import SwiftUI

final class CalendarIslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleStandardEditKeyEquivalent(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

/// Dynamic Island Full-Month Calendar Stage (pure SwiftUI Liquid Glass, 860×540, 120Hz spring morph from NotchIsland!)
@MainActor
final class CalendarWindowController: NSObject, NSWindowDelegate {
    var onReturnToIsland: (() -> Void)?

    private var panel: CalendarIslandPanel?
    private var cardView: NSView?
    private weak var hostingView: NSView?
    private let calendarManager: CalendarManager
    private let state: IslandState

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hoverCloseTask: DispatchWorkItem?
    private var activeScreen: NSScreen?

    private var cardW: CGFloat = 1080
    private var cardH: CGFloat = 680
    private let padX: CGFloat = 24
    private let padBottom: CGFloat = 28
    private let padTop: CGFloat = 4

    private var panelW: CGFloat { cardW + padX * 2 }
    private var panelH: CGFloat { cardH + padTop + padBottom }

    init(state: IslandState, calendarManager: CalendarManager) {
        self.state = state
        self.calendarManager = calendarManager
        super.init()
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func toggle() {
        if isVisible {
            dismiss(returnToIsland: false)
        } else {
            show()
        }
    }

    func prewarm() {
        if panel == nil {
            buildPanel()
            positionUnderNotch()
            panel?.contentView?.layoutSubtreeIfNeeded()
            // Silently allocate Metal/CoreAnimation backing store once off-opacity so first open is 0ms stutter
            if let p = panel {
                p.alphaValue = 0.0
                p.ignoresMouseEvents = true
                p.orderBack(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self, !self.state.isRoomExpanded, let p = self.panel else { return }
                    p.orderOut(nil)
                    p.alphaValue = 1.0
                    p.ignoresMouseEvents = false
                }
            }
        }
    }

    func show() {
        if panel == nil {
            buildPanel()
        }
        hoverCloseTask?.cancel()
        hoverCloseTask = nil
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
            // Direct & decisive collapse: big shell zips inward in 0.09s while NotchIsland immediately catches momentum with 0.7× Q-tan!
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
            layer.add(zip, forKey: "calZipOut")

            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1.0
            fade.toValue = 0.0
            fade.duration = dur
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            fade.fillMode = .forwards
            fade.isRemovedOnCompletion = false
            layer.add(fade, forKey: "calCardFadeOut")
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
            layer.add(fade, forKey: "calFadeOut")

            let slide = CABasicAnimation(keyPath: "transform.translation.y")
            slide.fromValue = 0.0
            slide.toValue = 12.0
            slide.duration = 0.12
            slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
            slide.fillMode = .forwards
            slide.isRemovedOnCompletion = false
            layer.add(slide, forKey: "calSlideOut")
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
        let maxW = max(920, min(1140, screen.visibleFrame.width - 64))
        let maxH = max(580, min(720, screen.visibleFrame.height - 64))
        cardW = maxW
        cardH = maxH
        let x = screen.frame.midX - panelW / 2
        let topAnchor = screen.visibleFrame.maxY
        let y = topAnchor - panelH
        let target = NSRect(x: x, y: y, width: panelW, height: panelH)
        // Avoid redundant synchronous display:true redraw right before the expand animation!
        if abs(p.frame.origin.x - target.origin.x) > 0.5 ||
           abs(p.frame.origin.y - target.origin.y) > 0.5 ||
           abs(p.frame.size.width - target.size.width) > 0.5 ||
           abs(p.frame.size.height - target.size.height) > 0.5 {
            p.setFrame(target, display: false)
        }
    }

    private func buildPanel() {
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        let p = CalendarIslandPanel(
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

        // Dedicated hardware-accelerated AppKit backdrop sibling (same 120Hz architecture as WorkroomWindowController!)
        let vfx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: cardW, height: cardH))
        vfx.material = .popover
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.autoresizingMask = [.width, .height]
        card.addSubview(vfx)

        let swiftView = FullMonthCalendarView(
            cal: calendarManager,
            onBack: { [weak self] in self?.dismiss(returnToIsland: true) },
            onTogglePin: { [weak self] in
                guard let self else { return }
                self.calendarManager.isFullCalendarPinned.toggle()
                if self.calendarManager.isFullCalendarPinned {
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
        let scaleFactor = (activeScreen ?? NSScreen.main)?.backingScaleFactor ?? 2.0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if b.width > 0 {
            layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
            layer.position = CGPoint(x: padX + b.width / 2, y: padBottom + b.height)
        }
        layer.removeAllAnimations()
        layer.opacity = 1.0
        layer.transform = CATransform3DIdentity
        // Rasterize ONLY the SwiftUI hosting layer during the 0.35s scale morph (NSVisualEffectView stays live)
        // so CoreAnimation scales one flat GPU texture at locked 120Hz with zero text re-rasterization!
        if let hostLayer = hostingView?.layer {
            hostLayer.rasterizationScale = scaleFactor
            hostLayer.shouldRasterize = true
        }
        CATransaction.commit()

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                self?.hostingView?.layer?.shouldRasterize = false
            }
        }
        let spring = CASpringAnimation(keyPath: "transform")
        spring.mass = 0.66
        spring.stiffness = 360
        spring.damping = 25
        spring.initialVelocity = 2.2
        spring.duration = spring.settlingDuration
        spring.fromValue = CATransform3DMakeScale(540.0 / cardW, 262.0 / cardH, 1.0)
        spring.toValue = CATransform3DIdentity
        layer.add(spring, forKey: "calMorphIn")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.11
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "calFadeIn")
        CATransaction.commit()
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
        guard isVisible, !calendarManager.isFullCalendarPinned, let screen = activeScreen ?? NSScreen.main else { return }
        let pt = NSEvent.mouseLocation
        let topAnchor = screen.visibleFrame.maxY
        let inZone = abs(pt.x - screen.frame.midX) <= (cardW / 2 + 12) &&
                     pt.y >= (topAnchor - cardH - 14) &&
                     pt.y <= screen.frame.maxY + 2
        if !inZone {
            if hoverCloseTask == nil {
                let task = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.isVisible, !self.calendarManager.isFullCalendarPinned else { return }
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
