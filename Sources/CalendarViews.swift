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
                                    ZStack {
                                        if newColor == item.hex {
                                            Circle()
                                                .strokeBorder(Color.primary, lineWidth: 1.5)
                                        }
                                        Circle()
                                            .fill(Color(hex: item.hex))
                                            .frame(width: 11.5, height: 11.5)
                                    }
                                    .frame(width: 17, height: 17)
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
                                                    ZStack {
                                                        if task.colorHex.uppercased() == item.hex.uppercased() {
                                                            Circle()
                                                                .strokeBorder(Color.primary, lineWidth: 1.4)
                                                        }
                                                        Circle()
                                                            .fill(Color(hex: item.hex))
                                                            .frame(width: 11, height: 11)
                                                    }
                                                    .frame(width: 16, height: 16)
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

            // Mount ONLY the active stage so hidden Week columns never burn CPU when editing in Month view!
            ZStack {
                if mode == .month {
                    CalendarMonthStageView(cal: cal, isActive: true)
                        .transition(.opacity)
                } else {
                    CalendarWeekStageView(cal: cal, isActive: true)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.14), value: mode)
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

// MARK: - 120Hz Hardware-Isolated Drag Engine (Dedicated 240×82 NSPanel — 0 NSHostingView Redraws Per Pixel!)

@MainActor
private final class CalendarDragGhostModel: ObservableObject {
    @Published var task: CalendarTask? = nil
    @Published var isCopy: Bool = false
    @Published var targetDateBadge: String? = nil
}

/// Tiny floating pill rendered inside its own 240×82 NSPanel so 120Hz mouse dragging
/// moves via WindowServer setFrameOrigin (0.03ms) with ZERO 1140×720 calendar redraws!
private struct CalendarDragGhostPillView: View {
    @ObservedObject var model: CalendarDragGhostModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if let task = model.task {
                let pillBg: Color = colorScheme == .dark
                    ? Color(white: 0.17).opacity(0.96)
                    : Color.white.opacity(0.97)
                let rimColor: Color = task.displayColor.opacity(colorScheme == .dark ? 0.55 : 0.42)

                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(task.displayColor)
                            .frame(width: 3, height: 13)
                        Text(task.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6.5)
                    .background(
                        ZStack {
                            Capsule().fill(pillBg)
                            Capsule().fill(task.displayColor.opacity(colorScheme == .dark ? 0.14 : 0.08))
                        }
                        .overlay(Capsule().stroke(rimColor, lineWidth: 0.9))
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.40 : 0.16), radius: 10, y: 5)
                    )
                    .overlay(alignment: .topTrailing) {
                        if model.isCopy {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white, Color(red: 0.16, green: 0.72, blue: 0.46))
                                .offset(x: 5, y: -5)
                        }
                    }
                    .frame(maxWidth: 205)

                    if let badge = model.targetDateBadge {
                        Text(model.isCopy ? "复制到 \(badge)" : "移至 \(badge)")
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(
                                Capsule().fill(
                                    model.isCopy
                                        ? Color(red: 0.16, green: 0.68, blue: 0.46).opacity(0.95)
                                        : Color.accentColor.opacity(0.94)
                                )
                            )
                    }
                }
            }
        }
        .frame(width: 240, height: 82)
        .background(Color.clear)
    }
}

@MainActor
final class CalendarDragGhostWindow {
    static let shared = CalendarDragGhostWindow()

    private let model = CalendarDragGhostModel()
    private var panel: NSPanel?
    private var hideToken: UInt64 = 0
    private let panelW: CGFloat = 240
    private let panelH: CGFloat = 82

    func prewarm() {
        _ = ensurePanel()
    }

