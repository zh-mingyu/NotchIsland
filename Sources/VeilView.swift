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

/// Lightweight foreground overlay (Clock Card + Bottom Pill + optional Aurora glow).
/// The actual left/right frosted glass curtains are pure GPU-composited AppKit layers in VeilWindowController for locked 120Hz ProMotion.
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

    var body: some View {
        ZStack {
            // Optional Aurora ambient glow fades in gently once curtains meet
            if state.style == .aurora {
                AuroraAmbientLayer()
                    .opacity(state.isRevealed ? 1.0 : 0.0)
                    .animation(.easeInOut(duration: 0.45), value: state.isRevealed)
                    .allowsHitTesting(false)
            }

            // Full-screen single-click hit area to wake Touch ID / Password
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    onRequestUnlock()
                }

            if isPrimaryScreen {
                // Centerpiece: Dynamic Lock + Rolling Numeric Liquid Glass Clock Card
                VStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Image(systemName: state.isLockedIcon ? "lock.fill" : "lock.open.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .scaleEffect(state.isLockedIcon ? 1.0 : 0.86)
                            .animation(.spring(response: 0.30, dampingFraction: 0.56), value: state.isLockedIcon)
                        Text(state.isAuthenticating ? "Authenticating…" : (state.isLockedIcon ? "Locked · Click or press any key" : "Securing…"))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(isDark ? .white.opacity(0.60) : .black.opacity(0.48))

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
                .padding(.vertical, 34)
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
