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
    private static let weekRangeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    private static let monthTitleFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f
    }()

    private static let dayHeaderFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()

    private static let dayShortFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日"
        return f
    }()

    private static let weekdayFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EEEE"
        return f
    }()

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
        cells.reserveCapacity(7)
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
        return "\(weekRangeFmt.string(from: first)) – \(weekRangeFmt.string(from: last))"
    }

    static func monthTitle(_ date: Date) -> String {
        monthTitleFmt.string(from: date)
    }

    static func dayHeaderTitle(_ date: Date) -> String {
        dayHeaderFmt.string(from: date)
    }

    static func dayShortTitle(_ date: Date) -> String {
        dayShortFmt.string(from: date)
    }

    static func weekdayTitle(_ date: Date) -> String {
        weekdayFmt.string(from: date)
    }
}

// MARK: - Compact NotchIsland Tab View (540×262)

struct NotchCalendarCompactView: View {
    @ObservedObject var cal: CalendarManager
    var onExpandMonth: () -> Void

    @Namespace private var compactSelectionNS
    @SwiftUI.State private var isAdding = false
    @SwiftUI.State private var newTitle = ""
    @SwiftUI.State private var newColor = "#4F46E5"
    @SwiftUI.State private var colorPickerTaskId: Int? = nil
    @SwiftUI.State private var hoveredTaskId: Int? = nil

    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private var cardFill: Color { Color.primary.opacity(0.05) }

    var body: some View {
        let cells = CalendarGridHelper.monthCells(for: cal.displayedMonth)
        let monthKey = CalendarManager.dayKey(cal.displayedMonth)
        let selectedKey = CalendarManager.dayKey(cal.selectedDate)
        let dayTasks = cal.tasks(forDayKey: selectedKey)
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
                        cal.jumpToToday()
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
                            .foregroundColor(.secondary.opacity(0.75))
                            .frame(maxWidth: .infinity)
                    }
                }

                // Day grid
                let cols = Array(repeating: GridItem(.flexible(), spacing: 1), count: 7)
                LazyVGrid(columns: cols, spacing: 2) {
                    ForEach(cells) { cell in
                        let isSel = cell.id == selectedKey
                        let dayItems = cal.tasks(forDayKey: cell.id)
                        Button {
                            cal.selectDate(cell.date)
                        } label: {
                            VStack(spacing: 1.5) {
                                Text("\(cell.dayNumber)")
                                    .font(.system(size: 10.5, weight: cell.isToday || isSel ? .bold : .regular, design: .rounded))
                                    .foregroundColor(
                                        cell.isToday ? .white :
                                        (cell.isCurrentMonth ? .primary : .secondary.opacity(0.38))
                                    )
                                    .frame(width: 20, height: 18)
                                    .background(
                                        ZStack {
                                            if cell.isToday {
                                                Circle()
                                                    .fill(Color.accentColor)
                                            } else if isSel {
                                                Circle()
                                                    .fill(Color.primary.opacity(0.14))
                                            }
                                        }
                                    )
                                    .animation(.easeOut(duration: 0.14), value: isSel)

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
                .id(monthKey)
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
                        .contentTransition(.numericText(countsDown: cal.dayNavDirection < 0))
                        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: selectedKey)
                    Spacer()

                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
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
                        .background(Capsule().fill(Color.accentColor.opacity(0.11)))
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
                                        .frame(width: 12, height: 12)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.primary, lineWidth: newColor == item.hex ? 1.5 : 0)
                                                .padding(-1.5)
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
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        if dayTasks.isEmpty {
                            Text("当天暂无日程")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary.opacity(0.8))
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 16)
                                .transition(.opacity)
                        } else {
                            ForEach(dayTasks) { task in
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 7) {
                                        Button {
                                            cal.toggleTask(task)
                                        } label: {
                                            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                                                .font(.system(size: 13.5, weight: .medium))
                                                .foregroundColor(task.displayColor)
                                                .contentTransition(.symbolEffect(.replace))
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
                                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                                    colorPickerTaskId = (colorPickerTaskId == task.id) ? nil : task.id
                                                }
                                            }

                                        Button {
                                            cal.deleteTask(id: task.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundColor(.secondary.opacity(0.65))
                                                .frame(width: 16, height: 16)
                                        }
                                        .buttonStyle(.plain)
                                        .opacity(hoveredTaskId == task.id ? 1 : 0)
                                    }

                                    if colorPickerTaskId == task.id {
                                        HStack(spacing: 7) {
                                            ForEach(CalendarManager.presetColors, id: \.hex) { item in
                                                Button {
                                                    cal.updateTaskColor(id: task.id, colorHex: item.hex)
                                                    withAnimation(.easeOut(duration: 0.16)) {
                                                        colorPickerTaskId = nil
                                                    }
                                                } label: {
                                                    Circle()
                                                        .fill(Color(hex: item.hex))
                                                        .frame(width: 11, height: 11)
                                                        .overlay(
                                                            Circle()
                                                                .stroke(Color.primary, lineWidth: task.colorHex.uppercased() == item.hex.uppercased() ? 1.4 : 0)
                                                                .padding(-1.5)
                                                        )
                                                }
                                                .buttonStyle(.plain)
                                                .help(item.name)
                                            }
                                            Spacer()
                                        }
                                        .padding(.leading, 21)
                                        .padding(.bottom, 1)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(hoveredTaskId == task.id || colorPickerTaskId == task.id
                                              ? Color.primary.opacity(0.055)
                                              : Color.primary.opacity(0.025))
                                )
                                .opacity(task.isCompleted ? 0.58 : 1.0)
                                .animation(.spring(response: 0.28, dampingFraction: 0.84), value: task.isCompleted)
                                .onHover { hit in
                                    withAnimation(.easeOut(duration: 0.12)) {
                                        hoveredTaskId = hit ? task.id : (hoveredTaskId == task.id ? nil : hoveredTaskId)
                                    }
                                }
                                .transition(
                                    .asymmetric(
                                        insertion: .opacity.combined(with: .scale(scale: 0.94)),
                                        removal: .opacity.combined(with: .scale(scale: 0.88))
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
                                .foregroundColor(.secondary.opacity(0.75))
                                .padding(.top, 6)
                                .padding(.leading, 4)

                            ForEach(ddls, id: \.task.id) { item in
                                Button {
                                    if let d = CalendarManager.dateFromKey(item.task.startDayKey) {
                                        cal.selectDate(d)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(item.task.displayColor)
                                            .frame(width: 5.5, height: 5.5)
                                        Text(item.task.title)
                                            .font(.system(size: 11))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("\(item.daysLeft)天后")
                                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                                            .foregroundColor(item.daysLeft <= 5 ? Color(red: 0.82, green: 0.28, blue: 0.30) : .secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(0.03))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .id(selectedKey)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .offset(x: cal.dayNavDirection >= 0 ? 10 : -10)),
                            removal: .opacity.combined(with: .offset(x: cal.dayNavDirection >= 0 ? -10 : 10))
                        )
                    )
                }
                .clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func commitNewTask() {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        cal.addTask(title: t, date: cal.selectedDate, colorHex: newColor)
        newTitle = ""
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            isAdding = false
        }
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

    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var modePillNS
    @SwiftUI.State private var mode: FullCalendarMode = .month
    @SwiftUI.State private var hasVisitedWeek: Bool = false

    private var stageVeil: Color {
        colorScheme == .dark ? Color.black.opacity(0.12) : Color.white.opacity(0.16)
    }

    private var pillSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.09) : Color.white.opacity(0.56)
    }

    private var pillRim: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.22), Color.white.opacity(0.06)]
                : [Color.white.opacity(0.88), Color.black.opacity(0.08)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            // VisionOS-style centered floating control pill aligned to 540px NotchIsland footprint
            ZStack {
                HStack(spacing: 7) {
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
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
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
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
                        cal.jumpToToday()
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
                                if m == .week && !hasVisitedWeek {
                                    hasVisitedWeek = true
                                }
                                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                                    mode = m
                                }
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
                    .fill(pillSurface)
                    .overlay(Capsule().stroke(pillRim, lineWidth: 0.75))
            )
            .padding(.top, 10)

            // Isolated Month & lazily-warmed Week subviews (zero double-render on initial open!)
            ZStack {
                CalendarMonthStageView(cal: cal, isActive: mode == .month)
                    .opacity(mode == .month ? 1 : 0)
                    .zIndex(mode == .month ? 1 : 0)
                    .allowsHitTesting(mode == .month)

                if hasVisitedWeek {
                    CalendarWeekStageView(cal: cal, isActive: mode == .week)
                        .opacity(mode == .week ? 1 : 0)
                        .zIndex(mode == .week ? 1 : 0)
                        .allowsHitTesting(mode == .week)
                }
            }
            .animation(.easeInOut(duration: 0.16), value: mode)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(stageVeil)
    }

    private var headerTitle: String {
        if mode == .month {
            return CalendarGridHelper.monthTitle(cal.displayedMonth)
        }
        return CalendarGridHelper.weekRangeTitle(for: CalendarGridHelper.weekCells(containing: cal.selectedDate))
    }
}

