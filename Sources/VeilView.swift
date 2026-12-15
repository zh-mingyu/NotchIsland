import SwiftUI
import AppKit

/// Slow ambient aurora mesh for Aurora Veil mode
struct AuroraAmbientLayer: View {
    @State private var drift = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.35, green: 0.62, blue: 1.0).opacity(0.32))
                .frame(width: 720, height: 720)
                .blur(radius: 150)
                .offset(x: drift ? -240 : 220, y: drift ? -160 : 120)

            Circle()
                .fill(Color(red: 0.68, green: 0.42, blue: 0.98).opacity(0.28))
                .frame(width: 660, height: 660)
                .blur(radius: 160)
                .offset(x: drift ? 260 : -200, y: drift ? 150 : -140)

            Circle()
                .fill(Color(red: 0.25, green: 0.85, blue: 0.78).opacity(0.22))
                .frame(width: 540, height: 540)
                .blur(radius: 140)
                .offset(x: drift ? 60 : -120, y: drift ? -200 : 200)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 9.0).repeatForever(autoreverses: true)) {
                drift = true
            }
        }
    }
}

/// Custom mechanical padlock shackle shape that physically clicks down into the lock body
struct LockShackleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = rect.width * 0.5
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return p
    }
}

/// Precision Swiss-watch / Apple Pay inspired optical Liquid Glass Lock Ring
struct PrecisionLockEmblem: View {
    let phase: VeilLockPhase
    let isDark: Bool

    private var ringProgress: CGFloat {
        switch phase {
        case .open: return 0.0
        case .sealing: return 0.72
        case .locked, .unlocked: return 1.0
        }
    }

    private var isShut: Bool {
        phase == .locked
    }

    private var accentColor: Color {
        switch phase {
        case .unlocked:
            return Color(red: 0.20, green: 0.84, blue: 0.48) // Crisp Apple emerald unlock
        default:
            return isDark ? Color.white.opacity(0.88) : Color.black.opacity(0.76)
        }
    }

    var body: some View {
        ZStack {
            // Expanding specular ripple halo right when the shackle snaps shut or unlocks
            Circle()
                .stroke(
                    phase == .unlocked
                        ? Color(red: 0.20, green: 0.84, blue: 0.48).opacity(0.55)
                        : (isDark ? Color.white.opacity(0.38) : Color.black.opacity(0.22)),
                    lineWidth: 1.5
                )
                .frame(width: 44, height: 44)
                .scaleEffect(phase == .locked || phase == .unlocked ? 1.62 : 0.92)
                .opacity(phase == .locked || phase == .unlocked ? 0.0 : 0.75)
                .animation(.easeOut(duration: 0.65), value: phase)

            // Base optical glass track
            Circle()
                .stroke(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 1.5)
                .frame(width: 42, height: 42)

            // Tightening clockwise specular arc
            Circle()
                .trim(from: 0, to: ringProgress)
                .stroke(
                    accentColor,
                    style: StrokeStyle(lineWidth: 1.75, lineCap: .round)
                )
                .frame(width: 42, height: 42)
                .rotationEffect(.degrees(-90))
                .animation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.38), value: phase)

            // Inner frosted micro-orb
            Circle()
                .fill(
                    phase == .unlocked
                        ? Color(red: 0.20, green: 0.84, blue: 0.48).opacity(0.16)
                        : (isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                )
                .frame(width: 36, height: 36)

            // Mechanical padlock (shackle physically lifts/clicks down + body micro-recoil)
            ZStack {
                LockShackleShape()
                    .stroke(accentColor, style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                    .frame(width: 9.5, height: 8.5)
                    .offset(x: isShut ? 0 : 1.2, y: isShut ? -4.5 : -7.6)
                    .rotationEffect(.degrees(isShut ? 0 : -16), anchor: .bottomLeading)
                    .animation(.spring(response: 0.30, dampingFraction: 0.56), value: isShut)

                RoundedRectangle(cornerRadius: 3.2, style: .continuous)
                    .fill(accentColor)
                    .frame(width: 14, height: 10.5)
                    .overlay(
                        Circle()
                            .fill(isDark ? Color.black.opacity(0.65) : Color.white.opacity(0.88))
                            .frame(width: 2.8, height: 2.8)
                    )
                    .offset(y: 4.5)
            }
            .scaleEffect(phase == .locked ? 1.0 : (phase == .unlocked ? 1.08 : 0.94))
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: phase)
        }
        .frame(width: 46, height: 46)
    }
}

