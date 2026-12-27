import Foundation

// Pure Foundation academic models shared by ParcelHelper, ParcelHelperWidget
// (APPLICATION_EXTENSION_API_ONLY = YES), and standalone swiftc regression tests.
// Never import UIKit, SwiftUI, or WebKit in this file.

enum WeekRule: String, Codable, CaseIterable, Hashable {
    case all
    case odd
    case even

    var label: String {
        switch self {
        case .all: return "每周"
        case .odd: return "单周"
        case .even: return "双周"
        }
    }

    var shortBadge: String {
        switch self {
        case .all: return ""
        case .odd: return "单"
        case .even: return "双"
        }
    }

    func matches(week: Int) -> Bool {
        switch self {
        case .all: return true
        case .odd: return week % 2 == 1
        case .even: return week % 2 == 0
        }
    }
}

struct SectionTimeSlot: Codable, Identifiable, Hashable {
    var section: Int
    var startTime: String // "HH:mm"
    var endTime: String   // "HH:mm"

    var id: Int { section }

    var startMinutes: Int? { Self.parseMinutes(startTime) }
    var endMinutes: Int? { Self.parseMinutes(endTime) }

    static func parseMinutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    static let defaultSlots: [SectionTimeSlot] = [
        SectionTimeSlot(section: 1, startTime: "08:00", endTime: "08:45"),
        SectionTimeSlot(section: 2, startTime: "08:55", endTime: "09:40"),
        SectionTimeSlot(section: 3, startTime: "10:00", endTime: "10:45"),
        SectionTimeSlot(section: 4, startTime: "10:55", endTime: "11:40"),
        SectionTimeSlot(section: 5, startTime: "14:00", endTime: "14:45"),
        SectionTimeSlot(section: 6, startTime: "14:55", endTime: "15:40"),
        SectionTimeSlot(section: 7, startTime: "16:00", endTime: "16:45"),
        SectionTimeSlot(section: 8, startTime: "16:55", endTime: "17:40"),
        SectionTimeSlot(section: 9, startTime: "19:00", endTime: "19:45"),
        SectionTimeSlot(section: 10, startTime: "19:55", endTime: "20:40"),
        SectionTimeSlot(section: 11, startTime: "20:50", endTime: "21:35"),
        SectionTimeSlot(section: 12, startTime: "21:45", endTime: "22:30")
    ]
}

struct SemesterConfig: Codable, Equatable {
    var semesterName: String
    var firstWeekMonday: Date
    var totalWeeks: Int
    var maxSectionsPerDay: Int
    var showWeekend: Bool
    var sectionTimes: [SectionTimeSlot]

    init(semesterName: String = "2026-2027学年 第一学期",
         firstWeekMonday: Date = SemesterConfig.defaultFirstMonday(),
         totalWeeks: Int = 20,
         maxSectionsPerDay: Int = 12,
         showWeekend: Bool = true,
         sectionTimes: [SectionTimeSlot] = SectionTimeSlot.defaultSlots) {
        self.semesterName = semesterName
        self.firstWeekMonday = Self.mondayOfWeek(containing: firstWeekMonday)
        self.totalWeeks = max(1, min(40, totalWeeks))
        self.maxSectionsPerDay = max(4, min(16, maxSectionsPerDay))
        self.showWeekend = showWeekend
        self.sectionTimes = Self.normalizedSlots(sectionTimes, count: max(4, min(16, maxSectionsPerDay)))
    }

