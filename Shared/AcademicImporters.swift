import Foundation
import CoreFoundation

// Pure Foundation + CoreFoundation importers for .ics, WakeUp (.wakeup_schedule
// / JSON / share token), and CSV/TSV timetables & exam schedules.
// Compiled into the iOS App and standalone CLI swiftc regression tests.

enum AcademicTextEncoding {
    static func decode(_ data: Data) -> String? {
        var payload = data
        // Strip UTF-8 BOM if present
        if payload.count >= 3, payload[0] == 0xEF, payload[1] == 0xBB, payload[2] == 0xBF {
            payload = payload.subdata(in: 3..<payload.count)
        }
        if let utf8 = String(data: payload, encoding: .utf8) {
            return utf8
        }
        let gbEncodingRaw = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        let gbEncoding = String.Encoding(rawValue: gbEncodingRaw)
        if let gb = String(data: payload, encoding: gbEncoding) {
            return gb
        }
        if let utf16 = String(data: payload, encoding: .utf16) {
            return utf16
        }
        return String(data: payload, encoding: .isoLatin1)
    }
}

struct AcademicImportResult {
    var courses: [CourseItem]
    var exams: [ExamItem]
    var inferredSemesterStart: Date?
    var inferredSectionTimes: [SectionTimeSlot]?
    var warnings: [String]
    var formatName: String

    var isEmpty: Bool { courses.isEmpty && exams.isEmpty }
}

struct ParsedWeekSpec {
    var startWeek: Int
    var endWeek: Int
    var weekRule: WeekRule
    var customWeeks: [Int]?
}

struct ParsedSectionSpec {
    var dayOfWeek: Int?
    var startSection: Int
    var endSection: Int
}

enum AcademicTextTokenizer {
    static func parseWeekday(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let n = Int(s), (1...7).contains(n) { return n }
        let map: [String: Int] = [
            "一": 1, "周一": 1, "星期一": 1, "礼拜一": 1, "mo": 1, "mon": 1, "monday": 1,
            "二": 2, "周二": 2, "星期二": 2, "礼拜二": 2, "tu": 2, "tue": 2, "tuesday": 2,
            "三": 3, "周三": 3, "星期三": 3, "礼拜三": 3, "we": 3, "wed": 3, "wednesday": 3,
            "四": 4, "周四": 4, "星期四": 4, "礼拜四": 4, "th": 4, "thu": 4, "thursday": 4,
            "五": 5, "周五": 5, "星期五": 5, "礼拜五": 5, "fr": 5, "fri": 5, "friday": 5,
            "六": 6, "周六": 6, "星期六": 6, "礼拜六": 6, "sa": 6, "sat": 6, "saturday": 6,
            "日": 7, "天": 7, "周日": 7, "周天": 7, "星期日": 7, "星期天": 7, "礼拜日": 7, "礼拜天": 7, "su": 7, "sun": 7, "sunday": 7
        ]
        if let matched = map[s] { return matched }
        for (k, v) in map where k.count >= 2 && s.contains(k) {
            return v
        }
        return nil
    }

    static func parseWeeks(_ raw: String, defaultEnd: Int = 16) -> ParsedWeekSpec {
        let cleaned = raw
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "～", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "~", with: "-")
            .replacingOccurrences(of: "至", with: "-")
            .replacingOccurrences(of: "到", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let rule: WeekRule
        if cleaned.contains("单") {
            rule = .odd
        } else if cleaned.contains("双") {
            rule = .even
        } else {
            rule = .all
        }

        // Remove surrounding labels so commas/ranges parse cleanly
        let stripped = cleaned
            .replacingOccurrences(of: #"(单周|双周|单|双|第|周|\(|\)|（|）|\{|\}|\[|\])"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var weeks: [Int] = []
        for token in stripped.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) {
            if token.contains("-") {
                let bounds = token.split(separator: "-").compactMap { Int($0.filter(\.isNumber)) }
                if bounds.count >= 2 {
                    let lo = max(1, min(bounds[0], bounds[1]))
                    let hi = min(40, max(bounds[0], bounds[1]))
                    for w in lo...hi { weeks.append(w) }
                }
            } else if let single = Int(token.filter(\.isNumber)), (1...40).contains(single) {
                weeks.append(single)
            }
        }

        let uniqueSorted = Array(Set(weeks)).sorted()
        guard let minW = uniqueSorted.first, let maxW = uniqueSorted.last else {
            return ParsedWeekSpec(startWeek: 1, endWeek: defaultEnd, weekRule: rule, customWeeks: nil)
        }

        // Determine if contiguous range
        let isContiguous = (uniqueSorted.count == maxW - minW + 1)
        if isContiguous {
            return ParsedWeekSpec(startWeek: minW, endWeek: maxW, weekRule: rule, customWeeks: nil)
        }

        // Check if filtered by odd/even rule equals full range parity
        if rule != .all {
            let expected = (minW...maxW).filter { rule.matches(week: $0) }
            if expected == uniqueSorted {
                return ParsedWeekSpec(startWeek: minW, endWeek: maxW, weekRule: rule, customWeeks: nil)
            }
        }

        return ParsedWeekSpec(startWeek: minW, endWeek: maxW, weekRule: rule, customWeeks: uniqueSorted)
    }

