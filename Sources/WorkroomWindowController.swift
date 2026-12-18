import AppKit
import Combine
import QuartzCore
import SwiftUI
import WebKit

final class WorkroomFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct RoomGlassBackdrop: View {
    var body: some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .adaptiveLiquidGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

@MainActor
private final class RoomHeaderModel: ObservableObject {
    @Published var title: String = "空间工作房"
    @Published var leaderState: String = "idle"
    @Published var isPinned: Bool = false
}

private struct RoomHeaderView: View {
    @ObservedObject var model: RoomHeaderModel
    var onBack: () -> Void
    var onTogglePin: () -> Void

    @SwiftUI.State private var backHover = false
    @SwiftUI.State private var pinHover = false

    private var statusColor: Color {
        switch model.leaderState {
        case "work": return .green
        case "done": return .cyan
        case "err": return .red
        case "idle": return .orange
        default: return .secondary.opacity(0.45)
        }
    }

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            // Sculpted Apple VisionOS-style floating control pill aligned to the 540px NotchIsland footprint
            ZStack {
                HStack(spacing: 7) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(model.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 96)

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 3.5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Rooms")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.88))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(
                            Capsule().fill(Color.primary.opacity(backHover ? 0.11 : 0.06))
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { backHover = $0 }

                    Spacer()

                    Button(action: onTogglePin) {
                        Image(systemName: model.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(model.isPinned ? .orange : .secondary)
                            .frame(width: 26, height: 26)
                            .background(
                                Circle().fill(
                                    model.isPinned
                                        ? Color.orange.opacity(0.14)
                                        : Color.primary.opacity(pinHover ? 0.11 : 0.06)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { pinHover = $0 }
                    .help("固定在顶部（不自动收起）")
                }
                .padding(.horizontal, 6)
            }
            .frame(width: 508, height: 34)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.045))
                    .overlay(
                        Capsule()
                            .stroke(Color.primary.opacity(0.09), lineWidth: 0.6)
                    )
            )
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }
}

/// Dynamic-Island-styled expanded Workroom stage:
/// - Anchored directly beneath the notch with identical macOS 26 Liquid Glass backdrop
/// - Springs seamlessly from NotchIsland's 540×262 footprint -> 820×470 at 120Hz (top-center anchored)
/// - Keeps WKWebView as a pure AppKit sibling above the glass backdrop (zero macOS 26 compositor freeze!)
/// - Auto-retracts on mouse exit when unpinned, or returns smoothly to NotchIsland Rooms tab via "‹ 返回"
@MainActor
final class WorkroomWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate {
    var onReturnToIsland: (() -> Void)?

    private var panel: WorkroomFloatingPanel?
    private var cardView: NSView?
    private var webView: WKWebView?
    private let headerModel = RoomHeaderModel()
    private let manager: WorkroomManager
    private let state: IslandState

    private var isPinned: Bool = false
    private var activeFloorId: String?
    private var loadedSceneMtime: Date?
    private var isWebLoaded: Bool = false
    private var lastPushedJSON: String = ""
    private var cancellables = Set<AnyCancellable>()
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var hoverCloseTask: DispatchWorkItem?
    private var activeScreen: NSScreen?

    private let cardW: CGFloat = 820
    private let cardH: CGFloat = 470
    private let padX: CGFloat = 24
    private let padBottom: CGFloat = 28
    private let padTop: CGFloat = 4
    private let headerH: CGFloat = 48

    private var panelW: CGFloat { cardW + padX * 2 }
    private var panelH: CGFloat { cardH + padTop + padBottom }

    init(state: IslandState, manager: WorkroomManager) {
        self.state = state
        self.manager = manager
        super.init()

        manager.$rawStatusJSON
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.isVisible {
                    let currentMtime = self.manager.sceneModificationDate(for: self.activeFloorId)
                    if currentMtime != self.loadedSceneMtime {
                        self.loadActiveScene()
                        return
                    }
                }
                self.pushStateToWeb(force: false)
            }
            .store(in: &cancellables)