    static var mondayCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2 // Monday
        cal.timeZone = .current
        return cal
    }

    static func defaultFirstMonday(for now: Date = Date(), calendar: Calendar = mondayCalendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: now)
        let year = comps.year ?? 2026
        let month = comps.month ?? 9
        let anchorMonth = month >= 8 ? 9 : 2
        let anchorDay = month >= 8 ? 7 : 23
        var start = DateComponents()
        start.year = year
        start.month = anchorMonth
        start.day = anchorDay
        let anchor = calendar.date(from: start) ?? now
        return mondayOfWeek(containing: anchor, calendar: calendar)
    }

    /// Converts Calendar weekday (1=Sun .. 7=Sat) into 1=周一 .. 7=周日.
    static func mondayIndex(for date: Date, calendar: Calendar = .current) -> Int {
        let wd = calendar.component(.weekday, from: date)
        return ((wd + 5) % 7) + 1
    }

    static func mondayOfWeek(containing date: Date, calendar: Calendar = mondayCalendar) -> Date {
        let startOfDay = calendar.startOfDay(for: date)
        let offset = mondayIndex(for: startOfDay, calendar: calendar) - 1
        return calendar.date(byAdding: .day, value: -offset, to: startOfDay) ?? startOfDay
    }

    static func normalizedSlots(_ slots: [SectionTimeSlot], count: Int) -> [SectionTimeSlot] {
        var bySection: [Int: SectionTimeSlot] = [:]
        for slot in slots { bySection[slot.section] = slot }
        var result: [SectionTimeSlot] = []
        for idx in 1...max(1, count) {
            if let existing = bySection[idx] {
                result.append(existing)
            } else if idx <= SectionTimeSlot.defaultSlots.count {
                result.append(SectionTimeSlot.defaultSlots[idx - 1])
            } else {
                let prevEnd = result.last?.endMinutes ?? (21 * 60 + 45)
                let s = min(23 * 60, prevEnd + 10)
                let e = min(23 * 60 + 59, s + 45)
                result.append(SectionTimeSlot(
                    section: idx,
                    startTime: String(format: "%02d:%02d", s / 60, s % 60),
                    endTime: String(format: "%02d:%02d", e / 60, e % 60)
                ))
            }
        }
        return result
    }

    func rawWeekOffset(on date: Date = Date(), calendar: Calendar = SemesterConfig.mondayCalendar) -> Int {
        let startMonday = Self.mondayOfWeek(containing: firstWeekMonday, calendar: calendar)
        let targetMonday = Self.mondayOfWeek(containing: date, calendar: calendar)
        let days = calendar.dateComponents([.day], from: startMonday, to: targetMonday).day ?? 0
        return Int(floor(Double(days) / 7.0)) + 1
    }

    func currentWeek(on date: Date = Date(), calendar: Calendar = SemesterConfig.mondayCalendar) -> Int {
        let raw = rawWeekOffset(on: date, calendar: calendar)
        return max(1, min(max(1, totalWeeks), raw))
    }

    func date(forWeek week: Int, dayOfWeek: Int, calendar: Calendar = SemesterConfig.mondayCalendar) -> Date {
        let startMonday = Self.mondayOfWeek(containing: firstWeekMonday, calendar: calendar)
        let daysOffset = (max(1, week) - 1) * 7 + (max(1, min(7, dayOfWeek)) - 1)
        return calendar.date(byAdding: .day, value: daysOffset, to: startMonday) ?? startMonday
    }

    func slot(for section: Int) -> SectionTimeSlot? {
        sectionTimes.first(where: { $0.section == section }) ??
            SectionTimeSlot.defaultSlots.first(where: { $0.section == section })
    }

    func timeRangeText(startSection: Int, endSection: Int) -> String {
        guard let start = slot(for: startSection), let end = slot(for: endSection) else {
            return startSection == endSection ? "第\(startSection)节" : "第\(startSection)-\(endSection)节"
        }
        return "\(start.startTime) - \(end.endTime)"
    }

    func sectionMinutesRange(startSection: Int, endSection: Int) -> (startMinutes: Int, endMinutes: Int)? {
        guard let start = slot(for: startSection)?.startMinutes,
              let end = slot(for: endSection)?.endMinutes else { return nil }
        return (start, max(start, end))
    }

    static let `default` = SemesterConfig()
}

struct CourseItem: Codable, Identifiable, Hashable {
    static let paletteHexes: [String] = [
        "#3B82F6", // 蓝
        "#10B981", // 翠绿
        "#F59E0B", // 琥珀
        "#8B5CF6", // 紫
        "#EC4899", // 玫粉
        "#06B6D4", // 青
        "#EF4444", // 珊瑚红
        "#6366F1"  // 靛青
    ]

    var id: String
    var name: String
    var teacher: String
    var classroom: String
    var dayOfWeek: Int // 1=周一 .. 7=周日
    var startSection: Int
    var endSection: Int
    var startWeek: Int
    var endWeek: Int
    var weekRule: WeekRule
    var customWeeks: [Int]?
    var colorHex: String
    var credit: Double?
    var note: String
    var source: String