    static func parseSections(_ raw: String) -> ParsedSectionSpec? {
        let normalized = raw
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "～", with: "-")
            .replacingOccurrences(of: "~", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "至", with: "-")

        var day: Int? = nil
        if let dayRange = normalized.range(of: #"(?:星期|周)[一二三四五六日天]"#, options: .regularExpression) {
            day = parseWeekday(String(normalized[dayRange]))
        }

        var working = normalized
        if let range = working.range(of: #"(?:星期|周)[一二三四五六日天]"#, options: .regularExpression) {
            working.removeSubrange(range)
        }
        // Remove week segments like {第1-16周} so week digits aren't confused with sections
        working = working.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
        working = working.replacingOccurrences(of: #"\d+\s*-\s*\d+\s*周"#, with: "", options: .regularExpression)

        // Match explicit section expressions like 第3,4节 / [05-06节] / 3-4
        let pattern = #"(\d+(?:[,\-]\d+)*)\s*节?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let nsRange = NSRange(working.startIndex..<working.endIndex, in: working)
        guard let match = regex.firstMatch(in: working, range: nsRange),
              let tokenRange = Range(match.range(at: 1), in: working) else {
            return nil
        }

        let token = String(working[tokenRange])
        let numbers = token
            .split(whereSeparator: { $0 == "," || $0 == "-" })
            .compactMap { Int($0) }
            .filter { (1...16).contains($0) }
        guard let start = numbers.min(), let end = numbers.max() else { return nil }
        return ParsedSectionSpec(dayOfWeek: day, startSection: start, endSection: end)
    }

    static func parseExamDateTimeRange(_ raw: String, calendar: Calendar = .current) -> (start: Date, end: Date)? {
        let normalized = raw
            .replacingOccurrences(of: "年", with: "-")
            .replacingOccurrences(of: "月", with: "-")
            .replacingOccurrences(of: "日", with: " ")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "～", with: "-")
            .replacingOccurrences(of: "~", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "至", with: "-")

        let fullPattern = #"(\d{4})-(\d{1,2})-(\d{1,2})[^\d]{0,16}(\d{1,2}):(\d{2})(?:\s*-\s*(\d{1,2}):(\d{2}))?"#
        if let regex = try? NSRegularExpression(pattern: fullPattern),
           let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)) {
            func intAt(_ idx: Int) -> Int? {
                guard idx < match.numberOfRanges,
                      let r = Range(match.range(at: idx), in: normalized) else { return nil }
                return Int(normalized[r])
            }
            if let year = intAt(1), let month = intAt(2), let day = intAt(3),
               let startH = intAt(4), let startM = intAt(5) {
                var startComps = DateComponents()
                startComps.year = year
                startComps.month = month
                startComps.day = day
                startComps.hour = startH
                startComps.minute = startM
                startComps.timeZone = calendar.timeZone
                guard let startDate = calendar.date(from: startComps) else { return nil }
                if let endH = intAt(6), let endM = intAt(7) {
                    var endComps = startComps
                    endComps.hour = endH
                    endComps.minute = endM
                    let endDate = calendar.date(from: endComps) ?? startDate.addingTimeInterval(2 * 3600)
                    return (startDate, endDate >= startDate ? endDate : startDate.addingTimeInterval(2 * 3600))
                }
                return (startDate, startDate.addingTimeInterval(2 * 3600))
            }
        }

        // Date-only fallback
        let dateOnlyPattern = #"(\d{4})-(\d{1,2})-(\d{1,2})"#
        if let regex = try? NSRegularExpression(pattern: dateOnlyPattern),
           let match = regex.firstMatch(in: normalized, range: NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)) {
            func intAt(_ idx: Int) -> Int? {
                guard let r = Range(match.range(at: idx), in: normalized) else { return nil }
                return Int(normalized[r])
            }
            if let year = intAt(1), let month = intAt(2), let day = intAt(3) {
                var comps = DateComponents()
                comps.year = year
                comps.month = month
                comps.day = day
                comps.hour = 9
                comps.minute = 0
                comps.timeZone = calendar.timeZone
                if let start = calendar.date(from: comps) {
                    return (start, start.addingTimeInterval(2 * 3600))
                }
            }
        }
        return nil
    }

    static func extractSeatNumber(from text: String) -> String {
        let pattern = #"座位(?:号)?[\s:：#]*([A-Za-z0-9\-]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
              let range = Range(match.range(at: 1), in: text) else { return "" }
        return String(text[range])
    }

    static func nearestSectionRange(startMinutes: Int, endMinutes: Int, slots: [SectionTimeSlot]) -> (start: Int, end: Int) {
        let source = slots.isEmpty ? SectionTimeSlot.defaultSlots : slots
        let valid = source.compactMap { slot -> (section: Int, start: Int, end: Int)? in
            guard let s = slot.startMinutes, let e = slot.endMinutes else { return nil }
            return (slot.section, s, e)
        }
        guard !valid.isEmpty else { return (1, 2) }

        let startSlot = valid.min(by: { abs($0.start - startMinutes) < abs($1.start - startMinutes) })!
        let endCandidates = valid.filter { $0.section >= startSlot.section }
        let endSlot = endCandidates.min(by: { abs($0.end - endMinutes) < abs($1.end - endMinutes) }) ?? startSlot
        return (startSlot.section, max(startSlot.section, endSlot.section))
    }

    static func parseSimpleDate(_ raw: String, calendar: Calendar = SemesterConfig.mondayCalendar) -> Date? {
        let parts = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ".", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "-")
            .compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var comps = DateComponents()
        comps.year = parts[0]
        comps.month = parts[1]
        comps.day = parts[2]
        comps.timeZone = calendar.timeZone
        return calendar.date(from: comps)
    }
}

