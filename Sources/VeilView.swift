import SwiftUI
import AppKit

/// Heavy behind-window blur layer for complete privacy obfuscation
struct VeilBlurBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var appearanceName: NSAppearance.Name?

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        if let name = appearanceName {
            v.appearance = NSAppearance(named: name)
        }
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.appearance = appearanceName.flatMap { NSAppearance(named: $0) }
    }
}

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

struct VeilOverlayView: View {
    @ObservedObject var state: VeilState
    let isPrimaryScreen: Bool
    let onRequestUnlock: () -> Void

    private var isDark: Bool {
        state.style != .frostedLight
    }

    private var timeString: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: state.now)
    }

    private var secondsString: String {
        let f = DateFormatter()
        f.dateFormat = "ss"
        return f.string(from: state.now)
    }

    private var dateString: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEE, MMM d"
        return f.string(from: state.now)
    }

    var body: some View {
        ZStack {
            backdropLayer
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    onRequestUnlock()
                }

            if isPrimaryScreen {
                // Centerpiece: Apple StandBy / visionOS Liquid Glass Clock Card
                VStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .semibold))
                        Text(state.isAuthenticating ? "Authenticating…" : "Click or press any key to unlock")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(isDark ? .white.opacity(0.55) : .black.opacity(0.45))

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(timeString)
                            .font(.system(size: 96, weight: .ultraLight, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(isDark ? .white.opacity(0.95) : .black.opacity(0.84))
                        Text(secondsString)
                            .font(.system(size: 28, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(isDark ? .white.opacity(0.45) : .black.opacity(0.38))
                    }

                    Text(dateString)
                        .font(.system(size: 18, weight: .medium, design: .rounded))
                        .tracking(0.6)
                        .foregroundColor(isDark ? .white.opacity(0.62) : .black.opacity(0.52))
                }
                .padding(.horizontal, 52)
                .padding(.vertical, 34)
                .adaptiveLiquidGlass(in: RoundedRectangle(cornerRadius: 38, style: .continuous))
                .shadow(color: .black.opacity(isDark ? 0.25 : 0.08), radius: 30, y: 12)
                .scaleEffect(state.isRevealed ? 1.0 : 0.92)
                .offset(y: state.isRevealed ? 0 : 22)
                .opacity(state.isRevealed ? 1.0 : 0.0)
                .animation(.spring(response: 0.52, dampingFraction: 0.82), value: state.isRevealed)
                .allowsHitTesting(false)

                // Whisper-subtle bottom Liquid Glass pill for theme switching & Touch ID unlock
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
                    .offset(y: state.isRevealed ? 0 : 14)
                    .animation(.spring(response: 0.56, dampingFraction: 0.85).delay(state.isRevealed ? 0.06 : 0), value: state.isRevealed)
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.18)) {
                            state.isHoveringControls = hovering
                        }
                    }
                    .padding(.bottom, 34)
                }
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
    }

    @ViewBuilder
    private var backdropLayer: some View {
        switch state.style {
        case .frostedLight:
            ZStack {
                VeilBlurBackdrop(material: .fullScreenUI, appearanceName: .vibrantLight)
                VeilBlurBackdrop(material: .popover, appearanceName: .vibrantLight)
                    .opacity(0.78)
                Color.white.opacity(0.46)
            }
        case .obsidian:
            ZStack {
                VeilBlurBackdrop(material: .fullScreenUI, appearanceName: .vibrantDark)
                VeilBlurBackdrop(material: .hudWindow, appearanceName: .vibrantDark)
                    .opacity(0.82)
                Color.black.opacity(0.42)
            }
        case .aurora:
            ZStack {
                VeilBlurBackdrop(material: .fullScreenUI, appearanceName: .vibrantDark)
                Color(red: 0.06, green: 0.07, blue: 0.12).opacity(0.58)
                AuroraAmbientLayer()
            }
        }
    }

    private func dotColor(for style: VeilStyle) -> Color {
        switch style {
        case .frostedLight: return Color(white: 0.94)
        case .obsidian: return Color(white: 0.18)
        case .aurora: return Color(red: 0.46, green: 0.62, blue: 1.0)
        }
    }
}