    init(id: String = UUID().uuidString,
         name: String,
         teacher: String = "",
         classroom: String = "",
         dayOfWeek: Int = 1,
         startSection: Int = 1,
         endSection: Int = 2,
         startWeek: Int = 1,
         endWeek: Int = 16,
         weekRule: WeekRule = .all,
         customWeeks: [Int]? = nil,
         colorHex: String? = nil,
         credit: Double? = nil,
         note: String = "",
         source: String = "manual") {
        self.id = id
        self.name = name
        self.teacher = teacher
        self.classroom = classroom
        self.dayOfWeek = max(1, min(7, dayOfWeek))
        let clampedStart = max(1, startSection)
        self.startSection = clampedStart
        self.endSection = max(clampedStart, endSection)
        let cleanedWeeks = customWeeks.map { Array(Set($0.filter { $0 > 0 })).sorted() }
        if let cleaned = cleanedWeeks, !cleaned.isEmpty {
            self.customWeeks = cleaned
            self.startWeek = cleaned.first ?? max(1, startWeek)
            self.endWeek = cleaned.last ?? max(self.startWeek, endWeek)
        } else {
            self.customWeeks = nil
            let sw = max(1, startWeek)
            self.startWeek = sw
            self.endWeek = max(sw, endWeek)
        }
        self.weekRule = weekRule
        self.colorHex = (colorHex?.isEmpty == false ? colorHex! : Self.colorHex(for: name))
        self.credit = credit
        self.note = note
        self.source = source
    }

    static func colorHex(for name: String) -> String {
        var hash: UInt64 = 5381
        for byte in name.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return paletteHexes[Int(hash % UInt64(paletteHexes.count))]
    }

    func isActive(inWeek week: Int) -> Bool {
        guard week >= 1 else { return false }
        if let custom = customWeeks, !custom.isEmpty {
            return custom.contains(week) && weekRule.matches(week: week)
        }
        return week >= startWeek && week <= endWeek && weekRule.matches(week: week)
    }

    var weekdayShortName: String {
        Self.weekdayName(dayOfWeek)
    }

    static func weekdayName(_ day: Int) -> String {
        switch day {
        case 1: return "周一"
        case 2: return "周二"
        case 3: return "周三"
        case 4: return "周四"
        case 5: return "周五"
        case 6: return "周六"
        case 7: return "周日"
        default: return "周一"
        }
    }

    var sectionSummary: String {
        startSection == endSection ? "第\(startSection)节" : "第\(startSection)-\(endSection)节"
    }

    var weeksSummary: String {
        if let custom = customWeeks, !custom.isEmpty {
            let compressed = Self.compressWeekRanges(custom)
            return weekRule == .all ? "\(compressed)周" : "\(compressed)周(\(weekRule.shortBadge))"
        }
        let range = startWeek == endWeek ? "\(startWeek)周" : "\(startWeek)-\(endWeek)周"
        return weekRule == .all ? range : "\(range)(\(weekRule.shortBadge))"
    }

    private static func compressWeekRanges(_ weeks: [Int]) -> String {
        let sorted = Array(Set(weeks)).sorted()
        guard !sorted.isEmpty else { return "" }
        var ranges: [String] = []
        var runStart = sorted[0]
        var runEnd = sorted[0]
        for w in sorted.dropFirst() {
            if w == runEnd + 1 {
                runEnd = w
            } else {
                ranges.append(runStart == runEnd ? "\(runStart)" : "\(runStart)-\(runEnd)")
                runStart = w
                runEnd = w
            }
        }
        ranges.append(runStart == runEnd ? "\(runStart)" : "\(runStart)-\(runEnd)")
        return ranges.joined(separator: ",")
    }

    var dedupeKey: String {
        let normName = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normRoom = classroom.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(normName)|\(dayOfWeek)|\(startSection)|\(endSection)|\(startWeek)|\(endWeek)|\(weekRule.rawValue)|\(normRoom)"
    }
}

struct ExamItem: Codable, Identifiable, Hashable {
    var id: String
    var courseName: String
    var examDate: Date
    var endDate: Date
    var location: String
    var seatNumber: String
    var examType: String
    var note: String
    var remindMinutesBefore: Int
    var isCompletedManual: Bool
    var source: String

