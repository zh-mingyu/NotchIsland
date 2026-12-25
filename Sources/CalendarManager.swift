import Foundation
import SwiftUI
import SQLite3

struct CalendarTask: Identifiable, Equatable {
    let id: Int
    var title: String
    var startDate: String   // "YYYY-MM-DD" (or ISO prefix)
    var endDate: String?    // FullCalendar exclusive end date "YYYY-MM-DD" or nil
    var allDay: Bool
    var isCompleted: Bool
    var colorHex: String

    var startDayKey: String {
        String(startDate.prefix(10))
    }

    var displayColor: Color {
        isCompleted ? Color(hex: "#10B981") : Color(hex: colorHex)
    }

    var rawColor: Color {
        Color(hex: colorHex)
    }

    /// Inclusive date check (FullCalendar stores all-day end_date as exclusive next day, e.g. 12-18..12-19 = only 12-18)
    func occursOn(dayKey: String) -> Bool {
        let s = startDayKey
        guard !s.isEmpty else { return false }
        if dayKey < s { return false }
        if let eRaw = endDate, !eRaw.isEmpty {
            let e = String(eRaw.prefix(10))
            if e > s {
                return dayKey < e
            }
        }
        return dayKey == s
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: Double
        switch cleaned.count {
        case 6:
            r = Double((int >> 16) & 0xFF) / 255.0
            g = Double((int >> 8) & 0xFF) / 255.0
            b = Double(int & 0xFF) / 255.0
        default:
            r = 0.31; g = 0.27; b = 0.90
        }
        self.init(red: r, green: g, blue: b)
    }
}

