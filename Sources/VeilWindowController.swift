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

/// Holds one screen's panel + its two GPU-accelerated angled silk-pleated Liquid Glass curtain halves
private struct ScreenVeilRig {
    let panel: VeilPanel
    let halfWidth: CGFloat
    let travelDistance: CGFloat
    let leftCurtain: NSVisualEffectView
    let rightCurtain: NSVisualEffectView
    let leftTint: CALayer
    let rightTint: CALayer
    let leftPleats: CAGradientLayer
    let rightPleats: CAGradientLayer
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

    private let drapeSkew: CGFloat = 0.15 // ~8.5 deg theater curtain drape angle (/   \)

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

    /// Builds a GPU transform combining horizontal translation + theater curtain drape skew (/ or \)
    private func makeDrapeTransform(tx: CGFloat, skew: CGFloat) -> CATransform3D {
        var t = CATransform3DIdentity
        t.m21 = skew
        t.m41 = tx
        return t
    }

    private func makeCurtainHalf(frame: NSRect, seamOnRight: Bool, style: VeilStyle) -> (NSVisualEffectView, CALayer, CAGradientLayer, CALayer) {
        let blur = NSVisualEffectView(frame: frame)
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true

        let tint = CALayer()
        tint.frame = CGRect(origin: .zero, size: frame.size)
        blur.layer?.addSublayer(tint)

        // Multi-fold vertical silk-glass pleat shimmer (100% GPU CAGradientLayer, zero CPU cost)
        let pleats = CAGradientLayer()
        pleats.frame = CGRect(origin: .zero, size: frame.size)
        pleats.startPoint = CGPoint(x: 0.0, y: 0.5)
        pleats.endPoint = CGPoint(x: 1.0, y: 0.5)
        pleats.locations = [0.0, 0.10, 0.21, 0.33, 0.46, 0.58, 0.70, 0.81, 0.91, 0.97, 1.0]
        pleats.opacity = 0.92
        blur.layer?.addSublayer(pleats)

        // Crisp luminous inner glass edge along the meeting seam
        let seam = CALayer()
        seam.frame = CGRect(
            x: seamOnRight ? frame.width - 2.0 : 0,
            y: 0,
            width: 2.0,
            height: frame.height
        )
        blur.layer?.addSublayer(seam)

        applyStyle(style, to: blur, tint: tint, pleats: pleats, seam: seam)
        return (blur, tint, pleats, seam)
    }

    private func applyStyle(_ style: VeilStyle, to blur: NSVisualEffectView, tint: CALayer, pleats: CAGradientLayer, seam: CALayer) {
        switch style {
        case .frostedLight:
            blur.appearance = NSAppearance(named: .vibrantLight)
            blur.material = .fullScreenUI
            tint.backgroundColor = NSColor(white: 1.0, alpha: 0.50).cgColor
            let hi = NSColor(white: 1.0, alpha: 0.52).cgColor
            let mid = NSColor(white: 0.90, alpha: 0.08).cgColor
            let sh = NSColor(red: 0.62, green: 0.68, blue: 0.78, alpha: 0.26).cgColor
            pleats.colors = [mid, sh, hi, sh, hi, mid, sh, hi, sh, hi, mid]
            seam.backgroundColor = NSColor(white: 1.0, alpha: 0.78).cgColor

        case .obsidian:
            blur.appearance = NSAppearance(named: .vibrantDark)
            blur.material = .fullScreenUI
            tint.backgroundColor = NSColor(white: 0.0, alpha: 0.54).cgColor
            let hi = NSColor(white: 1.0, alpha: 0.16).cgColor
            let mid = NSColor(white: 0.15, alpha: 0.04).cgColor
            let sh = NSColor(white: 0.0, alpha: 0.44).cgColor
            pleats.colors = [mid, sh, hi, sh, hi, mid, sh, hi, sh, hi, mid]
            seam.backgroundColor = NSColor(white: 1.0, alpha: 0.28).cgColor

        case .aurora:
            blur.appearance = NSAppearance(named: .vibrantDark)
            blur.material = .fullScreenUI
            tint.backgroundColor = NSColor(red: 0.05, green: 0.07, blue: 0.14, alpha: 0.60).cgColor
            let hi = NSColor(red: 0.62, green: 0.78, blue: 1.0, alpha: 0.22).cgColor
            let mid = NSColor(red: 0.25, green: 0.30, blue: 0.52, alpha: 0.06).cgColor
            let sh = NSColor(red: 0.02, green: 0.03, blue: 0.08, alpha: 0.45).cgColor
            pleats.colors = [mid, sh, hi, sh, hi, mid, sh, hi, sh, hi, mid]
            seam.backgroundColor = NSColor(red: 0.60, green: 0.78, blue: 1.0, alpha: 0.38).cgColor
        }
    }