    init(id: String = UUID().uuidString,
         courseName: String,
         examDate: Date,
         endDate: Date? = nil,
         location: String = "",
         seatNumber: String = "",
         examType: String = "期末考试",
         note: String = "",
         remindMinutesBefore: Int = 60,
         isCompletedManual: Bool = false,
         source: String = "manual") {
        self.id = id
        self.courseName = courseName
        self.examDate = examDate
        let computedEnd = endDate ?? examDate.addingTimeInterval(2 * 3600)
        self.endDate = max(examDate, computedEnd)
        self.location = location
        self.seatNumber = seatNumber
        self.examType = examType.isEmpty ? "期末考试" : examType
        self.note = note
        self.remindMinutesBefore = max(0, remindMinutesBefore)
        self.isCompletedManual = isCompletedManual
        self.source = source
    }

    func isFinished(at now: Date = Date()) -> Bool {
        isCompletedManual || endDate < now
    }

    func isOngoing(at now: Date = Date()) -> Bool {
        !isCompletedManual && examDate <= now && now <= endDate
    }

    func daysUntil(at now: Date = Date(), calendar: Calendar = .current) -> Int {
        let fromDay = calendar.startOfDay(for: now)
        let toDay = calendar.startOfDay(for: examDate)
        return calendar.dateComponents([.day], from: fromDay, to: toDay).day ?? 0
    }

    func countdownBadge(at now: Date = Date(), calendar: Calendar = .current) -> String {
        if isFinished(at: now) { return "已结束" }
        if isOngoing(at: now) { return "考试中" }
        let days = daysUntil(at: now, calendar: calendar)
        if days <= 0 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "HH:mm"
            return "今天 \(formatter.string(from: examDate))"
        }
        if days == 1 { return "明天" }
        return "剩 \(days) 天"
    }

    func detailedCountdown(at now: Date = Date()) -> String {
        if isFinished(at: now) { return "考试已结束" }
        if isOngoing(at: now) {
            let remainMinutes = max(0, Int(ceil(endDate.timeIntervalSince(now) / 60)))
            return "正在进行 · 距结束 \(remainMinutes) 分钟"
        }
        let interval = max(0, Int(examDate.timeIntervalSince(now)))
        let days = interval / 86_400
        let hours = (interval % 86_400) / 3_600
        let minutes = (interval % 3_600) / 60
        if days > 0 {
            return "\(days) 天 \(hours) 小时 \(minutes) 分"
        }
        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分"
        }
        return "即将开考 · 剩 \(max(1, minutes)) 分钟"
    }

    func formattedTimeRange(calendar: Calendar = .current) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.calendar = calendar
        df.timeZone = calendar.timeZone
        df.dateFormat = "MM-dd E HH:mm"
        let tf = DateFormatter()
        tf.locale = Locale(identifier: "zh_CN")
        tf.calendar = calendar
        tf.timeZone = calendar.timeZone
        tf.dateFormat = "HH:mm"
        return "\(df.string(from: examDate))-\(tf.string(from: endDate))"
    }

    var dedupeKey: String {
        let normName = courseName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let minuteBucket = Int(examDate.timeIntervalSince1970 / 60)
        return "\(normName)|\(minuteBucket)"
    }
}

struct AcademicSnapshot: Codable {
    var semester: SemesterConfig
    var courses: [CourseItem]
    var exams: [ExamItem]
    var savedPortalURL: String
    var savedPortalType: String
    var updatedAt: Date

    init(semester: SemesterConfig = .default,
         courses: [CourseItem] = [],
         exams: [ExamItem] = [],
         savedPortalURL: String = "",
         savedPortalType: String = "auto",
         updatedAt: Date = Date()) {
        self.semester = semester
        self.courses = courses
        self.exams = exams
        self.savedPortalURL = savedPortalURL
        self.savedPortalType = savedPortalType
        self.updatedAt = updatedAt
    }

    static let empty = AcademicSnapshot()

    func courses(forWeek week: Int, dayOfWeek: Int) -> [CourseItem] {
        courses
            .filter { $0.dayOfWeek == dayOfWeek && $0.isActive(inWeek: week) }
            .sorted { ($0.startSection, $0.endSection, $0.name) < ($1.startSection, $1.endSection, $1.name) }
    }

