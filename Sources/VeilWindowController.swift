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
                    // Any other key immediately wakes Touch ID / Password authentication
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

    func present() {
        guard !state.isActive else { return }
        state.isActive = true
        state.isCurtainDown = false
        state.isRevealed = false
        state.isLockedIcon = false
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
            panel.alphaValue = 1.0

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

            panels.append(panel)
        }

        // 1. Pull the glass curtain smoothly down from the top edge
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self, self.state.isActive else { return }
            self.state.isCurtainDown = true
        }

        // 2. Float in the dynamic clock card as the curtain sweeps across center
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, self.state.isActive else { return }
            self.state.isRevealed = true
        }

        // 3. Snap the lock icon shut with a tactile haptic click as the curtain lands
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { [weak self] in
            guard let self, self.state.isActive else { return }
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

        let closingPanels = panels
        panels.removeAll()

        // Wait for the glass curtain to roll cleanly back up to the top before ordering out
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.44) {
            for p in closingPanels {
                p.orderOut(nil)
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