    private func ensurePanel() -> NSPanel {
        if let p = panel { return p }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: panelW, height: panelH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: CalendarDragGhostPillView(model: model))
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = host
        self.panel = p
        return p
    }

    private func originForMouse(_ pt: NSPoint) -> NSPoint {
        NSPoint(x: pt.x - panelW / 2, y: pt.y - panelH / 2 - 4)
    }

    func show(task: CalendarTask, isCopy: Bool, at screenPoint: NSPoint) {
        hideToken &+= 1
        model.task = task
        model.isCopy = isCopy
        model.targetDateBadge = nil
        let p = ensurePanel()
        p.contentView?.layer?.removeAllAnimations()
        p.contentView?.layer?.transform = CATransform3DIdentity
        p.resetForStageShow()
        p.setFrameOrigin(originForMouse(screenPoint))
        p.orderFrontRegardless()
    }

    func moveToMouse() {
        panel?.setFrameOrigin(originForMouse(NSEvent.mouseLocation))
    }

    func updateBadge(isCopy: Bool, targetDateBadge: String?) {
        if model.isCopy != isCopy { model.isCopy = isCopy }
        if model.targetDateBadge != targetDateBadge { model.targetDateBadge = targetDateBadge }
    }

    func hideImmediately() {
        hideToken &+= 1
        panel?.orderOut(nil)
        panel?.alphaValue = 1.0
        panel?.contentView?.layer?.removeAllAnimations()
        panel?.contentView?.layer?.transform = CATransform3DIdentity
        model.task = nil
        model.targetDateBadge = nil
    }

    /// Ultra-crisp 0.06s hardware handoff so the real pill catches momentum immediately with zero gap.
    func landAndFade() {
        guard let p = panel, p.isVisible else {
            hideImmediately()
            return
        }
        hideToken &+= 1
        let token = hideToken
        model.targetDateBadge = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.06
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hideToken == token else { return }
                self.panel?.orderOut(nil)
                self.panel?.alphaValue = 1.0
                self.panel?.contentView?.layer?.removeAllAnimations()
                self.panel?.contentView?.layer?.transform = CATransform3DIdentity
                self.model.task = nil
            }
        })
    }

    func snapBackAndHide(to startScreenPoint: NSPoint) {
        guard let p = panel, p.isVisible else {
            hideImmediately()
            return
        }
        hideToken &+= 1
        let token = hideToken
        model.targetDateBadge = nil
        let targetOrigin = originForMouse(startScreenPoint)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.15
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            p.animator().setFrameOrigin(targetOrigin)
            p.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.hideToken == token else { return }
                self.panel?.orderOut(nil)
                self.panel?.alphaValue = 1.0
                self.model.task = nil
            }
        })
    }
}

/// Plain non-ObservableObject drag state machine: 0 SwiftUI notifications per pixel moved!
@MainActor
private final class CalendarDragEngine {
    var gridFrame: CGRect = .zero
    var onDraggingTaskChange: ((Int?) -> Void)?
    var onTargetChange: ((String?, Bool) -> Void)?

    private var activeTaskId: Int? = nil
    private var startScreenPoint: NSPoint = .zero
    private var lastHoveredKey: String? = nil
    private var lastIsCopy: Bool = false

    private func hitCell(at location: CGPoint, cells: [CalendarDayCell], columns: Int, rows: Int) -> CalendarDayCell? {
        guard gridFrame.width > 0, gridFrame.height > 0, !cells.isEmpty, gridFrame.contains(location) else {
            return nil
        }
        let localX = location.x - gridFrame.minX
        let localY = location.y - gridFrame.minY
        let col = min(max(0, Int(localX / (gridFrame.width / CGFloat(columns)))), columns - 1)
        let row = min(max(0, Int(localY / (gridFrame.height / CGFloat(rows)))), rows - 1)
        let idx = row * columns + col
        return idx < cells.count ? cells[idx] : nil
    }

    func updateDrag(
        task: CalendarTask,
        location: CGPoint,
        cells: [CalendarDayCell],
        columns: Int,
        rows: Int
    ) {
        let copy = NSEvent.modifierFlags.contains(.option)
        if activeTaskId != task.id {
            activeTaskId = task.id
            startScreenPoint = NSEvent.mouseLocation
            CalendarDragGhostWindow.shared.show(task: task, isCopy: copy, at: startScreenPoint)
            onDraggingTaskChange?(task.id)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        } else {
            // Pure hardware WindowServer move — 0 SwiftUI work, locked 120.0 FPS!
            CalendarDragGhostWindow.shared.moveToMouse()
        }

        let hit = hitCell(at: location, cells: cells, columns: columns, rows: rows)
        let hitKey = hit?.id
        if hitKey != lastHoveredKey || copy != lastIsCopy {
            if hitKey != lastHoveredKey, let hk = hitKey, hk != task.startDayKey {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            let badge: String?
            if let h = hit, (h.id != task.startDayKey || copy) {
                let m = Calendar.current.component(.month, from: h.date)
                badge = "\(m)月\(h.dayNumber)日"
            } else {
                badge = nil
            }
            CalendarDragGhostWindow.shared.updateBadge(isCopy: copy, targetDateBadge: badge)
            lastHoveredKey = hitKey
            lastIsCopy = copy
            onTargetChange?(hitKey, copy)
        }
    }

    func endDrag(
        task: CalendarTask,
        location: CGPoint,
        cells: [CalendarDayCell],
        columns: Int,
        rows: Int,
        cal: CalendarManager
    ) {
        guard activeTaskId == task.id else { return }
        let copy = NSEvent.modifierFlags.contains(.option)
        let target = hitCell(at: location, cells: cells, columns: columns, rows: rows)

        activeTaskId = nil
        lastHoveredKey = nil
        lastIsCopy = false
        onTargetChange?(nil, false)
        onDraggingTaskChange?(nil)

        if let target, (target.id != task.startDayKey || copy) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            CalendarDragGhostWindow.shared.landAndFade()
            if copy {
                cal.duplicateTask(id: task.id, to: target.date)
            } else {
                cal.moveTask(id: task.id, to: target.date)
            }
        } else {
            CalendarDragGhostWindow.shared.snapBackAndHide(to: startScreenPoint)
        }
    }

