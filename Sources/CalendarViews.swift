import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Shared Month Grid Helper

struct CalendarDayCell: Identifiable {
    let id: String
    let date: Date
    let dayNumber: Int
    let isCurrentMonth: Bool
    let isToday: Bool
}

@MainActor
enum CalendarGridHelper {
    /// Monday-first 42-day (6-week) or 35-day (5-week) grid for a given month
    static func monthCells(for monthDate: Date) -> [CalendarDayCell] {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        let comps = cal.dateComponents([.year, .month], from: monthDate)
        guard let firstOfMonth = cal.date(from: comps),
              let dayRange = cal.range(of: .day, in: .month, for: firstOfMonth) else { return [] }

        let weekday = cal.component(.weekday, from: firstOfMonth) // 1=Sun, 2=Mon...7=Sat
        let leading = (weekday + 5) % 7 // Mon=0 .. Sun=6
        let totalNeeded = leading + dayRange.count
        let totalCells = totalNeeded <= 35 ? 35 : 42

        guard let startDate = cal.date(byAdding: .day, value: -leading, to: firstOfMonth) else { return [] }
        let today = cal.startOfDay(for: Date())
        let targetMonth = cal.component(.month, from: firstOfMonth)

        var cells: [CalendarDayCell] = []
        cells.reserveCapacity(totalCells)
        for i in 0..<totalCells {
            guard let d = cal.date(byAdding: .day, value: i, to: startDate) else { continue }
            let dayNum = cal.component(.day, from: d)
            let isCur = cal.component(.month, from: d) == targetMonth
            let isTod = cal.isDate(d, inSameDayAs: today)
            cells.append(CalendarDayCell(
                id: CalendarManager.dayKey(d),
                date: d,
                dayNumber: dayNum,
                isCurrentMonth: isCur,
                isToday: isTod
            ))
        }
        return cells
    }

    static func weekCells(containing anchorDate: Date) -> [CalendarDayCell] {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        let day = cal.startOfDay(for: anchorDate)
        let weekday = cal.component(.weekday, from: day)
        let offsetToMonday = (weekday + 5) % 7
        guard let monday = cal.date(byAdding: .day, value: -offsetToMonday, to: day) else { return [] }
        let today = cal.startOfDay(for: Date())
        let targetMonth = cal.component(.month, from: day)
        var cells: [CalendarDayCell] = []
        for i in 0..<7 {
            guard let d = cal.date(byAdding: .day, value: i, to: monday) else { continue }
            cells.append(CalendarDayCell(
                id: CalendarManager.dayKey(d),
                date: d,
                dayNumber: cal.component(.day, from: d),
                isCurrentMonth: cal.component(.month, from: d) == targetMonth,
                isToday: cal.isDate(d, inSameDayAs: today)
            ))
        }
        return cells
    }

    static func weekRangeTitle(for cells: [CalendarDayCell]) -> String {
        guard let first = cells.first?.date, let last = cells.last?.date else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return "\(f.string(from: first)) – \(f.string(from: last))"
    }

    static func monthTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f.string(from: date)
    }

    static func dayHeaderTitle(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f.string(from: date)
    }
}

// MARK: - Compact NotchIsland Tab View (540×262)

struct NotchCalendarCompactView: View {
    @ObservedObject var cal: CalendarManager
    var onExpandMonth: () -> Void

    @SwiftUI.State private var isAdding = false
    @SwiftUI.State private var newTitle = ""
    @SwiftUI.State private var newColor = "#4F46E5"
    @SwiftUI.State private var colorPickerTaskId: Int? = nil

    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private var cardFill: Color { Color.primary.opacity(0.055) }

