import AppKit
import Carbon.HIToolbox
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

@MainActor
final class VeilWindowController {
    let state: VeilState
    private var panels: [VeilPanel] = []
    private var localKeyMonitor: Any?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasSleepAssertion: Bool = false

    init(state: VeilState) {
        self.state = state
        registerGlobalHotKey()
        installLocalKeyMonitor()
    }

    /// Registers Control + Option + Space via Carbon (works globally with zero Accessibility prompts)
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
                case 53, 36, 49: // Esc, Return, Space -> prompt Touch ID / Password unlock
                    self.requestUnlock()
                    return true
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
                    return false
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

    func present() {
        guard !state.isActive else { return }
        state.isActive = true
        state.isRevealed = false
        state.isAuthenticating = false
        state.isHoveringControls = false
        state.startClock()
        acquireNoDisplaySleep()
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)

        for p in panels { p.orderOut(nil) }
        panels.removeAll()

        let cursor = NSEvent.mouseLocation
        let primaryScreen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main ?? NSScreen.screens.first

        // Above menu bar, Dock, and NotchIsland, yet strictly below macOS Touch ID / Password auth dialog
        let veilLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 2)

        for screen in NSScreen.screens {
            let isPrimary = (screen == primaryScreen)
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
            panel.alphaValue = 0

            let view = VeilOverlayView(state: state, isPrimaryScreen: isPrimary) { [weak self] in
                self?.requestUnlock()
            }
            let hosting = NSHostingView(rootView: view)
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            panel.contentView = hosting

            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            if isPrimary {
                panel.makeKey()
                NSApp.activate(ignoringOtherApps: true)
            }

            // Silky Apple expo-out curtain dissolve (no harsh full-screen scale jump)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.46
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().alphaValue = 1.0
            }

            panels.append(panel)
        }

        // Staggered clock card + bottom pill float-in right as the mist settles
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            guard let self, self.state.isActive else { return }
            self.state.isRevealed = true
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
        state.isRevealed = false
        state.isAuthenticating = false
        state.stopClock()
        releaseNoDisplaySleep()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        let closingPanels = panels
        panels.removeAll()

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.36
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 0.2, 1.0)
            for p in closingPanels {
                p.animator().alphaValue = 0.0
            }
        }, completionHandler: {
            Task { @MainActor in
                for p in closingPanels {
                    p.orderOut(nil)
                }
            }
        })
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