    func cancelImmediately() {
        guard activeTaskId != nil else { return }
        activeTaskId = nil
        lastHoveredKey = nil
        lastIsCopy = false
        CalendarDragGhostWindow.shared.hideImmediately()
        onDraggingTaskChange?(nil)
        onTargetChange?(nil, false)
    }
}

// MARK: - Shared Helpers & Things 3 Style Inline Task Card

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

/// Local single-row glide-up entrance for newly added tasks in the Right Inspector:
/// Floats smoothly up out of the bottom composer without animating the other 42 calendar cells!
private struct TaskRowInsertModifier: ViewModifier {
    let isNew: Bool
    let accent: Color
    @SwiftUI.State private var appeared: Bool
    @SwiftUI.State private var glow: Bool

    init(isNew: Bool, accent: Color) {
        self.isNew = isNew
        self.accent = accent
        self._appeared = SwiftUI.State(initialValue: !isNew)
        self._glow = SwiftUI.State(initialValue: isNew)
    }

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent.opacity(glow ? 0.14 : 0.0))
            )
            .scaleEffect(appeared ? 1.0 : 0.96, anchor: .leading)
            .offset(y: appeared ? 0 : 10)
            .opacity(appeared ? 1.0 : 0.0)
            .onAppear {
                if !appeared {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        appeared = true
                    }
                    withAnimation(.easeOut(duration: 0.38).delay(0.08)) {
                        glow = false
                    }
                }
            }
    }
}

/// Immediate zero-pause touchdown settle: starts ALREADY visible at lifted 1.05x and settles cleanly to 1.0x!
private struct TaskLandedModifier: ViewModifier {
    let shouldPop: Bool
    @SwiftUI.State private var settled: Bool

    init(shouldPop: Bool) {
        self.shouldPop = shouldPop
        self._settled = SwiftUI.State(initialValue: !shouldPop)
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(settled ? 1.0 : 1.055, anchor: .center)
            .offset(y: settled ? 0 : -2.5)
            .onAppear {
                if !settled {
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.80)) {
                        settled = true
                    }
                }
            }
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

/// Isolated inspector selection state: owned via @State in MonthStageView (unsubscribed!)
/// and observed ONLY by DayInspectorPaneView so clicking a task NEVER re-evaluates the 42-cell month grid!
@MainActor
private final class CalendarInspectorState: ObservableObject {
    @Published var expandedTaskId: Int? = nil
}

