import AppKit
import SwiftUI

// MARK: - Compact NotchIsland Prompt Tab View (Clean, Minimal, Zero Clutter)

struct NotchPromptCompactView: View {
    @ObservedObject var vault: PromptVaultManager
    @ObservedObject var state: IslandState
    var onExpand: () -> Void

    @SwiftUI.State private var isEditingCard = false
    @SwiftUI.State private var editingPromptId: UUID? = nil
    @SwiftUI.State private var quickTitle = ""
    @SwiftUI.State private var quickContent = ""
    @SwiftUI.State private var hoveredCardId: UUID? = nil
    @SwiftUI.State private var hoveredCopyId: UUID? = nil

    private var cardFill: Color { Color.primary.opacity(0.05) }

    var body: some View {
        let items = vault.sortedPrompts

        VStack(spacing: 8) {
            if isEditingCard {
                quickAddCard
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 20, weight: .light))
                        .foregroundColor(.secondary.opacity(0.6))
                    Text("暂无 Prompt · 点击右下角新建或按 ⌘V 存入")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                        ForEach(items) { item in
                            compactPromptCard(item)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }

            // Ultra-minimal bottom strip: single clean + 新建 / 取消 button
            HStack {
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                        if isEditingCard {
                            closeEditor()
                        } else {
                            editingPromptId = nil
                            quickTitle = ""
                            quickContent = ""
                            isEditingCard = true
                        }
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: isEditingCard ? "xmark" : "plus")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(isEditingCard ? "取消" : "新建")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundColor(.primary.opacity(0.84))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.065)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func compactPromptCard(_ item: SavedPrompt) -> some View {
        let isCopied = vault.recentlyCopiedId == item.id
        let isCardHovered = hoveredCardId == item.id
        let isCopyHovered = hoveredCopyId == item.id

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8.5))
                        .foregroundColor(.orange.opacity(0.85))
                }
                Text(item.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Button {
                    vault.copyPrompt(item, state: state)
                } label: {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(
                            isCopied
                                ? Color(red: 0.16, green: 0.68, blue: 0.46)
                                : (isCopyHovered ? .primary : .secondary.opacity(0.75))
                        )
                        .frame(width: 22, height: 22)
                        .background(
                            Circle().fill(
                                isCopied
                                    ? Color(red: 0.16, green: 0.68, blue: 0.46).opacity(0.16)
                                    : (isCopyHovered ? Color.primary.opacity(0.11) : Color.clear)
                            )
                        )
                        .contentShape(Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .help("复制 Prompt")
                .onHover { hit in
                    hoveredCopyId = hit ? item.id : (hoveredCopyId == item.id ? nil : hoveredCopyId)
                }
            }

            Text(item.previewLine.isEmpty ? "（空内容）" : item.previewLine)
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.top, 5)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    isCopied
                        ? Color(red: 0.16, green: 0.68, blue: 0.46).opacity(0.11)
                        : (isCardHovered ? Color.primary.opacity(0.085) : cardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(
                            isCopied
                                ? Color(red: 0.16, green: 0.68, blue: 0.46).opacity(0.35)
                                : Color.primary.opacity(isCardHovered ? 0.12 : 0.055),
                            lineWidth: 0.6
                        )
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover { hit in
            hoveredCardId = hit ? item.id : (hoveredCardId == item.id ? nil : hoveredCardId)
        }
        .onTapGesture {
            vault.selectedPromptId = item.id
            onExpand()
        }
        .contextMenu {
            Button("复制") { vault.copyPrompt(item, state: state) }
            Button("展开编辑") {
                vault.selectedPromptId = item.id
                onExpand()
            }
            Button(item.isPinned ? "取消置顶" : "置顶") { vault.togglePin(id: item.id) }
            Divider()
            Button("删除", role: .destructive) { vault.deletePrompt(id: item.id) }
        }
    }

    private var quickAddCard: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                TextField("标题（可留空）", text: $quickTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.primary.opacity(0.055))
                    )

                Button {
                    saveQuickAdd()
                } label: {
                    Text("保存")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.accentColor))
                }
                .buttonStyle(.plain)
            }

            TextEditor(text: $quickContent)
                .font(.system(size: 11.5))
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)
                )
        )
    }

    private func closeEditor() {
        editingPromptId = nil
        quickTitle = ""
        quickContent = ""
        isEditingCard = false
    }

    private func saveQuickAdd() {
        let body = quickContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else {
            state.showToast("请先输入或粘贴内容")
            return
        }
        if let eid = editingPromptId {
            vault.updatePrompt(id: eid, title: quickTitle, content: body, tag: "")
            state.showToast("已更新")
        } else if let item = vault.addPrompt(title: quickTitle, content: body) {
            state.showToast("已保存 · \(item.title)")
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            closeEditor()
        }
    }
}

