import AppKit
import Carbon.HIToolbox
import Combine
import IOKit.pwr_mgt
import LocalAuthentication
import QuartzCore
import SwiftUI

final class VeilPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Zero-permission Carbon global hotkey bridge (Control + Option + Space)
private func veilHotKeyHandler(
    nextHandler: EventHandlerCallRef?,
    event: EventRef?,
    userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let userData else { return noErr }
    let controller = Unmanaged<VeilWindowController>.fromOpaque(userData).takeUnretainedValue()
    DispatchQueue.main.async {
        MainActor.assumeIsolated {
            controller.toggleOrUnlock()
        }
    }
    return noErr
}

/// Holds one screen's panel + its two GPU-accelerated left/right frosted curtain panels
private struct ScreenVeilRig {
    let panel: VeilPanel
    let halfWidth: CGFloat
    let leftCurtain: NSVisualEffectView
    let rightCurtain: NSVisualEffectView
    let leftTint: CALayer
    let rightTint: CALayer
    let leftSeam: CALayer
    let rightSeam: CALayer
}

@MainActor
final class VeilWindowController {
    let state: VeilState
    private var rigs: [ScreenVeilRig] = []
    private var localKeyMonitor: Any?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion: Bool = false
    private var styleCancellable: AnyCancellable?

    init(state: VeilState) {
        self.state = state
        registerGlobalHotKey()
        installLocalKeyMonitor()

        styleCancellable = state.$style.sink { [weak self] newStyle in
            self?.applyStyleToCurtains(newStyle)
        }
    }