/// Ultra-lightweight zero-reflow task row inside ScrollView:
/// ZERO hidden buttons, ZERO ScrollView height animation, ZERO sibling dimming — instant 120Hz selection!
private struct MinimalTaskRowView: View {
    let cal: CalendarManager
    let task: CalendarTask
    let isSelected: Bool
    var isCompactColumn: Bool = false
    var isDraggingThis: Bool = false
    let onSelect: () -> Void
    var onDragChanged: ((CalendarTask, CGPoint) -> Void)? = nil
    var onDragEnded: ((CalendarTask, CGPoint) -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var isHovered: Bool = false

    private var selectedFill: Color {
        task.displayColor.opacity(colorScheme == .dark ? 0.18 : 0.10)
    }

    private var hoverFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.07) : Color.white.opacity(0.54)
    }

    private var restingCompactFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.46)
    }

    var body: some View {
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

            Text(task.title)
                .font(.system(size: isCompactColumn ? 11.5 : 12.5, weight: isSelected ? .semibold : .medium))
                .foregroundColor(task.isCompleted ? .secondary : .primary)
                .strikethrough(task.isCompleted)
                .lineLimit(isCompactColumn ? 3 : 2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isHovered && !isSelected {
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
            }
        }
        .padding(.horizontal, isCompactColumn ? 7 : 10)
        .padding(.vertical, isCompactColumn ? 6.5 : 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? selectedFill : (isHovered ? hoverFill : (isCompactColumn ? restingCompactFill : Color.clear)))
                .overlay(alignment: .leading) {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(task.displayColor)
                            .frame(width: 2.5)
                            .padding(.vertical, 6)
                            .padding(.leading, 2.5)
                    }
                }
        )
        .opacity(isDraggingThis ? 0.28 : (task.isCompleted ? 0.55 : 1.0))
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: task.isCompleted)
        .animation(.easeOut(duration: 0.16), value: task.colorHex)
        .contentShape(Rectangle())
        .onHover { hit in
            isHovered = hit
        }
        .onTapGesture {
            onSelect()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named("calStage"))
                .onChanged { val in
                    onDragChanged?(task, val.location)
                }
                .onEnded { val in
                    onDragEnded?(task, val.location)
                }
        )
        .contextMenu {
            sharedTaskContextMenu(cal: cal, task: task, onEdit: onSelect)
        }
    }
}

/// Crisp, zero-reflow docked task editor card rendered OUTSIDE ScrollView so NSScrollView NEVER resizes!
private struct TaskQuickEditorCard: View {
    let cal: CalendarManager
    let task: CalendarTask
    let onDone: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var draftTitle: String = ""
    @SwiftUI.State private var loadedTask: CalendarTask? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(task.displayColor)
                    .frame(width: 3, height: 14)

                TextField("日程内容…", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.primary)
                    .onSubmit {
                        saveIfChanged()
                        onDone()
                    }
            }

            HStack(spacing: 4) {
                ForEach(CalendarManager.presetColors, id: \.hex) { item in
                    let active = task.colorHex.uppercased() == item.hex.uppercased()
                    Button {
                        cal.updateTaskColor(id: task.id, colorHex: item.hex)
                    } label: {
                        ZStack {
                            if active {
                                Circle()
                                    .strokeBorder(Color.primary.opacity(0.75), lineWidth: 1.4)
                            }
                            Circle()
                                .fill(Color(hex: item.hex))
                                .frame(width: 11.5, height: 11.5)
                        }
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(item.name)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                Button {
                    cal.duplicateTask(id: task.id)
                    onDone()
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
                    onDone()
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
                    saveIfChanged()
                    onDone()
                } label: {
                    Text("完成")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(colorScheme == .dark ? .black : .white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 4.5)
                        .background(Capsule().fill(Color.primary.opacity(0.84)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.08), lineWidth: 0.7)
                )
        )
        .onAppear {
            loadedTask = task
            draftTitle = task.title
        }
        .onChange(of: task.id) { _, _ in
            saveIfChanged()
            loadedTask = task
            draftTitle = task.title
        }
        .onDisappear {
            saveIfChanged()
        }
    }

    private func saveIfChanged() {
        let target = loadedTask ?? task
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != target.title else { return }
        let d = CalendarManager.dateFromKey(target.startDayKey) ?? cal.selectedDate
        cal.updateTask(id: target.id, title: trimmed, colorHex: target.colorHex, startDate: d)
    }
}

// MARK: - Month Stage View (120Hz Direct-Manipulation Drag + Isolated Inspector + Equatable 42-Cell Grid)

private struct CalendarMonthStageView: View {
    @ObservedObject var cal: CalendarManager
    var isActive: Bool

    @Environment(\.colorScheme) private var colorScheme
    // Unsubscribed @State references: 120Hz drag pointer & inspector accordion NEVER re-evaluate MonthStageView!
    @SwiftUI.State private var dragEngine = CalendarDragEngine()
    @SwiftUI.State private var inspectorState = CalendarInspectorState()
    @SwiftUI.State private var draggingTaskId: Int? = nil
    @SwiftUI.State private var dropTargetDayKey: String? = nil
    @SwiftUI.State private var isCopyDrag: Bool = false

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
        let rowCount = max(1, monthCells.count / 7)
        let monthKey = CalendarManager.dayKey(cal.displayedMonth)
        let selectedKey = CalendarManager.dayKey(cal.selectedDate)