// MARK: - Shared Helpers & Things 3 Style Inline Task Card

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
private func sharedTaskContextMenu(cal: CalendarManager, task: CalendarTask, onEdit: @escaping () -> Void) -> some View {
    Menu("切换颜色") {
        ForEach(CalendarManager.presetColors, id: \.hex) { item in
            Button(item.name) {
                cal.updateTaskColor(id: task.id, colorHex: item.hex)
            }
        }
    }
    Button("编辑日程") {
        onEdit()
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

/// Sculpted floating Apple capsule shown under the cursor during .onDrag (replaces blurry default snapshot!)
private struct DragTaskPreviewPill: View {
    let task: CalendarTask

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(task.displayColor)
                .frame(width: 3, height: 13)
            Text(task.title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(.regularMaterial)
                .overlay(
                    Capsule()
                        .stroke(task.displayColor.opacity(0.35), lineWidth: 0.8)
                )
        )
        .frame(maxWidth: 190)
    }
}

/// Single-container DropDelegate replacing 42 (or 7) per-cell AppKit .onDrop NSView responders!
/// Registered ONCE on the outer grid container so flipping months/weeks creates ZERO drop responders.
private struct CalendarGridDropDelegate: DropDelegate {
    let cal: CalendarManager
    let cells: [CalendarDayCell]
    let columns: Int
    let rows: Int
    let gridSize: CGSize
    let isActive: Bool
    let currentTargetKey: String?
    let onTargetChange: (String?, Bool) -> Void

    private func cell(at location: CGPoint) -> CalendarDayCell? {
        guard isActive, cal.draggingTask != nil, gridSize.width > 0, gridSize.height > 0, !cells.isEmpty else { return nil }
        let col = min(max(0, Int(location.x / (gridSize.width / CGFloat(columns)))), columns - 1)
        let row = min(max(0, Int(location.y / (gridSize.height / CGFloat(rows)))), rows - 1)
        let idx = row * columns + col
        return idx < cells.count ? cells[idx] : nil
    }

    func validateDrop(info: DropInfo) -> Bool {
        isActive && cal.draggingTask != nil
    }

    func dropEntered(info: DropInfo) {
        guard cal.draggingTask != nil else {
            onTargetChange(nil, false)
            return
        }
        let key = cell(at: info.location)?.id
        let isCopy = NSEvent.modifierFlags.contains(.option)
        if key != currentTargetKey, key != nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        onTargetChange(key, isCopy)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        // Ignore any trailing AppKit dropUpdated fired AFTER performDrop already cleared cal.draggingTask!
        guard cal.draggingTask != nil else {
            onTargetChange(nil, false)
            return DropProposal(operation: .cancel)
        }
        let key = cell(at: info.location)?.id
        let isCopy = NSEvent.modifierFlags.contains(.option)
        if key != currentTargetKey, key != nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        onTargetChange(key, isCopy)
        return DropProposal(operation: isCopy ? .copy : .move)
    }

    func dropExited(info: DropInfo) {
        onTargetChange(nil, false)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let target = cell(at: info.location) else {
            cal.draggingTask = nil
            cal.draggingTaskId = nil
            onTargetChange(nil, false)
            return false
        }
        let providers = info.itemProviders(for: [UTType.utf8PlainText, UTType.plainText, UTType.text])
        let ok = sharedHandleTaskDrop(cal: cal, providers: providers, to: target.date)
        // Clear draggingTask FIRST so any trailing AppKit dropUpdated is immediately rejected!
        cal.draggingTask = nil
        cal.draggingTaskId = nil
        onTargetChange(nil, false)
        DispatchQueue.main.async {
            onTargetChange(nil, false)
        }
        return ok
    }
}

/// Crisp single-pass GPU fade + gentle upward glide when switching days (zero multi-tick stagger stutter!)
private struct DayListAppearModifier: ViewModifier {
    @SwiftUI.State private var shown: Bool = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 7)
            .onAppear {
                withAnimation(.easeOut(duration: 0.18)) {
                    shown = true
                }
            }
    }
}