    private func registerGlobalHotKey() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            veilHotKeyHandler,
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x5645494C), id: 1) // 'VEIL'
        let modifiers: UInt32 = UInt32(controlKey | optionKey)
        RegisterEventHotKey(
            UInt32(kVK_Space),
            modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    private func installLocalKeyMonitor() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] ev in
            let keyCode = ev.keyCode
            let handled: Bool = MainActor.assumeIsolated {
                guard let self, self.state.isActive else { return false }
                switch keyCode {
                case 18: // 1 -> Frost
                    withAnimation(.easeInOut(duration: 0.25)) { self.state.style = .frostedLight }
                    return true
                case 19: // 2 -> Obsidian
                    withAnimation(.easeInOut(duration: 0.25)) { self.state.style = .obsidian }
                    return true
                case 20: // 3 -> Aurora
                    withAnimation(.easeInOut(duration: 0.25)) { self.state.style = .aurora }
                    return true
                default:
                    self.requestUnlock()
                    return true
                }
            }
            return handled ? nil : ev
        })
    }

    func toggleOrUnlock() {
        if state.isActive {
            requestUnlock()
        } else {
            present()
        }
    }

    private func makeCurtainHalf(frame: NSRect, seamOnRight: Bool, style: VeilStyle) -> (NSVisualEffectView, CALayer, CALayer) {
        let blur = NSVisualEffectView(frame: frame)
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true

        let tint = CALayer()
        tint.frame = CGRect(origin: .zero, size: frame.size)
        blur.layer?.addSublayer(tint)

        let seam = CALayer()
        seam.frame = CGRect(
            x: seamOnRight ? frame.width - 1.5 : 0,
            y: 0,
            width: 1.5,
            height: frame.height
        )
        blur.layer?.addSublayer(seam)

        applyStyle(style, to: blur, tint: tint, seam: seam)
        return (blur, tint, seam)
    }

    private func applyStyle(_ style: VeilStyle, to blur: NSVisualEffectView, tint: CALayer, seam: CALayer) {
        switch style {
        case .frostedLight:
            blur.appearance = NSAppearance(named: .vibrantLight)
            blur.material = .fullScreenUI
            tint.backgroundColor = NSColor(white: 1.0, alpha: 0.54).cgColor
            seam.backgroundColor = NSColor(white: 1.0, alpha: 0.70).cgColor
        case .obsidian:
            blur.appearance = NSAppearance(named: .vibrantDark)
            blur.material = .fullScreenUI
            tint.backgroundColor = NSColor(white: 0.0, alpha: 0.56).cgColor
            seam.backgroundColor = NSColor(white: 1.0, alpha: 0.22).cgColor
        case .aurora:
            blur.appearance = NSAppearance(named: .vibrantDark)
            blur.material = .fullScreenUI
            tint.backgroundColor = NSColor(red: 0.06, green: 0.07, blue: 0.13, alpha: 0.62).cgColor
            seam.backgroundColor = NSColor(red: 0.55, green: 0.72, blue: 1.0, alpha: 0.30).cgColor
        }
    }

    private func applyStyleToCurtains(_ style: VeilStyle) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.28)
        for rig in rigs {
            applyStyle(style, to: rig.leftCurtain, tint: rig.leftTint, seam: rig.leftSeam)
            applyStyle(style, to: rig.rightCurtain, tint: rig.rightTint, seam: rig.rightSeam)
        }
        CATransaction.commit()
    }

    func present() {
        guard !state.isActive else { return }
        state.isActive = true
        state.isCurtainDown = true
        state.isRevealed = false
        state.isLockedIcon = false
        state.isAuthenticating = false
        state.isHoveringControls = false
        state.startClock()
        acquireNoDisplaySleep()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)

        for rig in rigs { rig.panel.orderOut(nil) }
        rigs.removeAll()

        let cursor = NSEvent.mouseLocation
        let primaryScreen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main ?? NSScreen.screens.first
        let veilLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)

        for screen in NSScreen.screens {
            let isPrimary = (screen == primaryScreen)
            let size = screen.frame.size
            let halfW = ceil(size.width / 2.0)

            let panel = VeilPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = veilLevel
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.alphaValue = 1.0

            let root = NSView(frame: NSRect(origin: .zero, size: size))
            root.wantsLayer = true
            root.layer?.backgroundColor = NSColor.clear.cgColor
            root.layer?.masksToBounds = true

            // Left & right GPU-composited Liquid Glass curtain halves
            let (leftCurtain, leftTint, leftSeam) = makeCurtainHalf(
                frame: NSRect(x: 0, y: 0, width: halfW, height: size.height),
                seamOnRight: true,
                style: state.style
            )
            let (rightCurtain, rightTint, rightSeam) = makeCurtainHalf(
                frame: NSRect(x: halfW, y: 0, width: size.width - halfW, height: size.height),
                seamOnRight: false,
                style: state.style
            )
            root.addSubview(leftCurtain)
            root.addSubview(rightCurtain)

            // Lightweight SwiftUI foreground (clock card + bottom pill)
            let overlayView = VeilOverlayView(state: state, isPrimaryScreen: isPrimary) { [weak self] in
                self?.requestUnlock()
            }
            let hosting = NSHostingView(rootView: overlayView)
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            root.addSubview(hosting)

            panel.contentView = root
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            if isPrimary {
                panel.makeKey()
                NSApp.activate(ignoringOtherApps: true)
            }

            // Locked 120Hz GPU CoreAnimation: sweep left & right curtains inward to meet seamlessly at center!
            let timing = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            let duration: CFTimeInterval = 0.42

            let leftAnim = CABasicAnimation(keyPath: "transform.translation.x")
            leftAnim.fromValue = -halfW
            leftAnim.toValue = 0.0
            leftAnim.duration = duration
            leftAnim.timingFunction = timing
            leftCurtain.layer?.add(leftAnim, forKey: "curtainCloseLeft")

            let rightAnim = CABasicAnimation(keyPath: "transform.translation.x")
            rightAnim.fromValue = halfW
            rightAnim.toValue = 0.0
            rightAnim.duration = duration
            rightAnim.timingFunction = timing
            rightCurtain.layer?.add(rightAnim, forKey: "curtainCloseRight")

            rigs.append(ScreenVeilRig(
                panel: panel,
                halfWidth: halfW,
                leftCurtain: leftCurtain,
                rightCurtain: rightCurtain,
                leftTint: leftTint,
                rightTint: rightTint,
                leftSeam: leftSeam,
                rightSeam: rightSeam
            ))
        }

        // Fade out the center seam right after both halves meet, and float in the dynamic clock
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, self.state.isActive else { return }
            self.state.isRevealed = true
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.40) { [weak self] in
            guard let self, self.state.isActive else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.20)
            for rig in self.rigs {
                rig.leftSeam.opacity = 0.0
                rig.rightSeam.opacity = 0.0
            }
            CATransaction.commit()
            self.state.isLockedIcon = true
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Requires Touch ID or Mac login password via LocalAuthentication before unveiling
    func requestUnlock() {
        guard state.isActive, !state.isAuthenticating else { return }
        state.isAuthenticating = true

        let context = LAContext()
        context.localizedFallbackTitle = "Use Password"
        let reason = "Authenticate with Touch ID or your Mac password to unveil your screen."
        var error: NSError?

        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.state.isAuthenticating = false
                        if success {
                            self.dismiss()
                        }
                    }
                }
            }
        } else {
            state.isAuthenticating = false
            dismiss()
        }
    }

    private func dismiss() {
        guard state.isActive else { return }
        state.isActive = false
        state.isLockedIcon = false
        state.isRevealed = false
        state.isCurtainDown = false
        state.isAuthenticating = false
        state.stopClock()
        releaseNoDisplaySleep()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        let closingRigs = rigs
        rigs.removeAll()

        let timing = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
        let duration: CFTimeInterval = 0.36

        for rig in closingRigs {
            rig.leftSeam.opacity = 1.0
            rig.rightSeam.opacity = 1.0

            // Commit final off-screen transform so there is zero snap-back at animation end
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rig.leftCurtain.layer?.transform = CATransform3DMakeTranslation(-rig.halfWidth, 0, 0)
            rig.rightCurtain.layer?.transform = CATransform3DMakeTranslation(rig.halfWidth, 0, 0)
            CATransaction.commit()

            let leftOpen = CABasicAnimation(keyPath: "transform.translation.x")
            leftOpen.fromValue = 0.0
            leftOpen.toValue = -rig.halfWidth
            leftOpen.duration = duration
            leftOpen.timingFunction = timing
            rig.leftCurtain.layer?.add(leftOpen, forKey: "curtainOpenLeft")

            let rightOpen = CABasicAnimation(keyPath: "transform.translation.x")
            rightOpen.fromValue = 0.0
            rightOpen.toValue = rig.halfWidth
            rightOpen.duration = duration
            rightOpen.timingFunction = timing
            rig.rightCurtain.layer?.add(rightOpen, forKey: "curtainOpenRight")
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.03) {
            for rig in closingRigs {
                rig.panel.orderOut(nil)
            }
        }
    }

    private func acquireNoDisplaySleep() {
        guard !hasSleepAssertion else { return }
        let reason = "NotchIsland Privacy Veil active (keep display awake)" as CFString
        let res = IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason,
            &sleepAssertionID
        )
        if res == kIOReturnSuccess {
            hasSleepAssertion = true
        }
    }

    private func releaseNoDisplaySleep() {
        guard hasSleepAssertion else { return }
        IOPMAssertionRelease(sleepAssertionID)
        sleepAssertionID = 0
        hasSleepAssertion = false
    }

    deinit {
        if hasSleepAssertion {
            IOPMAssertionRelease(sleepAssertionID)
        }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
        if let hk = hotKeyRef { UnregisterEventHotKey(hk) }
        if let eh = eventHandlerRef { RemoveEventHandler(eh) }
    }
}