        ZStack {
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

                    // Equatable 42-cell grid: ZERO NSDraggingSession, ZERO per-frame relayout during 120Hz drag!
                    ZStack {
                        MonthStaticCellsGrid(
                            cal: cal,
                            monthKey: monthKey,
                            monthCells: monthCells,
                            rowCount: rowCount,
                            tasksVersion: cal.tasksVersion,
                            selectedKey: selectedKey,
                            draggingTaskId: draggingTaskId,
                            dropTargetDayKey: dropTargetDayKey,
                            isCopyDrag: isCopyDrag,
                            justLandedTaskId: cal.justLandedTaskId,
                            colorScheme: colorScheme,
                            hairlineColor: hairlineColor,
                            onTapTask: { cellDate, tid in
                                cal.selectDate(cellDate)
                                withAnimation(.easeOut(duration: 0.14)) {
                                    inspectorState.expandedTaskId = (inspectorState.expandedTaskId == tid) ? nil : tid
                                }
                            },
                            onEditTask: { cellDate, tid in
                                cal.selectDate(cellDate)
                                withAnimation(.easeOut(duration: 0.14)) {
                                    inspectorState.expandedTaskId = tid
                                }
                            },
                            onDragChanged: { task, loc in
                                guard isActive else { return }
                                dragEngine.updateDrag(task: task, location: loc, cells: monthCells, columns: 7, rows: rowCount)
                            },
                            onDragEnded: { task, loc in
                                dragEngine.endDrag(task: task, location: loc, cells: monthCells, columns: 7, rows: rowCount, cal: cal)
                            }
                        )
                        .equatable()
                        .id(monthKey)
                        .transition(.asymmetric(
                            insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                        ))
                    }
                    .background(
                        GeometryReader { geo in
                            let rect = geo.frame(in: .named("calStage"))
                            Color.clear
                                .onAppear { dragEngine.gridFrame = rect }
                                .onChange(of: rect) { _, newRect in dragEngine.gridFrame = newRect }
                        }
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

                // Right: Isolated Things 3 / Apple Reminders Day Inspector (also supports 120Hz drag onto Month Grid!)
                DayInspectorPaneView(
                    cal: cal,
                    inspectorState: inspectorState,
                    draggingTaskId: draggingTaskId,
                    panelSurface: panelSurface,
                    panelRim: panelRim,
                    hairlineColor: hairlineColor,
                    onDragChanged: { task, loc in
                        guard isActive else { return }
                        dragEngine.updateDrag(task: task, location: loc, cells: monthCells, columns: 7, rows: rowCount)
                    },
                    onDragEnded: { task, loc in
                        dragEngine.endDrag(task: task, location: loc, cells: monthCells, columns: 7, rows: rowCount, cal: cal)
                    }
                )
                .frame(width: 268)
                .frame(maxHeight: .infinity)
            }
            .padding(.horizontal, 14)
        }
        .coordinateSpace(name: "calStage")
        .onAppear {
            bindDragCallbacks()
        }
        .onChange(of: isActive) { _, active in
            if !active { dragEngine.cancelImmediately() }
        }
        .onChange(of: selectedKey) { _, _ in
            if let eid = inspectorState.expandedTaskId, !cal.tasks(forDayKey: selectedKey).contains(where: { $0.id == eid }) {
                inspectorState.expandedTaskId = nil
            }
        }
        .onChange(of: monthKey) { _, _ in
            dragEngine.cancelImmediately()
        }
    }

    private func bindDragCallbacks() {
        dragEngine.onDraggingTaskChange = { tid in
            if draggingTaskId != tid {
                draggingTaskId = tid
            }
        }
        dragEngine.onTargetChange = { key, copy in
            // Instant snap highlight (no multi-frame 42-cell fade animation during drag!)
            if dropTargetDayKey != key { dropTargetDayKey = key }
            if isCopyDrag != copy { isCopyDrag = copy }
        }
    }
}

