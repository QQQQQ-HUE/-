import Foundation
import WidgetKit
import UserNotifications

// Local atomic persistence, deduplicated imports, exam reminder notifications,
// and App Group widget snapshot synchronization for the Academic module.
@MainActor final class AcademicStore: ObservableObject {
    static let shared = AcademicStore()

    @Published private(set) var snapshot: AcademicSnapshot = .empty

    private let fileURL: URL
    private let persistenceQueue = DispatchQueue(label: "com.parcelhelper.academic.store", qos: .utility)

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = support.appendingPathComponent("ParcelHelper", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("academic-schedule.json")
        loadFromDisk()
        refreshWidgetSnapshot()
    }

    private func loadFromDisk() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? decoder.decode(AcademicSnapshot.self, from: data) {
            snapshot = decoded
            return
        }
        let backupURL = fileURL.appendingPathExtension("backup")
        if let data = try? Data(contentsOf: backupURL),
           let decoded = try? decoder.decode(AcademicSnapshot.self, from: data) {
            snapshot = decoded
            return
        }
        snapshot = .empty
    }

    func persist() {
        snapshot.updatedAt = Date()
        let current = snapshot
        let dest = fileURL
        let widgetSnap = buildWidgetSnapshot(for: current)

        persistenceQueue.async {
            do {
                let data = try JSONEncoder().encode(current)
                if let existing = try? Data(contentsOf: dest),
                   (try? JSONDecoder().decode(AcademicSnapshot.self, from: existing)) != nil {
                    try existing.write(to: dest.appendingPathExtension("backup"), options: .atomic)
                }
                try data.write(to: dest, options: .atomic)
                if AcademicWidgetSharedStore.write(widgetSnap) {
                    WidgetCenter.shared.reloadTimelines(ofKind: AcademicWidgetSharedStore.kind)
                }
            } catch {
                print("AcademicStore save failed: \(error)")
            }
        }
    }

    func refreshWidgetSnapshot() {
        let widgetSnap = buildWidgetSnapshot(for: snapshot)
        persistenceQueue.async {
            if AcademicWidgetSharedStore.write(widgetSnap) {
                WidgetCenter.shared.reloadTimelines(ofKind: AcademicWidgetSharedStore.kind)
            }
        }
    }

    private func buildWidgetSnapshot(for state: AcademicSnapshot, now: Date = Date()) -> AcademicWidgetSnapshot {
        let week = state.semester.currentWeek(on: now)
        let todayList = state.todayActiveCourses(on: now).map { course -> AcademicWidgetCourse in
            let minutes = state.semester.sectionMinutesRange(startSection: course.startSection, endSection: course.endSection)
            return AcademicWidgetCourse(
                id: course.id,
                name: course.name,
                classroom: course.classroom,
                teacher: course.teacher,
                timeRange: state.semester.timeRangeText(startSection: course.startSection, endSection: course.endSection),
                sectionSummary: course.sectionSummary,
                colorHex: course.colorHex,
                startMinutes: minutes?.startMinutes ?? 0,
                endMinutes: minutes?.endMinutes ?? 0
            )
        }
        let upcoming = state.upcomingExams(on: now)
        let nextExam = upcoming.first.map { exam in
            AcademicWidgetExam(
                id: exam.id,
                courseName: exam.courseName,
                examDate: exam.examDate,
                endDate: exam.endDate,
                location: exam.location,
                seatNumber: exam.seatNumber,
                examType: exam.examType
            )
        }
        return AcademicWidgetSnapshot(
            semesterName: state.semester.semesterName,
            weekNumber: week,
            isOddWeek: week % 2 == 1,
            todayCourses: todayList,
            nextExam: nextExam,
            upcomingExamCount: upcoming.count,
            updatedAt: now
        )
    }

    // MARK: - Courses CRUD

    func upsertCourse(_ course: CourseItem) {
        if let idx = snapshot.courses.firstIndex(where: { $0.id == course.id }) {
            snapshot.courses[idx] = course
        } else {
            snapshot.courses.append(course)
        }
        snapshot.courses.sort { ($0.dayOfWeek, $0.startSection, $0.name) < ($1.dayOfWeek, $1.startSection, $1.name) }
        persist()
    }

    func deleteCourse(id: String) {
        snapshot.courses.removeAll { $0.id == id }
        persist()
    }

    func clearAllCourses() {
        snapshot.courses.removeAll()
        persist()
    }

    // MARK: - Exams CRUD & Notifications

    func upsertExam(_ exam: ExamItem) {
        if let idx = snapshot.exams.firstIndex(where: { $0.id == exam.id }) {
            snapshot.exams[idx] = exam
        } else {
            snapshot.exams.append(exam)
        }
        snapshot.exams.sort { $0.examDate < $1.examDate }
        scheduleNotification(for: exam)
        persist()
    }

    func deleteExam(id: String) {
        snapshot.exams.removeAll { $0.id == id }
        cancelNotification(for: id)
        persist()
    }

    func toggleExamCompleted(id: String) {
        guard let idx = snapshot.exams.firstIndex(where: { $0.id == id }) else { return }
        snapshot.exams[idx].isCompletedManual.toggle()
        let updated = snapshot.exams[idx]
        if updated.isCompletedManual {
            cancelNotification(for: id)
        } else {
            scheduleNotification(for: updated)
        }
        persist()
    }

    func clearAllExams() {
        let ids = snapshot.exams.map(\.id)
        snapshot.exams.removeAll()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids.map { "exam-\($0)" })
        persist()
    }

    // MARK: - Semester & Portal Preferences

    func updateSemester(_ config: SemesterConfig) {
        snapshot.semester = config
        persist()
    }

    func savePortalPreference(url: String, type: String) {
        snapshot.savedPortalURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        snapshot.savedPortalType = type
        persist()
    }

    // MARK: - Batch Import with Deduplication

    @discardableResult
    func importResult(_ result: AcademicImportResult,
                      replaceExistingCourses: Bool = false,
                      replaceExistingExams: Bool = false,
                      applyInferredSemesterStart: Bool = true,
                      applyInferredSectionTimes: Bool = true) -> (addedCourses: Int, addedExams: Int) {
        var addedCourses = 0
        var addedExams = 0

        if applyInferredSemesterStart, let start = result.inferredSemesterStart {
            snapshot.semester.firstWeekMonday = SemesterConfig.mondayOfWeek(containing: start)
        }
        if applyInferredSectionTimes, let slots = result.inferredSectionTimes, !slots.isEmpty {
            let maxCount = max(snapshot.semester.maxSectionsPerDay, slots.map(\.section).max() ?? 12)
            snapshot.semester.maxSectionsPerDay = min(16, maxCount)
            snapshot.semester.sectionTimes = SemesterConfig.normalizedSlots(slots, count: snapshot.semester.maxSectionsPerDay)
        }

        if !result.courses.isEmpty {
            if replaceExistingCourses {
                snapshot.courses = []
            }
            var existingKeys = Set(snapshot.courses.map(\.dedupeKey))
            for course in result.courses {
                let key = course.dedupeKey
                if !existingKeys.contains(key) {
                    snapshot.courses.append(course)
                    existingKeys.insert(key)
                    addedCourses += 1
                }
            }
            snapshot.courses.sort { ($0.dayOfWeek, $0.startSection, $0.name) < ($1.dayOfWeek, $1.startSection, $1.name) }
        }

        if !result.exams.isEmpty {
            if replaceExistingExams {
                let oldIds = snapshot.exams.map(\.id)
                UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: oldIds.map { "exam-\($0)" })
                snapshot.exams = []
            }
            var existingKeys = Set(snapshot.exams.map(\.dedupeKey))
            for exam in result.exams {
                let key = exam.dedupeKey
                if !existingKeys.contains(key) {
                    snapshot.exams.append(exam)
                    existingKeys.insert(key)
                    scheduleNotification(for: exam)
                    addedExams += 1
                }
            }
            snapshot.exams.sort { $0.examDate < $1.examDate }
        }

        persist()
        return (addedCourses, addedExams)
    }

    // MARK: - Local Exam Reminders

    func cancelNotification(for examID: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["exam-\(examID)"])
    }

    func scheduleNotification(for exam: ExamItem) {
        cancelNotification(for: exam.id)
        guard !exam.isCompletedManual, exam.remindMinutesBefore > 0 else { return }
        let triggerDate = exam.examDate.addingTimeInterval(-Double(exam.remindMinutesBefore * 60))
        let delay = triggerDate.timeIntervalSinceNow
        guard delay > 5 else { return }

        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            let status = settings.authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else {
                if status == .notDetermined {
                    Task {
                        let granted = await ParcelNotifications.requestPermission()
                        guard granted else { return }
                        await MainActor.run { self.enqueueNotification(exam: exam, triggerDate: triggerDate) }
                    }
                }
                return
            }
            Task { @MainActor in
                self.enqueueNotification(exam: exam, triggerDate: triggerDate)
            }
        }
    }

    private func enqueueNotification(exam: ExamItem, triggerDate: Date) {
        let content = UNMutableNotificationContent()
        content.title = "考试提醒：\(exam.courseName)"
        var details: [String] = [exam.formattedTimeRange()]
        if !exam.location.isEmpty { details.append("考场：\(exam.location)") }
        if !exam.seatNumber.isEmpty { details.append("座位：\(exam.seatNumber)") }
        content.body = details.joined(separator: " · ")
        content.sound = .default
        content.userInfo = ["examID": exam.id]

        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: triggerDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: "exam-\(exam.id)", content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }
}