// MARK: - ICS (.ics) Importer

enum ICSAcademicParser {
    private struct RawEvent {
        var summary = ""
        var location = ""
        var description = ""
        var dtStartRaw = ""
        var dtStartParams = ""
        var dtEndRaw = ""
        var dtEndParams = ""
        var rrule = ""
    }

    private struct CourseBucketKey: Hashable {
        var name: String
        var teacher: String
        var classroom: String
        var dayOfWeek: Int
        var startSection: Int
        var endSection: Int
    }

    static func parse(_ text: String, semester: SemesterConfig) -> AcademicImportResult {
        let unfolded = unfoldLines(text)
        var events: [RawEvent] = []
        var current: RawEvent?

        for line in unfolded {
            let trimmed = line.trimmingCharacters(in: .newlines)
            if trimmed == "BEGIN:VEVENT" {
                current = RawEvent()
            } else if trimmed == "END:VEVENT" {
                if let event = current, !event.summary.isEmpty, !event.dtStartRaw.isEmpty {
                    events.append(event)
                }
                current = nil
            } else if current != nil, let colon = trimmed.firstIndex(of: ":") {
                let left = String(trimmed[..<colon])
                let value = String(trimmed[trimmed.index(after: colon)...])
                let parts = left.split(separator: ";", maxSplits: 1)
                let prop = parts.first.map { String($0).uppercased() } ?? ""
                let params = parts.count > 1 ? String(parts[1]) : ""

                switch prop {
                case "SUMMARY":
                    current?.summary = unescape(value)
                case "LOCATION":
                    current?.location = unescape(value)
                case "DESCRIPTION":
                    current?.description = unescape(value)
                case "DTSTART":
                    current?.dtStartRaw = value.trimmingCharacters(in: .whitespaces)
                    current?.dtStartParams = params
                case "DTEND":
                    current?.dtEndRaw = value.trimmingCharacters(in: .whitespaces)
                    current?.dtEndParams = params
                case "RRULE":
                    current?.rrule = value.trimmingCharacters(in: .whitespaces).uppercased()
                default:
                    break
                }
            }
        }

        let calendar = SemesterConfig.mondayCalendar
        var courses: [CourseItem] = []
        var exams: [ExamItem] = []
        var warnings: [String] = []

        // Group non-RRULE repeating class VEVENTs into a single CourseItem
        var groupedSingleEvents: [CourseBucketKey: [Date]] = [:]
        var inferredEarliestDate: Date?

        for event in events {
            guard let startDate = parseICSDate(event.dtStartRaw, params: event.dtStartParams, calendar: calendar) else {
                warnings.append("跳过无法解析日期的事件：\(event.summary)")
                continue
            }
            let endDate = parseICSDate(event.dtEndRaw, params: event.dtEndParams, calendar: calendar)
                ?? startDate.addingTimeInterval(90 * 60)

            let combined = "\(event.summary) \(event.description)"
            let examKeywords = ["考试", "期末", "期中", "补考", "考场", "重修考试", "Exam", "EXAM"]
            let isExam = event.rrule.isEmpty && examKeywords.contains(where: { combined.contains($0) })

            if isExam {
                let seat = AcademicTextTokenizer.extractSeatNumber(from: combined)
                exams.append(ExamItem(
                    courseName: event.summary,
                    examDate: startDate,
                    endDate: max(startDate, endDate),
                    location: event.location,
                    seatNumber: seat,
                    examType: combined.contains("期中") ? "期中考试" : (combined.contains("补考") ? "补考" : "期末考试"),
                    note: event.description,
                    source: "ics"
                ))
                continue
            }

            if inferredEarliestDate == nil || startDate < inferredEarliestDate! {
                inferredEarliestDate = startDate
            }

            let teacher = extractTeacher(from: event.description)
            let dayOfWeek = SemesterConfig.mondayIndex(for: startDate, calendar: calendar)
            let sections: (start: Int, end: Int)
            if let explicit = AcademicTextTokenizer.parseSections(event.description) {
                sections = (explicit.startSection, explicit.endSection)
            } else {
                let sc = calendar.dateComponents([.hour, .minute], from: startDate)
                let ec = calendar.dateComponents([.hour, .minute], from: endDate)
                let sMin = (sc.hour ?? 8) * 60 + (sc.minute ?? 0)
                let eMin = max(sMin + 40, (ec.hour ?? 9) * 60 + (ec.minute ?? 40))
                sections = AcademicTextTokenizer.nearestSectionRange(
                    startMinutes: sMin,
                    endMinutes: eMin,
                    slots: semester.sectionTimes
                )
            }

            if !event.rrule.isEmpty {
                let ruleMap = parseRRule(event.rrule)
                let startWeek = max(1, semester.rawWeekOffset(on: startDate, calendar: calendar))
                var interval = Int(ruleMap["INTERVAL"] ?? "1") ?? 1
                if interval < 1 { interval = 1 }
                let rule: WeekRule = interval == 2 ? (startWeek % 2 == 1 ? .odd : .even) : .all

                let endWeek: Int
                if let countStr = ruleMap["COUNT"], let count = Int(countStr), count > 0 {
                    endWeek = min(40, startWeek + (count - 1) * interval)
                } else if let untilRaw = ruleMap["UNTIL"],
                          let untilDate = parseICSDate(untilRaw, params: "", calendar: calendar) {
                    endWeek = min(40, max(startWeek, semester.rawWeekOffset(on: untilDate, calendar: calendar)))
                } else {
                    endWeek = min(40, max(startWeek, semester.totalWeeks))
                }

                courses.append(CourseItem(
                    name: event.summary,
                    teacher: teacher,
                    classroom: event.location,
                    dayOfWeek: dayOfWeek,
                    startSection: sections.start,
                    endSection: sections.end,
                    startWeek: startWeek,
                    endWeek: endWeek,
                    weekRule: rule,
                    note: event.description,
                    source: "ics"
                ))
            } else {
                let key = CourseBucketKey(
                    name: event.summary,
                    teacher: teacher,
                    classroom: event.location,
                    dayOfWeek: dayOfWeek,
                    startSection: sections.start,
                    endSection: sections.end
                )
                groupedSingleEvents[key, default: []].append(startDate)
            }
        }

        // Convert grouped single weekly events into consolidated CourseItems
        let referenceMonday = semester.firstWeekMonday
        for (key, dates) in groupedSingleEvents {
            let weekNumbers = Array(Set(dates.map { d -> Int in
                let startMon = SemesterConfig.mondayOfWeek(containing: referenceMonday, calendar: calendar)
                let targetMon = SemesterConfig.mondayOfWeek(containing: d, calendar: calendar)
                let diffDays = calendar.dateComponents([.day], from: startMon, to: targetMon).day ?? 0
                return Int(floor(Double(diffDays) / 7.0)) + 1
            }.filter { (1...40).contains($0) })).sorted()

            if weekNumbers.isEmpty {
                let fallbackStart = dates.min() ?? referenceMonday
                let fallbackWeek = max(1, semester.currentWeek(on: fallbackStart, calendar: calendar))
                courses.append(CourseItem(
                    name: key.name,
                    teacher: key.teacher,
                    classroom: key.classroom,
                    dayOfWeek: key.dayOfWeek,
                    startSection: key.startSection,
                    endSection: key.endSection,
                    startWeek: fallbackWeek,
                    endWeek: fallbackWeek,
                    weekRule: .all,
                    source: "ics"
                ))
                continue
            }

            let minW = weekNumbers.first!
            let maxW = weekNumbers.last!
            var rule: WeekRule = .all
            var custom: [Int]? = nil

            if weekNumbers.count == maxW - minW + 1 {
                rule = .all
            } else {
                let oddMatch = (minW...maxW).filter { $0 % 2 == 1 } == weekNumbers
                let evenMatch = (minW...maxW).filter { $0 % 2 == 0 } == weekNumbers
                if oddMatch && weekNumbers.count >= 2 {
                    rule = .odd
                } else if evenMatch && weekNumbers.count >= 2 {
                    rule = .even
                } else {
                    custom = weekNumbers
                }
            }

            courses.append(CourseItem(
                name: key.name,
                teacher: key.teacher,
                classroom: key.classroom,
                dayOfWeek: key.dayOfWeek,
                startSection: key.startSection,
                endSection: key.endSection,
                startWeek: minW,
                endWeek: maxW,
                weekRule: rule,
                customWeeks: custom,
                source: "ics"
            ))
        }

        courses.sort { ($0.dayOfWeek, $0.startSection, $0.name) < ($1.dayOfWeek, $1.startSection, $1.name) }
        exams.sort { $0.examDate < $1.examDate }

        let inferredMonday = inferredEarliestDate.map { SemesterConfig.mondayOfWeek(containing: $0, calendar: calendar) }
        return AcademicImportResult(
            courses: courses,
            exams: exams,
            inferredSemesterStart: inferredMonday,
            inferredSectionTimes: nil,
            warnings: warnings,
            formatName: "ICS 日历"
        )
    }