/// Ultra-lightweight Equatable 42-cell grid: ZERO per-cell .onHover, ZERO .onDrag/.onDrop, ZERO cross-grid dragging ball!
/// Clicking a day gives an instantaneous Apple Calendar in-place tactile pill pop with zero dirty-rect lag.
private struct MonthStaticCellsGrid: View, Equatable {
    let cal: CalendarManager // plain reference (NOT @ObservedObject!)
    let monthKey: String
    let monthCells: [CalendarDayCell]
    let rowCount: Int
    let tasksVersion: Int
    let selectedKey: String
    let draggingTaskId: Int?
    let dropTargetDayKey: String?
    let isCopyDrag: Bool
    let justLandedTaskId: Int?
    let colorScheme: ColorScheme
    let hairlineColor: Color
    let onTapTask: (Date, Int) -> Void
    let onEditTask: (Date, Int) -> Void
    let onDragChanged: (CalendarTask, CGPoint) -> Void
    let onDragEnded: (CalendarTask, CGPoint) -> Void

    nonisolated static func == (lhs: MonthStaticCellsGrid, rhs: MonthStaticCellsGrid) -> Bool {
        lhs.monthKey == rhs.monthKey &&
        lhs.tasksVersion == rhs.tasksVersion &&
        lhs.selectedKey == rhs.selectedKey &&
        lhs.draggingTaskId == rhs.draggingTaskId &&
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
        let isDrop = (dropTargetDayKey == cell.id) && (draggingTaskId != nil)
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
        let isDraggingThis = draggingTaskId == task.id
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
        .scaleEffect(isDraggingThis ? 0.96 : 1.0)
        .opacity(isDraggingThis ? 0.26 : (task.isCompleted ? 0.52 : 1.0))
        .animation(.easeOut(duration: 0.24), value: isJustLanded)
        .animation(.easeOut(duration: 0.10), value: isDraggingThis)
        .modifier(TaskLandedModifier(shouldPop: isJustLanded))
        .contentShape(Rectangle())
        .onTapGesture {
            onTapTask(cellDate, task.id)
        }
        .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .named("calStage"))
                .onChanged { val in
                    onDragChanged(task, val.location)
                }
                .onEnded { val in
                    onDragEnded(task, val.location)
                }
        )
        .contextMenu {
            sharedTaskContextMenu(cal: cal, task: task, onEdit: {
                onEditTask(cellDate, task.id)
            })
        }
    }
}

/// Isolated Things 3 / Apple Reminders Right Inspector (typing/editing/selecting NEVER touches the 42-cell month grid!)
private struct DayInspectorPaneView: View {
    @ObservedObject var cal: CalendarManager
    @ObservedObject var inspectorState: CalendarInspectorState
    let draggingTaskId: Int?
    let panelSurface: Color
    let panelRim: LinearGradient
    let hairlineColor: Color
    let onDragChanged: (CalendarTask, CGPoint) -> Void
    let onDragEnded: (CalendarTask, CGPoint) -> Void

    @Environment(\.colorScheme) private var colorScheme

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
                        .animation(.spring(response: 0.24, dampingFraction: 0.86), value: pendingCount)
                }
                .animation(.spring(response: 0.24, dampingFraction: 0.88), value: selectedKey)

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
                            .animation(.easeOut(duration: 0.16), value: progress)
                    }
                    .frame(width: 18, height: 18)
                    .help("已完成 \(doneCount)/\(items.count)")
                }
            }
            .padding(.horizontal, 4)

            Rectangle()
                .fill(hairlineColor)
                .frame(height: 0.6)

            // Zero-Reflow ZStack: ScrollView stays 100% constant height — NEVER resizes NSScrollView when opening editor!
            ZStack(alignment: .bottom) {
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
                        } else {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, task in
                                let isSel = inspectorState.expandedTaskId == task.id
                                MinimalTaskRowView(
                                    cal: cal,
                                    task: task,
                                    isSelected: isSel,
                                    isDraggingThis: draggingTaskId == task.id,
                                    onSelect: {
                                        withAnimation(.easeOut(duration: 0.14)) {
                                            inspectorState.expandedTaskId = isSel ? nil : task.id
                                        }
                                    },
                                    onDragChanged: onDragChanged,
                                    onDragEnded: onDragEnded
                                )
                                .modifier(TaskRowInsertModifier(isNew: cal.justLandedTaskId == task.id, accent: task.displayColor))
                                .id(task.id)

                                if idx < items.count - 1 {
                                    Rectangle()
                                        .fill(hairlineColor)
                                        .frame(height: 0.5)
                                        .padding(.leading, 32)
                                        .padding(.trailing, 8)
                                }
                            }
                        }
                    }
                    .padding(.bottom, inspectorState.expandedTaskId != nil ? 124 : 74)
                    .modifier(DayListAppearModifier())
                    .id(selectedKey)
                }
                .clipped()

                // Floating bottom dock: swaps cleanly between Task Editor and Isolated Composer without resizing ScrollView!
                if let eid = inspectorState.expandedTaskId, let activeTask = items.first(where: { $0.id == eid }) {
                    TaskQuickEditorCard(cal: cal, task: activeTask) {
                        withAnimation(.easeOut(duration: 0.13)) {
                            inspectorState.expandedTaskId = nil
                        }
                    }
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.10), radius: 12, y: 4)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else {
                    DayInspectorComposerView(cal: cal)
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity)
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
}