    private func applyStyleToCurtains(_ style: VeilStyle) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.28)
        for rig in rigs {
            applyStyle(style, to: rig.leftCurtain, tint: rig.leftTint, pleats: rig.leftPleats, seam: rig.leftSeam)
            applyStyle(style, to: rig.rightCurtain, tint: rig.rightTint, pleats: rig.rightPleats, seam: rig.rightSeam)
        }
        CATransaction.commit()
    }

    func present() {
        guard !state.isActive else { return }
        state.isActive = true
        state.isCurtainDown = true
        state.isRevealed = false
        state.lockPhase = .open
        state.sealPulse = false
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

            // Strictly keep NSVisualEffectView within screen bounds (0...size.width) so WindowServer
            // never samples out-of-bounds black pixels on the right/left display edge!
            let (leftCurtain, leftTint, leftPleats, leftSeam) = makeCurtainHalf(
                frame: NSRect(x: 0, y: 0, width: halfW, height: size.height),
                seamOnRight: true,
                style: state.style
            )
            let (rightCurtain, rightTint, rightPleats, rightSeam) = makeCurtainHalf(
                frame: NSRect(x: halfW, y: 0, width: size.width - halfW, height: size.height),
                seamOnRight: false,
                style: state.style
            )
            root.addSubview(leftCurtain)
            root.addSubview(rightCurtain)

            // Lightweight SwiftUI foreground (dynamic clock card + bottom pill)
            let overlayView = VeilOverlayView(state: state, isPrimaryScreen: isPrimary) { [weak self] in
                self?.requestUnlock()
            }
            let hosting = NSHostingView(rootView: overlayView)
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.wantsLayer = true
            hosting.layer?.drawsAsynchronously = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            root.addSubview(hosting)

            panel.contentView = root
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            if isPrimary {
                panel.makeKey()
                NSApp.activate(ignoringOtherApps: true)
            }

            // Locked 120Hz GPU CoreAnimation: angled theater curtains (/   \) sweep inward & settle vertically
            let timing = CAMediaTimingFunction(controlPoints: 0.19, 1.0, 0.22, 1.0)
            let duration: CFTimeInterval = 0.56
            // Generous travel distance accounting for drapeSkew overhang at top corners so curtains clear the screen 100%
            let travel = halfW + ceil(drapeSkew * size.height * 0.6) + 120

            let leftStart = makeDrapeTransform(tx: -travel, skew: drapeSkew)
            let rightStart = makeDrapeTransform(tx: travel, skew: -drapeSkew)

            let leftAnim = CABasicAnimation(keyPath: "transform")
            leftAnim.fromValue = NSValue(caTransform3D: leftStart)
            leftAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            leftAnim.duration = duration
            leftAnim.timingFunction = timing
            leftCurtain.layer?.add(leftAnim, forKey: "curtainCloseLeft")

            let rightAnim = CABasicAnimation(keyPath: "transform")
            rightAnim.fromValue = NSValue(caTransform3D: rightStart)
            rightAnim.toValue = NSValue(caTransform3D: CATransform3DIdentity)
            rightAnim.duration = duration
            rightAnim.timingFunction = timing
            rightCurtain.layer?.add(rightAnim, forKey: "curtainCloseRight")

            // Synchronized GPU pleat & seam relaxation: pleats smoothly unfurl *during* the 0.56s glide (zero sudden pop at the end!)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            leftPleats.opacity = 0.14
            rightPleats.opacity = 0.14
            leftSeam.opacity = 0.0
            rightSeam.opacity = 0.0
            CATransaction.commit()

            let pleatRelax = CABasicAnimation(keyPath: "opacity")
            pleatRelax.fromValue = 0.85
            pleatRelax.toValue = 0.14
            pleatRelax.duration = duration
            pleatRelax.timingFunction = timing
            leftPleats.add(pleatRelax, forKey: "pleatRelaxL")
            rightPleats.add(pleatRelax, forKey: "pleatRelaxR")

            let seamFade = CABasicAnimation(keyPath: "opacity")
            seamFade.fromValue = 0.88
            seamFade.toValue = 0.0
            seamFade.duration = duration
            seamFade.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0.0, 0.25, 1.0)
            leftSeam.add(seamFade, forKey: "seamFadeL")
            rightSeam.add(seamFade, forKey: "seamFadeR")

            rigs.append(ScreenVeilRig(
                panel: panel,
                halfWidth: halfW,
                travelDistance: travel,
                leftCurtain: leftCurtain,
                rightCurtain: rightCurtain,
                leftTint: leftTint,
                rightTint: rightTint,
                leftPleats: leftPleats,
                rightPleats: rightPleats,
                leftSeam: leftSeam,
                rightSeam: rightSeam
            ))
        }

        // 1. Float in the clock card & begin spinning the optical lock ring as curtains converge
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
            guard let self, self.state.isActive else { return }
            self.state.isRevealed = true
            self.state.lockPhase = .sealing
        }

        // 2. Curtains kiss at center: emit vertical optical seal pulse & snap shackle shut with tactile feedback
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.46) { [weak self] in
            guard let self, self.state.isActive else { return }
            self.state.sealPulse = true
            self.state.lockPhase = .locked
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) { [weak self] in
                self?.state.sealPulse = false
            }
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
        state.lockPhase = .unlocked
        state.isAuthenticating = false
        state.stopClock()
        releaseNoDisplaySleep()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)

        let closingRigs = rigs
        rigs.removeAll()

        // Brief 0.16s emerald unlock beat (shackle lifts & glows green), then sweep curtains 100% off-screen
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            self?.state.isRevealed = false
            self?.state.isCurtainDown = false

            let timing = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
            let duration: CFTimeInterval = 0.44
            let skew = self?.drapeSkew ?? 0.17

            for rig in closingRigs {
                let travel = rig.travelDistance
                let leftEnd = self?.makeDrapeTransform(tx: -travel, skew: skew) ?? CATransform3DMakeTranslation(-travel, 0, 0)
                let rightEnd = self?.makeDrapeTransform(tx: travel, skew: -skew) ?? CATransform3DMakeTranslation(travel, 0, 0)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                rig.leftSeam.opacity = 0.85
                rig.rightSeam.opacity = 0.85
                rig.leftPleats.opacity = 0.85
                rig.rightPleats.opacity = 0.85
                rig.leftCurtain.layer?.transform = leftEnd
                rig.rightCurtain.layer?.transform = rightEnd
                CATransaction.commit()

                let pleatGather = CABasicAnimation(keyPath: "opacity")
                pleatGather.fromValue = 0.14
                pleatGather.toValue = 0.85
                pleatGather.duration = duration
                pleatGather.timingFunction = timing
                rig.leftPleats.add(pleatGather, forKey: "pleatGatherL")
                rig.rightPleats.add(pleatGather, forKey: "pleatGatherR")

                let seamAppear = CABasicAnimation(keyPath: "opacity")
                seamAppear.fromValue = 0.0
                seamAppear.toValue = 0.85
                seamAppear.duration = duration * 0.6
                seamAppear.timingFunction = timing
                rig.leftSeam.add(seamAppear, forKey: "seamAppearL")
                rig.rightSeam.add(seamAppear, forKey: "seamAppearR")

                let leftOpen = CABasicAnimation(keyPath: "transform")
                leftOpen.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
                leftOpen.toValue = NSValue(caTransform3D: leftEnd)
                leftOpen.duration = duration
                leftOpen.timingFunction = timing
                rig.leftCurtain.layer?.add(leftOpen, forKey: "curtainOpenLeft")

                let rightOpen = CABasicAnimation(keyPath: "transform")
                rightOpen.fromValue = NSValue(caTransform3D: CATransform3DIdentity)
                rightOpen.toValue = NSValue(caTransform3D: rightEnd)
                rightOpen.duration = duration
                rightOpen.timingFunction = timing
                rig.rightCurtain.layer?.add(rightOpen, forKey: "curtainOpenRight")
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.04) {
                for rig in closingRigs {
                    rig.panel.orderOut(nil)
                }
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