    private static func unfoldLines(_ text: String) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var result: [String] = []
        for raw in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !result.isEmpty {
                result[result.count - 1] += String(line.dropFirst())
            } else {
                result.append(line)
            }
        }
        return result
    }

    private static func unescape(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseRRule(_ rrule: String) -> [String: String] {
        var map: [String: String] = [:]
        for part in rrule.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                map[String(kv[0]).uppercased()] = String(kv[1]).uppercased()
            }
        }
        return map
    }

    private static func parseICSDate(_ raw: String, params: String, calendar: Calendar) -> Date? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        if value.hasSuffix("Z") {
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return df.date(from: value)
        }
        if let tzRange = params.range(of: #"TZID=([^;:]+)"#, options: .regularExpression) {
            let tzID = String(params[tzRange]).replacingOccurrences(of: "TZID=", with: "")
            df.timeZone = TimeZone(identifier: tzID) ?? calendar.timeZone
        } else {
            df.timeZone = calendar.timeZone
        }
        for fmt in ["yyyyMMdd'T'HHmmss", "yyyyMMdd'T'HHmm", "yyyyMMdd"] {
            df.dateFormat = fmt
            if let date = df.date(from: value) {
                return date
            }
        }
        return nil
    }

    private static func extractTeacher(from description: String) -> String {
        let pattern = #"(?:教师|老师|任课教师|Teacher)[\s:：]*([^\n,，;；]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: description, range: NSRange(description.startIndex..<description.endIndex, in: description)),
              let range = Range(match.range(at: 1), in: description) else { return "" }
        return String(description[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - WakeUp (.wakeup_schedule / JSON / Share Token) Importer

enum WakeUpScheduleParser {
    struct WakeUpTimeSlot: Decodable {
        var node: Int
        var startTime: String
        var endTime: String
    }

    struct WakeUpTableConfig: Decodable {
        var startDate: String?
        var maxWeek: Int?
        var nodes: Int?
        var tableName: String?
    }

    struct WakeUpBaseCourse: Decodable {
        var id: Int
        var courseName: String
        var color: String?
        var credit: Double?
        var note: String?
    }

    struct WakeUpDetailItem: Decodable {
        var id: Int
        var day: Int
        var room: String?
        var teacher: String?
        var startNode: Int
        var step: Int
        var startWeek: Int
        var endWeek: Int
        var type: Int? // 0=每周 1=单周 2=双周
    }

    static func parse(_ text: String, semester: SemesterConfig) -> AcademicImportResult {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 5-line WakeUp export (.wakeup_schedule)
        if lines.count >= 5,
           lines[1].hasPrefix("["),
           lines[2].hasPrefix("{"),
           lines[3].hasPrefix("["),
           lines[4].hasPrefix("[") {
            return parseFiveLineFormat(lines: lines, semester: semester)
        }

        // JSON object or array fallback
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            return parseJSONFormat(trimmed, semester: semester)
        }

        return AcademicImportResult(
            courses: [],
            exams: [],
            inferredSemesterStart: nil,
            inferredSectionTimes: nil,
            warnings: ["未识别到有效的 WakeUp 5行文件或 JSON 课表内容"],
            formatName: "WakeUp 课表"
        )
    }

    private static func parseFiveLineFormat(lines: [String], semester: SemesterConfig) -> AcademicImportResult {
        let decoder = JSONDecoder()
        var warnings: [String] = []

        var inferredTimes: [SectionTimeSlot]? = nil
        if let timeData = lines[1].data(using: .utf8),
           let rawSlots = try? decoder.decode([WakeUpTimeSlot].self, from: timeData), !rawSlots.isEmpty {
            inferredTimes = rawSlots
                .filter { $0.node > 0 }
                .sorted { $0.node < $1.node }
                .map { SectionTimeSlot(section: $0.node, startTime: $0.startTime, endTime: $0.endTime) }
        }

        var inferredStart: Date? = nil
        if let cfgData = lines[2].data(using: .utf8),
           let cfg = try? decoder.decode(WakeUpTableConfig.self, from: cfgData),
           let startStr = cfg.startDate,
           let parsedDate = AcademicTextTokenizer.parseSimpleDate(startStr) {
            inferredStart = SemesterConfig.mondayOfWeek(containing: parsedDate)
        }

        guard let baseData = lines[3].data(using: .utf8),
              let baseCourses = try? decoder.decode([WakeUpBaseCourse].self, from: baseData),
              let detailData = lines[4].data(using: .utf8),
              let details = try? decoder.decode([WakeUpDetailItem].self, from: detailData) else {
            return AcademicImportResult(
                courses: [],
                exams: [],
                inferredSemesterStart: inferredStart,
                inferredSectionTimes: inferredTimes,
                warnings: ["WakeUp 第 4/5 行 JSON 解析失败，请确认文件未被截断"],
                formatName: "WakeUp 课表"
            )
        }

        let baseMap = Dictionary(uniqueKeysWithValues: baseCourses.map { ($0.id, $0) })
        var courses: [CourseItem] = []

        for detail in details {
            guard let base = baseMap[detail.id] else {
                warnings.append("跳过未知课程 ID：\(detail.id)")
                continue
            }
            let rule: WeekRule
            switch detail.type ?? 0 {
            case 1: rule = .odd
            case 2: rule = .even
            default: rule = .all
            }
            let endSec = detail.startNode + max(1, detail.step) - 1
            let cleanedColor = normalizeHexColor(base.color)
            courses.append(CourseItem(
                name: base.courseName,
                teacher: detail.teacher ?? "",
                classroom: detail.room ?? "",
                dayOfWeek: detail.day,
                startSection: detail.startNode,
                endSection: endSec,
                startWeek: detail.startWeek,
                endWeek: detail.endWeek,
                weekRule: rule,
                colorHex: cleanedColor,
                credit: base.credit,
                note: base.note ?? "",
                source: "wakeup"
            ))
        }

        courses.sort { ($0.dayOfWeek, $0.startSection, $0.name) < ($1.dayOfWeek, $1.startSection, $1.name) }
        return AcademicImportResult(
            courses: courses,
            exams: [],
            inferredSemesterStart: inferredStart,
            inferredSectionTimes: inferredTimes,
            warnings: warnings,
            formatName: "WakeUp 课表"
        )
    }

    private static func parseJSONFormat(_ jsonText: String, semester: SemesterConfig) -> AcademicImportResult {
        guard let data = jsonText.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return AcademicImportResult(courses: [], exams: [], inferredSemesterStart: nil, inferredSectionTimes: nil,
                                        warnings: ["JSON 语法解析失败"], formatName: "JSON 课表")
        }

        let rawItems: [[String: Any]]
        if let arr = obj as? [[String: Any]] {
            rawItems = arr
        } else if let dict = obj as? [String: Any] {
            if let list = dict["courseList"] as? [[String: Any]] {
                rawItems = list
            } else if let list = dict["courses"] as? [[String: Any]] {
                rawItems = list
            } else {
                rawItems = []
            }
        } else {
            rawItems = []
        }

        var courses: [CourseItem] = []
        for item in rawItems {
            let name = (item["name"] as? String)
                ?? (item["courseName"] as? String)
                ?? (item["kcmc"] as? String)
                ?? ""
            guard !name.isEmpty else { continue }
            let teacher = (item["teacher"] as? String) ?? (item["xm"] as? String) ?? ""
            let room = (item["room"] as? String) ?? (item["classroom"] as? String) ?? (item["cdmc"] as? String) ?? ""
            let day = (item["day"] as? Int) ?? (item["dayOfWeek"] as? Int) ?? AcademicTextTokenizer.parseWeekday("\(item["day"] ?? "")") ?? 1
            let startNode = (item["startNode"] as? Int) ?? (item["startSection"] as? Int) ?? 1
            let step = (item["step"] as? Int) ?? 2
            let endNode = (item["endSection"] as? Int) ?? (startNode + max(1, step) - 1)
            let startWeek = (item["startWeek"] as? Int) ?? 1
            let endWeek = (item["endWeek"] as? Int) ?? semester.totalWeeks
            let typeVal = (item["type"] as? Int) ?? 0
            let rule: WeekRule = typeVal == 1 ? .odd : (typeVal == 2 ? .even : .all)
            let credit = item["credit"] as? Double
            let color = normalizeHexColor(item["color"] as? String)
            let note = (item["note"] as? String) ?? ""

            courses.append(CourseItem(
                name: name,
                teacher: teacher,
                classroom: room,
                dayOfWeek: day,
                startSection: startNode,
                endSection: endNode,
                startWeek: startWeek,
                endWeek: endWeek,
                weekRule: rule,
                colorHex: color,
                credit: credit,
                note: note,
                source: "json"
            ))
        }

        return AcademicImportResult(
            courses: courses,
            exams: [],
            inferredSemesterStart: nil,
            inferredSectionTimes: nil,
            warnings: courses.isEmpty ? ["未在 JSON 中找到包含课程名称的条目"] : [],
            formatName: "JSON 课表"
        )
    }

    static func extractShareToken(from text: String) -> String? {
        let patterns = [
            #"「([A-Za-z0-9]{16,40})」"#,
            #"口令[为是:：\s]*([A-Za-z0-9]{16,40})"#,
            #"\b([0-9a-fA-F]{32})\b"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)),
               let range = Range(match.range(at: 1), in: text) {
                return String(text[range])
            }
        }
        return nil
    }

    static func fetchSharedSchedule(token: String, semester: SemesterConfig) async throws -> AcademicImportResult {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://i.wakeup.fun/share_schedule/get?key=\(encoded)") else {
            throw NSError(domain: "WakeUpImport", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "口令格式无效"])
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("243", forHTTPHeaderField: "version")
        request.setValue("WakeUpSchedule/243", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "WakeUpImport", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "WakeUp 服务器返回异常，请稍后重试或改用导出文件导入"])
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "WakeUpImport", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "口令返回数据格式异常"])
        }
        let status = json["status"] as? Int ?? 0
        guard status == 1, let body = json["data"] as? String, !body.isEmpty else {
            let msg = (json["message"] as? String) ?? "分享口令可能已过期，请在 WakeUp 中重新生成分享口令或导出 .wakeup_schedule 文件"
            throw NSError(domain: "WakeUpImport", code: 4, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        let parsed = parse(body, semester: semester)
        if parsed.isEmpty {
            throw NSError(domain: "WakeUpImport", code: 5,
                          userInfo: [NSLocalizedDescriptionKey: "口令内容已读取，但未解析出有效课程"])
        }
        return parsed
    }

    private static func normalizeHexColor(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        let hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        if hex.count == 6 {
            return "#" + hex.uppercased()
        }
        if hex.count == 8 {
            // WakeUp uses #AARRGGBB; strip leading alpha channel
            return "#" + String(hex.suffix(6)).uppercased()
        }
        return nil
    }
}