/// Direct AppKit NSTextField bridge: 0 SwiftUI @State/@Binding updates per keystroke,
/// 0 NSHostingView layout passes while typing, native Chinese IME at 0.1ms!
@MainActor
private final class DirectTextFieldHandle {
    weak var textField: NSTextField?
    var onSubmitText: ((String) -> Void)?

    func submitCurrent() {
        guard let tf = textField else { return }
        let raw = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        tf.stringValue = ""
        onSubmitText?(raw)
    }
}

private struct DirectAppKitTextField: NSViewRepresentable {
    let placeholder: String
    let handle: DirectTextFieldHandle
    let onSubmit: (String) -> Void

    final class Coordinator: NSObject, NSTextFieldDelegate {
        let handle: DirectTextFieldHandle
        var onSubmit: (String) -> Void

        init(handle: DirectTextFieldHandle, onSubmit: @escaping (String) -> Void) {
            self.handle = handle
            self.onSubmit = onSubmit
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                // Only submit when IME has no marked composition text!
                if textView.hasMarkedText() { return false }
                let raw = control.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else { return true }
                control.stringValue = ""
                onSubmit(raw)
                return true
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(handle: handle, onSubmit: onSubmit)
    }

    func makeNSView(context: Context) -> NSTextField {
        let tf = NSTextField()
        tf.placeholderString = placeholder
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        tf.textColor = .labelColor
        tf.lineBreakMode = .byTruncatingTail
        tf.usesSingleLineMode = true
        tf.cell?.isScrollable = true
        tf.cell?.wraps = false
        tf.delegate = context.coordinator
        handle.textField = tf
        handle.onSubmitText = onSubmit
        return tf
    }

    func updateNSView(_ nsView: NSTextField, context: Context) {
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
        context.coordinator.onSubmit = onSubmit
        handle.textField = nsView
        handle.onSubmitText = onSubmit
    }
}

/// Zero-lag fixed-height quick-add composer backed by pure AppKit NSTextField:
/// 0 SwiftUI transactions per keystroke, 0 NSHostingView layouts while typing, instant Enter!
private struct DayInspectorComposerView: View {
    let cal: CalendarManager // plain reference (never observes cal!)

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var colorHex: String = "#4F46E5"
    @SwiftUI.State private var fieldHandle = DirectTextFieldHandle()

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: colorHex))
                    .frame(width: 10, height: 10)
                    .frame(width: 16, height: 16)

                DirectAppKitTextField(
                    placeholder: "添加到当天…",
                    handle: fieldHandle,
                    onSubmit: { text in
                        cal.addTask(title: text, date: cal.selectedDate, colorHex: colorHex)
                    }
                )
                .frame(height: 18)

                Button {
                    fieldHandle.submitCurrent()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 17))
                        .foregroundColor(Color(hex: colorHex).opacity(0.88))
                }
                .buttonStyle(.plain)
                .help("添加日程 (Enter)")
            }

            HStack(spacing: 4) {
                ForEach(CalendarManager.presetColors, id: \.hex) { item in
                    let active = colorHex.uppercased() == item.hex.uppercased()
                    Button {
                        colorHex = item.hex
                    } label: {
                        ZStack {
                            if active {
                                Circle()
                                    .strokeBorder(Color.primary.opacity(0.75), lineWidth: 1.4)
                            }
                            Circle()
                                .fill(Color(hex: item.hex))
                                .frame(width: 11.5, height: 11.5)
                        }
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(item.name)
                }
                Spacer()
            }
            .padding(.leading, 1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .dark ? Color(white: 0.15).opacity(0.92) : Color.white.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.65)
                )
        )
    }
}

// MARK: - Week Stage View (Serene 7-Column Layout + 120Hz Direct-Manipulation Drag + In-Place Tactile Date Pill)