        manager.$forceRefreshNonce
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.loadedSceneMtime = nil
                self.lastPushedJSON = ""
                if self.isVisible {
                    self.updateHeaderTitle()
                    self.loadActiveScene()
                }
            }
            .store(in: &cancellables)
    }

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func prewarm() {
        if panel == nil {
            buildPanel()
            webView?.loadHTMLString("<!doctype html><html><body style='background:transparent'></body></html>", baseURL: nil)
        }
    }

    func show(floorId: String? = nil) {
        let targetId = floorId ?? activeFloorId ?? manager.customFloors.first?.id ?? manager.floors.first?.id
        let latestMtime = manager.sceneModificationDate(for: targetId)
        let needReload = (panel == nil) || (targetId != activeFloorId) || (latestMtime != loadedSceneMtime)
        activeFloorId = targetId
        if let tid = targetId {
            state.selectedRoomId = tid
        }

        if panel == nil {
            buildPanel()
        }
        hoverCloseTask?.cancel()
        hoverCloseTask = nil
        positionUnderNotch()
        updateHeaderTitle()
        if needReload {
            loadActiveScene()
        } else {
            pushStateToWeb(force: true)
        }

        guard let p = panel else { return }
        webView?.isHidden = false
        state.isRoomExpanded = true
        p.ignoresMouseEvents = false
        p.alphaValue = 1.0
        p.orderFrontRegardless()
        p.makeKey()
        animateExpand()
        startHoverTracking()
    }

    func toggle() {
        if isVisible {
            dismiss(returnToIsland: false)
        } else {
            show()
        }
    }

    func hide() {
        dismiss(returnToIsland: false)
    }

    private func positionUnderNotch() {
        guard let p = panel else { return }
        let pt = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pt) } ?? NSScreen.main ?? NSScreen.screens[0]
        activeScreen = screen
        let x = screen.frame.midX - panelW / 2
        let topAnchor = screen.visibleFrame.maxY
        let y = topAnchor - panelH
        p.setFrame(NSRect(x: x, y: y, width: panelW, height: panelH), display: true)
    }

    private func buildPanel() {
        let style: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]
        let p = WorkroomFloatingPanel(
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

        // Dynamic Island container card anchored at top-center (exact 4pt below menu bar like NotchIsland)
        let card = NSView(frame: NSRect(x: padX, y: padBottom, width: cardW, height: cardH))
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor.clear.cgColor
        card.layer?.cornerRadius = 28
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 0.8
        card.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor

        // Layer 0: Dedicated hardware-accelerated AppKit backdrop (locked 120Hz, matches Calendar!)
        let vfx = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: cardW, height: cardH))
        vfx.material = .popover
        vfx.blendingMode = .behindWindow
        vfx.state = .active
        vfx.autoresizingMask = [.width, .height]
        card.addSubview(vfx)

        // Layer 1: Sculpted SwiftUI VisionOS-style floating pill header (sibling above glass, never wraps WKWebView)
        let headerView = RoomHeaderView(
            model: headerModel,
            onBack: { [weak self] in self?.backClicked() },
            onTogglePin: { [weak self] in self?.togglePinClicked() }
        )
        let headerHost = NSHostingView(rootView: headerView)
        headerHost.frame = NSRect(x: 0, y: cardH - headerH, width: cardW, height: headerH)
        headerHost.wantsLayer = true
        headerHost.layer?.backgroundColor = NSColor.clear.cgColor

        // Layer 2: Pure AppKit WKWebView sibling (zero glassEffect compositor conflict!)
        let cfg = WKWebViewConfiguration()
        let web = WKWebView(frame: NSRect(x: 12, y: 12, width: cardW - 24, height: cardH - headerH - 12), configuration: cfg)
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        web.wantsLayer = true
        web.layer?.cornerRadius = 18
        web.layer?.masksToBounds = true

        card.addSubview(web)
        card.addSubview(headerHost)
        root.addSubview(card)
        p.contentView = root

        self.cardView = card
        self.webView = web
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

        // Seamless morph scale starting from NotchIsland's exact 540×262 footprint -> 820×470!
        let spring = CASpringAnimation(keyPath: "transform")
        spring.mass = 0.70
        spring.stiffness = 320
        spring.damping = 22.5
        spring.initialVelocity = 2.0
        spring.duration = spring.settlingDuration
        spring.fromValue = CATransform3DMakeScale(540.0 / cardW, 262.0 / cardH, 1.0)
        spring.toValue = CATransform3DIdentity
        layer.add(spring, forKey: "islandMorphIn")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        fade.duration = 0.12
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "roomFadeIn")
    }

    private func dismiss(returnToIsland: Bool) {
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
            // Hide remote WKWebView immediately so GPU shrinks ONLY the pure hardware glass shell at 120Hz!
            webView?.isHidden = true
            let b = layer.bounds
            if b.width > 0 && layer.anchorPoint != CGPoint(x: 0.5, y: 1.0) {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
                layer.position = CGPoint(x: padX + b.width / 2, y: padBottom + b.height)
                CATransaction.commit()
            }
            let dur: CFTimeInterval = 0.18
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) { [weak self] in
                guard let self else { return }
                self.state.isRoomExpanded = false
                self.onReturnToIsland?()
            }

            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    self?.panel?.orderOut(nil)
                    self?.panel?.ignoresMouseEvents = false
                    self?.webView?.isHidden = false
                    self?.cardView?.layer?.removeAllAnimations()
                    self?.cardView?.layer?.opacity = 1.0
                    self?.cardView?.layer?.transform = CATransform3DIdentity
                }
            }
            let shrink = CABasicAnimation(keyPath: "transform")
            shrink.fromValue = CATransform3DIdentity
            shrink.toValue = CATransform3DMakeScale(540.0 / cardW, 262.0 / cardH, 1.0)
            shrink.duration = dur
            shrink.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.9, 0.3, 1.0)
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            layer.add(shrink, forKey: "roomMorphReturn")

            let cardFade = CABasicAnimation(keyPath: "opacity")
            cardFade.fromValue = 1.0
            cardFade.toValue = 0.0
            cardFade.beginTime = CACurrentMediaTime() + 0.06
            cardFade.duration = dur - 0.06
            cardFade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            cardFade.fillMode = .forwards
            cardFade.isRemovedOnCompletion = false
            layer.add(cardFade, forKey: "roomCardFadeOut")
            CATransaction.commit()
            return
        }

        if let layer = cardView?.layer {
            let b = layer.bounds
            if b.width > 0 && layer.anchorPoint != CGPoint(x: 0.5, y: 1.0) {
                layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
                layer.position = CGPoint(x: padX + b.width / 2, y: padBottom + b.height)
            }
            let shrink = CABasicAnimation(keyPath: "transform")
            shrink.duration = 0.13
            shrink.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shrink.fromValue = CATransform3DIdentity
            shrink.toValue = CATransform3DMakeScale(0.86, 0.78, 1.0)
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            layer.add(shrink, forKey: "islandMorphOut")
        }

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            p.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.panel?.orderOut(nil)
                self?.panel?.ignoresMouseEvents = false
                self?.cardView?.layer?.removeAllAnimations()
                self?.cardView?.layer?.transform = CATransform3DIdentity
                self?.state.isRoomExpanded = false
            }
        })
    }

    private func startHoverTracking() {
        stopHoverTracking()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkHoverBounds()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown]) { [weak self] ev in
            MainActor.assumeIsolated {
                if ev.type == .keyDown && ev.keyCode == 53 { // Esc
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
        guard isVisible, !isPinned, let screen = activeScreen ?? NSScreen.main else { return }
        let pt = NSEvent.mouseLocation
        let topAnchor = screen.visibleFrame.maxY
        let inZone = abs(pt.x - screen.frame.midX) <= (cardW / 2 + 12) &&
                     pt.y >= (topAnchor - cardH - 14) &&
                     pt.y <= screen.frame.maxY + 2
        if !inZone {
            if hoverCloseTask == nil {
                let task = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self, self.isVisible, !self.isPinned else { return }
                        self.hoverCloseTask = nil
                        self.dismiss(returnToIsland: false)
                    }
                }
                hoverCloseTask = task
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: task)
            }
        } else {
            hoverCloseTask?.cancel()
            hoverCloseTask = nil
        }
    }

    private func updateHeaderTitle() {
        if let fid = activeFloorId, let fl = manager.floors.first(where: { $0.id == fid }) {
            headerModel.title = fl.title
            headerModel.leaderState = fl.leaderState
        } else {
            headerModel.title = "空间工作房"
            headerModel.leaderState = "idle"
        }
    }

    private func loadActiveScene() {
        guard let web = webView else { return }
        isWebLoaded = false
        lastPushedJSON = ""
        loadedSceneMtime = manager.sceneModificationDate(for: activeFloorId)
        let html = manager.loadSceneHTML(for: activeFloorId)
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isWebLoaded = true
        pushStateToWeb(force: true)
    }

    private func pushStateToWeb(force: Bool) {
        guard isWebLoaded, let web = webView else { return }
        let json = manager.rawStatusJSON
        guard !json.isEmpty else { return }
        if !force && json == lastPushedJSON { return }
        lastPushedJSON = json

        let jsonB64 = Data(json.utf8).base64EncodedString()
        let fidB64 = Data((activeFloorId ?? "").utf8).base64EncodedString()
        let js = """
        try {
          const dec = b => new TextDecoder().decode(Uint8Array.from(atob(b), c => c.charCodeAt(0)));
          const data = JSON.parse(dec('\(jsonB64)'));
          const fid = dec('\(fidB64)');
          const fl = (data.floors || []).find(f => f.id === fid) || (data.floors || [])[0] || null;
          if (typeof window.__DESKPET_RECEIVE__ === 'function' && fl) {
            window.__DESKPET_RECEIVE__(fl, data);
          } else if (typeof window.__DESKPET_APPLY__ === 'function') {
            window.__DESKPET_APPLY__(data, null);
          }
        } catch(e) {}
        """
        web.evaluateJavaScript(js, completionHandler: nil)
    }

    @objc private func backClicked() {
        dismiss(returnToIsland: true)
    }

    @objc private func togglePinClicked() {
        isPinned.toggle()
        headerModel.isPinned = isPinned
        if isPinned {
            hoverCloseTask?.cancel()
            hoverCloseTask = nil
        }
    }
}