// MARK: - CSV / TSV Importer

enum CSVScheduleParser {
    static let courseCSVTemplate = """
    课程名称,星期,节次,周次,单双周,教室,教师,学分,备注
    高等数学A,周一,1-2,1-16周,每周,教A-101,张老师,4,闭卷
    大学物理实验,周三,5-6,2-16周,双周,实验楼B204,李老师,1.5,提前10分钟到
    数据结构,周五,3-4,"1-6,8-14周",每周,计院302,王老师,3,
    """

    static let examCSVTemplate = """
    课程名称,考试时间,地点,座位号,考试类型,备注
    高等数学A,2027-01-12 09:00-11:00,教A-301,24,期末考试,带学生证和计算器
    大学英语四级,2027-01-14 14:30-16:30,逸夫楼202,12,期末考试,带2B铅笔
    """

    static func parse(_ text: String, semester: SemesterConfig) -> AcademicImportResult {
        let rows = parseDelimitedRows(text)
            .filter { row in row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) }
        guard !rows.isEmpty else {
            return AcademicImportResult(courses: [], exams: [], inferredSemesterStart: nil, inferredSectionTimes: nil,
                                        warnings: ["未读取到任何 CSV 表格行"], formatName: "CSV 表格")
        }

        let firstRowJoined = rows[0].joined(separator: " ").lowercased()
        let isExamHeader = ["考试时间", "考场", "座位", "考试日期", "exam"].contains { firstRowJoined.contains($0) }
        let isCourseHeader = ["星期", "节次", "周次", "教室", "教师", "course", "weekday"].contains { firstRowJoined.contains($0) }