private struct CalendarWeekStageView: View {
    @ObservedObject var cal: CalendarManager
    var isActive: Bool

    @Environment(\.colorScheme) private var colorScheme
    @SwiftUI.State private var dragEngine = CalendarDragEngine()
    @SwiftUI.State private var draggingTaskId: Int? = nil
    @SwiftUI.State private var dropTargetDayKey: String? = nil
    @SwiftUI.State private var isCopyDrag: Bool = false
    @SwiftUI.State private var expandedTaskId: Int? = nil
    @SwiftUI.State private var addingDayKey: String? = nil
    @SwiftUI.State private var inlineNewTitle: String = ""
    @SwiftUI.State private var inlineNewColor: String = "#4F46E5"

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

        ZStack(alignment: .bottom) {
            ZStack {
                HStack(spacing: 8) {
                    ForEach(Array(weekCells.enumerated()), id: \.element.id) { idx, cell in
                        weekColumnView(cell, weekdayLabel: weekdays[idx], isSelected: cell.id == selectedKey, weekCells: weekCells)
                    }
                }
                .id(weekKey)
                .transition(.asymmetric(
                    insertion: .move(edge: cal.navDirection >= 0 ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: cal.navDirection >= 0 ? .leading : .trailing).combined(with: .opacity)
                ))
            }
            .background(
                GeometryReader { geo in
                    let rect = geo.frame(in: .named("calStage"))
                    Color.clear
                        .onAppear { dragEngine.gridFrame = rect }
                        .onChange(of: rect) { _, newRect in dragEngine.gridFrame = newRect }
                }
            )
            .clipped()
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let eid = expandedTaskId, let activeTask = cal.tasks.first(where: { $0.id == eid }) {
                TaskQuickEditorCard(cal: cal, task: activeTask) {
                    withAnimation(.easeOut(duration: 0.13)) {
                        expandedTaskId = nil
                    }
                }
                .frame(width: 300)
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.12), radius: 14, y: 6)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .coordinateSpace(name: "calStage")
        .onAppear {
            bindDragCallbacks()
        }
        .onChange(of: isActive) { _, active in
            if !active { dragEngine.cancelImmediately() }
        }
        .onChange(of: weekKey) { _, _ in
            dragEngine.cancelImmediately()
            expandedTaskId = nil
        }
    }

    private func bindDragCallbacks() {
        dragEngine.onDraggingTaskChange = { tid in
            if draggingTaskId != tid {
                draggingTaskId = tid
            }
        }
        dragEngine.onTargetChange = { key, copy in
            if dropTargetDayKey != key { dropTargetDayKey = key }
            if isCopyDrag != copy { isCopyDrag = copy }
        }
    }

    private func weekColumnView(_ cell: CalendarDayCell, weekdayLabel: String, isSelected: Bool, weekCells: [CalendarDayCell]) -> some View {
        let items = cal.tasks(forDayKey: cell.id)
        let isDrop = (dropTargetDayKey == cell.id) && (draggingTaskId != nil)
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

                    HStack(spacing: 2) {
                        ForEach(CalendarManager.presetColors, id: \.hex) { item in
                            ZStack {
                                if inlineNewColor == item.hex {
                                    Circle()
                                        .strokeBorder(Color.primary.opacity(0.75), lineWidth: 1.3)
                                }
                                Circle()
                                    .fill(Color(hex: item.hex))
                                    .frame(width: 9.5, height: 9.5)
                            }
                            .frame(width: 15, height: 15)
                            .contentShape(Circle())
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
                        let isSel = expandedTaskId == task.id
                        MinimalTaskRowView(
                            cal: cal,
                            task: task,
                            isSelected: isSel,
                            isCompactColumn: true,
                            isDraggingThis: draggingTaskId == task.id,
                            onSelect: {
                                cal.selectDate(cell.date)
                                withAnimation(.easeOut(duration: 0.14)) {
                                    expandedTaskId = isSel ? nil : task.id
                                }
                            },
                            onDragChanged: { t, loc in
                                guard isActive else { return }
                                dragEngine.updateDrag(task: t, location: loc, cells: weekCells, columns: 7, rows: 1)
                            },
                            onDragEnded: { t, loc in
                                dragEngine.endDrag(task: t, location: loc, cells: weekCells, columns: 7, rows: 1, cal: cal)
                            }
                        )
                        .modifier(TaskLandedModifier(shouldPop: cal.justLandedTaskId == task.id))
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