// MARK: - Expanded 120Hz Liquid Glass Prompt Vault (Minimal Apple Notes Style)

struct FullPromptVaultView: View {
    @ObservedObject var vault: PromptVaultManager
    @ObservedObject var state: IslandState
    var onBack: () -> Void
    var onTogglePin: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var searchQuery: String = ""
    @SwiftUI.State private var draftTitle: String = ""
    @SwiftUI.State private var draftContent: String = ""
    @SwiftUI.State private var hoveredRowId: UUID? = nil
    @SwiftUI.State private var isSyncingDraft: Bool = false

    private var stageVeil: Color {
        colorScheme == .dark ? Color.black.opacity(0.12) : Color.white.opacity(0.16)
    }

    private var panelSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.065) : Color.white.opacity(0.56)
    }

    private var panelRim: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.18), Color.white.opacity(0.04)]
                : [Color.white.opacity(0.85), Color.black.opacity(0.07)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var hairlineColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.065)
    }

    private var selectedPrompt: SavedPrompt? {
        if let sid = vault.selectedPromptId, let found = vault.prompts.first(where: { $0.id == sid }) {
            return found
        }
        return vault.sortedPrompts.first
    }

    var body: some View {
        let filtered = vault.filteredPrompts(query: searchQuery, tag: nil)
        let current = selectedPrompt

        VStack(spacing: 12) {
            // VisionOS centered floating control pill
            ZStack {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(.secondary)
                    TextField("搜索 Prompt…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .frame(width: 210)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary.opacity(0.65))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(Color.primary.opacity(0.055)))

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 3.5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Prompt")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.88))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    HStack(spacing: 6) {
                        Button {
                            if let saved = vault.saveFromClipboard(state: state) {
                                syncDraft(from: saved)
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.accentColor)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.accentColor.opacity(0.11)))
                        }
                        .buttonStyle(.plain)
                        .help("从剪贴板存入")

                        Button {
                            let created = vault.createBlankPrompt()
                            syncDraft(from: created)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.primary.opacity(0.85))
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("新建 Prompt")

                        Button(action: onTogglePin) {
                            Image(systemName: vault.isVaultPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(vault.isVaultPinned ? .orange : .secondary)
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle().fill(vault.isVaultPinned ? Color.orange.opacity(0.14) : Color.primary.opacity(0.06))
                                )
                        }
                        .buttonStyle(.plain)
                        .help("固定在顶部（不自动收起）")
                    }
                }
                .padding(.horizontal, 6)
            }
            .frame(width: 520, height: 34)
            .background(
                Capsule()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.56))
                    .overlay(Capsule().stroke(panelRim, lineWidth: 0.75))
            )
            .padding(.top, 10)

            // Clean Master-Detail Workspace (No tag clutter)
            HStack(spacing: 12) {
                // Left List
                Group {
                    if filtered.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "text.quote")
                                .font(.system(size: 20, weight: .light))
                                .foregroundColor(.secondary.opacity(0.5))
                            Text(vault.prompts.isEmpty ? "暂无 Prompt" : "无匹配项")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 4) {
                                ForEach(filtered) { item in
                                    sidebarRow(item, isSelected: current?.id == item.id)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .padding(10)
                .frame(width: 256)
                .frame(maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(panelSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(panelRim, lineWidth: 0.8)
                        )
                )

                // Right Editor
                Group {
                    if let active = current {
                        editorPane(for: active)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "square.and.pencil")
                                .font(.system(size: 24, weight: .light))
                                .foregroundColor(.secondary.opacity(0.45))
                            Text("点顶部「+」新建，或点剪贴板图标直接导入")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(panelSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(panelRim, lineWidth: 0.8)
                        )
                )
            }
            .padding(.horizontal, 14)
        }
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(stageVeil)
        .onAppear {
            if let cur = selectedPrompt {
                vault.selectedPromptId = cur.id
                syncDraft(from: cur)
            }
        }
        .onChange(of: state.isRoomExpanded) { _, expanded in
            if expanded, let cur = selectedPrompt {
                syncDraft(from: cur)
            }
        }
        .onChange(of: vault.selectedPromptId) { _, newId in
            if let id = newId, let found = vault.prompts.first(where: { $0.id == id }) {
                syncDraft(from: found)
            }
        }
    }

    private func sidebarRow(_ item: SavedPrompt, isSelected: Bool) -> some View {
        let isCopied = vault.recentlyCopiedId == item.id
        let isHover = hoveredRowId == item.id
        let rowBg: Color = isSelected
            ? (colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.88))
            : (isHover ? (colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.45)) : Color.clear)

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8.5))
                            .foregroundColor(.orange)
                    }
                    Text(item.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                Text(item.previewLine.isEmpty ? "（空内容）" : item.previewLine)
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                vault.copyPrompt(item, state: state)
            } label: {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(isCopied ? Color(red: 0.16, green: 0.68, blue: 0.46) : .secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        Circle().fill(isCopied ? Color(red: 0.16, green: 0.68, blue: 0.46).opacity(0.14) : Color.primary.opacity(0.06))
                    )
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .opacity(isHover || isSelected || isCopied ? 1 : 0)
            .help("复制")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(rowBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isSelected ? (colorScheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.07)) : Color.clear,
                            lineWidth: 0.65
                        )
                )
        )
        .contentShape(Rectangle())
        .onHover { hit in
            hoveredRowId = hit ? item.id : (hoveredRowId == item.id ? nil : hoveredRowId)
        }
        .onTapGesture {
            commitCurrentDraft()
            vault.selectedPromptId = item.id
            syncDraft(from: item)
        }
        .contextMenu {
            Button("复制") { vault.copyPrompt(item, state: state) }
            Button(item.isPinned ? "取消置顶" : "置顶") { vault.togglePin(id: item.id) }
            Divider()
            Button("删除", role: .destructive) { vault.deletePrompt(id: item.id) }
        }
    }

    private func editorPane(for item: SavedPrompt) -> some View {
        let isCopied = vault.recentlyCopiedId == item.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("输入标题…", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .onChange(of: draftTitle) { _, newVal in
                        guard !isSyncingDraft, newVal != item.title else { return }
                        vault.updatePrompt(id: item.id, title: newVal, content: draftContent, tag: "")
                    }
                Spacer()
            }

            Rectangle()
                .fill(hairlineColor)
                .frame(height: 0.6)

            ZStack(alignment: .topLeading) {
                if draftContent.isEmpty {
                    Text("在这里输入或 ⌘V 粘贴你的 Prompt…")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary.opacity(0.55))
                        .padding(.top, 8)
                        .padding(.leading, 10)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draftContent)
                    .font(.system(size: 12.5))
                    .lineSpacing(3.5)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .onChange(of: draftContent) { _, newVal in
                        guard !isSyncingDraft, newVal != item.content else { return }
                        vault.updatePrompt(id: item.id, title: draftTitle, content: newVal, tag: "")
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.04) : Color.white.opacity(0.65))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(hairlineColor, lineWidth: 0.6)
                    )
            )

            HStack(spacing: 8) {
                Button {
                    vault.togglePin(id: item.id)
                } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(item.isPinned ? .orange : .secondary)
                        .frame(width: 28, height: 26)
                        .background(Circle().fill(item.isPinned ? Color.orange.opacity(0.12) : Color.primary.opacity(0.055)))
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "取消置顶" : "置顶")

                Button {
                    vault.deletePrompt(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(Color(red: 0.80, green: 0.26, blue: 0.30))
                        .frame(width: 28, height: 26)
                        .background(Circle().fill(Color(red: 0.80, green: 0.26, blue: 0.30).opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("删除")

                Spacer()

                Button {
                    commitCurrentDraft()
                    if let latest = vault.prompts.first(where: { $0.id == item.id }) {
                        vault.copyPrompt(latest, state: state)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10.5, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                        Text(isCopied ? "已复制" : "一键复制")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(isCopied ? .white : (colorScheme == .dark ? .black : .white))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6.5)
                    .background(
                        Capsule().fill(
                            isCopied
                                ? Color(red: 0.16, green: 0.68, blue: 0.46)
                                : Color.primary.opacity(0.86)
                        )
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func syncDraft(from item: SavedPrompt) {
        isSyncingDraft = true
        draftTitle = item.title
        draftContent = item.content
        DispatchQueue.main.async {
            isSyncingDraft = false
        }
    }

    private func commitCurrentDraft() {
        guard let cur = selectedPrompt else { return }
        vault.updatePrompt(id: cur.id, title: draftTitle, content: draftContent, tag: "")
    }
}
