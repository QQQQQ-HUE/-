import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Color Helper

extension Color {
    init(academicHex: String) {
        let cleaned = academicHex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            self = AppTheme.accent
            return
        }
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((value >> 16) & 0xFF) / 255.0
            g = Double((value >> 8) & 0xFF) / 255.0
            b = Double(value & 0xFF) / 255.0
        } else {
            self = AppTheme.accent
            return
        }
        self.init(red: r, green: g, blue: b)
    }
}

private enum AcademicPalette {
    static let page = Color(uiColor: UIColor { t in
        t.userInterfaceStyle == .dark ? .black : UIColor(red: 241/255, green: 241/255, blue: 245/255, alpha: 1)
    })
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    static let soft = Color(uiColor: .tertiarySystemGroupedBackground)
    static let green = Color(red: 52/255, green: 168/255, blue: 83/255)
    static let orange = Color(red: 240/255, green: 138/255, blue: 46/255)
}

enum AcademicSubTab: String, CaseIterable, Identifiable {
    case course
    case exam

    var id: String { rawValue }
    var title: String {
        switch self {
        case .course: return "课程表"
        case .exam: return "考试"
        }
    }
}

// MARK: - Pickup Home Overview Card

struct PickupAcademicOverviewCard: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @AppStorage("native.academic.showOnPickupHome") private var showOnHome = true
    var onOpenAcademic: (AcademicSubTab) -> Void

    var body: some View {
        let coursesEmpty = academicStore.snapshot.courses.isEmpty
        let examsEmpty = academicStore.snapshot.exams.isEmpty
        if showOnHome && (!coursesEmpty || !examsEmpty) {
            let nextCourseInfo = academicStore.snapshot.nextOrOngoingCourse()
            let nextExam = academicStore.snapshot.upcomingExams().first
            let currentWeek = academicStore.snapshot.semester.currentWeek()

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "graduationcap.fill")
                            .foregroundStyle(AppTheme.accent)
                        Text("今日学业概览")
                            .font(.system(size: 16, weight: .bold))
                    }
                    Spacer()
                    Text("第 \(currentWeek) 周 · \(currentWeek % 2 == 1 ? "单" : "双")周")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(AcademicPalette.soft, in: Capsule())
                }

                HStack(spacing: 10) {
                    Button {
                        onOpenAcademic(.course)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: "clock.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(nextCourseInfo?.isOngoing == true ? AcademicPalette.green : AppTheme.accent)
                                Text(nextCourseInfo == nil ? "今日课程" : (nextCourseInfo!.isOngoing ? "正在上课" : "下节课"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            if let info = nextCourseInfo {
                                Text(info.course.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(info.course.classroom.isEmpty ? "待定地点" : info.course.classroom) · \(info.timeText.split(separator: " ").first.map(String.init) ?? info.timeText)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("今日已无课程")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text(coursesEmpty ? "点击添加或导入" : "好好休息或拿个快递")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                        .background(AcademicPalette.soft, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenAcademic(.exam)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: "flag.checkered")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AcademicPalette.orange)
                                Text("最近考试")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            if let exam = nextExam {
                                Text(exam.courseName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text("\(exam.countdownBadge()) · \(exam.location.isEmpty ? "待定考场" : exam.location)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(AcademicPalette.orange)
                                    .lineLimit(1)
                            } else {
                                Text("暂无待考")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.primary)
                                Text("点击管理考试倒计时")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(11)
                        .background(AcademicPalette.soft, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(AcademicPalette.card, in: RoundedRectangle(cornerRadius: 22))
        }
    }
}

// MARK: - Main Academic Tab View

struct AcademicHomeView: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @State private var activeSubTab: AcademicSubTab = .course
    @State private var useDayView = false
    @State private var selectedWeek: Int = 1
    @State private var selectedDay: Int = SemesterConfig.mondayIndex(for: Date())
    @State private var showWeekPicker = false

    @State private var editingCourse: CourseItem?
    @State private var showCourseEditor = false
    @State private var editingExam: ExamItem?
    @State private var showExamEditor = false
    @State private var showImportSheet = false
    @State private var showPortalSync = false
    @State private var showSemesterSettings = false
    @State private var examFilter = 0 // 0 待考, 1 全部, 2 已结束

    private var semester: SemesterConfig { academicStore.snapshot.semester }
    private var currentRealWeek: Int { semester.currentWeek() }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(alignment: .center) {
                    Text("学业")
                        .font(.system(size: 32, weight: .bold))

                    Button {
                        showWeekPicker.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text("第\(selectedWeek)周")
                            Text(selectedWeek % 2 == 1 ? "单" : "双")
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(selectedWeek == currentRealWeek ? Color.white.opacity(0.25) : AppTheme.accent.opacity(0.18), in: Capsule())
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selectedWeek == currentRealWeek ? .white : AppTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selectedWeek == currentRealWeek ? AppTheme.accent : AppTheme.accent.opacity(0.12), in: Capsule())
                    }
                    .popover(isPresented: $showWeekPicker) {
                        weekPickerPopover
                            .presentationCompactAdaptation(.popover)
                    }

                    Spacer()

                    if activeSubTab == .course {
                        Button {
                            withAnimation(.snappy) { useDayView.toggle() }
                        } label: {
                            Image(systemName: useDayView ? "calendar.day.timeline.left" : "square.grid.3x3")
                                .font(.system(size: 16, weight: .medium))
                                .frame(width: 34, height: 34)
                                .background(AcademicPalette.card, in: Circle())
                        }
                        .accessibilityLabel(useDayView ? "切换周视图" : "切换日视图")
                    }

                    Menu {
                        Button {
                            editingCourse = nil
                            showCourseEditor = true
                        } label: { Label("手动添加课程", systemImage: "plus.rectangle.on.rectangle") }

                        Button {
                            editingExam = nil
                            showExamEditor = true
                        } label: { Label("手动添加考试", systemImage: "flag.badge.ellipsis") }

                        Divider()

                        Button { showImportSheet = true } label: {
                            Label("导入 .ics / WakeUp / CSV", systemImage: "square.and.arrow.down")
                        }

                        Button { showPortalSync = true } label: {
                            Label("教务网页同步", systemImage: "globe")
                        }

                        Divider()

                        Button { showSemesterSettings = true } label: {
                            Label("学期与节次设置", systemImage: "gearshape")
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(AppTheme.accent, in: Circle())
                    }
                    .accessibilityLabel("学业菜单")
                }

                Picker("视图切换", selection: $activeSubTab) {
                    ForEach(AcademicSubTab.allCases) { tab in
                        Text(tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 10)
            .background(AcademicPalette.page)

            if activeSubTab == .course {
                if academicStore.snapshot.courses.isEmpty {
                    emptyCourseState
                } else if useDayView {
                    dayScheduleView
                } else {
                    weekGridView
                }
            } else {
                examListView
            }
        }
        .background(AcademicPalette.page)
        .onAppear {
            selectedWeek = currentRealWeek
            selectedDay = SemesterConfig.mondayIndex(for: Date())
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("AcademicNavigationOpen"))) { note in
            if let sub = note.userInfo?["subTab"] as? String,
               let parsed = AcademicSubTab(rawValue: sub) {
                activeSubTab = parsed
            }
        }
        .sheet(isPresented: $showCourseEditor) {
            CourseEditorSheet(initialCourse: editingCourse)
        }
        .sheet(isPresented: $showExamEditor) {
            ExamEditorSheet(initialExam: editingExam)
        }
        .sheet(isPresented: $showImportSheet) {
            AcademicImportSheet(onOpenPortalSync: {
                showImportSheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    showPortalSync = true
                }
            })
        }
        .fullScreenCover(isPresented: $showPortalSync) {
            EduPortalSyncView()
        }
        .sheet(isPresented: $showSemesterSettings) {
            SemesterSettingsSheet()
        }
    }

    // MARK: - Week Picker Popover

    private var weekPickerPopover: some View {
        VStack(spacing: 12) {
            HStack {
                Text("切换周次")
                    .font(.headline)
                Spacer()
                Button("回到本周") {
                    selectedWeek = currentRealWeek
                    showWeekPicker = false
                }
                .font(.caption.weight(.semibold))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(1...semester.totalWeeks, id: \.self) { week in
                    Button {
                        selectedWeek = week
                        showWeekPicker = false
                    } label: {
                        VStack(spacing: 1) {
                            Text("\(week)")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                            Text(week == currentRealWeek ? "本周" : (week % 2 == 1 ? "单" : "双"))
                                .font(.system(size: 9))
                        }
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .foregroundStyle(week == selectedWeek ? .white : (week == currentRealWeek ? AppTheme.accent : .primary))
                        .background(
                            week == selectedWeek ? AppTheme.accent : AcademicPalette.soft,
                            in: RoundedRectangle(cornerRadius: 10)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("当前学期：\(semester.semesterName)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 280)
    }

    // MARK: - Week Grid View

    private var weekGridView: some View {
        let dayCount = semester.showWeekend ? 7 : 5
        let days = Array(1...dayCount)
        let rowHeight: CGFloat = 56
        let timeRailWidth: CGFloat = 38
        let todayWeek = currentRealWeek
        let todayDay = SemesterConfig.mondayIndex(for: Date())

        return VStack(spacing: 0) {
            // Weekday Header Row
            HStack(spacing: 2) {
                VStack(spacing: 1) {
                    let mondayDate = semester.date(forWeek: selectedWeek, dayOfWeek: 1)
                    Text("\(Calendar.current.component(.month, from: mondayDate))月")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: timeRailWidth)

                ForEach(days, id: \.self) { day in
                    let date = semester.date(forWeek: selectedWeek, dayOfWeek: day)
                    let isToday = (selectedWeek == todayWeek && day == todayDay)
                    VStack(spacing: 2) {
                        Text(CourseItem.weekdayName(day).replacingOccurrences(of: "周", with: ""))
                            .font(.system(size: 11, weight: .semibold))
                        Text("\(Calendar.current.component(.day, from: date))")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(isToday ? .white : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(isToday ? .white : .primary)
                    .background(isToday ? AppTheme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(AcademicPalette.card)

            ScrollView {
                GeometryReader { geo in
                    let colWidth = max(36, (geo.size.width - timeRailWidth - CGFloat(days.count + 1) * 2) / CGFloat(days.count))
                    let totalHeight = CGFloat(semester.maxSectionsPerDay) * rowHeight

                    ZStack(alignment: .topLeading) {
                        // Horizontal grid lines + time rail
                        ForEach(1...semester.maxSectionsPerDay, id: \.self) { sec in
                            let y = CGFloat(sec - 1) * rowHeight
                            let slot = semester.slot(for: sec)
                            HStack(spacing: 0) {
                                VStack(spacing: 1) {
                                    Text("\(sec)")
                                        .font(.system(size: 12, weight: .bold, design: .rounded))
                                    Text(slot?.startTime ?? "")
                                        .font(.system(size: 8, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Text(slot?.endTime ?? "")
                                        .font(.system(size: 8, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                .frame(width: timeRailWidth, height: rowHeight)

                                Rectangle()
                                    .fill(Color.primary.opacity(0.06))
                                    .frame(height: 0.7)
                                    .frame(maxWidth: .infinity, alignment: .top)
                                    .offset(y: -rowHeight / 2)
                            }
                            .offset(y: y)
                        }

                        // Tappable empty slots for quick adding
                        ForEach(days, id: \.self) { day in
                            ForEach(1...semester.maxSectionsPerDay, id: \.self) { sec in
                                Color.clear
                                    .frame(width: colWidth, height: rowHeight)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        editingCourse = CourseItem(
                                            name: "",
                                            dayOfWeek: day,
                                            startSection: sec,
                                            endSection: min(semester.maxSectionsPerDay, sec + 1),
                                            startWeek: 1,
                                            endWeek: semester.totalWeeks
                                        )
                                        showCourseEditor = true
                                    }
                                    .offset(
                                        x: timeRailWidth + 2 + CGFloat(day - 1) * (colWidth + 2),
                                        y: CGFloat(sec - 1) * rowHeight
                                    )
                            }
                        }

                        // Course blocks for selected week
                        ForEach(academicStore.snapshot.courses.filter { $0.dayOfWeek <= dayCount && $0.isActive(inWeek: selectedWeek) }) { course in
                            let start = max(1, min(semester.maxSectionsPerDay, course.startSection))
                            let end = max(start, min(semester.maxSectionsPerDay, course.endSection))
                            let span = CGFloat(end - start + 1)
                            let blockColor = Color(academicHex: course.colorHex)

                            Button {
                                editingCourse = course
                                showCourseEditor = true
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(course.name)
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(span >= 2 ? 3 : 1)
                                        .multilineTextAlignment(.leading)
                                    if !course.classroom.isEmpty {
                                        Text("@\(course.classroom)")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.white.opacity(0.92))
                                            .lineLimit(2)
                                    }
                                    if course.weekRule != .all {
                                        Text(course.weekRule.label)
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(Color.white.opacity(0.22), in: Capsule())
                                            .foregroundStyle(.white)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(4)
                                .frame(width: max(28, colWidth - 3), height: max(28, span * rowHeight - 4), alignment: .topLeading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(blockColor.opacity(0.92))
                                )
                            }
                            .buttonStyle(.plain)
                            .offset(
                                x: timeRailWidth + 3.5 + CGFloat(course.dayOfWeek - 1) * (colWidth + 2),
                                y: CGFloat(start - 1) * rowHeight + 2
                            )
                        }
                    }
                    .frame(height: totalHeight)
                }
                .frame(height: CGFloat(semester.maxSectionsPerDay) * rowHeight)
                .padding(.horizontal, 4)
                .padding(.top, 4)
                .padding(.bottom, 100)
            }
        }
    }

    // MARK: - Day Schedule View

    private var dayScheduleView: some View {
        let dayCourses = academicStore.snapshot.courses(forWeek: selectedWeek, dayOfWeek: selectedDay)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(1...7, id: \.self) { day in
                            let date = semester.date(forWeek: selectedWeek, dayOfWeek: day)
                            let isSelected = (day == selectedDay)
                            Button {
                                selectedDay = day
                            } label: {
                                VStack(spacing: 3) {
                                    Text(CourseItem.weekdayName(day))
                                        .font(.system(size: 12, weight: .semibold))
                                    Text("\(Calendar.current.component(.day, from: date))日")
                                        .font(.system(size: 11, design: .rounded))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .foregroundStyle(isSelected ? .white : .primary)
                                .background(isSelected ? AppTheme.accent : AcademicPalette.card, in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if dayCourses.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(AppTheme.accent)
                        Text("\(CourseItem.weekdayName(selectedDay))没有课程")
                            .font(.headline)
                        Text("点击右上角 + 可手动添加课程")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(AcademicPalette.card, in: RoundedRectangle(cornerRadius: 20))
                } else {
                    ForEach(dayCourses) { course in
                        Button {
                            editingCourse = course
                            showCourseEditor = true
                        } label: {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(academicHex: course.colorHex))
                                    .frame(width: 5)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(course.name)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Text(course.weeksSummary)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(.secondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(AcademicPalette.soft, in: Capsule())
                                    }
                                    Text("\(course.sectionSummary) · \(semester.timeRangeText(startSection: course.startSection, endSection: course.endSection))")
                                        .font(.system(size: 13))
                                        .foregroundStyle(AppTheme.accent)
                                    HStack(spacing: 12) {
                                        if !course.classroom.isEmpty {
                                            Label(course.classroom, systemImage: "mappin.and.ellipse")
                                        }
                                        if !course.teacher.isEmpty {
                                            Label(course.teacher, systemImage: "person")
                                        }
                                    }
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(14)
                            .background(AcademicPalette.card, in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 100)
        }
    }

    // MARK: - Empty Course State

    private var emptyCourseState: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 48))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.top, 20)
                Text("还没有导入课程表")
                    .font(.title3.bold())
                Text("支持手动添加（含单双周/自定义周）、导入 .ics / WakeUp / CSV，或登录学校教务网页一键提取。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)

                VStack(spacing: 10) {
                    Button {
                        showPortalSync = true
                    } label: {
                        Label("教务网页同步课表", systemImage: "globe")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(.white)
                            .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        showImportSheet = true
                    } label: {
                        Label("导入 .ics / WakeUp / CSV", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(AppTheme.accent)
                            .background(AppTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        editingCourse = nil
                        showCourseEditor = true
                    } label: {
                        Label("手动添加第一门课", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(.primary)
                            .background(AcademicPalette.soft, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .padding(.top, 4)
            }
            .padding(22)
            .background(AcademicPalette.card, in: RoundedRectangle(cornerRadius: 24))
            .padding(.horizontal, 18)
            .padding(.top, 12)
        }
    }

    // MARK: - Exam List & Countdown View

    private var filteredExams: [ExamItem] {
        switch examFilter {
        case 0: return academicStore.snapshot.upcomingExams()
        case 2: return academicStore.snapshot.finishedExams()
        default:
            return academicStore.snapshot.upcomingExams() + academicStore.snapshot.finishedExams()
        }
    }

    private var examListView: some View {
        let upcoming = academicStore.snapshot.upcomingExams()

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let next = upcoming.first {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("下一场考试")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                            Spacer()
                            Text(next.examType)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.22), in: Capsule())
                        }
                        Text(next.courseName)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                        Text(next.detailedCountdown())
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.95))
                        HStack(spacing: 12) {
                            Label(next.formattedTimeRange(), systemImage: "calendar")
                            if !next.location.isEmpty {
                                Label(next.location + (next.seatNumber.isEmpty ? "" : " · 座\(next.seatNumber)"), systemImage: "mappin.and.ellipse")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.88))
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        LinearGradient(
                            colors: [AppTheme.accent, AppTheme.accent.opacity(0.75)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 22)
                    )
                }

                Picker("筛选", selection: $examFilter) {
                    Text("待考 (\(upcoming.count))").tag(0)
                    Text("全部 (\(academicStore.snapshot.exams.count))").tag(1)
                    Text("已结束").tag(2)
                }
                .pickerStyle(.segmented)

                if filteredExams.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(AcademicPalette.green)
                        Text(academicStore.snapshot.exams.isEmpty ? "暂无考试安排" : "当前筛选下没有考试")
                            .font(.headline)
                        HStack(spacing: 10) {
                            Button("添加考试") {
                                editingExam = nil
                                showExamEditor = true
                            }
                            .buttonStyle(.borderedProminent)
                            Button("教务同步") { showPortalSync = true }
                                .buttonStyle(.bordered)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .background(AcademicPalette.card, in: RoundedRectangle(cornerRadius: 20))
                } else {
                    ForEach(filteredExams) { exam in
                        let finished = exam.isFinished()
                        let ongoing = exam.isOngoing()
                        let badgeColor: Color = finished ? .secondary : (ongoing ? AcademicPalette.green : AcademicPalette.orange)

                        Button {
                            editingExam = exam
                            showExamEditor = true
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 8) {
                                        Text(exam.courseName)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundStyle(finished ? .secondary : .primary)
                                        Spacer()
                                        Text(exam.countdownBadge())
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(badgeColor)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 4)
                                            .background(badgeColor.opacity(0.14), in: Capsule())
                                    }
                                    Label(exam.formattedTimeRange(), systemImage: "clock")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 12) {
                                        if !exam.location.isEmpty {
                                            Label(exam.location, systemImage: "mappin.and.ellipse")
                                        }
                                        if !exam.seatNumber.isEmpty {
                                            Label("座位 \(exam.seatNumber)", systemImage: "number.square")
                                        }
                                        if exam.remindMinutesBefore > 0 && !finished {
                                            Label("提前\(exam.remindMinutesBefore >= 60 ? "\(exam.remindMinutesBefore / 60)h" : "\(exam.remindMinutesBefore)m")", systemImage: "bell.fill")
                                        }
                                    }
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                }
                            }
                            .padding(14)
                            .background(AcademicPalette.card, in: RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                academicStore.toggleExamCompleted(id: exam.id)
                            } label: {
                                Label(exam.isCompletedManual ? "恢复为待考" : "标记已完成", systemImage: exam.isCompletedManual ? "arrow.uturn.backward" : "checkmark.circle")
                            }
                            Button(role: .destructive) {
                                academicStore.deleteExam(id: exam.id)
                            } label: {
                                Label("删除考试", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 100)
        }
    }
}

// MARK: - Course Editor Sheet

struct CourseEditorSheet: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @Environment(\.dismiss) private var dismiss

    let initialCourse: CourseItem?

    @State private var name = ""
    @State private var teacher = ""
    @State private var classroom = ""
    @State private var dayOfWeek = 1
    @State private var startSection = 1
    @State private var endSection = 2
    @State private var startWeek = 1
    @State private var endWeek = 16
    @State private var weekRule: WeekRule = .all
    @State private var useCustomWeeks = false
    @State private var selectedWeeks: Set<Int> = Set(1...16)
    @State private var colorHex = CourseItem.paletteHexes[0]
    @State private var creditText = ""
    @State private var note = ""
    @State private var showDeleteConfirm = false

    private var isEditingExisting: Bool {
        guard let initialCourse else { return false }
        return academicStore.snapshot.courses.contains(where: { $0.id == initialCourse.id })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("课程名称（必填）", text: $name)
                    TextField("上课教室（如 教A-101）", text: $classroom)
                    TextField("任课教师", text: $teacher)
                    TextField("学分（可选）", text: $creditText)
                        .keyboardType(.decimalPad)
                }

                Section("上课时间") {
                    Picker("星期", selection: $dayOfWeek) {
                        ForEach(1...7, id: \.self) { day in
                            Text(CourseItem.weekdayName(day)).tag(day)
                        }
                    }
                    Stepper("开始节次：第 \(startSection) 节", value: $startSection, in: 1...academicStore.snapshot.semester.maxSectionsPerDay)
                        .onChange(of: startSection) { _, newVal in
                            if endSection < newVal { endSection = newVal }
                        }
                    Stepper("结束节次：第 \(endSection) 节", value: $endSection, in: startSection...academicStore.snapshot.semester.maxSectionsPerDay)
                }

                Section("周次与单双周") {
                    Picker("频率", selection: $weekRule) {
                        ForEach(WeekRule.allCases, id: \.self) { rule in
                            Text(rule.label).tag(rule)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("自定义不连续周次", isOn: $useCustomWeeks)

                    if useCustomWeeks {
                        let total = academicStore.snapshot.semester.totalWeeks
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                            ForEach(1...total, id: \.self) { w in
                                let picked = selectedWeeks.contains(w)
                                Button {
                                    if picked { selectedWeeks.remove(w) } else { selectedWeeks.insert(w) }
                                } label: {
                                    Text("\(w)")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .frame(maxWidth: .infinity, minHeight: 34)
                                        .foregroundStyle(picked ? .white : .primary)
                                        .background(picked ? AppTheme.accent : AcademicPalette.soft, in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    } else {
                        Stepper("起始周：第 \(startWeek) 周", value: $startWeek, in: 1...academicStore.snapshot.semester.totalWeeks)
                            .onChange(of: startWeek) { _, newVal in
                                if endWeek < newVal { endWeek = newVal }
                            }
                        Stepper("结束周：第 \(endWeek) 周", value: $endWeek, in: startWeek...academicStore.snapshot.semester.totalWeeks)
                    }
                }

                Section("卡片颜色") {
                    HStack(spacing: 12) {
                        ForEach(CourseItem.paletteHexes, id: \.self) { hex in
                            Circle()
                                .fill(Color(academicHex: hex))
                                .frame(width: 28, height: 28)
                                .overlay {
                                    if colorHex.caseInsensitiveCompare(hex) == .orderedSame {
                                        Image(systemName: "checkmark")
                                            .font(.caption.bold())
                                            .foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture { colorHex = hex }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("备注") {
                    TextField("课程备注（可选）", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }

                if isEditingExisting {
                    Section {
                        Button("删除课程", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(isEditingExisting ? "编辑课程" : "添加课程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("确定删除这门课程？", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) {
                    if let id = initialCourse?.id {
                        academicStore.deleteCourse(id: id)
                    }
                    dismiss()
                }
            }
            .onAppear {
                if let c = initialCourse {
                    name = c.name
                    teacher = c.teacher
                    classroom = c.classroom
                    dayOfWeek = c.dayOfWeek
                    startSection = c.startSection
                    endSection = c.endSection
                    startWeek = c.startWeek
                    endWeek = c.endWeek
                    weekRule = c.weekRule
                    if let custom = c.customWeeks, !custom.isEmpty {
                        useCustomWeeks = true
                        selectedWeeks = Set(custom)
                    } else {
                        useCustomWeeks = false
                        selectedWeeks = Set(c.startWeek...c.endWeek)
                    }
                    colorHex = c.colorHex
                    creditText = c.credit.map { String(format: "%g", $0) } ?? ""
                    note = c.note
                } else {
                    endWeek = academicStore.snapshot.semester.totalWeeks
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let item = CourseItem(
            id: initialCourse?.id ?? UUID().uuidString,
            name: trimmedName,
            teacher: teacher.trimmingCharacters(in: .whitespacesAndNewlines),
            classroom: classroom.trimmingCharacters(in: .whitespacesAndNewlines),
            dayOfWeek: dayOfWeek,
            startSection: startSection,
            endSection: endSection,
            startWeek: startWeek,
            endWeek: endWeek,
            weekRule: weekRule,
            customWeeks: useCustomWeeks ? Array(selectedWeeks).sorted() : nil,
            colorHex: colorHex,
            credit: Double(creditText),
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            source: initialCourse?.source ?? "manual"
        )
        academicStore.upsertCourse(item)
        dismiss()
    }
}

// MARK: - Exam Editor Sheet

struct ExamEditorSheet: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @Environment(\.dismiss) private var dismiss

    let initialExam: ExamItem?

    @State private var courseName = ""
    @State private var examDate = Date().addingTimeInterval(3 * 86400)
    @State private var durationMinutes = 120
    @State private var location = ""
    @State private var seatNumber = ""
    @State private var examType = "期末考试"
    @State private var remindMinutesBefore = 60
    @State private var note = ""
    @State private var isCompletedManual = false
    @State private var showDeleteConfirm = false

    private let examTypes = ["期末考试", "期中考试", "随堂测验", "补考", "四六级", "其他"]
    private let remindOptions: [(label: String, minutes: Int)] = [
        ("不提醒", 0),
        ("提前 30 分钟", 30),
        ("提前 1 小时", 60),
        ("提前 3 小时", 180),
        ("提前 1 天", 1440)
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("考试信息") {
                    TextField("科目名称（必填）", text: $courseName)
                    Picker("考试类型", selection: $examType) {
                        ForEach(examTypes, id: \.self) { Text($0).tag($0) }
                    }
                    TextField("考场地点（如 教A-301）", text: $location)
                    TextField("座位号（可选）", text: $seatNumber)
                }

                Section("时间与提醒") {
                    DatePicker("开始时间", selection: $examDate, displayedComponents: [.date, .hourAndMinute])
                    Picker("考试时长", selection: $durationMinutes) {
                        Text("60 分钟").tag(60)
                        Text("90 分钟").tag(90)
                        Text("100 分钟").tag(100)
                        Text("120 分钟").tag(120)
                        Text("150 分钟").tag(150)
                        Text("180 分钟").tag(180)
                    }
                    Picker("开考前提醒", selection: $remindMinutesBefore) {
                        ForEach(remindOptions, id: \.minutes) { option in
                            Text(option.label).tag(option.minutes)
                        }
                    }
                }

                Section("备注与状态") {
                    TextField("需带物品、证件提示等", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                    if initialExam != nil {
                        Toggle("标记为已结束", isOn: $isCompletedManual)
                    }
                }

                if initialExam != nil {
                    Section {
                        Button("删除考试", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(initialExam == nil ? "添加考试" : "编辑考试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("确定删除这场考试？", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) {
                    if let id = initialExam?.id {
                        academicStore.deleteExam(id: id)
                    }
                    dismiss()
                }
            }
            .onAppear {
                if let e = initialExam {
                    courseName = e.courseName
                    examDate = e.examDate
                    durationMinutes = max(30, Int(e.endDate.timeIntervalSince(e.examDate) / 60))
                    location = e.location
                    seatNumber = e.seatNumber
                    examType = e.examType
                    remindMinutesBefore = e.remindMinutesBefore
                    note = e.note
                    isCompletedManual = e.isCompletedManual
                }
            }
        }
    }

    private func save() {
        let trimmed = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let item = ExamItem(
            id: initialExam?.id ?? UUID().uuidString,
            courseName: trimmed,
            examDate: examDate,
            endDate: examDate.addingTimeInterval(TimeInterval(durationMinutes * 60)),
            location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            seatNumber: seatNumber.trimmingCharacters(in: .whitespacesAndNewlines),
            examType: examType,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            remindMinutesBefore: remindMinutesBefore,
            isCompletedManual: isCompletedManual,
            source: initialExam?.source ?? "manual"
        )
        academicStore.upsertExam(item)
        dismiss()
    }
}

// MARK: - Unified Import Sheet (.ics / WakeUp / CSV / EduPortal)

struct AcademicImportSheet: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @Environment(\.dismiss) private var dismiss
    var onOpenPortalSync: () -> Void

    @State private var rawText = ""
    @State private var showFileImporter = false
    @State private var parsedResult: AcademicImportResult?
    @State private var replaceCourses = false
    @State private var replaceExams = false
    @State private var applySemesterStart = true
    @State private var applySectionTimes = true
    @State private var isFetchingToken = false
    @State private var message: String?
    @State private var finishedMessage: String?

    private var detectedWakeUpToken: String? {
        WakeUpScheduleParser.extractShareToken(from: rawText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("快捷导入渠道") {
                    Button {
                        onOpenPortalSync()
                    } label: {
                        Label("打开教务网页登录并自动提取课表/考试", systemImage: "globe")
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("选择本地文件（.ics / .wakeup_schedule / .csv / .json）", systemImage: "folder")
                    }
                }

                Section("粘贴内容或 WakeUp 分享口令") {
                    TextEditor(text: $rawText)
                        .frame(minHeight: 130)
                        .font(.footnote.monospaced())

                    HStack {
                        Button("读取剪贴板") {
                            rawText = UIPasteboard.general.string ?? ""
                        }
                        Spacer()
                        Button("智能识别") {
                            parsedResult = UnifiedAcademicImporter.parse(text: rawText, semester: academicStore.snapshot.semester)
                            if parsedResult?.isEmpty == true, let warn = parsedResult?.warnings.first {
                                message = warn
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let token = detectedWakeUpToken {
                        Button {
                            fetchWakeUp(token: token)
                        } label: {
                            HStack {
                                if isFetchingToken { ProgressView().controlSize(.small) }
                                Text("在线拉取 WakeUp 口令课表（\(token.prefix(6))…）")
                            }
                        }
                        .disabled(isFetchingToken)
                    }

                    HStack(spacing: 12) {
                        Button("复制课程 CSV 模板") {
                            UIPasteboard.general.string = CSVScheduleParser.courseCSVTemplate
                            message = "已复制课程 CSV 模板到剪贴板，可粘贴修改后再导入。"
                        }
                        .font(.caption)
                        Spacer()
                        Button("复制考试 CSV 模板") {
                            UIPasteboard.general.string = CSVScheduleParser.examCSVTemplate
                            message = "已复制考试 CSV 模板到剪贴板，可粘贴修改后再导入。"
                        }
                        .font(.caption)
                    }
                }

                if let result = parsedResult, !result.isEmpty {
                    Section("识别预览 · \(result.formatName)") {
                        LabeledContent("课程数量", value: "\(result.courses.count) 门")
                        LabeledContent("考试数量", value: "\(result.exams.count) 场")
                        if let start = result.inferredSemesterStart {
                            Toggle("应用识别到的开学周一（\(start.formatted(date: .abbreviated, time: .omitted))）", isOn: $applySemesterStart)
                        }
                        if let slots = result.inferredSectionTimes, !slots.isEmpty {
                            Toggle("应用识别到的节次作息时间（\(slots.count) 节）", isOn: $applySectionTimes)
                        }
                        if !result.courses.isEmpty {
                            Toggle("覆盖现有课程表（关闭则自动去重合并）", isOn: $replaceCourses)
                        }
                        if !result.exams.isEmpty {
                            Toggle("覆盖现有考试列表（关闭则自动去重合并）", isOn: $replaceExams)
                        }
                        Button {
                            let stats = academicStore.importResult(
                                result,
                                replaceExistingCourses: replaceCourses && !result.courses.isEmpty,
                                replaceExistingExams: replaceExams && !result.exams.isEmpty,
                                applyInferredSemesterStart: applySemesterStart,
                                applyInferredSectionTimes: applySectionTimes
                            )
                            finishedMessage = "成功导入 \(stats.addedCourses) 门课程、\(stats.addedExams) 场考试。"
                        } label: {
                            Text("确认导入")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    if !result.courses.isEmpty {
                        Section("课程样例（最多预览 10 条）") {
                            ForEach(result.courses.prefix(10)) { c in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.subheadline.weight(.semibold))
                                    Text("\(c.weekdayShortName) \(c.sectionSummary) · \(c.weeksSummary) · \(c.classroom)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if !result.exams.isEmpty {
                        Section("考试样例（最多预览 10 条）") {
                            ForEach(result.exams.prefix(10)) { e in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.courseName).font(.subheadline.weight(.semibold))
                                    Text("\(e.formattedTimeRange()) · \(e.location)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("导入课表与考试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.calendarEvent, .commaSeparatedText, .plainText, .json, .data],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url),
                          let decoded = AcademicTextEncoding.decode(data) else {
                        message = "无法读取所选文件，请确认文件编码为 UTF-8 或 GB18030。"
                        return
                    }
                    rawText = decoded
                    let parsed = UnifiedAcademicImporter.parse(text: decoded, semester: academicStore.snapshot.semester)
                    parsedResult = parsed
                    if parsed.isEmpty {
                        message = parsed.warnings.first ?? "未从文件中解析出有效课表或考试。"
                    }
                case .failure(let error):
                    message = "选择文件失败：\(error.localizedDescription)"
                }
            }
            .alert("提示", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("确定", role: .cancel) { message = nil }
            } message: { Text(message ?? "") }
            .alert("导入成功", isPresented: Binding(
                get: { finishedMessage != nil },
                set: { if !$0 { finishedMessage = nil } }
            )) {
                Button("完成") {
                    finishedMessage = nil
                    dismiss()
                }
            } message: { Text(finishedMessage ?? "") }
        }
    }

    private func fetchWakeUp(token: String) {
        isFetchingToken = true
        Task {
            defer { isFetchingToken = false }
            do {
                let res = try await WakeUpScheduleParser.fetchSharedSchedule(
                    token: token,
                    semester: academicStore.snapshot.semester
                )
                parsedResult = res
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

// MARK: - Semester & Section Times Settings Sheet

struct SemesterSettingsSheet: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("native.academic.showOnPickupHome") private var showOnPickupHome = true

    @State private var draft: SemesterConfig = .default
    @State private var confirmClearCourses = false
    @State private var confirmClearExams = false

    var body: some View {
        NavigationStack {
            Form {
                Section("学期设置") {
                    TextField("学期名称", text: $draft.semesterName)
                    DatePicker("第 1 周所在周", selection: $draft.firstWeekMonday, displayedComponents: .date)
                        .onChange(of: draft.firstWeekMonday) { _, newValue in
                            draft.firstWeekMonday = SemesterConfig.mondayOfWeek(containing: newValue)
                        }
                    LabeledContent("当前周次预览", value: "第 \(draft.currentWeek()) 周（\(draft.currentWeek() % 2 == 1 ? "单周" : "双周")）")
                    Stepper("总周数：\(draft.totalWeeks) 周", value: $draft.totalWeeks, in: 1...40)
                    Stepper("每天最大节数：\(draft.maxSectionsPerDay) 节", value: $draft.maxSectionsPerDay, in: 4...16)
                        .onChange(of: draft.maxSectionsPerDay) { _, newCount in
                            draft.sectionTimes = SemesterConfig.normalizedSlots(draft.sectionTimes, count: newCount)
                        }
                    Toggle("周视图显示周末（周六/周日）", isOn: $draft.showWeekend)
                    Toggle("在「取件」首页显示今日学业概览", isOn: $showOnPickupHome)
                }

                Section {
                    ForEach(draft.sectionTimes.indices, id: \.self) { idx in
                        HStack {
                            Text("第 \(draft.sectionTimes[idx].section) 节")
                                .font(.subheadline.weight(.medium))
                                .frame(width: 64, alignment: .leading)
                            TextField("08:00", text: $draft.sectionTimes[idx].startTime)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.center)
                                .padding(.vertical, 4)
                                .background(AcademicPalette.soft, in: RoundedRectangle(cornerRadius: 6))
                            Text("—").foregroundStyle(.secondary)
                            TextField("08:45", text: $draft.sectionTimes[idx].endTime)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.center)
                                .padding(.vertical, 4)
                                .background(AcademicPalette.soft, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    Button("恢复默认高校作息时间") {
                        draft.sectionTimes = SemesterConfig.normalizedSlots(SectionTimeSlot.defaultSlots, count: draft.maxSectionsPerDay)
                    }
                } header: {
                    Text("节次作息时间（HH:mm）")
                }

                Section("数据管理") {
                    Button("清空全部课程", role: .destructive) { confirmClearCourses = true }
                    Button("清空全部考试", role: .destructive) { confirmClearExams = true }
                }
            }
            .navigationTitle("学期与节次设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        draft.firstWeekMonday = SemesterConfig.mondayOfWeek(containing: draft.firstWeekMonday)
                        academicStore.updateSemester(draft)
                        dismiss()
                    }
                }
            }
            .confirmationDialog("确定清空所有课程？此操作不可撤销。", isPresented: $confirmClearCourses) {
                Button("确认清空课程", role: .destructive) { academicStore.clearAllCourses() }
            }
            .confirmationDialog("确定清空所有考试？此操作不可撤销。", isPresented: $confirmClearExams) {
                Button("确认清空考试", role: .destructive) { academicStore.clearAllExams() }
            }
            .onAppear {
                draft = academicStore.snapshot.semester
            }
        }
    }
}