@MainActor
final class CalendarManager: ObservableObject {
    @Published var tasks: [CalendarTask] = [] {
        didSet { rebuildIndex() }
    }
    private(set) var tasksByDayKey: [String: [CalendarTask]] = [:]
    private(set) var tasksVersion: Int = 0
    @Published var isFullCalendarPinned: Bool = false
    @Published var navDirection: Int = 1
    var dayNavDirection: Int = 1
    var draggingTaskId: Int? = nil
    var draggingTask: CalendarTask? = nil
    @Published var justLandedTaskId: Int? = nil
    private var landedClearWork: DispatchWorkItem?
    @Published var selectedDate: Date = Calendar.current.startOfDay(for: Date())
    @Published var displayedMonth: Date = {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: Date())
        return cal.date(from: comps) ?? Date()
    }()

    static let presetColors: [(hex: String, name: String)] = [
        ("#EF4444", "紧急"),
        ("#F59E0B", "提醒"),
        ("#4F46E5", "科研"),
        ("#06B6D4", "事务"),
        ("#10B981", "完成"),
        ("#8B5CF6", "灵感")
    ]

    private let dbPath: String
    private let ioQueue = DispatchQueue(label: "com.notchisland.calendar.io", qos: .userInitiated)
    private var pollTimer: Timer?
    private var lastModDate: Date?

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    init() {
        let home = NSHomeDirectory()
        let appSup = (home as NSString).appendingPathComponent("Library/Application Support/SDU软院效率中枢")
        try? FileManager.default.createDirectory(atPath: appSup, withIntermediateDirectories: true)
        self.dbPath = (appSup as NSString).appendingPathComponent("todo_calendar.db")
        ensureSchema()
        reload(force: true)

        pollTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.reload(force: false)
            }
        }
    }

    func cleanup() {
        pollTimer?.invalidate()
    }

    static func dayKey(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    static func dateFromKey(_ key: String) -> Date? {
        dayFormatter.date(from: String(key.prefix(10)))
    }

    static func nextDayKey(_ key: String) -> String {
        guard let d = dateFromKey(key),
              let next = Calendar.current.date(byAdding: .day, value: 1, to: d) else {
            return key
        }
        return dayKey(next)
    }

    private func rebuildIndex() {
        var map: [String: [CalendarTask]] = [:]
        let cal = Calendar.current
        for t in tasks {
            let s = t.startDayKey
            guard !s.isEmpty else { continue }
            if let eRaw = t.endDate, !eRaw.isEmpty {
                let e = String(eRaw.prefix(10))
                if e > s, let sDate = Self.dateFromKey(s), let eDate = Self.dateFromKey(e) {
                    var cur = sDate
                    var steps = 0
                    while cur < eDate && steps < 60 {
                        map[Self.dayKey(cur), default: []].append(t)
                        guard let next = cal.date(byAdding: .day, value: 1, to: cur) else { break }
                        cur = next
                        steps += 1
                    }
                    continue
                }
            }
            map[s, default: []].append(t)
        }
        for key in map.keys {
            map[key]?.sort { a, b in
                if a.isCompleted != b.isCompleted { return !a.isCompleted }
                if a.colorHex != b.colorHex { return a.colorHex < b.colorHex }
                return a.id < b.id
            }
        }
        tasksByDayKey = map
        tasksVersion &+= 1
    }

    func tasks(forDayKey key: String) -> [CalendarTask] {
        tasksByDayKey[key] ?? []
    }

    func tasks(on date: Date) -> [CalendarTask] {
        tasksByDayKey[Self.dayKey(date)] ?? []
    }

    /// Upcoming incomplete tasks strictly after today (within next 30 days) for DDL countdown strip
    func upcomingDDLs(limit: Int = 5) -> [(task: CalendarTask, daysLeft: Int)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let todayKey = Self.dayKey(today)
        var out: [(CalendarTask, Int)] = []
        for t in tasks where !t.isCompleted {
            let s = t.startDayKey
            guard s > todayKey, let d = Self.dateFromKey(s) else { continue }
            let diff = cal.dateComponents([.day], from: today, to: d).day ?? 0
            if diff >= 1 && diff <= 30 {
                out.append((t, diff))
            }
        }
        out.sort { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            // Prioritize red (#EF4444) exams/DDLs
            let aRed = a.0.colorHex.uppercased() == "#EF4444"
            let bRed = b.0.colorHex.uppercased() == "#EF4444"
            if aRed != bRed { return aRed }
            return a.0.id < b.0.id
        }
        return Array(out.prefix(limit))
    }

    func selectDate(_ date: Date) {
        let d = Calendar.current.startOfDay(for: date)
        guard !Calendar.current.isDate(d, inSameDayAs: selectedDate) else { return }
        dayNavDirection = d >= selectedDate ? 1 : -1
        let cal = Calendar.current
        let needsMonthChange = !cal.isDate(d, equalTo: displayedMonth, toGranularity: .month)
        if needsMonthChange {
            navDirection = d >= displayedMonth ? 1 : -1
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                selectedDate = d
                let comps = cal.dateComponents([.year, .month], from: d)
                if let m = cal.date(from: comps) {
                    displayedMonth = m
                }
            }
        } else {
            // Same-month selection: avoid global 42-cell withAnimation so the pure-GPU gliding dot
            // and staggered inspector cascade run at locked 120Hz with zero layout stutter!
            selectedDate = d
        }
    }

    func shiftMonth(by delta: Int) {
        navDirection = delta >= 0 ? 1 : -1
        if let next = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    func shiftWeek(by delta: Int) {
        navDirection = delta >= 0 ? 1 : -1
        dayNavDirection = delta >= 0 ? 1 : -1
        if let next = Calendar.current.date(byAdding: .day, value: delta * 7, to: selectedDate) {
            selectedDate = Calendar.current.startOfDay(for: next)
            let cal = Calendar.current
            if !cal.isDate(selectedDate, equalTo: displayedMonth, toGranularity: .month) {
                let comps = cal.dateComponents([.year, .month], from: selectedDate)
                if let m = cal.date(from: comps) {
                    displayedMonth = m
                }
            }
        }
    }

    func jumpToToday() {
        let today = Calendar.current.startOfDay(for: Date())
        dayNavDirection = today >= selectedDate ? 1 : -1
        let cal = Calendar.current
        let needsMonthChange = !cal.isDate(today, equalTo: displayedMonth, toGranularity: .month)
        if needsMonthChange {
            navDirection = today >= displayedMonth ? 1 : -1
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                selectedDate = today
                let comps = cal.dateComponents([.year, .month], from: today)
                if let m = cal.date(from: comps) {
                    displayedMonth = m
                }
            }
        } else {
            selectedDate = today
        }
    }

    // MARK: - SQLite Operations

    private func ensureSchema() {
        let path = dbPath
        ioQueue.async {
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)
            sqlite3_exec(handle, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;", nil, nil, nil)
            let sql = """
            CREATE TABLE IF NOT EXISTS tasks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                start_date TEXT NOT NULL,
                end_date TEXT,
                all_day BOOLEAN DEFAULT 1,
                is_completed BOOLEAN DEFAULT 0,
                color_hex TEXT DEFAULT '#4F46E5'
            );
            """
            sqlite3_exec(handle, sql, nil, nil, nil)
        }
    }

    func reload(force: Bool) {
        let path = dbPath
        let prevMod = lastModDate
        ioQueue.async { [weak self] in
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let mdate = attrs[.modificationDate] as? Date else { return }
            if !force, let prev = prevMod, prev == mdate { return }

            var db: OpaquePointer?
            guard sqlite3_open_v2("file:\(path)?mode=ro", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
                  let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 800)

            let sql = "SELECT id, title, start_date, end_date, all_day, is_completed, color_hex FROM tasks ORDER BY start_date ASC, id ASC"
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else { return }
            defer { sqlite3_finalize(s) }

            var loaded: [CalendarTask] = []
            while sqlite3_step(s) == SQLITE_ROW {
                let id = Int(sqlite3_column_int(s, 0))
                let title = sqlite3_column_text(s, 1).map { String(cString: $0) } ?? ""
                let start = sqlite3_column_text(s, 2).map { String(cString: $0) } ?? ""
                let end = sqlite3_column_text(s, 3).map { String(cString: $0) }
                let allDay = sqlite3_column_int(s, 4) != 0
                let comp = sqlite3_column_int(s, 5) != 0
                let color = sqlite3_column_text(s, 6).map { String(cString: $0) } ?? "#4F46E5"
                loaded.append(CalendarTask(
                    id: id,
                    title: title,
                    startDate: start,
                    endDate: (end?.isEmpty == true) ? nil : end,
                    allDay: allDay,
                    isCompleted: comp,
                    colorHex: color.isEmpty ? "#4F46E5" : color
                ))
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.lastModDate = mdate
                if loaded != self.tasks {
                    if self.tasks.isEmpty {
                        self.tasks = loaded
                    } else {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            self.tasks = loaded
                        }
                    }
                }
            }
        }
    }

    func addTask(title: String, date: Date, colorHex: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let startKey = Self.dayKey(date)
        let endKey = Self.nextDayKey(startKey)
        let path = dbPath

        // Single-pass WAL insert (~0.5-1.5ms): real SQLite rowid immediately -> ZERO tempId->realId double-redraw!
        var insertedId: Int = 0
        var db: OpaquePointer?
        if sqlite3_open(path, &db) == SQLITE_OK, let handle = db {
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 500)
            sqlite3_exec(handle, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;", nil, nil, nil)
            let sql = "INSERT INTO tasks (title, start_date, end_date, all_day, is_completed, color_hex) VALUES (?, ?, ?, 1, 0, ?)"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(s, 1, trimmed, -1, transient)
                sqlite3_bind_text(s, 2, startKey, -1, transient)
                sqlite3_bind_text(s, 3, endKey, -1, transient)
                sqlite3_bind_text(s, 4, colorHex, -1, transient)
                if sqlite3_step(s) == SQLITE_DONE {
                    insertedId = Int(sqlite3_last_insert_rowid(handle))
                }
            }
        } else if let db {
            sqlite3_close(db)
        }
        if let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date {
            self.lastModDate = mdate
        }
        let finalId = insertedId > 0 ? insertedId : (-Int(Date().timeIntervalSinceReferenceDate * 1000) - Int.random(in: 1...999))
        let newTask = CalendarTask(
            id: finalId,
            title: trimmed,
            startDate: startKey,
            endDate: endKey,
            allDay: true,
            isCompleted: false,
            colorHex: colorHex
        )
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        markTaskLanded(finalId)
        var nextTasks = tasks
        nextTasks.append(newTask)
        nextTasks.sort { ($0.startDate, $0.id) < ($1.startDate, $1.id) }
        tasks = nextTasks
    }


    func toggleTask(_ task: CalendarTask) {
        let newState = !task.isCompleted
        // Optimistic UI update + subtle trackpad haptic
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        if let idx = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[idx].isCompleted = newState
        }
        let tid = task.id
        let path = dbPath
        ioQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)

            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, "UPDATE tasks SET is_completed = ? WHERE id = ?", -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                sqlite3_bind_int(s, 1, newState ? 1 : 0)
                sqlite3_bind_int(s, 2, Int32(tid))
                sqlite3_step(s)
            }
            let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            DispatchQueue.main.async {
                if let mdate { self?.lastModDate = mdate }
            }
        }
    }


    func updateTaskColor(id: Int, colorHex: String) {
        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            tasks[idx].colorHex = colorHex
        }
        let path = dbPath
        ioQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)

            let sql = "UPDATE tasks SET color_hex = ? WHERE id = ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(s, 1, colorHex, -1, transient)
                sqlite3_bind_int(s, 2, Int32(id))
                sqlite3_step(s)
            }
            let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            DispatchQueue.main.async {
                if let mdate { self?.lastModDate = mdate }
            }
        }
    }


    func updateTask(id: Int, title: String, colorHex: String, startDate: Date) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let startKey = Self.dayKey(startDate)
        let endKey = Self.nextDayKey(startKey)
        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            tasks[idx].title = trimmed
            tasks[idx].colorHex = colorHex
            tasks[idx].startDate = startKey
            tasks[idx].endDate = endKey
        }
        let path = dbPath
        ioQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)

            let sql = "UPDATE tasks SET title = ?, color_hex = ?, start_date = ?, end_date = ? WHERE id = ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(s, 1, trimmed, -1, transient)
                sqlite3_bind_text(s, 2, colorHex, -1, transient)
                sqlite3_bind_text(s, 3, startKey, -1, transient)
                sqlite3_bind_text(s, 4, endKey, -1, transient)
                sqlite3_bind_int(s, 5, Int32(id))
                sqlite3_step(s)
            }
            let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            DispatchQueue.main.async {
                if let mdate { self?.lastModDate = mdate }
            }
        }
    }


    func duplicateTask(id: Int, to targetDate: Date? = nil) {
        guard let existing = tasks.first(where: { $0.id == id }) else { return }
        let destDate: Date = {
            if let t = targetDate { return t }
            return Self.dateFromKey(existing.startDayKey) ?? selectedDate
        }()
        var spanDays = 1
        if let sDate = Self.dateFromKey(existing.startDayKey),
           let eRaw = existing.endDate,
           let eDate = Self.dateFromKey(eRaw) {
            spanDays = max(1, Calendar.current.dateComponents([.day], from: sDate, to: eDate).day ?? 1)
        }
        let startKey = Self.dayKey(destDate)
        let endDate = Calendar.current.date(byAdding: .day, value: spanDays, to: destDate) ?? destDate
        let endKey = Self.dayKey(endDate)
        let title = existing.title
        let colorHex = existing.colorHex
        let path = dbPath

        // Optimistic instant insert so ⌥-drag touchdown starts on frame 0 with zero DB wait!
        let tempId = -Int(Date().timeIntervalSinceReferenceDate * 1000) - Int.random(in: 1...999)
        let optimistic = CalendarTask(
            id: tempId,
            title: title,
            startDate: startKey,
            endDate: endKey,
            allDay: true,
            isCompleted: false,
            colorHex: colorHex
        )
        markTaskLanded(tempId)
        var nextTasks = tasks
        nextTasks.append(optimistic)
        nextTasks.sort { ($0.startDate, $0.id) < ($1.startDate, $1.id) }
        tasks = nextTasks

        ioQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)

            var insertedId: Int = 0
            let sql = "INSERT INTO tasks (title, start_date, end_date, all_day, is_completed, color_hex) VALUES (?, ?, ?, 1, 0, ?)"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(s, 1, title, -1, transient)
                sqlite3_bind_text(s, 2, startKey, -1, transient)
                sqlite3_bind_text(s, 3, endKey, -1, transient)
                sqlite3_bind_text(s, 4, colorHex, -1, transient)
                if sqlite3_step(s) == SQLITE_DONE {
                    insertedId = Int(sqlite3_last_insert_rowid(handle))
                }
            }
            let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            DispatchQueue.main.async {
                guard let self else { return }
                if let mdate { self.lastModDate = mdate }
                if insertedId > 0, let idx = self.tasks.firstIndex(where: { $0.id == tempId }) {
                    let realTask = CalendarTask(
                        id: insertedId,
                        title: title,
                        startDate: startKey,
                        endDate: endKey,
                        allDay: true,
                        isCompleted: false,
                        colorHex: colorHex
                    )
                    if self.justLandedTaskId == tempId {
                        self.justLandedTaskId = insertedId
                    }
                    self.tasks[idx] = realTask
                }
            }
        }
    }


    func moveTask(id: Int, to targetDate: Date) {
        guard let existing = tasks.first(where: { $0.id == id }) else { return }
        // Preserve multi-day span length if task spanned multiple days
        var spanDays = 1
        if let sDate = Self.dateFromKey(existing.startDayKey),
           let eRaw = existing.endDate,
           let eDate = Self.dateFromKey(eRaw) {
            spanDays = max(1, Calendar.current.dateComponents([.day], from: sDate, to: eDate).day ?? 1)
        }
        let newStart = Self.dayKey(targetDate)
        let newEndDate = Calendar.current.date(byAdding: .day, value: spanDays, to: targetDate) ?? targetDate
        let newEnd = Self.dayKey(newEndDate)

        if let idx = tasks.firstIndex(where: { $0.id == id }) {
            markTaskLanded(id)
            // Keep tasks in SQL sort order WITHOUT global 42-cell withAnimation so ONLY the landed pill animates at 120Hz!
            var updated = tasks
            updated[idx].startDate = newStart
            updated[idx].endDate = newEnd
            updated.sort { ($0.startDate, $0.id) < ($1.startDate, $1.id) }
            tasks = updated
        }

        let path = dbPath
        ioQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)

            let sql = "UPDATE tasks SET start_date = ?, end_date = ? WHERE id = ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(s, 1, newStart, -1, transient)
                sqlite3_bind_text(s, 2, newEnd, -1, transient)
                sqlite3_bind_int(s, 3, Int32(id))
                sqlite3_step(s)
            }
            // Record new mdate so the 3s external poller doesn't needlessly re-flash our own write mid-animation
            let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            DispatchQueue.main.async {
                if let mdate { self?.lastModDate = mdate }
            }
        }
    }


    func deleteTask(id: Int) {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        tasks.removeAll { $0.id == id }
        let path = dbPath
        ioQueue.async { [weak self] in
            var db: OpaquePointer?
            guard sqlite3_open(path, &db) == SQLITE_OK, let handle = db else {
                if let db { sqlite3_close(db) }
                return
            }
            defer { sqlite3_close(handle) }
            sqlite3_busy_timeout(handle, 1000)

            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(handle, "DELETE FROM tasks WHERE id = ?", -1, &stmt, nil) == SQLITE_OK, let s = stmt {
                defer { sqlite3_finalize(s) }
                sqlite3_bind_int(s, 1, Int32(id))
                sqlite3_step(s)
            }
            let mdate = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            DispatchQueue.main.async {
                if let mdate { self?.lastModDate = mdate }
            }
        }
    }

    private func markTaskLanded(_ id: Int) {
        landedClearWork?.cancel()
        justLandedTaskId = id
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.justLandedTaskId == id else { return }
                self.justLandedTaskId = nil
            }
        }
        landedClearWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: work)
    }
}
