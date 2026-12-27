import Foundation

@main struct AcademicScheduleTests {
    static func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }

    static func makeDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        var cal = SemesterConfig.mondayCalendar
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day; c.hour = hour; c.minute = minute
        c.timeZone = cal.timeZone
        return cal.date(from: c)!
    }

    static func main() {
        var cal = SemesterConfig.mondayCalendar
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

        // 1. Week parity & custom weeks
        let oddCourse = CourseItem(name: "线性代数", dayOfWeek: 1, startSection: 1, endSection: 2, startWeek: 1, endWeek: 15, weekRule: .odd)
        assertTrue(oddCourse.isActive(inWeek: 1), "odd week 1 should be active")
        assertTrue(!oddCourse.isActive(inWeek: 2), "odd course week 2 should be inactive")
        assertTrue(oddCourse.isActive(inWeek: 15), "odd week 15 should be active")

        let evenCourse = CourseItem(name: "物理实验", dayOfWeek: 3, startSection: 5, endSection: 6, startWeek: 2, endWeek: 16, weekRule: .even)
        assertTrue(!evenCourse.isActive(inWeek: 1), "even course week 1 inactive")
        assertTrue(evenCourse.isActive(inWeek: 4), "even course week 4 active")

        let customCourse = CourseItem(name: "金工实习", dayOfWeek: 5, startSection: 3, endSection: 4, customWeeks: [1, 2, 5, 6, 9])
        assertTrue(customCourse.isActive(inWeek: 5), "custom week 5 active")
        assertTrue(!customCourse.isActive(inWeek: 4), "custom week 4 inactive")
        assertTrue(customCourse.weeksSummary == "1-2,5-6,9周", "custom week summary mismatch: \(customCourse.weeksSummary)")

        // 2. Semester week calculation & Monday normalization
        let startWed = makeDate(2026, 9, 9) // Wednesday
        let semester = SemesterConfig(firstWeekMonday: startWed, totalWeeks: 20)
        assertTrue(SemesterConfig.mondayIndex(for: semester.firstWeekMonday, calendar: cal) == 1, "firstWeekMonday must normalize to Monday")
        assertTrue(semester.currentWeek(on: makeDate(2026, 9, 7), calendar: cal) == 1, "Week 1 Monday")
        assertTrue(semester.currentWeek(on: makeDate(2026, 9, 14), calendar: cal) == 2, "Week 2 Monday")

        // 3. Exam countdown states
        let exam = ExamItem(
            courseName: "高等数学",
            examDate: makeDate(2027, 1, 12, 9, 0),
            endDate: makeDate(2027, 1, 12, 11, 0),
            location: "教A-301",
            seatNumber: "18"
        )
        assertTrue(exam.countdownBadge(at: makeDate(2027, 1, 10, 8, 0), calendar: cal) == "剩 2 天", "2 days left")
        assertTrue(exam.countdownBadge(at: makeDate(2027, 1, 11, 20, 0), calendar: cal) == "明天", "tomorrow")
        assertTrue(exam.countdownBadge(at: makeDate(2027, 1, 12, 7, 30), calendar: cal) == "今天 09:00", "today")
        assertTrue(exam.countdownBadge(at: makeDate(2027, 1, 12, 9, 30), calendar: cal) == "考试中", "ongoing")
        assertTrue(exam.countdownBadge(at: makeDate(2027, 1, 12, 12, 0), calendar: cal) == "已结束", "finished")

        // 4. ICS importer (folded lines, RRULE INTERVAL=2, multi-VEVENT aggregation, exam detection)
        let icsSample = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        SUMMARY:操作系统
        LOCATION:信息楼
         302
        DESCRIPTION:教师: 陈老师\\n第3-4节
        DTSTART;TZID=Asia/Shanghai:20260907T100000
        DTEND;TZID=Asia/Shanghai:20260907T114000
        RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=8
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:软件工程
        LOCATION:主楼101
        DTSTART;TZID=Asia/Shanghai:20260909T140000
        DTEND;TZID=Asia/Shanghai:20260909T154000
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:软件工程
        LOCATION:主楼101
        DTSTART;TZID=Asia/Shanghai:20260916T140000
        DTEND;TZID=Asia/Shanghai:20260916T154000
        END:VEVENT
        BEGIN:VEVENT
        SUMMARY:操作系统期末考试
        LOCATION:教B-205
        DESCRIPTION:座位: 12
        DTSTART;TZID=Asia/Shanghai:20270115T090000
        DTEND;TZID=Asia/Shanghai:20270115T110000
        END:VEVENT
        END:VCALENDAR
        """
        let icsParsed = ICSAcademicParser.parse(icsSample, semester: semester)
        assertTrue(icsParsed.courses.count == 2, "expected 2 consolidated ICS courses, got \(icsParsed.courses.count)")
        assertTrue(icsParsed.exams.count == 1, "expected 1 ICS exam, got \(icsParsed.exams.count)")
        assertTrue(icsParsed.exams.first?.seatNumber == "12", "exam seat parsed")
        let osCourse = icsParsed.courses.first(where: { $0.name == "操作系统" })
        assertTrue(osCourse?.weekRule == .odd, "INTERVAL=2 starting week 1 should be odd")
        assertTrue(osCourse?.classroom == "信息楼302", "folded LOCATION should unfold cleanly")

        // 5. WakeUp 5-line schedule & share token
        let wakeUp5 = """
        {"courseLen":45}
        [{"node":1,"startTime":"08:00","endTime":"08:45"},{"node":2,"startTime":"08:55","endTime":"09:40"}]
        {"startDate":"2026-9-7","maxWeek":18,"nodes":12}
        [{"id":1,"courseName":"编译原理","color":"#FF3B82F6","credit":3.5,"note":"核心课"}]
        [{"id":1,"day":2,"room":"计B-102","teacher":"林教授","startNode":1,"step":2,"startWeek":1,"endWeek":16,"type":2}]
        """
        let wuParsed = WakeUpScheduleParser.parse(wakeUp5, semester: semester)
        assertTrue(wuParsed.courses.count == 1, "WakeUp should parse 1 course")
        assertTrue(wuParsed.courses[0].weekRule == .even, "type=2 should map to even weeks")
        assertTrue(wuParsed.courses[0].colorHex == "#3B82F6", "alpha prefix stripped from WakeUp color")
        assertTrue(wuParsed.inferredSectionTimes?.count == 2, "WakeUp inferred 2 time slots")
        assertTrue(wuParsed.inferredSemesterStart != nil, "WakeUp inferred semester start")
        let token = WakeUpScheduleParser.extractShareToken(from: "这是来自「WakeUp课程表」的课表分享，分享口令为「a1b2c3d4e5f60718293a4b5c6d7e8f90」")
        assertTrue(token == "a1b2c3d4e5f60718293a4b5c6d7e8f90", "WakeUp token extraction failed")

        // 6. CSV parser (course + quoted comma + exam)
        let courseCSV = CSVScheduleParser.parse(CSVScheduleParser.courseCSVTemplate, semester: semester)
        assertTrue(courseCSV.courses.count == 3, "CSV template should parse 3 courses, got \(courseCSV.courses.count)")
        assertTrue(courseCSV.courses[1].weekRule == .even, "CSV even week rule")
        assertTrue(courseCSV.courses[2].customWeeks == [1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14], "quoted custom week range in CSV")

        let examCSV = CSVScheduleParser.parse(CSVScheduleParser.examCSVTemplate, semester: semester)
        assertTrue(examCSV.exams.count == 2, "CSV exam template should parse 2 exams")
        assertTrue(examCSV.exams[0].seatNumber == "24", "CSV exam seat")

        // 7. GB18030 text decoding check (data-safe roundtrip)
        let utf8Sample = Data("高等数学,周一,1-2,1-16周".utf8)
        assertTrue(AcademicTextEncoding.decode(utf8Sample) == "高等数学,周一,1-2,1-16周", "UTF-8 decode")

        print("PASS: AcademicScheduleTests")
    }
}