        if isExamHeader {
            return parseExamRows(rows)
        } else if isCourseHeader {
            return parseCourseRows(rows, semester: semester, hasHeader: true)
        }

        // Headerless heuristic: check if column 1 looks like a date (2026-01-12)
        if rows[0].count >= 2, AcademicTextTokenizer.parseExamDateTimeRange(rows[0][1]) != nil {
            return parseExamRows(rows, hasHeader: false)
        }
        return parseCourseRows(rows, semester: semester, hasHeader: false)
    }

    private static func parseCourseRows(_ rows: [[String]], semester: SemesterConfig, hasHeader: Bool) -> AcademicImportResult {
        var idxName = 0, idxDay = 1, idxSection = 2, idxWeek = 3, idxRule = 4, idxRoom = 5, idxTeacher = 6, idxCredit = 7, idxNote = 8
        let dataRows: ArraySlice<[String]>

        if hasHeader {
            let header = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            func find(_ keys: [String]) -> Int? {
                header.firstIndex(where: { col in keys.contains(where: { col.contains($0) }) })
            }
            idxName = find(["课程", "科目", "name", "course"]) ?? 0
            idxDay = find(["星期", "周几", "day", "week"]) ?? -1
            idxSection = find(["节次", "上课时间", "节", "section", "node"]) ?? -1
            idxWeek = find(["周次", "起止周", "周数", "weeks"]) ?? -1
            idxRule = find(["单双", "类型", "rule", "type"]) ?? -1
            idxRoom = find(["教室", "地点", "room", "location"]) ?? -1
            idxTeacher = find(["教师", "老师", "teacher"]) ?? -1
            idxCredit = find(["学分", "credit"]) ?? -1
            idxNote = find(["备注", "note"]) ?? -1
            dataRows = rows.dropFirst()
        } else {
            dataRows = rows[...]
        }

        func cell(_ row: [String], _ idx: Int) -> String {
            guard idx >= 0, idx < row.count else { return "" }
            return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var courses: [CourseItem] = []
        var warnings: [String] = []

        for (offset, row) in dataRows.enumerated() {
            let name = cell(row, idxName)
            guard !name.isEmpty else { continue }

            let dayText = cell(row, idxDay)
            let secText = cell(row, idxSection)
            let weekText = cell(row, idxWeek)
            let ruleText = cell(row, idxRule)

            let parsedSec = AcademicTextTokenizer.parseSections(secText)
            let day = AcademicTextTokenizer.parseWeekday(dayText) ?? parsedSec?.dayOfWeek ?? 1
            let startSec = parsedSec?.startSection ?? 1
            let endSec = parsedSec?.endSection ?? min(semester.maxSectionsPerDay, startSec + 1)

            let combinedWeek = ruleText.isEmpty ? weekText : "\(weekText) \(ruleText)"
            let weekSpec = AcademicTextTokenizer.parseWeeks(combinedWeek, defaultEnd: semester.totalWeeks)

            if day < 1 || day > 7 {
                warnings.append("第 \(offset + 1) 行星期无法识别，已默认为周一")
            }

            let creditVal = Double(cell(row, idxCredit))
            courses.append(CourseItem(
                name: name,
                teacher: cell(row, idxTeacher),
                classroom: cell(row, idxRoom),
                dayOfWeek: day,
                startSection: startSec,
                endSection: endSec,
                startWeek: weekSpec.startWeek,
                endWeek: weekSpec.endWeek,
                weekRule: weekSpec.weekRule,
                customWeeks: weekSpec.customWeeks,
                credit: creditVal,
                note: cell(row, idxNote),
                source: "csv"
            ))
        }

        return AcademicImportResult(
            courses: courses,
            exams: [],
            inferredSemesterStart: nil,
            inferredSectionTimes: nil,
            warnings: warnings,
            formatName: "CSV 课表"
        )
    }

    private static func parseExamRows(_ rows: [[String]], hasHeader: Bool = true) -> AcademicImportResult {
        var idxName = 0, idxTime = 1, idxRoom = 2, idxSeat = 3, idxType = 4, idxNote = 5
        let dataRows: ArraySlice<[String]>

        if hasHeader {
            let header = rows[0].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            func find(_ keys: [String]) -> Int? {
                header.firstIndex(where: { col in keys.contains(where: { col.contains($0) }) })
            }
            idxName = find(["课程", "科目", "name", "course"]) ?? 0
            idxTime = find(["考试时间", "时间", "日期", "time", "date"]) ?? 1
            idxRoom = find(["考场", "地点", "教室", "location", "room"]) ?? -1
            idxSeat = find(["座位", "seat"]) ?? -1
            idxType = find(["类型", "性质", "形式", "type"]) ?? -1
            idxNote = find(["备注", "note"]) ?? -1
            dataRows = rows.dropFirst()
        } else {
            dataRows = rows[...]
        }

        func cell(_ row: [String], _ idx: Int) -> String {
            guard idx >= 0, idx < row.count else { return "" }
            return row[idx].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var exams: [ExamItem] = []
        var warnings: [String] = []

        for row in dataRows {
            let name = cell(row, idxName)
            guard !name.isEmpty else { continue }
            let timeRaw = cell(row, idxTime)
            guard let range = AcademicTextTokenizer.parseExamDateTimeRange(timeRaw) else {
                warnings.append("跳过无法识别时间的考试：\(name)")
                continue
            }
            exams.append(ExamItem(
                courseName: name,
                examDate: range.start,
                endDate: range.end,
                location: cell(row, idxRoom),
                seatNumber: cell(row, idxSeat),
                examType: cell(row, idxType),
                note: cell(row, idxNote),
                source: "csv"
            ))
        }

        exams.sort { $0.examDate < $1.examDate }
        return AcademicImportResult(
            courses: [],
            exams: exams,
            inferredSemesterStart: nil,
            inferredSectionTimes: nil,
            warnings: warnings,
            formatName: "CSV 考试"
        )
    }

    static func parseDelimitedRows(_ text: String) -> [[String]] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let firstLine = normalized.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? ""
        let delimiter: Character = firstLine.contains("\t") && !firstLine.contains(",") ? "\t" : ","

        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var idx = normalized.startIndex

        while idx < normalized.endIndex {
            let ch = normalized[idx]
            if inQuotes {
                if ch == "\"" {
                    let next = normalized.index(after: idx)
                    if next < normalized.endIndex, normalized[next] == "\"" {
                        field.append("\"")
                        idx = next
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == delimiter {
                    row.append(field)
                    field = ""
                } else if ch == "\n" {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                } else {
                    field.append(ch)
                }
            }
            idx = normalized.index(after: idx)
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

// MARK: - Unified Router

enum UnifiedAcademicImporter {
    static func parse(text: String, semester: SemesterConfig) -> AcademicImportResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return AcademicImportResult(courses: [], exams: [], inferredSemesterStart: nil, inferredSectionTimes: nil,
                                        warnings: ["内容为空，请先选择文件或粘贴内容"], formatName: "未识别")
        }

        if trimmed.uppercased().contains("BEGIN:VCALENDAR") {
            return ICSAcademicParser.parse(trimmed, semester: semester)
        }

        let lines = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if lines.count >= 5 && lines[1].hasPrefix("[") && lines[2].hasPrefix("{") && lines[3].hasPrefix("[") && lines[4].hasPrefix("[") {
            return WakeUpScheduleParser.parse(trimmed, semester: semester)
        }

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            return WakeUpScheduleParser.parse(trimmed, semester: semester)
        }

        if let token = WakeUpScheduleParser.extractShareToken(from: trimmed),
           trimmed.contains("WakeUp") || trimmed.contains("口令") || trimmed.count <= 48 {
            return AcademicImportResult(
                courses: [],
                exams: [],
                inferredSemesterStart: nil,
                inferredSectionTimes: nil,
                warnings: ["检测到 WakeUp 分享口令「\(token)」，请点击下方「在线拉取 WakeUp 口令课表」按钮导入"],
                formatName: "WakeUp 分享口令"
            )
        }

        return CSVScheduleParser.parse(trimmed, semester: semester)
    }
}
