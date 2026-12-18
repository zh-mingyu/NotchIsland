import SwiftUI

struct NotchNetworkView: View {
    @ObservedObject var net: NetworkMonitor

    @SwiftUI.State private var isAddingSite = false
    @SwiftUI.State private var newName = ""
    @SwiftUI.State private var newURL = ""

    private var cardFill: Color { Color.primary.opacity(0.055) }

    var body: some View {
        VStack(spacing: 8) {
            // Top bar: Live Mac Throughput + Speed Test Pill + Ping All + Add Site
            HStack(spacing: 7) {
                // Live interface throughput capsule
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.green)
                        Text(NetworkMonitor.formatRate(net.liveDownBps))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(.primary)
                            .frame(minWidth: 52, alignment: .leading)
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.blue)
                        Text(NetworkMonitor.formatRate(net.liveUpBps))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundColor(.primary)
                            .frame(minWidth: 52, alignment: .leading)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(cardFill))

                Spacer()

                // Download Speed Test button / live Mbps readout
                Button {
                    net.toggleSpeedTest()
                } label: {
                    HStack(spacing: 4) {
                        if net.isSpeedTesting {
                            ProgressView()
                                .controlSize(.mini)
                                .scaleEffect(0.72)
                        } else {
                            Image(systemName: "gauge.with.dots.needle.67percent")
                                .font(.system(size: 10, weight: .semibold))
                        }

                        if let mbps = net.speedMbps {
                            Text(String(format: "%.1f Mbps", mbps))
                                .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                        } else if let err = net.speedError {
                            Text(err)
                                .font(.system(size: 10.5, weight: .semibold))
                        } else {
                            Text(net.isSpeedTesting ? "测速中…" : "测网速")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                    }
                    .foregroundColor(net.isSpeedTesting ? .orange : .accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill((net.isSpeedTesting ? Color.orange : Color.accentColor).opacity(0.13))
                    )
                }
                .buttonStyle(.plain)
                .help("下载测速（Cloudflare 10MB 流）")

                // Re-probe all sites
                Button {
                    net.probeAll()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(net.isProbingAll ? "检测中" : "测延迟")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(.primary.opacity(0.85))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(cardFill))
                }
                .buttonStyle(.plain)

                // Add custom site button
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isAddingSite.toggle()
                    }
                } label: {
                    Image(systemName: isAddingSite ? "xmark" : "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(cardFill))
                }
                .buttonStyle(.plain)
                .help("添加自定义测速网站")
            }

            // Thin live speed progress bar when running download test
            if net.isSpeedTesting {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [.blue, .cyan],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, geo.size.width * net.speedProgress))
                            .animation(.easeOut(duration: 0.12), value: net.speedProgress)
                    }
                }
                .frame(height: 3)
            }

            // Inline add custom site row
            if isAddingSite {
                HStack(spacing: 6) {
                    TextField("名称（可选）", text: $newName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 84)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(cardFill))

                    TextField("网址，如 arxiv.org 或 https://...", text: $newURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(cardFill))
                        .onSubmit { submitAddSite() }

                    Button("添加") {
                        submitAddSite()
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(Color.accentColor))
                    .buttonStyle(.plain)
                }
            }

            // 3-column Multi-Site Latency Grid
            let cols = [
                GridItem(.flexible(), spacing: 7),
                GridItem(.flexible(), spacing: 7),
                GridItem(.flexible(), spacing: 7)
            ]
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: cols, spacing: 7) {
                    ForEach(net.sites) { site in
                        siteCard(site)
                    }
                }
                .padding(.top, 1)
            }
        }
        .onAppear {
            net.onTabVisible()
        }
    }

    private func siteCard(_ site: SiteTarget) -> some View {
        let probe = net.results[site.id] ?? .idle
        let (dotColor, label, textColor): (Color, String, Color) = {
            switch probe {
            case .idle:
                return (.secondary.opacity(0.4), "—", .secondary)
            case .probing:
                return (.blue, "···", .secondary)
            case .ok(let ms):
                if ms < 120 { return (.green, "\(ms) ms", .green) }
                if ms < 350 { return (.orange, "\(ms) ms", .orange) }
                return (.red, "\(ms) ms", .red)
            case .failed(let msg):
                return (.gray.opacity(0.6), msg, .secondary)
            }
        }()

        return Button {
            net.probeSingle(site)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6.5, height: 6.5)

                Text(site.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer(minLength: 2)

                Text(label)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(textColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.primary.opacity(0.06), lineWidth: 0.6)
                    )
            )
        }
        .buttonStyle(.plain)
        .help("点击单独重测 \(site.url)")
        .contextMenu {
            Button("重新测延迟") { net.probeSingle(site) }
            Button("复制网址") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(site.url, forType: .string)
            }
            Divider()
            Button("移除此站点", role: .destructive) { net.removeSite(site) }
            Button("恢复默认列表") { net.resetDefaultSites() }
        }
    }

    private func submitAddSite() {
        let u = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return }
        net.addSite(name: newName, rawURL: u)
        newName = ""
        newURL = ""
        isAddingSite = false
    }
}