/// Things 3 / Apple Reminders style serene task row with zero-lag 120Hz in-place accordion editing.
private struct InlineTaskCardView: View {
    let cal: CalendarManager // plain reference (parent already supplies fresh task value)
    let task: CalendarTask
    let isExpanded: Bool
    var isDimmedByFocus: Bool = false
    var isCompactColumn: Bool = false
    let onToggleExpand: () -> Void
    let onCollapse: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var isHovered: Bool = false
    @SwiftUI.State private var isEditingTitle: Bool = false
    @SwiftUI.State private var draftTitle: String = ""
    @FocusState private var titleFocused: Bool

    private var liftedCardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.11) : Color.white.opacity(0.88)
    }

    private var hoverCardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.54)
    }

    private var restingCompactFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.46)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    cal.toggleTask(task)
                } label: {
                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: isCompactColumn ? 13 : 14.5, weight: .medium))
                        .foregroundColor(task.displayColor)
                        .contentTransition(.symbolEffect(.replace))
                        .padding(.top, 1)
                }
                .buttonStyle(.plain)

                if isExpanded && isEditingTitle {
                    TextField("日程内容…", text: $draftTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: isCompactColumn ? 11.5 : 12.5, weight: .medium))
                        .foregroundColor(.primary)
                        .focused($titleFocused)
                        .onSubmit { commitTitleEdit() }
                } else {
                    Text(task.title)
                        .font(.system(size: isCompactColumn ? 11.5 : 12.5, weight: .medium))
                        .foregroundColor(task.isCompleted ? .secondary : .primary)
                        .strikethrough(task.isCompleted)
                        .lineLimit(isCompactColumn ? 3 : 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isExpanded {
                                draftTitle = task.title
                                isEditingTitle = true
                                DispatchQueue.main.async {
                                    titleFocused = true
                                }
                            } else {
                                onToggleExpand()
                            }
                        }
                }

                Button {
                    cal.deleteTask(id: task.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.65))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .opacity(!isExpanded && isHovered ? 1 : 0)
                .allowsHitTesting(!isExpanded && isHovered)
            }
            .padding(.horizontal, isCompactColumn ? 7 : 10)
            .padding(.vertical, isCompactColumn ? 6.5 : 8)

            // Zero-teardown continuous-height drawer (0 <-> 56pt): 0 structural insertions/removals, locked 120Hz!
            VStack(alignment: .leading, spacing: 8) {
                // Minimalist live color dots
                HStack(spacing: isCompactColumn ? 5 : 7) {
                    ForEach(CalendarManager.presetColors, id: \.hex) { item in
                        let active = task.colorHex.uppercased() == item.hex.uppercased()
                        Button {
                            cal.updateTaskColor(id: task.id, colorHex: item.hex)
                        } label: {
                            Circle()
                                .fill(Color(hex: item.hex))
                                .frame(width: isCompactColumn ? 10 : 11.5, height: isCompactColumn ? 10 : 11.5)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary.opacity(0.75), lineWidth: active ? 1.4 : 0)
                                        .padding(-2)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(item.name)
                    }
                    Spacer(minLength: 0)
                }

                // Restrained Apple action strip
                HStack(spacing: 5) {
                    Button {
                        cal.duplicateTask(id: task.id)
                        onCollapse()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.055)))
                    }
                    .buttonStyle(.plain)
                    .help("复制日程")

                    Button {
                        cal.deleteTask(id: task.id)
                        onCollapse()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(Color(red: 0.80, green: 0.26, blue: 0.30))
                            .frame(width: 24, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(red: 0.80, green: 0.26, blue: 0.30).opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help("删除日程")

                    Spacer(minLength: 0)

                    Button {
                        commitAndCollapse()
                    } label: {
                        Text("完成")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(colorScheme == .dark ? .black : .white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.84)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, isCompactColumn ? 7 : 32)
            .padding(.trailing, isCompactColumn ? 7 : 10)
            .padding(.bottom, 9)
            .frame(height: isExpanded ? 56 : 0, alignment: .top)
            .opacity(isExpanded ? 1 : 0)
            .clipped()
            .allowsHitTesting(isExpanded)
        }
        .background(
            RoundedRectangle(cornerRadius: isExpanded ? 12 : 9, style: .continuous)
                .fill(
                    isExpanded
                        ? liftedCardFill
                        : (isHovered ? hoverCardFill : (isCompactColumn ? restingCompactFill : Color.clear))
                )
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(task.displayColor.opacity(0.85))
                        .frame(width: 2.5)
                        .padding(.vertical, 8)
                        .padding(.leading, 3.5)
                        .opacity(isExpanded ? 1 : 0)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: isExpanded ? 12 : 9, style: .continuous)
                        .stroke(
                            isExpanded
                                ? (colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.085))
                                : Color.clear,
                            lineWidth: 0.7
                        )
                )
        )
        .opacity(isExpanded ? 1.0 : (isDimmedByFocus ? 0.50 : (task.isCompleted ? 0.55 : 1.0)))
        .contentShape(Rectangle())
        .onHover { hit in
            isHovered = hit
        }
        .onTapGesture {
            if !isExpanded {
                onToggleExpand()
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            if !expanded {
                if isEditingTitle {
                    saveIfChanged()
                    isEditingTitle = false
                    titleFocused = false
                }
            } else {
                draftTitle = task.title
            }
        }
        .onAppear {
            draftTitle = task.title
        }
        .onDrag({
            cal.draggingTaskId = task.id
            cal.draggingTask = task
            return NSItemProvider(object: "task:\(task.id)" as NSString)
        }, preview: {
            DragTaskPreviewPill(task: task)
        })
        .contextMenu {
            sharedTaskContextMenu(cal: cal, task: task, onEdit: {
                if !isExpanded { onToggleExpand() }
            })
        }
    }

    private func saveIfChanged() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != task.title else { return }
        let d = CalendarManager.dateFromKey(task.startDayKey) ?? cal.selectedDate
        cal.updateTask(id: task.id, title: trimmed, colorHex: task.colorHex, startDate: d)
    }

    private func commitTitleEdit() {
        saveIfChanged()
        isEditingTitle = false
        titleFocused = false
    }

    private func commitAndCollapse() {
        if isEditingTitle {
            saveIfChanged()
            isEditingTitle = false
            titleFocused = false
        }
        onCollapse()
    }
}

