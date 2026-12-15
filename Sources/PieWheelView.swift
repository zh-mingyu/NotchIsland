import SwiftUI
import AppKit

/// Annular radial wedge sector (from innerRadius to outerRadius)
struct RadialWedge: Shape {
    var startAngle: Angle
    var endAngle: Angle
    var innerRadius: CGFloat
    var outerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.addArc(center: c, radius: outerRadius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        p.addArc(center: c, radius: innerRadius, startAngle: endAngle, endAngle: startAngle, clockwise: true)
        p.closeSubpath()
        return p
    }
}

struct PieWheelView: View {
    @ObservedObject var state: PieState

    private let outerRadius: CGFloat = 132
    private let innerRadius: CGFloat = 44
    private let iconRadius: CGFloat = 90

    var body: some View {
        let count = max(1, state.items.count)
        let sliceDeg = 360.0 / Double(count)

        ZStack {
            // Main Radial Content directly wrapped in native macOS 26 Liquid Glass (with macOS 14/15 fallback)
            ZStack {
                // Whisper-thin radial divider hairlines
                ForEach(0..<count, id: \.self) { i in
                    let boundaryDeg = -90.0 - sliceDeg / 2.0 + Double(i) * sliceDeg
                    let rad = boundaryDeg * .pi / 180.0
                    Path { p in
                        let c = CGPoint(x: outerRadius, y: outerRadius)
                        p.move(to: CGPoint(x: c.x + cos(rad) * (innerRadius + 3), y: c.y + sin(rad) * (innerRadius + 3)))
                        p.addLine(to: CGPoint(x: c.x + cos(rad) * (outerRadius - 4), y: c.y + sin(rad) * (outerRadius - 4)))
                    }
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.65)
                }

                // 6 Radial Slices with luminous tinted glass highlight & outward nudge
                ForEach(Array(state.items.enumerated()), id: \.element.id) { index, item in
                    let centerDeg = -90.0 + Double(index) * sliceDeg
                    let startDeg = centerDeg - sliceDeg / 2.0 + 1.8
                    let endDeg = centerDeg + sliceDeg / 2.0 - 1.8
                    let centerRad = centerDeg * .pi / 180.0
                    let isSelected = state.selectedIndex == index
                    let nudge: CGFloat = isSelected ? 5.5 : 0

                    ZStack {
                        if isSelected {
                            RadialWedge(
                                startAngle: .degrees(startDeg),
                                endAngle: .degrees(endDeg),
                                innerRadius: innerRadius + 3,
                                outerRadius: outerRadius - 4
                            )
                            .fill(item.tint.opacity(0.20))
                            .overlay(
                                RadialWedge(
                                    startAngle: .degrees(startDeg),
                                    endAngle: .degrees(endDeg),
                                    innerRadius: innerRadius + 3,
                                    outerRadius: outerRadius - 4
                                )
                                .stroke(item.tint.opacity(0.48), lineWidth: 1.0)
                            )
                        }

                        VStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: isSelected ? 21 : 17.5, weight: .semibold))
                                .foregroundColor(isSelected ? item.tint : .primary.opacity(0.85))
                            Text(item.title)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                .foregroundColor(isSelected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .offset(
                            x: cos(centerRad) * (iconRadius + nudge),
                            y: sin(centerRad) * (iconRadius + nudge)
                        )
                    }
                    .animation(.spring(response: 0.18, dampingFraction: 0.78), value: isSelected)
                }
            }
            .frame(width: outerRadius * 2, height: outerRadius * 2)
            .adaptiveLiquidGlass(in: Circle())

            // Layered Center Hub in its own elevated Liquid Glass orb
            ZStack {
                if let idx = state.selectedIndex, state.items.indices.contains(idx) {
                    let active = state.items[idx]
                    VStack(spacing: 2) {
                        Image(systemName: active.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(active.tint)
                        Text(active.title)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                } else {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.secondary.opacity(0.75))
                }
            }
            .frame(width: innerRadius * 2 - 6, height: innerRadius * 2 - 6)
            .adaptiveLiquidGlass(in: Circle())
        }
        .frame(width: 310, height: 310)
        .opacity(state.isVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: state.isVisible)
        .background(Color.clear)
    }
}