/// Lightweight foreground overlay (Clock Card + Precision Lock + Vertical Seal Pulse + Bottom Pill).
/// The actual left/right angled silk-pleated frosted curtains are pure GPU-composited AppKit layers for locked 120Hz ProMotion.
struct VeilOverlayView: View {
    @ObservedObject var state: VeilState
    let isPrimaryScreen: Bool
    let onRequestUnlock: () -> Void

    private var isDark: Bool {
        state.style != .frostedLight
    }

    private var hourString: String {
        let f = DateFormatter()
        f.dateFormat = "HH"
        return f.string(from: state.now)
    }

    private var minuteString: String {
        let f = DateFormatter()
        f.dateFormat = "mm"
        return f.string(from: state.now)
    }

    private var secondsString: String {
        let f = DateFormatter()
        f.dateFormat = "ss"
        return f.string(from: state.now)
    }

    private var secondValue: Int {
        Calendar.current.component(.second, from: state.now)
    }

    private var dateString: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE, MMM d"
        return f.string(from: state.now)
    }

    private var statusLabel: String {
        if state.isAuthenticating { return "Authenticating…" }
        switch state.lockPhase {
        case .open, .sealing: return "Sealing Privacy Veil…"
        case .locked: return "Click or press any key to unlock"
        case .unlocked: return "Unlocked"
        }
    }

    var body: some View {
        ZStack {
            // Optional Aurora ambient glow fades in gently once curtains meet
            if state.style == .aurora {
                AuroraAmbientLayer()
                    .opacity(state.isRevealed ? 1.0 : 0.0)
                    .animation(.easeInOut(duration: 0.45), value: state.isRevealed)
                    .allowsHitTesting(false)
            }

            // Vertical optical glass seal pulse right where left & right curtains kiss at center
            LinearGradient(
                colors: [
                    Color.clear,
                    (isDark ? Color.white : Color(red: 0.65, green: 0.80, blue: 1.0)).opacity(0.65),
                    Color.clear
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: state.sealPulse ? 2.5 : 0.5)
            .blur(radius: state.sealPulse ? 4 : 0)
            .scaleEffect(y: state.sealPulse ? 1.0 : 0.12)
            .opacity(state.sealPulse ? 0.92 : 0.0)
            .animation(.easeOut(duration: 0.32), value: state.sealPulse)
            .allowsHitTesting(false)

            // Full-screen single-click hit area to wake Touch ID / Password
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    onRequestUnlock()
                }

            if isPrimaryScreen {
                // Centerpiece: Precision Optical Lock Ring + Dynamic Rolling Numeric Liquid Glass Clock Card
                VStack(spacing: 14) {
                    VStack(spacing: 8) {
                        PrecisionLockEmblem(phase: state.lockPhase, isDark: isDark)

                        Text(statusLabel)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(
                                state.lockPhase == .unlocked
                                    ? Color(red: 0.20, green: 0.84, blue: 0.48)
                                    : (isDark ? .white.opacity(0.56) : .black.opacity(0.46))
                            )
                            .animation(.easeInOut(duration: 0.2), value: statusLabel)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(hourString)
                            .font(.system(size: 96, weight: .ultraLight, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundColor(isDark ? .white.opacity(0.96) : .black.opacity(0.86))

                        Text(":")
                            .font(.system(size: 86, weight: .ultraLight, design: .rounded))
                            .foregroundColor(isDark ? .white.opacity(secondValue % 2 == 0 ? 0.85 : 0.28) : .black.opacity(secondValue % 2 == 0 ? 0.72 : 0.22))
                            .offset(y: -5)
                            .animation(.easeInOut(duration: 0.45), value: secondValue)

                        Text(minuteString)
                            .font(.system(size: 96, weight: .ultraLight, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundColor(isDark ? .white.opacity(0.96) : .black.opacity(0.86))

                        Text(secondsString)
                            .font(.system(size: 28, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundColor(isDark ? .white.opacity(0.48) : .black.opacity(0.40))
                            .padding(.leading, 6)
                    }
                    .animation(.spring(response: 0.36, dampingFraction: 0.84), value: state.now)

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                            Capsule()
                                .fill(isDark ? Color.white.opacity(0.42) : Color.black.opacity(0.32))
                                .frame(width: max(6, barGeo.size.width * CGFloat(secondValue) / 59.0))
                                .animation(.spring(response: 0.45, dampingFraction: 0.85), value: secondValue)
                        }
                    }
                    .frame(width: 140, height: 2.5)

                    Text(dateString)
                        .font(.system(size: 17, weight: .medium, design: .rounded))
                        .tracking(0.6)
                        .foregroundColor(isDark ? .white.opacity(0.64) : .black.opacity(0.54))
                }
                .padding(.horizontal, 52)
                .padding(.vertical, 32)
                .adaptiveLiquidGlass(in: RoundedRectangle(cornerRadius: 38, style: .continuous))
                .shadow(color: .black.opacity(isDark ? 0.25 : 0.08), radius: 30, y: 12)
                .scaleEffect(state.isRevealed ? 1.0 : 0.92)
                .opacity(state.isRevealed ? 1.0 : 0.0)
                .animation(.spring(response: 0.42, dampingFraction: 0.82), value: state.isRevealed)
                .allowsHitTesting(false)

                // Bottom Liquid Glass pill for theme switching & Touch ID unlock
                VStack {
                    Spacer()
                    HStack(spacing: 14) {
                        HStack(spacing: 8) {
                            ForEach(VeilStyle.allCases) { style in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.28)) {
                                        state.style = style
                                    }
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(dotColor(for: style))
                                            .frame(width: 9, height: 9)
                                            .overlay(
                                                Circle()
                                                    .stroke(isDark ? Color.white.opacity(0.5) : Color.black.opacity(0.22), lineWidth: 0.7)
                                            )
                                        Text(style.rawValue)
                                            .font(.system(size: 11.5, weight: state.style == style ? .semibold : .medium))
                                            .foregroundColor(isDark ? .white.opacity(state.style == style ? 0.95 : 0.62) : .black.opacity(state.style == style ? 0.88 : 0.52))
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(
                                        Capsule()
                                            .fill(state.style == style ? (isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.08)) : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider()
                            .frame(height: 14)
                            .opacity(0.35)

                        Button {
                            onRequestUnlock()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "touchid")
                                    .font(.system(size: 12, weight: .semibold))
                                Text("Unlock")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .foregroundColor(isDark ? .white.opacity(0.88) : .black.opacity(0.78))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .adaptiveLiquidGlass(in: Capsule())
                    .opacity(state.isRevealed ? (state.isHoveringControls ? 0.98 : 0.48) : 0.0)
                    .offset(y: state.isRevealed ? 0 : 12)
                    .animation(.spring(response: 0.45, dampingFraction: 0.85), value: state.isRevealed)
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.18)) {
                            state.isHoveringControls = hovering
                        }
                    }
                    .padding(.bottom, 34)
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(isDark ? .dark : .light)
    }

    private func dotColor(for style: VeilStyle) -> Color {
        switch style {
        case .frostedLight: return Color(white: 0.94)
        case .obsidian: return Color(white: 0.18)
        case .aurora: return Color(red: 0.46, green: 0.62, blue: 1.0)
        }
    }
}