// MARK: - Month Stage View (Zero-Lag Single-DropDelegate Grid + In-Place Tactile Date Pill + Isolated Inspector)

private struct CalendarMonthStageView: View {
    @ObservedObject var cal: CalendarManager
    var isActive: Bool

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var dropTargetDayKey: String? = nil
    @SwiftUI.State private var isCopyDrag: Bool = false
    @SwiftUI.State private var expandedTaskId: Int? = nil
    @SwiftUI.State private var gridSize: CGSize = .zero

    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    private var panelSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.065) : Color.white.opacity(0.54)
    }

    private var panelRim: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.18), Color.white.opacity(0.04)]
                : [Color.white.opacity(0.84), Color.black.opacity(0.07)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var hairlineColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.065)
    }

    var body: some View {
        let monthCells = CalendarGridHelper.monthCells(for: cal.displayedMonth)
        let rowCount = monthCells.count / 7
        let monthKey = CalendarManager.dayKey(cal.displayedMonth)
        let selectedKey = CalendarManager.dayKey(cal.selectedDate)

        HStack(spacing: 14) {
            // Left: Unified Serene Hairline Month Canvas
            VStack(spacing: 0) {
                // Clean weekday header strip
                HStack(spacing: 0) {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { idx, w in
                        Text(w)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(idx >= 5 ? .secondary.opacity(0.6) : .secondary.opacity(0.85))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                }

                Rectangle()
                    .fill(hairlineColor)
                    .frame(height: 0.6)

                // Zero per-cell .onDrop/.onHover! One single DropDelegate on the outer container!
                ZStack {
                    MonthStaticCellsGrid(
                        cal: cal,
                        monthKey: monthKey,
                        monthCells: monthCells,
                        rowCount: rowCount,
                        tasksVersion: cal.tasksVersion,
                        selectedKey: selectedKey,
                        dropTargetDayKey: dropTargetDayKey,
                        isCopyDrag: isCopyDrag,
                        justLandedTaskId: cal.justLandedTaskId,
                        colorScheme: colorScheme,
                        hairlineColor: hairlineColor,
                        onTapTask: { cellDate, tid in
                            cal.selectDate(cellDate)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                expandedTaskId = (expandedTaskId == tid) ? nil : tid
                            }
                        },
                        onEditTask: { cellDate, tid in
                            cal.selectDate(cellDate)
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                expandedTaskId = tid
                            }
                        }
                    )
                    .equatable()
                    .compositingGroup()
                    .id(monthKey)
                    .transition(.asymmetric(
                        insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                    ))
                }
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { gridSize = geo.size }
                            .onChange(of: geo.size) { _, newSize in gridSize = newSize }
                    }
                )
                .onDrop(
                    of: [UTType.utf8PlainText, UTType.plainText, UTType.text],
                    delegate: CalendarGridDropDelegate(
                        cal: cal,
                        cells: monthCells,
                        columns: 7,
                        rows: max(1, rowCount),
                        gridSize: gridSize,
                        isActive: isActive,
                        currentTargetKey: dropTargetDayKey,
                        onTargetChange: { key, copy in
                            if dropTargetDayKey != key || isCopyDrag != copy {
                                withAnimation(.easeOut(duration: 0.09)) {
                                    dropTargetDayKey = key
                                    isCopyDrag = copy
                                }
                            }
                        }
                    )
                )
            }
            .clipped()
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(panelSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(panelRim, lineWidth: 0.8)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right: Isolated Things 3 / Apple Reminders Day Inspector
            DayInspectorPaneView(
                cal: cal,
                expandedTaskId: $expandedTaskId,
                panelSurface: panelSurface,
                panelRim: panelRim,
                hairlineColor: hairlineColor
            )
            .frame(width: 268)
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
        .onChange(of: selectedKey) { _, _ in
            if dropTargetDayKey != nil {
                dropTargetDayKey = nil
            }
            if let eid = expandedTaskId, !cal.tasks(forDayKey: selectedKey).contains(where: { $0.id == eid }) {
                expandedTaskId = nil
            }
        }
        .onChange(of: cal.tasksVersion) { _, _ in
            if dropTargetDayKey != nil {
                dropTargetDayKey = nil
            }
        }
        .onChange(of: monthKey) { _, _ in
            if dropTargetDayKey != nil {
                dropTargetDayKey = nil
            }
        }
    }
}

