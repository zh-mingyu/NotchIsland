import SwiftUI
import AppKit

/// Ultra-clean Apple Finder Folder Grid — zero clutter, zero category pills, zero app branding
struct SmartFileStageView: View {
    @ObservedObject var mgr: SmartFileManager
    var state: IslandState
    var onBack: () -> Void
    var onTogglePin: () -> Void

    @SwiftUI.State private var hoveredId: String? = nil

    private var hairline: Color { Color.primary.opacity(0.08) }

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 14), count: 4)

        VStack(spacing: 16) {
            // Minimal centered VisionOS pill aligned to 540px NotchIsland footprint
            ZStack {
                Text("猜你想点")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 3.5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Shelf")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.86))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    HStack(spacing: 5) {
                        Button {
                            mgr.refreshPredictions()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(.secondary)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)

                        Button(action: onTogglePin) {
                            Image(systemName: mgr.isStagePinned ? "pin.fill" : "pin")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundColor(mgr.isStagePinned ? .orange : .secondary)
                                .frame(width: 24, height: 24)
                                .background(
                                    Circle().fill(mgr.isStagePinned ? Color.orange.opacity(0.14) : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(width: 508, height: 34)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.045))
                    .overlay(Capsule().stroke(hairline, lineWidth: 0.6))
            )
            .padding(.top, 10)

            if mgr.folders.isEmpty {
                Spacer()
                Text(mgr.isScanning ? "正在整理常用文件夹…" : "暂无推荐文件夹")
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                Spacer()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: cols, spacing: 14) {
                        ForEach(mgr.folders.prefix(12)) { folder in
                            folderTile(folder)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                }
            }
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private func folderTile(_ folder: PredictedFolder) -> some View {
        let isHovered = hoveredId == folder.id
        let icon = mgr.folderIcon(for: folder.url)
        let tip = folder.latestFileName.isEmpty
            ? folder.url.path
            : "\(folder.url.path)\n最近改动：\(folder.latestFileName)"

        return Button {
            mgr.openFolder(folder)
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 58, height: 58)
                        .scaleEffect(isHovered ? 1.05 : 1.0)
                        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovered)

                    if folder.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.orange)
                            .offset(x: 4, y: -2)
                    }
                }

                VStack(spacing: 2) {
                    Text(folder.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(folder.subtitle)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.82))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.075) : Color.primary.opacity(0.03))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(isHovered ? Color.primary.opacity(0.14) : Color.primary.opacity(0.055), lineWidth: 0.55)
                    )
            )
        }
        .buttonStyle(.plain)
        .help(tip)
        .onHover { h in hoveredId = h ? folder.id : (hoveredId == folder.id ? nil : hoveredId) }
        .onDrag {
            mgr.recordInteraction(path: folder.url.path)
            return NSItemProvider(object: folder.url as NSURL)
        }
        .contextMenu {
            Button("在 Finder 中打开") { mgr.openFolder(folder) }
            Button("在终端中打开") { mgr.openInTerminal(folder) }
            Button("复制完整路径") { mgr.copyPath(folder, state: state) }
            Divider()
            Button(folder.isPinned ? "取消置顶" : "置顶文件夹") { mgr.togglePin(folder) }
            Button("不再推荐", role: .destructive) { mgr.muteFolder(folder) }
        }
    }
}
