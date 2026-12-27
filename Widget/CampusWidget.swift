import SwiftUI
import WidgetKit

struct CampusWidgetEntry: TimelineEntry {
    let date: Date
    let academic: AcademicWidgetSnapshot
    let pendingParcels: Int
}

struct CampusWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CampusWidgetEntry {
        CampusWidgetEntry(date: Date(), academic: .empty, pendingParcels: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (CampusWidgetEntry) -> Void) {
        completion(load())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CampusWidgetEntry>) -> Void) {
        let entry = load()
        let nextRefresh = Date().addingTimeInterval(30 * 60)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }

    private func load() -> CampusWidgetEntry {
        CampusWidgetEntry(
            date: Date(),
            academic: AcademicWidgetSharedStore.read(),
            pendingParcels: HomeWidgetSharedStore.read().pendingTotal
        )
    }
}

private struct CampusWidgetView: View {
    let entry: CampusWidgetEntry
    @Environment(\.widgetFamily) private var family

    private var accent: Color {
        Color(red: 47/255, green: 123/255, blue: 246/255)
    }

    private var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: entry.date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    private var remainingCourses: [AcademicWidgetCourse] {
        entry.academic.todayCourses.filter { $0.endMinutes >= nowMinutes || $0.endMinutes == 0 }
    }

    private var nextExamItem: ExamItem? {
        guard let raw = entry.academic.nextExam else { return nil }
        let item = raw.asExamItem()
        return item.isFinished(at: entry.date) ? nil : item
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallLayout
            case .systemLarge:
                largeLayout
            default:
                mediumLayout
            }
        }
        .containerBackground(Color(uiColor: .secondarySystemGroupedBackground), for: .widget)
        .widgetURL(URL(string: "parcelhelper://academic"))
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("第\(entry.academic.weekNumber)周·\(entry.academic.isOddWeek ? "单" : "双")")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                Spacer()
                if entry.pendingParcels > 0 {
                    Label("\(entry.pendingParcels)", systemImage: "shippingbox.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.orange)
                }
            }
            if let next = remainingCourses.first {
                Text(next.name)
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(2)
                Text(next.classroom.isEmpty ? next.sectionSummary : "\(next.classroom)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(next.timeRange)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(accent)
            } else {
                Text("今日无课")
                    .font(.system(size: 15, weight: .bold))
                Text("轻松安排时间")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let exam = nextExamItem {
                Text("考试：\(exam.courseName) · \(exam.countdownBadge(at: entry.date))")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("第\(entry.academic.weekNumber)周·\(entry.academic.isOddWeek ? "单" : "双")周")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accent)
                    Spacer()
                }
                if remainingCourses.isEmpty {
                    Text("今日已无课程")
                        .font(.system(size: 14, weight: .bold))
                    Text("打开 App 可编辑或导入课表")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(remainingCourses.prefix(2)) { c in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text("\(c.timeRange) · \(c.classroom.isEmpty ? c.sectionSummary : c.classroom)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("最近考试")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if let exam = nextExamItem {
                        Text(exam.courseName)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                        Text(exam.countdownBadge(at: entry.date))
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.orange)
                    } else {
                        Text("暂无待考")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(entry.pendingParcels > 0 ? .orange : accent)
                    Text("待取 \(entry.pendingParcels) 件")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .frame(width: 112, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var largeLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("校园概览")
                        .font(.system(size: 17, weight: .bold))
                    Text("第 \(entry.academic.weekNumber) 周 · \(entry.academic.isOddWeek ? "单周" : "双周")")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "shippingbox.fill")
                    Text("\(entry.pendingParcels) 件待取")
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(entry.pendingParcels > 0 ? Color.orange : accent, in: Capsule())
            }

            if let exam = nextExamItem {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("考试倒计时 · \(exam.courseName)")
                            .font(.system(size: 12, weight: .bold))
                        Text(exam.location.isEmpty ? exam.formattedTimeRange() : "\(exam.formattedTimeRange()) · \(exam.location)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(exam.countdownBadge(at: entry.date))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                }
                .padding(10)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            }

            Text("今日课程")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.secondary)

            if entry.academic.todayCourses.isEmpty {
                Text("今天没有课程安排")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ForEach(entry.academic.todayCourses.prefix(5)) { c in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(accent)
                            .frame(width: 4, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name)
                                .font(.system(size: 13, weight: .semibold))
                                .lineLimit(1)
                            Text("\(c.sectionSummary) · \(c.classroom.isEmpty ? "待定地点" : c.classroom)")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(c.timeRange.split(separator: " ").first.map(String.init) ?? "")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct CampusScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AcademicWidgetSharedStore.kind, provider: CampusWidgetProvider()) { entry in
            CampusWidgetView(entry: entry)
        }
        .configurationDisplayName("校园概览（课表 + 考试 + 快递）")
        .description("同屏查看今日课程、最近考试倒计时与待取包裹数量")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