/// Ultra-lightweight Equatable 42-cell grid: ZERO per-cell .onHover, ZERO per-cell .onDrop, ZERO cross-grid dragging ball!
/// Clicking a day gives an instantaneous Apple Calendar in-place tactile pill pop with zero dirty-rect lag.
private struct MonthStaticCellsGrid: View, Equatable {
    let cal: CalendarManager // plain reference (NOT @ObservedObject!)
    let monthKey: String
    let monthCells: [CalendarDayCell]
    let rowCount: Int
    let tasksVersion: Int
    let selectedKey: String
    let dropTargetDayKey: String?
    let isCopyDrag: Bool
    let justLandedTaskId: Int?
    let colorScheme: ColorScheme
    let hairlineColor: Color
    let onTapTask: (Date, Int) -> Void
    let onEditTask: (Date, Int) -> Void

    nonisolated static func == (lhs: MonthStaticCellsGrid, rhs: MonthStaticCellsGrid) -> Bool {
        lhs.monthKey == rhs.monthKey &&
        lhs.tasksVersion == rhs.tasksVersion &&
        lhs.selectedKey == rhs.selectedKey &&
        lhs.dropTargetDayKey == rhs.dropTargetDayKey &&
        lhs.isCopyDrag == rhs.isCopyDrag &&
        lhs.justLandedTaskId == rhs.justLandedTaskId &&
        lhs.colorScheme == rhs.colorScheme
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rowCount, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { c in
                        let cell = monthCells[r * 7 + c]
                        dayCellView(
                            cell,
                            isSelected: cell.id == selectedKey,
                            isWeekend: c >= 5,
                            showRightDivider: c < 6,
                            showBottomDivider: r < rowCount - 1
                        )
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func dayCellView(
        _ cell: CalendarDayCell,
        isSelected: Bool,
        isWeekend: Bool,
        showRightDivider: Bool,
        showBottomDivider: Bool
    ) -> some View {
        let items = cal.tasks(forDayKey: cell.id)
        let dragging = cal.draggingTask
        let isDrop = (dropTargetDayKey == cell.id) && (dragging != nil)
        let ballBg: Color = colorScheme == .dark ? Color(white: 0.94) : Color(white: 0.14)
        let ballFg: Color = colorScheme == .dark ? .black : .white
        let numColor: Color = cell.isToday
            ? .white
            : (isSelected ? ballFg : (cell.isCurrentMonth ? (isWeekend ? .primary.opacity(0.70) : .primary) : .secondary.opacity(0.32)))

        return VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 4) {
                Text("\(cell.dayNumber)")
                    .font(.system(size: 11, weight: (cell.isToday || isSelected) ? .bold : .medium, design: .rounded))
                    .foregroundColor(numColor)
                    .frame(width: 22, height: 22)
                    .background {
                        ZStack {
                            if cell.isToday {
                                Circle()
                                    .fill(Color.accentColor)
                                    .frame(width: 21, height: 21)
                                if isSelected {
                                    Circle()
                                        .stroke(Color.accentColor.opacity(0.55), lineWidth: 1.5)
                                        .frame(width: 26, height: 26)
                                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                                }
                            } else if isSelected {
                                Circle()
                                    .fill(ballBg)
                                    .frame(width: 22, height: 22)
                                    .transition(.scale(scale: 0.82).combined(with: .opacity))
                            }
                        }
                        .animation(.spring(response: 0.20, dampingFraction: 0.82), value: isSelected)
                    }

                if items.count > 3 {
                    Text("\(items.count)")
                        .font(.system(size: 9, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundColor(.secondary.opacity(0.6))
                }
                Spacer(minLength: 0)
                if isDrop && isCopyDrag {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.accentColor)
                }
            }

            if items.count > 3 {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(items) { task in
                            monthTaskPill(task, cellDate: cell.date)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(items) { task in
                        monthTaskPill(task, cellDate: cell.date)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            if isDrop {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.075))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.accentColor.opacity(0.42), lineWidth: 1.0)
                    )
                    .padding(3)
            } else if cell.isToday {
                // Today: soft airy wash + sleek top accent edge (never boxy!)
                ZStack(alignment: .top) {
                    Color.accentColor.opacity(colorScheme == .dark ? 0.08 : 0.045)
                    Capsule()
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(height: 2.2)
                        .padding(.horizontal, 8)
                        .padding(.top, 1.5)
                }
            }
        }
        .overlay(alignment: .trailing) {
            if showRightDivider {
                Rectangle().fill(hairlineColor).frame(width: 0.5)
            }
        }
        .overlay(alignment: .bottom) {
            if showBottomDivider {
                Rectangle().fill(hairlineColor).frame(height: 0.5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            cal.selectDate(cell.date)
        }
    }

    private func monthTaskPill(_ task: CalendarTask, cellDate: Date) -> some View {
        let isDraggingThis = dropTargetDayKey != nil && cal.draggingTask?.id == task.id
        let isJustLanded = justLandedTaskId == task.id
        let baseTint: Color = task.displayColor.opacity(
            colorScheme == .dark
                ? (task.isCompleted ? 0.07 : 0.17)
                : (task.isCompleted ? 0.045 : 0.095)
        )
        return HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(task.displayColor.opacity(task.isCompleted ? 0.45 : 0.92))
                .frame(width: 2.5, height: 11)

            Text(task.title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(task.isCompleted ? .secondary : .primary.opacity(0.92))
                .strikethrough(task.isCompleted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isJustLanded ? task.displayColor.opacity(colorScheme == .dark ? 0.28 : 0.18) : baseTint)
        )
        .opacity(isDraggingThis ? 0.34 : (task.isCompleted ? 0.52 : 1.0))
        .animation(.easeOut(duration: 0.16), value: isJustLanded)
        .animation(.easeOut(duration: 0.10), value: isDraggingThis)
        .contentShape(Rectangle())
        .onTapGesture {
            onTapTask(cellDate, task.id)
        }
        .onDrag({
            cal.draggingTaskId = task.id
            cal.draggingTask = task
            return NSItemProvider(object: "task:\(task.id)" as NSString)
        }, preview: {
            DragTaskPreviewPill(task: task)
        })
        .contextMenu {
            sharedTaskContextMenu(cal: cal, task: task, onEdit: {
                onEditTask(cellDate, task.id)
            })
        }
    }
}

/// Isolated Things 3 / Apple Reminders Right Inspector (typing/editing NEVER touches the 42-cell month grid!)
private struct DayInspectorPaneView: View {
    @ObservedObject var cal: CalendarManager
    @Binding var expandedTaskId: Int?
    let panelSurface: Color
    let panelRim: LinearGradient
    let hairlineColor: Color

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var inspectorNewTitle: String = ""
    @SwiftUI.State private var inspectorNewColor: String = "#4F46E5"
    @SwiftUI.State private var showComposerColors: Bool = false
    @FocusState private var composerFocused: Bool

    var body: some View {
        let selectedKey = CalendarManager.dayKey(cal.selectedDate)
        let items = cal.tasks(forDayKey: selectedKey)
        let pendingCount = items.filter { !$0.isCompleted }.count
        let doneCount = items.count - pendingCount
        let progress = items.isEmpty ? 0.0 : Double(doneCount) / Double(items.count)
        let dayDir = cal.dayNavDirection
        let isToday = Calendar.current.isDateInToday(cal.selectedDate)

        VStack(alignment: .leading, spacing: 10) {
            // Editorial Date Header + Minimalist Progress Ring
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(CalendarGridHelper.dayShortTitle(cal.selectedDate))
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundColor(.primary)
                            .contentTransition(.numericText(countsDown: dayDir < 0))
                        if isToday {
                            Text("今天")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                .transition(.scale(scale: 0.85).combined(with: .opacity))
                        }
                    }
                    Text(items.isEmpty
                         ? CalendarGridHelper.weekdayTitle(cal.selectedDate)
                         : "\(CalendarGridHelper.weekdayTitle(cal.selectedDate)) · \(pendingCount) 待办")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .contentTransition(.numericText(countsDown: dayDir < 0))
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.86), value: selectedKey)
                .animation(.spring(response: 0.26, dampingFraction: 0.86), value: pendingCount)

                Spacer()

                if !items.isEmpty {
                    ZStack {
                        Circle()
                            .stroke(Color.primary.opacity(0.08), lineWidth: 2.2)
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(
                                progress >= 1.0 ? Color(red: 0.16, green: 0.68, blue: 0.46) : Color.accentColor,
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .animation(.spring(response: 0.36, dampingFraction: 0.82), value: progress)
                    }
                    .frame(width: 18, height: 18)
                    .help("已完成 \(doneCount)/\(items.count)")
                }
            }
            .padding(.horizontal, 4)

            Rectangle()
                .fill(hairlineColor)
                .frame(height: 0.6)

            // Clean Things 3 Agenda List (zero ScrollViewReader fight, zero 42-cell redraw on unfold!)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    if items.isEmpty {
                        VStack(spacing: 7) {
                            Image(systemName: "sun.max")
                                .font(.system(size: 20, weight: .light))
                                .foregroundColor(.secondary.opacity(0.45))
                            Text("这一天很清闲")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondary.opacity(0.75))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, task in
                            InlineTaskCardView(
                                cal: cal,
                                task: task,
                                isExpanded: expandedTaskId == task.id,
                                isDimmedByFocus: expandedTaskId != nil && expandedTaskId != task.id,
                                onToggleExpand: {
                                    withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                        expandedTaskId = (expandedTaskId == task.id) ? nil : task.id
                                    }
                                },
                                onCollapse: {
                                    withAnimation(.spring(response: 0.20, dampingFraction: 0.90)) {
                                        expandedTaskId = nil
                                    }
                                }
                            )
                            .id(task.id)
                            .transition(
                                .asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.95)).combined(with: .move(edge: .top)),
                                    removal: .opacity.combined(with: .scale(scale: 0.90))
                                )
                            )

                            if idx < items.count - 1 {
                                let hideDivider = expandedTaskId == task.id || expandedTaskId == items[idx + 1].id
                                Rectangle()
                                    .fill(hairlineColor)
                                    .frame(height: 0.5)
                                    .padding(.leading, 32)
                                    .padding(.trailing, 8)
                                    .opacity(hideDivider ? 0 : 1)
                            }
                        }
                    }
                }
                .modifier(DayListAppearModifier())
                .id(selectedKey)
            }
            .clipped()

            // Sleek Single-Line Quick-Add Composer
            VStack(spacing: 7) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                            showComposerColors.toggle()
                        }
                    } label: {
                        Circle()
                            .fill(Color(hex: inspectorNewColor))
                            .frame(width: 10, height: 10)
                            .overlay(
                                Circle()
                                    .stroke(Color.primary.opacity(showComposerColors ? 0.65 : 0.15), lineWidth: showComposerColors ? 1.4 : 0.8)
                                    .padding(-2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help("选择标签颜色")

                    TextField("添加到当天…", text: $inspectorNewTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .focused($composerFocused)
                        .onSubmit { submitInspectorAdd() }

                    if !inspectorNewTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button {
                            submitInspectorAdd()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 17))
                                .foregroundColor(Color(hex: inspectorNewColor))
                        }
                        .buttonStyle(.plain)
                        .transition(.scale(scale: 0.75).combined(with: .opacity))
                    }
                }

                if showComposerColors || composerFocused {
                    HStack(spacing: 8) {
                        ForEach(CalendarManager.presetColors, id: \.hex) { item in
                            let active = inspectorNewColor.uppercased() == item.hex.uppercased()
                            Button {
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.86)) {
                                    inspectorNewColor = item.hex
                                }
                            } label: {
                                Circle()
                                    .fill(Color(hex: item.hex))
                                    .frame(width: 11.5, height: 11.5)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.primary.opacity(0.75), lineWidth: active ? 1.4 : 0)
                                            .padding(-2)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(item.name)
                        }
                        Spacer()
                    }
                    .padding(.leading, 1)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(composerFocused
                          ? (colorScheme == .dark ? Color.white.opacity(0.09) : Color.white)
                          : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.038)))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.primary.opacity(composerFocused ? 0.14 : 0.05), lineWidth: 0.65)
                    )
            )
            .animation(.spring(response: 0.24, dampingFraction: 0.86), value: composerFocused)
            .animation(.spring(response: 0.24, dampingFraction: 0.86), value: inspectorNewTitle.isEmpty)
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(panelSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(panelRim, lineWidth: 0.8)
                )
        )
    }

    private func submitInspectorAdd() {
        let t = inspectorNewTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        cal.addTask(title: t, date: cal.selectedDate, colorHex: inspectorNewColor)
        inspectorNewTitle = ""
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            showComposerColors = false
        }
    }
}