    func todayActiveCourses(on now: Date = Date()) -> [CourseItem] {
        let week = semester.currentWeek(on: now)
        let day = SemesterConfig.mondayIndex(for: now)
        return courses(forWeek: week, dayOfWeek: day)
    }

    func nextOrOngoingCourse(on now: Date = Date(), calendar: Calendar = .current) -> (course: CourseItem, isOngoing: Bool, timeText: String)? {
        let today = todayActiveCourses(on: now)
        guard !today.isEmpty else { return nil }
        let comps = calendar.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        for course in today {
            guard let range = semester.sectionMinutesRange(startSection: course.startSection, endSection: course.endSection) else {
                continue
            }
            if nowMinutes >= range.startMinutes && nowMinutes <= range.endMinutes {
                return (course, true, semester.timeRangeText(startSection: course.startSection, endSection: course.endSection))
            }
            if nowMinutes < range.startMinutes {
                return (course, false, semester.timeRangeText(startSection: course.startSection, endSection: course.endSection))
            }
        }
        return nil
    }

    func upcomingExams(on now: Date = Date()) -> [ExamItem] {
        exams
            .filter { !$0.isFinished(at: now) }
            .sorted { $0.examDate < $1.examDate }
    }

    func finishedExams(on now: Date = Date()) -> [ExamItem] {
        exams
            .filter { $0.isFinished(at: now) }
            .sorted { $0.examDate > $1.examDate }
    }
}

// MARK: - Widget Snapshot (shared between App and ParcelHelperWidget)

struct AcademicWidgetCourse: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var classroom: String
    var teacher: String
    var timeRange: String
    var sectionSummary: String
    var colorHex: String
    var startMinutes: Int
    var endMinutes: Int
}

struct AcademicWidgetExam: Codable, Identifiable, Hashable {
    var id: String
    var courseName: String
    var examDate: Date
    var endDate: Date
    var location: String
    var seatNumber: String
    var examType: String

    func asExamItem() -> ExamItem {
        ExamItem(id: id, courseName: courseName, examDate: examDate, endDate: endDate,
                 location: location, seatNumber: seatNumber, examType: examType)
    }
}

struct AcademicWidgetSnapshot: Codable {
    var semesterName: String
    var weekNumber: Int
    var isOddWeek: Bool
    var todayCourses: [AcademicWidgetCourse]
    var nextExam: AcademicWidgetExam?
    var upcomingExamCount: Int
    var updatedAt: Date

    static let empty = AcademicWidgetSnapshot(
        semesterName: SemesterConfig.default.semesterName,
        weekNumber: 1,
        isOddWeek: true,
        todayCourses: [],
        nextExam: nil,
        upcomingExamCount: 0,
        updatedAt: .distantPast
    )
}

enum AcademicWidgetSharedStore {
    static let kind = "ParcelHelperCampus"
    private static let filename = "parcelhelper-academic-widget.json"

    static var configuredGroup: String {
        Bundle.main.object(forInfoDictionaryKey: "ParcelHelperWidgetGroup") as? String ?? ""
    }

    static func validGroup(_ group: String) -> Bool {
        group.range(of: #"^group\.[A-Za-z0-9][A-Za-z0-9.-]*$"#, options: .regularExpression) != nil &&
        !group.contains("..") && !group.hasSuffix(".")
    }

    private static var groupURL: URL? {
        let group = configuredGroup
        guard validGroup(group) else { return nil }
        #if os(iOS) || os(macOS)
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
        #else
        return nil
        #endif
    }

    static var isAvailable: Bool { groupURL != nil }

    private static var snapshotURL: URL? {
        groupURL?.appendingPathComponent(filename)
    }

    static func read() -> AcademicWidgetSnapshot {
        guard let url = snapshotURL,
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode(AcademicWidgetSnapshot.self, from: data) else {
            return .empty
        }
        return value
    }

    @discardableResult
    static func write(_ snapshot: AcademicWidgetSnapshot) -> Bool {
        guard let url = snapshotURL else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(snapshot) else { return false }
        do {
            if (try? Data(contentsOf: url)) != data {
                try data.write(to: url, options: .atomic)
            }
            return true
        } catch {
            return false
        }
    }
}
