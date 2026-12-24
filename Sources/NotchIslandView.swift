import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct NotchShape: Shape {
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(bottomRadius, rect.height / 2, rect.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}

struct LegacyVisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

extension View {
    /// Uses native macOS 26 Liquid Glass as a background layer (never wrapping WKWebView/child remote layers inside glassEffect!).
    @ViewBuilder
    func adaptiveLiquidGlass<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26.0, *) {
            self.background(
                Color.clear
                    .glassEffect(.regular, in: shape)
                    .allowsHitTesting(false)
            )
        } else {
            self.background(
                LegacyVisualEffectBlur(material: .popover, blendingMode: .behindWindow)
                    .clipShape(shape)
                    .overlay(
                        shape.stroke(Color.primary.opacity(0.14), lineWidth: 0.8)
                    )
                    .allowsHitTesting(false)
            )
        }
    }
}

struct HoverPreviewCard: View {
    @ObservedObject var state: IslandState

    var body: some View {
        Group {
            if let img = state.hoveredPreviewImage {
                VStack(spacing: 8) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if !state.hoveredPreviewTitle.isEmpty {
                        Text(state.hoveredPreviewTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(12)
                .frame(width: 326, height: 262)
                .adaptiveLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            } else if let task = state.hoveredTask {
                VStack(alignment: .leading, spacing: 10) {
                    // Header: Status + Title + Project
                    HStack(spacing: 7) {
                        Circle()
                            .fill(task.isRunning ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(task.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Spacer()
                        Text(task.isRunning ? "Running" : "Background")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(task.isRunning ? .green : .orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill((task.isRunning ? Color.green : Color.orange).opacity(0.14)))
                    }

                    Text("Workspace · \(task.project)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)

                    // Recent Tool Actions
                    if !task.recentActions.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Recent Actions")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.secondary)
                            ForEach(task.recentActions, id: \.self) { act in
                                HStack(spacing: 5) {
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(.blue)
                                    Text(act)
                                        .font(.system(size: 11))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
                    }

                    // Live Thinking / Latest Output
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latest Thinking")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)
                        Text(task.detailThinking.isEmpty ? task.tickerText : task.detailThinking)
                            .font(.system(size: 11.5))
                            .foregroundColor(.primary.opacity(0.9))
                            .lineLimit(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .frame(width: 326, height: 262, alignment: .topLeading)
                .adaptiveLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }
}

struct NotchIslandView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var monitor: AntigravityMonitor
    @ObservedObject var workrooms: WorkroomManager
    @ObservedObject var calendar: CalendarManager
    @ObservedObject var network: NetworkMonitor
    @ObservedObject var smartFiles: SmartFileManager
    @ObservedObject var prompts: PromptVaultManager

    private var primaryFg: Color { .primary }
    private var secondaryFg: Color { .secondary }
    private var cardFill: Color { Color.primary.opacity(0.055) }

    var body: some View {
        VStack(spacing: 0) {
            // Unified Liquid Glass design for BOTH MacBook built-in screen & external monitors
            ZStack(alignment: .top) {
                // Privacy-first collapsed state: gentle delayed bloom-in after panel retracts (zero black brick!)
                let hasRunning = monitor.activeTasks.contains { $0.isRunning }
                let hasBg = !monitor.activeTasks.isEmpty
                Capsule()
                    .fill(
                        hasRunning
                            ? Color.green.opacity(0.65)
                            : (hasBg ? Color.orange.opacity(0.55) : Color.primary.opacity(0.18))
                    )
                    .frame(width: 40, height: 3.5)
                    .padding(.top, 2)
                    .scaleEffect(x: state.isExpanded ? 0.35 : 1.0, y: 1.0, anchor: .center)
                    .opacity(state.isExpanded ? 0 : 1)
                    .animation(
                        state.isExpanded
                            ? .easeOut(duration: 0.1)
                            : .spring(response: 0.28, dampingFraction: 0.82).delay(0.11),
                        value: state.isExpanded
                    )
                    .allowsHitTesting(false)

                // Expanded Adaptive Liquid Glass Island (pure SwiftUI, rock-solid 120Hz)
                expandedContent
                    .frame(width: 540, height: 262)
                    .adaptiveLiquidGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.top, 4)
                    .offset(y: (state.isExpanded || state.instantExpand) ? 0 : -10)
                    .opacity(state.isExpanded ? 1 : 0)
                    .animation(
                        state.instantExpand
                            ? nil
                            : .easeOut(duration: state.isExpanded ? 0.16 : 0.14),
                        value: state.isExpanded
                    )
                    .allowsHitTesting(state.isExpanded)
            }
            .onDrop(of: [.fileURL], isTargeted: $state.isDropTargeted) { providers in
                handleDrop(providers: providers)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.clear)
    }

    // MARK: - Always-On Live Thinking Capsule (Codex-style live task + CoT, pure Apple Liquid Glass)
    private var alwaysOnStatusPill: some View {
        let active = monitor.activeTasks
        let task = monitor.primaryTask
        let dotColor: Color = {
            guard let t = task else { return .secondary.opacity(0.5) }
            if t.isRunning { return .green }
            if t.isBackgroundActive { return .orange }
            return .secondary.opacity(0.55)
        }()

        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(dotColor.opacity(0.22))
                    .frame(width: 18, height: 18)
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
            }

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text(task?.title ?? "Idle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(primaryFg)
                        .lineLimit(1)

                    if let proj = task?.project, !proj.isEmpty {
                        Text(proj)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(secondaryFg)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)

                    if active.count > 1 {
                        Text("+\(active.count - 1)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(primaryFg)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(cardFill))
                    }
                }

                Text(task?.tickerText ?? "Hover to expand · Drop files to stash")
                    .font(.system(size: 10.5))
                    .foregroundColor(secondaryFg)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            if !state.stashedFiles.isEmpty {
                Divider().frame(height: 18)
                HStack(spacing: 3) {
                    Image(systemName: "tray.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.blue)
                    Text("\(state.stashedFiles.count)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundColor(primaryFg)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(width: 326, height: 44)
        .adaptiveLiquidGlass(in: Capsule())
        .onTapGesture {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                state.isExpanded = true
            }
        }
    }

    // MARK: - Collapsed Wings (MacBook Physical Notch)
    private var notchedCollapsedWings: some View {
        let active = monitor.activeTasks
        let runningCount = active.filter { $0.isRunning }.count
        return HStack {
            HStack(spacing: 4) {
                Circle()
                    .fill(runningCount > 0 ? Color.green : (active.isEmpty ? Color.white.opacity(0.35) : Color.orange))
                    .frame(width: 6, height: 6)
                Text(active.isEmpty ? "Idle" : "\(active.count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.white.opacity(0.9))
            }
            .padding(.leading, 12)

            Spacer()

            HStack(spacing: 4) {
                if !state.stashedFiles.isEmpty {
                    Image(systemName: "tray.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.blue)
                    Text("\(state.stashedFiles.count)")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundColor(.white.opacity(0.9))
                }
            }
            .padding(.trailing, 12)
        }
        .frame(height: state.notchHeight)
    }

    // MARK: - Expanded Island: Pinned Antigravity Live Strip + Shelf / Clipboard
    private var expandedContent: some View {
        VStack(spacing: 10) {
            // Header: Tabs + Toast + Pin
            HStack(spacing: 2) {
                ForEach(IslandTab.allCases) { tab in
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                            state.activeTab = tab
                            if tab != .rooms { state.isRoomExpanded = false }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 10, weight: .medium))
                            Text(tab.rawValue)
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(state.activeTab == tab ? Color.primary.opacity(0.11) : Color.clear)
                        )
                        .foregroundColor(state.activeTab == tab ? primaryFg : secondaryFg)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    state.isPinned.toggle()
                    state.showToast(state.isPinned ? "已固定" : "取消固定")
                } label: {
                    Image(systemName: state.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(state.isPinned ? .orange : secondaryFg)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(cardFill))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 13)
            .padding(.horizontal, 16)

            // Clean body + floating single-line bottom Toast pill (never squeezes or wraps in header!)
            ZStack(alignment: .bottom) {
                Group {
                    switch state.activeTab {
                    case .tasks:
                        tasksTab
                    case .rooms:
                        roomsTab
                    case .calendar:
                        if !state.isRoomExpanded {
                            NotchCalendarCompactView(cal: calendar) {
                                state.onExpandCalendar?()
                            }
                        }
                    case .network:
                        NotchNetworkView(net: network)
                    case .shelf:
                        shelfTab
                    case .clipboard:
                        clipboardTab
                    case .prompts:
                        NotchPromptCompactView(vault: prompts, state: state) {
                            state.onExpandPrompts?()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let toast = state.toastText {
                    Text(toast)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 0.6))
                                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 2)
                        )
                        .padding(.bottom, 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.85), value: state.toastText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Tab 0: Live Antigravity Tasks & Thinking Feed (Alive Windows Only)
    private var tasksTab: some View {
        Group {
            if monitor.tasks.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(secondaryFg)
                    Text("No active AI agent sessions")
                        .font(.system(size: 12))
                        .foregroundColor(secondaryFg)
                    Button("Open Antigravity") {
                        monitor.focusAntigravityApp()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(primaryFg)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(cardFill))
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(monitor.tasks.prefix(6)) { task in
                            Button {
                                monitor.focusApp(for: task.source)
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Circle()
                                        .fill(task.isRunning ? Color.green : Color.orange)
                                        .frame(width: 8, height: 8)
                                        .padding(.top, 5)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(task.source)
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundColor(secondaryFg)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(cardFill))
                                            Text(task.title)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundColor(primaryFg)
                                                .lineLimit(1)
                                            Text(task.project)
                                                .font(.system(size: 10.5))
                                                .foregroundColor(secondaryFg)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(task.isRunning ? "Running" : "Background")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundColor(task.isRunning ? .green : .orange)
                                        }

                                        Text(task.tickerText)
                                            .font(.system(size: 11))
                                            .foregroundColor(secondaryFg)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(cardFill)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .stroke(
                                                    task.isRunning ? Color.green.opacity(0.32) : Color.orange.opacity(0.28),
                                                    lineWidth: 0.8
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering {
                                    state.showTaskPreview(task)
                                } else if state.hoveredTask?.id == task.id {
                                    state.clearPreview()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: Spatial Workrooms (Rooms Summary + Morphing Embedded Stage)
    private func roomDotColor(_ st: String) -> Color {
        switch st {
        case "work": return .green
        case "done": return .cyan
        case "err": return .red
        case "idle": return .orange
        default: return .secondary.opacity(0.45)
        }
    }

    private var roomsTab: some View {
        let customList = workrooms.customFloors
        return Group {
            if customList.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(secondaryFg)
                    Text("暂无自建工作房间")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(primaryFg)
                    Text("复制 Prompt 发给任意窗口，即可生成专属工作场景")
                        .font(.system(size: 10.5))
                        .foregroundColor(secondaryFg)
                    Button {
                        WorkroomManager.copyRoomBuilderPrompt(state: state)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10, weight: .semibold))
                            Text("复制建房 Prompt")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(cardFill))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                VStack(spacing: 7) {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: cols, spacing: 8) {
                        ForEach(customList) { fl in
                            let isActive = fl.leaderState == "work" || fl.activeSquads > 0
                            let statusLabel: String = {
                                if fl.leaderState == "work" {
                                    return fl.activeSquads > 0 ? "运行中 · \(fl.activeSquads) 活跃" : "运行中"
                                }
                                if fl.leaderState == "done" { return "刚交卷" }
                                if fl.leaderState == "idle" { return "待命" }
                                if fl.leaderState == "err" { return "异常" }
                                return "离线"
                            }()
                            let activityLine: String = {
                                if fl.leaderState == "work" && !fl.leaderText.isEmpty {
                                    return fl.leaderText
                                }
                                if !fl.recentActivity.isEmpty {
                                    return fl.recentActivity
                                }
                                if !fl.subtitle.isEmpty {
                                    return fl.subtitle
                                }
                                return statusLabel
                            }()

                            Button {
                                state.onPopOutRoom?(fl.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 4.5) {
                                    // Row 1: Full untruncated title + subtle relative age (zero loud blue badge!)
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(roomDotColor(fl.leaderState))
                                            .frame(width: 6.5, height: 6.5)
                                        Text(fl.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(primaryFg)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        if !fl.recentAge.isEmpty {
                                            Text(fl.recentAge)
                                                .font(.system(size: 9.5, design: .rounded).monospacedDigit())
                                                .foregroundColor(secondaryFg.opacity(0.75))
                                        }
                                    }

                                    // Row 2: Real workspace pulse / current tool action
                                    Text(activityLine)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(secondaryFg)
                                        .lineLimit(1)

                                    // Row 3: Quiet monochrome category + honest live status
                                    HStack(spacing: 6) {
                                        Text(fl.badge)
                                            .font(.system(size: 9.5))
                                            .foregroundColor(secondaryFg.opacity(0.7))
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        Text(statusLabel)
                                            .font(.system(size: 9.5, weight: isActive ? .semibold : .regular))
                                            .foregroundColor(
                                                fl.leaderState == "work" ? Color(red: 0.16, green: 0.66, blue: 0.45) :
                                                (fl.leaderState == "done" ? Color.accentColor : secondaryFg.opacity(0.75))
                                            )
                                    }
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .opacity(fl.leaderState == "away" && fl.activeSquads == 0 ? 0.78 : 1.0)
                                .background(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .fill(isActive ? Color.primary.opacity(0.07) : Color.primary.opacity(0.04))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .stroke(
                                                    isActive ? Color.primary.opacity(0.14) : Color.primary.opacity(0.07),
                                                    lineWidth: 0.6
                                                )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }

                HStack(spacing: 8) {
                    Spacer()
                    Button {
                        workrooms.refreshAll(state: state)
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9.5, weight: .medium))
                            Text("刷新全部")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.8))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(cardFill))
                    }
                    .buttonStyle(.plain)

                    Button {
                        WorkroomManager.copyRoomBuilderPrompt(state: state)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 9.5, weight: .medium))
                            Text("复制建房 Prompt")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.82))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(cardFill))
                    }
                    .buttonStyle(.plain)
                }
                }
            }
        }
    }

    // MARK: - Tab 1: File Drop Shelf
    private var shelfTab: some View {
        VStack(spacing: 6) {
            if state.stashedFiles.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: state.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(state.isDropTargeted ? .blue : secondaryFg)
                    Text(state.isDropTargeted ? "Release to stash files" : "拖入文件，或按 ⌘V 粘贴剪贴板内容")
                        .font(.system(size: 12))
                        .foregroundColor(secondaryFg)
                    HStack(spacing: 8) {
                        Button {
                            state.pasteFromClipboardToShelf()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 10, weight: .medium))
                                Text("粘贴剪贴板")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundColor(primaryFg.opacity(0.88))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5.5)
                            .background(
                                Capsule()
                                    .fill(Color.primary.opacity(0.07))
                                    .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.5))
                            )
                        }
                        .buttonStyle(.plain)

                        Button {
                            state.onExpandSmartFiles?()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10, weight: .medium))
                                Text("猜你想点")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundColor(primaryFg.opacity(0.88))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5.5)
                            .background(
                                Capsule()
                                    .fill(Color.primary.opacity(0.07))
                                    .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.5))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            state.isDropTargeted ? Color.blue.opacity(0.8) : primaryFg.opacity(0.14),
                            style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                        )
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(state.isDropTargeted ? Color.blue.opacity(0.12) : cardFill)
                        )
                )
            } else {
                let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVGrid(columns: cols, spacing: 8) {
                        ForEach(state.stashedFiles) { file in
                            VStack(spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    Group {
                                        if file.isPreviewImage {
                                            Image(nsImage: file.thumbnail)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 62, height: 62)
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .stroke(primaryFg.opacity(0.12), lineWidth: 0.6)
                                                )
                                        } else {
                                            Image(nsImage: file.thumbnail)
                                                .resizable()
                                                .aspectRatio(contentMode: .fit)
                                                .frame(width: 42, height: 42)
                                                .frame(width: 62, height: 62)
                                                .background(
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .fill(cardFill)
                                                )
                                        }
                                    }
                                    Button {
                                        state.removeFile(file)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 14))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black.opacity(0.65))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 5, y: -5)
                                }

                                Text(file.name)
                                    .font(.system(size: 10))
                                    .foregroundColor(primaryFg)
                                    .lineLimit(1)
                                    .frame(maxWidth: 74)
                            }
                            .padding(5)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(cardFill)
                            )
                            .onDrag {
                                NSItemProvider(object: file.url as NSURL)
                            }
                            .onHover { hovering in
                                if hovering && file.isPreviewImage {
                                    let fullImg = NSImage(contentsOf: file.url) ?? file.thumbnail
                                    state.showPreview(image: fullImg, title: file.name)
                                } else if !hovering {
                                    state.clearPreview()
                                }
                            }
                            .onTapGesture {
                                state.revealInFinder(file)
                            }
                            .contextMenu {
                                Button("Copy Full Path") { state.copyPath(file) }
                                Button("Reveal in Finder") { state.revealInFinder(file) }
                                Divider()
                                Button("Remove") { state.removeFile(file) }
                            }
                        }
                    }
                    .padding(.top, 4)
                    .padding(.trailing, 2)
                }

                HStack(spacing: 8) {
                    Text("\(state.stashedFiles.count) items")
                        .font(.system(size: 10))
                        .foregroundColor(secondaryFg)
                    Spacer()
                    Button {
                        state.onExpandSmartFiles?()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9.5, weight: .medium))
                            Text("猜你想点")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundColor(primaryFg.opacity(0.85))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        state.pasteFromClipboardToShelf()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("粘贴")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }
                    .buttonStyle(.plain)

                    Button("Clear") { state.clearFiles() }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(primaryFg)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 2: Clipboard History
    private var clipboardTab: some View {
        VStack(spacing: 6) {
            if state.clipHistory.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(secondaryFg)
                    Text("Copied text, images & files appear here automatically")
                        .font(.system(size: 12))
                        .foregroundColor(secondaryFg)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(state.clipHistory.prefix(6)) { item in
                            Button {
                                state.copyClip(item)
                            } label: {
                                HStack(spacing: 9) {
                                    if let img = item.previewImage {
                                        Image(nsImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 24, height: 24)
                                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                    Text(item.previewText)
                                        .font(.system(size: 12))
                                        .foregroundColor(primaryFg)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10.5))
                                        .foregroundColor(secondaryFg)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(cardFill)
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering, case .image = item.payload, let img = item.previewImage {
                                    state.showPreview(image: img, title: item.previewText)
                                } else if !hovering {
                                    state.clearPreview()
                                }
                            }
                            .contextMenu {
                                Button("复制") { state.copyClip(item) }
                                if case .text(let rawText) = item.payload {
                                    Button("存为 Prompt") {
                                        if let saved = prompts.addPrompt(title: "", content: rawText) {
                                            state.showToast("已存入 Prompt · \(saved.title)")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Clear") { state.clearClips() }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(primaryFg)
                        .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Drop Handler
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var found = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                found = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    var url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let u = item as? URL {
                        url = u
                    } else if let str = item as? String {
                        url = URL(string: str)
                    }
                    if let validUrl = url {
                        Task { @MainActor in
                            state.addFiles([validUrl])
                        }
                    }
                }
            }
        }
        return found
    }
}