// MARK: - Week Stage View (Serene 7-Column Layout + Single DropDelegate + In-Place Tactile Date Pill)

private struct CalendarWeekStageView: View {
    @ObservedObject var cal: CalendarManager
    var isActive: Bool

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var dropTargetDayKey: String? = nil
    @SwiftUI.State private var isCopyDrag: Bool = false
    @SwiftUI.State private var expandedTaskId: Int? = nil
    @SwiftUI.State private var addingDayKey: String? = nil
    @SwiftUI.State private var inlineNewTitle: String = ""
    @SwiftUI.State private var inlineNewColor: String = "#4F46E5"
    @SwiftUI.State private var gridSize: CGSize = .zero

    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    private var colSurface: Color {
        colorScheme == .dark ? Color.white.opacity(0.065) : Color.white.opacity(0.54)
    }

    private var colRim: LinearGradient {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.white.opacity(0.18), Color.white.opacity(0.04)]
                : [Color.white.opacity(0.84), Color.black.opacity(0.07)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        let weekCells = CalendarGridHelper.weekCells(containing: cal.selectedDate)
        let weekKey = weekCells.first?.id ?? ""
        let selectedKey = CalendarManager.dayKey(cal.selectedDate)

        ZStack {
            HStack(spacing: 8) {
                ForEach(Array(weekCells.enumerated()), id: \.element.id) { idx, cell in
                    weekColumnView(cell, weekdayLabel: weekdays[idx], isSelected: cell.id == selectedKey)
                }
            }
            .compositingGroup()
            .id(weekKey)
            .transition(.asymmetric(
                insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
            ))
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { gridSize = geo.size }
                    .onChange(of: geo.size) { _, newSize in gridSize = newSize }
            }
        )
        .onDrop(
            of: [UTType.utf8PlainText, UTType.plainText, UTType.text],
            delegate: CalendarGridDropDelegate(
                cal: cal,
                cells: weekCells,
                columns: 7,
                rows: 1,
                gridSize: gridSize,
                isActive: isActive,
                currentTargetKey: dropTargetDayKey,
                onTargetChange: { key, copy in
                    if dropTargetDayKey != key || isCopyDrag != copy {
                        withAnimation(.easeOut(duration: 0.14)) {
                            dropTargetDayKey = key
                            isCopyDrag = copy
                        }
                    }
                }
            )
        )
        .clipped()
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: cal.tasksVersion) { _, _ in
            if dropTargetDayKey != nil { dropTargetDayKey = nil }
        }
        .onChange(of: selectedKey) { _, _ in
            if dropTargetDayKey != nil { dropTargetDayKey = nil }
        }
        .onChange(of: weekKey) { _, _ in
            if dropTargetDayKey != nil { dropTargetDayKey = nil }
        }
    }

    private func weekColumnView(_ cell: CalendarDayCell, weekdayLabel: String, isSelected: Bool) -> some View {
        let items = cal.tasks(forDayKey: cell.id)
        let dragging = cal.draggingTask
        let isDrop = (dropTargetDayKey == cell.id) && (dragging != nil)
        let isAddingHere = addingDayKey == cell.id
        let ballBg: Color = colorScheme == .dark ? Color(white: 0.94) : Color(white: 0.14)
        let ballFg: Color = colorScheme == .dark ? .black : .white

        let baseFill: Color = isDrop
            ? Color.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.085)
            : (cell.isToday ? Color.accentColor.opacity(colorScheme == .dark ? 0.09 : 0.05) : colSurface)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(weekdayLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(cell.isToday ? .accentColor : .secondary)
                        .frame(height: 14, alignment: .leading)
                    Text("\(cell.dayNumber)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(cell.isToday ? .white : (isSelected ? ballFg : .primary))
                        .frame(width: 28, height: 28)
                        .background {
                            ZStack {
                                if cell.isToday {
                                    Circle()
                                        .fill(Color.accentColor)
                                        .frame(width: 27, height: 27)
                                    if isSelected {
                                        Circle()
                                            .stroke(Color.accentColor.opacity(0.55), lineWidth: 1.5)
                                            .frame(width: 33, height: 33)
                                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                                    }
                                } else if isSelected {
                                    Circle()
                                        .fill(ballBg)
                                        .frame(width: 28, height: 28)
                                        .transition(.scale(scale: 0.82).combined(with: .opacity))
                                }
                            }
                            .animation(.spring(response: 0.20, dampingFraction: 0.82), value: isSelected)
                        }
                }
                Spacer()
                Button {
                    cal.selectDate(cell.date)
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                        if addingDayKey == cell.id {
                            addingDayKey = nil
                        } else {
                            addingDayKey = cell.id
                            inlineNewTitle = ""
                        }
                    }
                } label: {
                    Image(systemName: isAddingHere ? "xmark" : "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.7))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.05)))
                }
                .buttonStyle(.plain)
            }

            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.6)

            if isAddingHere {
                VStack(spacing: 6) {
                    TextField("新建日程…", text: $inlineNewTitle)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .onSubmit { commitWeekInlineAdd(for: cell.date) }

                    HStack(spacing: 4.5) {
                        ForEach(CalendarManager.presetColors, id: \.hex) { item in
                            Circle()
                                .fill(Color(hex: item.hex))
                                .frame(width: 9.5, height: 9.5)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary.opacity(0.75), lineWidth: inlineNewColor == item.hex ? 1.3 : 0)
                                        .padding(-1.5)
                                )
                                .onTapGesture { inlineNewColor = item.hex }
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(7)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.055))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 0.65)
                        )
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(items) { task in
                        InlineTaskCardView(
                            cal: cal,
                            task: task,
                            isExpanded: expandedTaskId == task.id,
                            isDimmedByFocus: expandedTaskId != nil && expandedTaskId != task.id,
                            isCompactColumn: true,
                            onToggleExpand: {
                                cal.selectDate(cell.date)
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                    expandedTaskId = (expandedTaskId == task.id) ? nil : task.id
                                }
                            },
                            onCollapse: {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                    expandedTaskId = nil
                                }
                            }
                        )
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.94)),
                                removal: .opacity.combined(with: .scale(scale: 0.88))
                            )
                        )
                    }
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(baseFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(
                                isDrop ? AnyShapeStyle(Color.accentColor.opacity(0.42)) : AnyShapeStyle(colRim),
                                lineWidth: isDrop ? 1.0 : 0.8
                            )
                    )
                if cell.isToday && !isDrop {
                    Capsule()
                        .fill(Color.accentColor.opacity(0.75))
                        .frame(height: 2.2)
                        .padding(.horizontal, 14)
                        .padding(.top, 2)
                }
            }
        )
        .contentShape(Rectangle())
        .onTapGesture {
            cal.selectDate(cell.date)
        }
    }

    private func commitWeekInlineAdd(for date: Date) {
        let t = inlineNewTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        cal.addTask(title: t, date: date, colorHex: inlineNewColor)
        inlineNewTitle = ""
        withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
            addingDayKey = nil
        }
    }
}