    var body: some View {
        let cells = CalendarGridHelper.monthCells(for: cal.displayedMonth)
        let dayTasks = cal.tasks(on: cal.selectedDate)
        let isViewingToday = Calendar.current.isDateInToday(cal.selectedDate)
        let ddls = isViewingToday ? cal.upcomingDDLs(limit: 4) : []

        HStack(spacing: 12) {
            // Left: Compact Mini Month Calendar
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Text(CalendarGridHelper.monthTitle(cal.displayedMonth))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.primary)
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.20)) { cal.shiftMonth(by: -1) }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .semibold))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)

                    Button {
                        withAnimation(.easeOut(duration: 0.20)) { cal.jumpToToday() }
                    } label: {
                        Text("今")
                            .font(.system(size: 9.5, weight: .semibold))
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(cardFill))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.primary)

                    Button {
                        withAnimation(.easeOut(duration: 0.20)) { cal.shiftMonth(by: 1) }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                }

                // Weekday headers
                HStack(spacing: 0) {
                    ForEach(weekdays, id: \.self) { w in
                        Text(w)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }

                // Day grid
                let cols = Array(repeating: GridItem(.flexible(), spacing: 1), count: 7)
                LazyVGrid(columns: cols, spacing: 2) {
                    ForEach(cells) { cell in
                        let isSel = Calendar.current.isDate(cell.date, inSameDayAs: cal.selectedDate)
                        let dayItems = cal.tasks(on: cell.date)
                        Button {
                            cal.selectDate(cell.date)
                        } label: {
                            VStack(spacing: 1.5) {
                                Text("\(cell.dayNumber)")
                                    .font(.system(size: 10.5, weight: cell.isToday || isSel ? .bold : .regular, design: .rounded))
                                    .foregroundColor(
                                        cell.isToday ? .white :
                                        (cell.isCurrentMonth ? .primary : .secondary.opacity(0.4))
                                    )
                                    .frame(width: 20, height: 18)
                                    .background(
                                        Circle().fill(
                                            cell.isToday ? Color.red.opacity(0.88) :
                                            (isSel ? Color.accentColor.opacity(0.18) : Color.clear)
                                        )
                                    )

                                // Up to 3 tiny color dots
                                HStack(spacing: 2) {
                                    ForEach(dayItems.prefix(3)) { t in
                                        Circle()
                                            .fill(t.displayColor)
                                            .frame(width: 3.2, height: 3.2)
                                    }
                                }
                                .frame(height: 3.5)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 1)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .id(CalendarManager.dayKey(cal.displayedMonth))
                .transition(.asymmetric(
                    insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                ))
                Spacer(minLength: 0)
            }
            .clipped()
            .frame(width: 212)

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 0.7)
                .padding(.vertical, 4)

            // Right: Selected Day Agenda + Quick Add + Expand Full Month
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Text(CalendarGridHelper.dayHeaderTitle(cal.selectedDate))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()

                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            isAdding.toggle()
                        }
                    } label: {
                        Image(systemName: isAdding ? "xmark" : "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.primary)
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(cardFill))
                    }
                    .buttonStyle(.plain)
                    .help("快速新建日程")

                    Button(action: onExpandMonth) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 9, weight: .semibold))
                            Text("月历")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                }

                if isAdding {
                    VStack(spacing: 5) {
                        HStack(spacing: 6) {
                            TextField("新建日程，回车保存…", text: $newTitle)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.06))
                                )
                                .onSubmit { commitNewTask() }

                            Button("添加") { commitNewTask() }
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4.5)
                                .background(Capsule().fill(Color(hex: newColor)))
                                .buttonStyle(.plain)
                        }
                        HStack(spacing: 7) {
                            ForEach(CalendarManager.presetColors, id: \.hex) { item in
                                Button {
                                    newColor = item.hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: item.hex))
                                        .frame(width: 13, height: 13)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.primary, lineWidth: newColor == item.hex ? 1.5 : 0)
                                                .padding(-2)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 2)
                    }
                    .padding(7)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(cardFill)
                    )
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 5) {
                        if dayTasks.isEmpty {
                            Text("当天暂无日程")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 14)
                        } else {
                            ForEach(dayTasks) { task in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Button {
                                            cal.toggleTask(task)
                                        } label: {
                                            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 13))
                                                .foregroundColor(task.displayColor)
                                        }
                                        .buttonStyle(.plain)

                                        Text(task.title)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundColor(task.isCompleted ? .secondary : .primary)
                                            .strikethrough(task.isCompleted)
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                withAnimation(.easeOut(duration: 0.14)) {
                                                    colorPickerTaskId = (colorPickerTaskId == task.id) ? nil : task.id
                                                }
                                            }

                                        Button {
                                            cal.deleteTask(id: task.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundColor(.secondary.opacity(0.6))
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    if colorPickerTaskId == task.id {
                                        HStack(spacing: 7) {
                                            ForEach(CalendarManager.presetColors, id: \.hex) { item in
                                                Button {
                                                    cal.updateTaskColor(id: task.id, colorHex: item.hex)
                                                    colorPickerTaskId = nil
                                                } label: {
                                                    Circle()
                                                        .fill(Color(hex: item.hex))
                                                        .frame(width: 12, height: 12)
                                                        .overlay(
                                                            Circle()
                                                                .stroke(Color.primary, lineWidth: task.colorHex.uppercased() == item.hex.uppercased() ? 1.5 : 0)
                                                                .padding(-1.5)
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                                .help(item.name)
                                            }
                                            Spacer()
                                        }
                                        .padding(.leading, 20)
                                        .padding(.bottom, 1)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(cardFill)
                                        .overlay(
                                            HStack {
                                                RoundedRectangle(cornerRadius: 2)
                                                    .fill(task.displayColor)
                                                    .frame(width: 3)
                                                    .padding(.vertical, 4)
                                                    .padding(.leading, 2)
                                                Spacer()
                                            }
                                        )
                                )
                                .contextMenu {
                                    Menu("切换颜色") {
                                        ForEach(CalendarManager.presetColors, id: \.hex) { item in
                                            Button(item.name) {
                                                cal.updateTaskColor(id: task.id, colorHex: item.hex)
                                            }
                                        }
                                    }
                                    Button(task.isCompleted ? "标记未完成" : "标记已完成") {
                                        cal.toggleTask(task)
                                    }
                                    Button("复制到明天") {
                                        if let base = CalendarManager.dateFromKey(task.startDayKey),
                                           let next = Calendar.current.date(byAdding: .day, value: 1, to: base) {
                                            cal.duplicateTask(id: task.id, to: next)
                                        }
                                    }
                                    Button("再复制一份") {
                                        cal.duplicateTask(id: task.id)
                                    }
                                    Button("复制文字") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(task.title, forType: .string)
                                    }
                                    Divider()
                                    Button("删除", role: .destructive) {
                                        cal.deleteTask(id: task.id)
                                    }
                                }
                            }
                        }

                        if !ddls.isEmpty {
                            Text("即将到来")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundColor(.secondary)
                                .padding(.top, 4)
                                .padding(.leading, 2)

                            ForEach(ddls, id: \.task.id) { item in
                                Button {
                                    if let d = CalendarManager.dateFromKey(item.task.startDayKey) {
                                        cal.selectDate(d)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(item.task.displayColor)
                                            .frame(width: 6, height: 6)
                                        Text(item.task.title)
                                            .font(.system(size: 11))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(item.daysLeft)天后")
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                            .foregroundColor(item.daysLeft <= 5 ? .red : .secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(0.035))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func commitNewTask() {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        cal.addTask(title: t, date: cal.selectedDate, colorHex: newColor)
        newTitle = ""
        isAdding = false
    }
}

// MARK: - Full-Month / Full-Week Dynamic Island Expanded Calendar View

enum FullCalendarMode: String, CaseIterable {
    case month = "月"
    case week = "周"
}

struct FullMonthCalendarView: View {
    @ObservedObject var cal: CalendarManager
    var onBack: () -> Void
    var onTogglePin: () -> Void

    @Namespace private var modePillNS
    @SwiftUI.State private var mode: FullCalendarMode = .month
    @SwiftUI.State private var editingTask: CalendarTask? = nil
    @SwiftUI.State private var addingForDate: Date? = nil
    @SwiftUI.State private var draftTitle: String = ""
    @SwiftUI.State private var draftColor: String = "#4F46E5"
    @SwiftUI.State private var draftDate: Date = Date()
    @SwiftUI.State private var dropTargetDayKey: String? = nil
    @SwiftUI.State private var inspectorNewTitle: String = ""
    @SwiftUI.State private var inspectorNewColor: String = "#4F46E5"

    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private var cardFill: Color { Color.primary.opacity(0.045) }

    var body: some View {
        VStack(spacing: 10) {
            // VisionOS-style centered floating control pill aligned to 540px NotchIsland footprint
            ZStack {
                HStack(spacing: 7) {
                    Button {
                        withAnimation(.easeOut(duration: 0.22)) {
                            if mode == .month {
                                cal.shiftMonth(by: -1)
                            } else {
                                cal.shiftWeek(by: -1)
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)

                    Text(headerTitle)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.primary)
                        .contentTransition(.numericText())
                        .frame(minWidth: mode == .month ? 84 : 112)

                    Button {
                        withAnimation(.easeOut(duration: 0.22)) {
                            if mode == .month {
                                cal.shiftMonth(by: 1)
                            } else {
                                cal.shiftWeek(by: 1)
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(.easeOut(duration: 0.22)) {
                            cal.jumpToToday()
                        }
                    } label: {
                        Text("今天")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.primary.opacity(0.85))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)

                    // Month / Week segmented pill with native sliding glass indicator
                    HStack(spacing: 2) {
                        ForEach(FullCalendarMode.allCases, id: \.self) { m in
                            Button {
                                mode = m
                            } label: {
                                Text(m.rawValue)
                                    .font(.system(size: 11, weight: mode == m ? .bold : .medium))
                                    .foregroundColor(mode == m ? .primary : .secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background {
                                        if mode == m {
                                            Capsule()
                                                .fill(Color.primary.opacity(0.13))
                                                .matchedGeometryEffect(id: "calModePill", in: modePillNS)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .animation(.easeInOut(duration: 0.18), value: mode)
                    .padding(2)
                    .background(Capsule().fill(Color.primary.opacity(0.05)))
                }

                HStack {
                    Button(action: onBack) {
                        HStack(spacing: 3.5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Cal")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(.primary.opacity(0.88))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button(action: onTogglePin) {
                        Image(systemName: cal.isFullCalendarPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(cal.isFullCalendarPinned ? .orange : .secondary)
                            .frame(width: 26, height: 26)
                            .background(
                                Circle().fill(cal.isFullCalendarPinned ? Color.orange.opacity(0.14) : Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("固定在顶部（不自动收起）")
                }
                .padding(.horizontal, 6)
            }
            .frame(width: 520, height: 34)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(0.045))
                    .overlay(Capsule().stroke(Color.primary.opacity(0.09), lineWidth: 0.6))
            )
            .padding(.top, 10)

            // Isolated child subviews so toggling `mode` NEVER re-diffs the 42 month cells or 7 week columns!
            ZStack {
                CalendarMonthStageView(
                    cal: cal,
                    isActive: mode == .month,
                    onAdd: { openAdd(for: $0) },
                    onEdit: { openEdit($0) }
                )
                .opacity(mode == .month ? 1 : 0)
                .zIndex(mode == .month ? 1 : 0)
                .allowsHitTesting(mode == .month)

                CalendarWeekStageView(
                    cal: cal,
                    isActive: mode == .week,
                    onAdd: { openAdd(for: $0) },
                    onEdit: { openEdit($0) }
                )
                .opacity(mode == .week ? 1 : 0)
                .zIndex(mode == .week ? 1 : 0)
                .allowsHitTesting(mode == .week)
            }
            .animation(.easeInOut(duration: 0.16), value: mode)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Inline Create / Edit Glass Dock (appears smoothly at bottom when adding or editing a task)
            if editingTask != nil || addingForDate != nil {
                editorDock
                    .padding(.horizontal, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }

    private var headerTitle: String {
        if mode == .month {
            return CalendarGridHelper.monthTitle(cal.displayedMonth)
        }
        return CalendarGridHelper.weekRangeTitle(for: CalendarGridHelper.weekCells(containing: cal.selectedDate))
    }

    private var editorDock: some View {
        HStack(spacing: 10) {
            Text(editingTask != nil ? "编辑日程" : "新建日程 (\(CalendarManager.dayKey(draftDate)))")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)

            TextField("输入日程内容…", text: $draftTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                )
                .onSubmit { saveDraft() }

            HStack(spacing: 6) {
                ForEach(CalendarManager.presetColors, id: \.hex) { item in
                    Button {
                        draftColor = item.hex
                        if let existing = editingTask {
                            cal.updateTaskColor(id: existing.id, colorHex: item.hex)
                        }
                    } label: {
                        Circle()
                            .fill(Color(hex: item.hex))
                            .frame(width: 15, height: 15)
                            .overlay(
                                Circle()
                                    .stroke(Color.primary, lineWidth: draftColor.uppercased() == item.hex.uppercased() ? 1.6 : 0)
                                    .padding(-2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(item.name)
                }
            }

            if let t = editingTask {
                Button(t.isCompleted ? "标未完" : "标完成") {
                    cal.toggleTask(t)
                    closeEditor()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.green)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.green.opacity(0.14)))
                .buttonStyle(.plain)

                Button("复制") {
                    cal.duplicateTask(id: t.id)
                    closeEditor()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.accentColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                .buttonStyle(.plain)

                Button("删除") {
                    cal.deleteTask(id: t.id)
                    closeEditor()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.red)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.red.opacity(0.14)))
                .buttonStyle(.plain)
            }

            Button("保存") { saveDraft() }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color(hex: draftColor)))
                .buttonStyle(.plain)

            Button { closeEditor() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 0.7)
                )
        )
    }

    private func openAdd(for date: Date) {
        editingTask = nil
        addingForDate = date
        draftTitle = ""
        draftColor = "#4F46E5"
        draftDate = date
    }

    private func openEdit(_ task: CalendarTask) {
        addingForDate = nil
        editingTask = task
        draftTitle = task.title
        draftColor = task.colorHex
        draftDate = CalendarManager.dateFromKey(task.startDayKey) ?? cal.selectedDate
    }

    private func saveDraft() {
        let t = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let existing = editingTask {
            cal.updateTask(id: existing.id, title: t, colorHex: draftColor, startDate: draftDate)
        } else {
            cal.addTask(title: t, date: draftDate, colorHex: draftColor)
        }
        closeEditor()
    }

    private func closeEditor() {
        editingTask = nil
        addingForDate = nil
        draftTitle = ""
    }
}

// MARK: - Isolated Month & Week Subviews (zero re-diff when toggling Month <-> Week!)

@MainActor
private func sharedHandleTaskDrop(cal: CalendarManager, providers: [NSItemProvider], to date: Date) -> Bool {
    let isCopy = NSEvent.modifierFlags.contains(.option)
    if let tid = cal.draggingTaskId {
        cal.draggingTaskId = nil
        if isCopy {
            cal.duplicateTask(id: tid, to: date)
        } else {
            cal.moveTask(id: tid, to: date)
        }
        return true
    }
    guard let p = providers.first else { return false }
    if p.canLoadObject(ofClass: NSString.self) {
        _ = p.loadObject(ofClass: NSString.self) { obj, _ in
            guard let str = obj as? String, str.hasPrefix("task:"), let tid = Int(str.dropFirst(5)) else { return }
            Task { @MainActor in
                if isCopy {
                    cal.duplicateTask(id: tid, to: date)
                } else {
                    cal.moveTask(id: tid, to: date)
                }
            }
        }
        return true
    }
    return false
}

@MainActor
@ViewBuilder
private func sharedTaskContextMenu(cal: CalendarManager, task: CalendarTask, onEdit: @escaping (CalendarTask) -> Void) -> some View {
    Menu("切换颜色") {
        ForEach(CalendarManager.presetColors, id: \.hex) { item in
            Button(item.name) {
                cal.updateTaskColor(id: task.id, colorHex: item.hex)
            }
        }
    }
    Button("编辑日程") {
        onEdit(task)
    }
    Button(task.isCompleted ? "标记未完成" : "标记已完成") {
        cal.toggleTask(task)
    }
    Divider()
    Button("复制到明天") {
        if let base = CalendarManager.dateFromKey(task.startDayKey),
           let next = Calendar.current.date(byAdding: .day, value: 1, to: base) {
            cal.duplicateTask(id: task.id, to: next)
        }
    }
    Button("再复制一份") {
        cal.duplicateTask(id: task.id)
    }
    Button("复制文字") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(task.title, forType: .string)
    }
    Divider()
    Button("删除", role: .destructive) {
        cal.deleteTask(id: task.id)
    }
}

private struct CalendarMonthStageView: View {
    @ObservedObject var cal: CalendarManager
    var isActive: Bool
    var onAdd: (Date) -> Void
    var onEdit: (CalendarTask) -> Void

    @SwiftUI.State private var dropTargetDayKey: String? = nil
    @SwiftUI.State private var inspectorNewTitle: String = ""
    @SwiftUI.State private var inspectorNewColor: String = "#4F46E5"

    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private var cardFill: Color { Color.primary.opacity(0.045) }

    var body: some View {
        let monthCells = CalendarGridHelper.monthCells(for: cal.displayedMonth)
        let rowCount = monthCells.count / 7
        let selectedKey = CalendarManager.dayKey(cal.selectedDate)

        HStack(spacing: 12) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(weekdays, id: \.self) { w in
                        Text(w)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }

                VStack(spacing: 5) {
                    ForEach(0..<rowCount, id: \.self) { r in
                        HStack(spacing: 5) {
                            ForEach(0..<7, id: \.self) { c in
                                let cell = monthCells[r * 7 + c]
                                dayCellView(cell, isSelected: cell.id == selectedKey)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
                .id(CalendarManager.dayKey(cal.displayedMonth))
                .transition(.asymmetric(
                    insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                ))
            }
            .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            selectedDayInspector
                .frame(width: 244)
                .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
    }

    private func dayCellView(_ cell: CalendarDayCell, isSelected: Bool) -> some View {
        let items = cal.tasks(forDayKey: cell.id)
        let isDrop = dropTargetDayKey == cell.id

        let fillColor: Color = isDrop
            ? Color.accentColor.opacity(0.16)
            : (isSelected ? Color.accentColor.opacity(0.08) : (cell.isCurrentMonth ? cardFill : Color.primary.opacity(0.018)))
        let strokeColor: Color = isDrop
            ? Color.accentColor
            : (isSelected ? Color.accentColor.opacity(0.55) : (cell.isToday ? Color.red.opacity(0.42) : Color.primary.opacity(0.06)))
        let strokeWidth: CGFloat = (isDrop || isSelected) ? 1.2 : 0.6

        return VStack(alignment: .leading, spacing: 2.5) {
            dayCellHeader(cell, isSelected: isSelected, count: items.count)

            if items.count > 3 {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(items) { task in
                            monthTaskPill(task, cellDate: cell.date)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { task in
                        monthTaskPill(task, cellDate: cell.date)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(5.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(strokeColor, lineWidth: strokeWidth)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            cal.selectDate(cell.date)
        }
        .onDrop(of: isActive ? [UTType.utf8PlainText, UTType.plainText, UTType.text] : [], isTargeted: Binding(
            get: { dropTargetDayKey == cell.id },
            set: { hit in dropTargetDayKey = hit ? cell.id : (dropTargetDayKey == cell.id ? nil : dropTargetDayKey) }
        )) { providers in
            sharedHandleTaskDrop(cal: cal, providers: providers, to: cell.date)
        }
    }

    private func dayCellHeader(_ cell: CalendarDayCell, isSelected: Bool, count: Int) -> some View {
        let numColor: Color = cell.isToday ? .white : (cell.isCurrentMonth ? .primary : .secondary.opacity(0.45))
        let badgeBg: Color = cell.isToday ? Color.red.opacity(0.88) : (isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        return HStack(spacing: 4) {
            Text("\(cell.dayNumber)")
                .font(.system(size: 11, weight: (cell.isToday || isSelected) ? .bold : .medium, design: .rounded))
                .foregroundColor(numColor)
                .frame(width: 20, height: 20)
                .background(Circle().fill(badgeBg))

            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundColor(.secondary.opacity(0.65))
            }

            Spacer()

            Button {
                cal.selectDate(cell.date)
                onAdd(cell.date)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.7))
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
        }
    }

    private func monthTaskPill(_ task: CalendarTask, cellDate: Date) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(task.displayColor)
                .frame(width: 2.5, height: 11)

            Text(task.title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(task.isCompleted ? .secondary : .primary)
                .strikethrough(task.isCompleted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(task.displayColor.opacity(task.isCompleted ? 0.08 : 0.14))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            cal.selectDate(cellDate)
            onEdit(task)
        }
        .onDrag {
            cal.draggingTaskId = task.id
            return NSItemProvider(object: "task:\(task.id)" as NSString)
        }
        .contextMenu { sharedTaskContextMenu(cal: cal, task: task, onEdit: onEdit) }
    }

    private var selectedDayInspector: some View {
        let items = cal.tasks(on: cal.selectedDate)
        let pendingCount = items.filter { !$0.isCompleted }.count

        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(CalendarGridHelper.dayHeaderTitle(cal.selectedDate))
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(.primary)
                Text(items.isEmpty ? "暂无日程" : "\(items.count) 项日程 · \(pendingCount) 待办")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    if items.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "checkmark.seal")
                                .font(.system(size: 20, weight: .light))
                                .foregroundColor(.secondary.opacity(0.55))
                            Text("这一天很清闲")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        ForEach(items) { task in
                            HStack(spacing: 8) {
                                Button {
                                    cal.toggleTask(task)
                                } label: {
                                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundColor(task.displayColor)
                                }
                                .buttonStyle(.plain)

                                Text(task.title)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(task.isCompleted ? .secondary : .primary)
                                    .strikethrough(task.isCompleted)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    cal.deleteTask(id: task.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundColor(.secondary.opacity(0.55))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7.5)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(task.displayColor.opacity(task.isCompleted ? 0.06 : 0.11))
                                    .overlay(
                                        HStack {
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(task.displayColor)
                                                .frame(width: 3)
                                            Spacer()
                                        }
                                        .padding(.vertical, 5)
                                        .padding(.leading, 3)
                                    )
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onEdit(task)
                            }
                            .onDrag {
                                cal.draggingTaskId = task.id
                                return NSItemProvider(object: "task:\(task.id)" as NSString)
                            }
                            .contextMenu { sharedTaskContextMenu(cal: cal, task: task, onEdit: onEdit) }
                        }
                    }
                }
            }

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    TextField("添加到当天…", text: $inspectorNewTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .onSubmit { submitInspectorAdd() }

                    Button {
                        submitInspectorAdd()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(
                                inspectorNewTitle.trimmingCharacters(in: .whitespaces).isEmpty
                                    ? .secondary.opacity(0.35)
                                    : Color(hex: inspectorNewColor)
                            )
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    ForEach(CalendarManager.presetColors, id: \.hex) { item in
                        Button {
                            inspectorNewColor = item.hex
                        } label: {
                            Circle()
                                .fill(Color(hex: item.hex))
                                .frame(width: 12, height: 12)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary, lineWidth: inspectorNewColor == item.hex ? 1.5 : 0)
                                        .padding(-1.5)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(item.name)
                    }
                    Spacer()
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.primary.opacity(0.035))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.07), lineWidth: 0.6)
                )
        )
    }

    private func submitInspectorAdd() {
        let t = inspectorNewTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        cal.addTask(title: t, date: cal.selectedDate, colorHex: inspectorNewColor)
        inspectorNewTitle = ""
    }
}

private struct CalendarWeekStageView: View {
    @ObservedObject var cal: CalendarManager
    var isActive: Bool
    var onAdd: (Date) -> Void
    var onEdit: (CalendarTask) -> Void

    @SwiftUI.State private var dropTargetDayKey: String? = nil
    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private var cardFill: Color { Color.primary.opacity(0.045) }

    var body: some View {
        let weekCells = CalendarGridHelper.weekCells(containing: cal.selectedDate)
        let weekKey = weekCells.first?.id ?? ""
        ZStack {
            HStack(spacing: 8) {
                ForEach(Array(weekCells.enumerated()), id: \.element.id) { idx, cell in
                    weekColumnView(cell, weekdayLabel: weekdays[idx])
                }
            }
            .id(weekKey)
            .transition(.asymmetric(
                insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
            ))
        }
        .clipped()
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func weekColumnView(_ cell: CalendarDayCell, weekdayLabel: String) -> some View {
        let items = cal.tasks(forDayKey: cell.id)
        let isDrop = dropTargetDayKey == cell.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(weekdayLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(cell.isToday ? .red : .secondary)
                    Text("\(cell.dayNumber)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(cell.isToday ? .red : .primary)
                }
                Spacer()
                Button {
                    cal.selectDate(cell.date)
                    onAdd(cell.date)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
            }

            Divider().opacity(0.45)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(items) { task in
                        HStack(alignment: .top, spacing: 6) {
                            Button {
                                cal.toggleTask(task)
                            } label: {
                                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 12.5))
                                    .foregroundColor(task.displayColor)
                                    .padding(.top, 1)
                            }
                            .buttonStyle(.plain)

                            Text(task.title)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(task.isCompleted ? .secondary : .primary)
                                .strikethrough(task.isCompleted)
                                .lineLimit(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6.5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(task.displayColor.opacity(task.isCompleted ? 0.08 : 0.14))
                                .overlay(
                                    HStack {
                                        RoundedRectangle(cornerRadius: 1.5)
                                            .fill(task.displayColor)
                                            .frame(width: 2.5)
                                        Spacer()
                                    }
                                    .padding(.vertical, 4)
                                    .padding(.leading, 2)
                                )
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            cal.selectDate(cell.date)
                            onEdit(task)
                        }
                        .onDrag {
                            cal.draggingTaskId = task.id
                            return NSItemProvider(object: "task:\(task.id)" as NSString)
                        }
                        .contextMenu { sharedTaskContextMenu(cal: cal, task: task, onEdit: onEdit) }
                    }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isDrop ? Color.accentColor.opacity(0.15) : (cell.isToday ? Color.red.opacity(0.04) : cardFill))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            isDrop ? Color.accentColor : (cell.isToday ? Color.red.opacity(0.4) : Color.primary.opacity(0.06)),
                            lineWidth: isDrop ? 1.4 : 0.7
                        )
                )
        )
        .onDrop(of: isActive ? [UTType.utf8PlainText, UTType.plainText, UTType.text] : [], isTargeted: Binding(
            get: { dropTargetDayKey == cell.id },
            set: { hit in dropTargetDayKey = hit ? cell.id : (dropTargetDayKey == cell.id ? nil : dropTargetDayKey) }
        )) { providers in
            sharedHandleTaskDrop(cal: cal, providers: providers, to: cell.date)
        }
    }
}
