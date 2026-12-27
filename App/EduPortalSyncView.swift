import SwiftUI
import UIKit
import WebKit

enum EduPortalAdapter: String, CaseIterable, Identifiable {
    case auto
    case zfNew
    case zfOld
    case qiangzhi
    case shuwei
    case generic

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "自动识别"
        case .zfNew: return "新正方 (jwglxt)"
        case .zfOld: return "旧正方 (ASP.NET)"
        case .qiangzhi: return "强智教务 (jsxsd)"
        case .shuwei: return "树维教务 (EAMS)"
        case .generic: return "通用表格提取"
        }
    }
}

enum EduPortalJSExtractor {
    /// JavaScript DOM extractor executed inside the user's authenticated WKWebView.
    /// Recursively traverses accessible same-origin iframes/frames and supports
    /// 新正方, 旧正方, 强智, 树维, and generic HTML timetable/exam tables.
    static let script = #"""
(function() {
  const globalObj = typeof window !== 'undefined' ? window : globalThis;

  function norm(s) {
    return String(s || '').replace(/\u00a0/g, ' ').replace(/\s+/g, ' ').trim();
  }

  function linesOf(el) {
    if (!el) return [];
    const html = String(el.innerHTML || '');
    const withNewlines = html
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<\/(div|p|li|tr|h[1-6])>/gi, '\n')
      .replace(/<[^>]+>/g, '');
    return withNewlines
      .split(/\n+/)
      .map(norm)
      .filter(Boolean);
  }

  function collectDocuments(win, visited, out) {
    if (!win) return;
    if (visited.indexOf(win) !== -1) return;
    visited.push(win);
    try {
      if (win.document) out.push(win.document);
    } catch (e) {
      return;
    }
    try {
      const frames = win.frames || [];
      for (let i = 0; i < frames.length; i++) {
        collectDocuments(frames[i], visited, out);
      }
    } catch (e) {}
    try {
      const frameEls = win.document.querySelectorAll('iframe, frame');
      for (let i = 0; i < frameEls.length; i++) {
        try {
          if (frameEls[i].contentWindow) {
            collectDocuments(frameEls[i].contentWindow, visited, out);
          }
        } catch (e) {}
      }
    } catch (e) {}
  }

  function parseWeekday(text) {
    const s = norm(text).toLowerCase();
    const map = [
      ['星期一', 1], ['周一', 1], ['mon', 1],
      ['星期二', 2], ['周二', 2], ['tue', 2],
      ['星期三', 3], ['周三', 3], ['wed', 3],
      ['星期四', 4], ['周四', 4], ['thu', 4],
      ['星期五', 5], ['周五', 5], ['fri', 5],
      ['星期六', 6], ['周六', 6], ['sat', 6],
      ['星期日', 7], ['星期天', 7], ['周日', 7], ['周天', 7], ['sun', 7]
    ];
    for (let i = 0; i < map.length; i++) {
      if (s.indexOf(map[i][0]) !== -1) return map[i][1];
    }
    return 0;
  }

  function parseSectionNumbers(text) {
    const cleaned = norm(text).replace(/[～~—至]/g, '-').replace(/，/g, ',');
    const m = cleaned.match(/(\d+(?:[,\-]\d+)*)\s*节/);
    if (!m) return null;
    const nums = m[1].split(/[,\-]/).map(x => parseInt(x, 10)).filter(n => n >= 1 && n <= 16);
    if (!nums.length) return null;
    return { start: Math.min.apply(null, nums), end: Math.max.apply(null, nums) };
  }

  function parseWeeksRaw(text) {
    const s = norm(text);
    const m = s.match(/(\{[^}]*周[^}]*\}|\d+(?:\s*[-–~至,，]\s*\d+)*\s*周(?:\s*[\(（][单双]周?[\)）])?(?:\s*[单双]周)?)/);
    return m ? m[1] : s;
  }

  function extractZFNewCourses(doc) {
    const results = [];
    // Grid view: #kbgrid_table_0 td .timetable_con
    const gridCells = doc.querySelectorAll('#kbgrid_table_0 td');
    for (let i = 0; i < gridCells.length; i++) {
      const td = gridCells[i];
      let day = 0;
      const tdId = td.getAttribute('id') || '';
      const idMatch = tdId.match(/^(\d+)-(\d+)/);
      if (idMatch) day = parseInt(idMatch[1], 10);
      const blocks = td.querySelectorAll('.timetable_con');
      for (let b = 0; b < blocks.length; b++) {
        const blk = blocks[b];
        const titleEl = blk.querySelector('.title');
        const name = norm(titleEl ? titleEl.textContent : '');
        if (!name) continue;
        let sectionsText = '';
        let weeksText = '';
        let room = '';
        let teacher = '';
        const pEls = blk.querySelectorAll('p');
        for (let p = 0; p < pEls.length; p++) {
          const pEl = pEls[p];
          const text = norm(pEl.textContent);
          const icon = pEl.querySelector('span[title], .glyphicon');
          const iconTitle = icon ? norm(icon.getAttribute('title') || '') : '';
          if (iconTitle.indexOf('节') !== -1 || iconTitle.indexOf('周') !== -1 || /\(\d+-\d+节\)/.test(text)) {
            sectionsText = text;
            weeksText = parseWeeksRaw(text);
          } else if (iconTitle.indexOf('地点') !== -1 || iconTitle.indexOf('场地') !== -1 || text.indexOf('上课地点') !== -1) {
            room = text.replace(/^上课地点[:：\s]*/, '').replace(/^场地[:：\s]*/, '');
          } else if (iconTitle.indexOf('教师') !== -1 || text.indexOf('教师') !== -1) {
            teacher = text.replace(/^教师[:：\s]*/, '');
          } else if (!room && p === 1 && text.indexOf('周') === -1) {
            room = text;
          } else if (!teacher && p === 2) {
            teacher = text;
          }
        }
        const sec = parseSectionNumbers(sectionsText);
        if (!day && idMatch) day = parseInt(idMatch[1], 10);
        results.push({
          name: name,
          teacher: teacher,
          classroom: room,
          dayOfWeek: day >= 1 && day <= 7 ? day : 1,
          startSection: sec ? sec.start : (idMatch ? parseInt(idMatch[2], 10) : 1),
          endSection: sec ? sec.end : (idMatch ? parseInt(idMatch[2], 10) + 1 : 2),
          weeksRaw: weeksText || '1-16周',
          source: 'portal_zf_new'
        });
      }
    }
    if (results.length > 0) return results;

    // List view: #kblist_table
    const listTable = doc.querySelector('#kblist_table');
    if (listTable) {
      let currentDay = 1;
      const rows = listTable.querySelectorAll('tr');
      for (let r = 0; r < rows.length; r++) {
        const tr = rows[r];
        const dayHeader = tr.querySelector('.festival, [id^="xq_"]');
        if (dayHeader) {
          const parsedDay = parseWeekday(dayHeader.textContent);
          if (parsedDay) currentDay = parsedDay;
        }
        const titleEl = tr.querySelector('.title');
        const name = norm(titleEl ? titleEl.textContent : '');
        if (!name) continue;
        const rowText = norm(tr.textContent);
        const sec = parseSectionNumbers(rowText);
        const roomMatch = rowText.match(/(?:上课地点|场地)[:：\s]*([^\s]+(?:\s+[^\s]+)?)/);
        const teacherMatch = rowText.match(/教师[:：\s]*([^\s]+)/);
        results.push({
          name: name,
          teacher: teacherMatch ? teacherMatch[1] : '',
          classroom: roomMatch ? roomMatch[1] : '',
          dayOfWeek: currentDay,
          startSection: sec ? sec.start : 1,
          endSection: sec ? sec.end : 2,
          weeksRaw: parseWeeksRaw(rowText),
          source: 'portal_zf_new'
        });
      }
    }
    return results;
  }

  function extractZFOldCourses(doc) {
    const results = [];
    const table = doc.querySelector('#Table1, table.blacktab');
    if (!table) return results;
    const rows = table.querySelectorAll('tr');
    for (let r = 0; r < rows.length; r++) {
      const cells = rows[r].querySelectorAll('td, th');
      let dayCounter = 0;
      for (let c = 0; c < cells.length; c++) {
        const cell = cells[c];
        const text = norm(cell.textContent);
        if (!text || text.length < 4) continue;
        // Skip header / time rail cells
        if (/^(时间|节次|上午|下午|晚上|早晨|第\d+节)$/.test(text)) continue;
        if (parseWeekday(text) && text.length <= 5) continue;
        dayCounter++;
        const lines = linesOf(cell);
        // Old Zhengfang separates multiple courses in one cell with blank / repeat patterns
        // Group starting from any line before a line containing "周...节{第...周}"
        for (let idx = 0; idx < lines.length; idx++) {
          const line = lines[idx];
          if ((/^\{?第?\d+/.test(line) || /^(?:周|星期)[一二三四五六日天]/.test(line)) && line.indexOf('周') !== -1 && line.indexOf('节') !== -1 && idx >= 1) {
            const name = lines[idx - 1];
            if (!name || /^(周|星期|上午|下午|晚上)/.test(name)) continue;
            const teacher = (idx + 1 < lines.length && lines[idx + 1].indexOf('周') === -1) ? lines[idx + 1] : '';
            const room = (idx + 2 < lines.length && lines[idx + 2].indexOf('周') === -1) ? lines[idx + 2] : '';
            const day = parseWeekday(line) || (dayCounter >= 1 && dayCounter <= 7 ? dayCounter : 1);
            const sec = parseSectionNumbers(line);
            const weekMatch = line.match(/\{([^}]+)\}/);
            results.push({
              name: name,
              teacher: teacher,
              classroom: room,
              dayOfWeek: day,
              startSection: sec ? sec.start : 1,
              endSection: sec ? sec.end : 2,
              weeksRaw: weekMatch ? weekMatch[1] : parseWeeksRaw(line),
              source: 'portal_zf_old'
            });
          }
        }
      }
    }
    return results;
  }

  function extractQiangzhiCourses(doc) {
    const results = [];
    const blocks = doc.querySelectorAll('#kbtable .kbcontent, table.kbtable .kbcontent');
    for (let i = 0; i < blocks.length; i++) {
      const blk = blocks[i];
      const rawText = norm(blk.textContent);
      if (!rawText) continue;

      const td = blk.closest ? blk.closest('td') : blk.parentElement;
      const tr = td && td.closest ? td.closest('tr') : (td ? td.parentElement : null);
      let day = 1;
      let startSec = 1;
      let endSec = 2;

      if (td) {
        const siblings = td.parentElement ? Array.prototype.slice.call(td.parentElement.children) : [];
        const colIdx = siblings.indexOf(td);
        if (colIdx >= 1 && colIdx <= 7) day = colIdx;
      }
      if (tr) {
        const headerCell = tr.querySelector('th, td');
        const sec = headerCell ? parseSectionNumbers(headerCell.textContent) : null;
        if (sec) { startSec = sec.start; endSec = sec.end; }
        else {
          const allRows = doc.querySelectorAll('#kbtable tr, table.kbtable tr');
          for (let ri = 0; ri < allRows.length; ri++) {
            if (allRows[ri] === tr && ri >= 1) {
              startSec = (ri - 1) * 2 + 1;
              endSec = startSec + 1;
              break;
            }
          }
        }
      }

      // Split multiple courses separated by "---------------------"
      const partsHtml = String(blk.innerHTML || '').split(/-{5,}/);
      for (let p = 0; p < partsHtml.length; p++) {
        const partHtml = partsHtml[p];
        const tmp = doc.createElement('div');
        tmp.innerHTML = partHtml;
        const text = norm(tmp.textContent);
        if (!text) continue;
        const lines = linesOf(tmp);
        const name = lines[0] || '';
        if (!name) continue;
        const teacherEl = tmp.querySelector('font[title*="老师"], font[title*="教师"]');
        const weekEl = tmp.querySelector('font[title*="周次"], font[title*="周"]');
        const roomEl = tmp.querySelector('font[title*="教室"], font[title*="地点"]');
        const teacher = teacherEl ? norm(teacherEl.textContent) : '';
        const weeksRaw = weekEl ? norm(weekEl.textContent) : parseWeeksRaw(text);
        const room = roomEl ? norm(roomEl.textContent) : '';
        const secOverride = parseSectionNumbers(weeksRaw) || parseSectionNumbers(text);

        results.push({
          name: name,
          teacher: teacher,
          classroom: room,
          dayOfWeek: day,
          startSection: secOverride ? secOverride.start : startSec,
          endSection: secOverride ? secOverride.end : endSec,
          weeksRaw: weeksRaw || '1-16周',
          source: 'portal_qiangzhi'
        });
      }
    }
    return results;
  }

  function extractGenericCourses(doc) {
    const results = [];
    const tables = doc.querySelectorAll('table');
    for (let t = 0; t < tables.length; t++) {
      const table = tables[t];
      const rows = table.querySelectorAll('tr');
      if (rows.length < 2) continue;
      let headerRowIdx = -1;
      const dayCols = {};
      for (let r = 0; r < Math.min(3, rows.length); r++) {
        const cells = rows[r].querySelectorAll('th, td');
        let matchedCount = 0;
        for (let c = 0; c < cells.length; c++) {
          const d = parseWeekday(cells[c].textContent);
          if (d) { dayCols[c] = d; matchedCount++; }
        }
        if (matchedCount >= 5) { headerRowIdx = r; break; }
      }
      if (headerRowIdx === -1) continue;

      for (let r = headerRowIdx + 1; r < rows.length; r++) {
        const cells = rows[r].querySelectorAll('td, th');
        const firstText = cells.length > 0 ? norm(cells[0].textContent) : '';
        const rowSec = parseSectionNumbers(firstText);
        const baseStart = rowSec ? rowSec.start : Math.max(1, (r - headerRowIdx));
        const baseEnd = rowSec ? rowSec.end : baseStart;
        for (let c = 0; c < cells.length; c++) {
          const day = dayCols[c];
          if (!day) continue;
          const cell = cells[c];
          const lines = linesOf(cell);
          if (!lines.length) continue;
          const rowspan = parseInt(cell.getAttribute('rowspan') || '1', 10) || 1;
          const name = lines[0];
          if (!name || name.length < 2) continue;
          let teacher = '';
          let room = '';
          let weeksRaw = '1-16周';
          for (let li = 1; li < lines.length; li++) {
            const line = lines[li];
            if (line.indexOf('周') !== -1) {
              weeksRaw = parseWeeksRaw(line);
            } else if (!room && (/[A-Za-z]?\d{3,}|楼|室|馆|场/.test(line))) {
              room = line;
            } else if (!teacher) {
              teacher = line;
            }
          }
          results.push({
            name: name,
            teacher: teacher,
            classroom: room,
            dayOfWeek: day,
            startSection: baseStart,
            endSection: Math.max(baseEnd, baseStart + rowspan - 1),
            weeksRaw: weeksRaw,
            source: 'portal_generic'
          });
        }
      }
      if (results.length > 0) return results;
    }
    return results;
  }

  function extractExams(doc) {
    const results = [];
    // New Zhengfang jqGrid rows
    const jqRows = doc.querySelectorAll('#tabGrid tr.jqgrow');
    if (jqRows.length > 0) {
      for (let i = 0; i < jqRows.length; i++) {
        const tr = jqRows[i];
        const getCol = (suffix) => {
          const el = tr.querySelector('[aria-describedby$="' + suffix + '"]');
          return el ? norm(el.textContent) : '';
        };
        const name = getCol('_kcmc');
        const time = getCol('_kssj');
        if (!name || !time) continue;
        results.push({
          courseName: name,
          timeRaw: time,
          location: getCol('_cdmc'),
          seatNumber: getCol('_zwh'),
          examType: getCol('_ksfs') || getCol('_ksmc') || '期末考试',
          source: 'portal_zf_new'
        });
      }
      if (results.length > 0) return results;
    }

    // Old Zhengfang (#DataGrid1), Qiangzhi (#dataList), and generic exam tables
    const tables = doc.querySelectorAll('#DataGrid1, #dataList, table');
    for (let t = 0; t < tables.length; t++) {
      const table = tables[t];
      const rows = table.querySelectorAll('tr');
      if (rows.length < 2) continue;
      let headerIdx = -1;
      let idxName = -1, idxTime = -1, idxDate = -1, idxRoom = -1, idxSeat = -1, idxType = -1;
      for (let r = 0; r < Math.min(3, rows.length); r++) {
        const cells = rows[r].querySelectorAll('th, td');
        for (let c = 0; c < cells.length; c++) {
          const h = norm(cells[c].textContent);
          if (idxName === -1 && (h.indexOf('课程') !== -1 || h.indexOf('科目') !== -1)) idxName = c;
          else if (idxTime === -1 && (h.indexOf('考试时间') !== -1 || h === '时间')) idxTime = c;
          else if (idxDate === -1 && (h.indexOf('考试日期') !== -1 || h.indexOf('日期') !== -1)) idxDate = c;
          else if (idxRoom === -1 && (h.indexOf('考场') !== -1 || h.indexOf('地点') !== -1 || h.indexOf('教室') !== -1)) idxRoom = c;
          else if (idxSeat === -1 && h.indexOf('座位') !== -1) idxSeat = c;
          else if (idxType === -1 && (h.indexOf('类型') !== -1 || h.indexOf('形式') !== -1 || h.indexOf('性质') !== -1)) idxType = c;
        }
        if (idxName !== -1 && (idxTime !== -1 || idxDate !== -1)) {
          headerIdx = r;
          break;
        }
        idxName = -1; idxTime = -1; idxDate = -1; idxRoom = -1; idxSeat = -1; idxType = -1;
      }
      if (headerIdx === -1) continue;

      for (let r = headerIdx + 1; r < rows.length; r++) {
        const cells = rows[r].querySelectorAll('td');
        if (cells.length <= idxName) continue;
        const name = norm(cells[idxName].textContent);
        if (!name) continue;
        const timePart = idxTime !== -1 && cells[idxTime] ? norm(cells[idxTime].textContent) : '';
        const datePart = idxDate !== -1 && cells[idxDate] ? norm(cells[idxDate].textContent) : '';
        const combinedTime = datePart && timePart && timePart.indexOf(datePart) === -1 ? (datePart + ' ' + timePart) : (timePart || datePart);
        if (!combinedTime) continue;
        results.push({
          courseName: name,
          timeRaw: combinedTime,
          location: idxRoom !== -1 && cells[idxRoom] ? norm(cells[idxRoom].textContent) : '',
          seatNumber: idxSeat !== -1 && cells[idxSeat] ? norm(cells[idxSeat].textContent) : '',
          examType: idxType !== -1 && cells[idxType] ? norm(cells[idxType].textContent) : '期末考试',
          source: 'portal_table'
        });
      }
      if (results.length > 0) return results;
    }
    return results;
  }

  function extractFromDocumentList(docs, mode, adapter) {
    let courses = [];
    let exams = [];
    let matchedAdapter = adapter;

    for (let i = 0; i < docs.length; i++) {
      const doc = docs[i];
      if (mode === 'courses' || mode === 'both') {
        let found = [];
        if (adapter === 'zfNew') found = extractZFNewCourses(doc);
        else if (adapter === 'zfOld') found = extractZFOldCourses(doc);
        else if (adapter === 'qiangzhi') found = extractQiangzhiCourses(doc);
        else if (adapter === 'generic' || adapter === 'shuwei') found = extractGenericCourses(doc);
        else {
          found = extractZFNewCourses(doc);
          if (found.length) matchedAdapter = 'zfNew';
          if (!found.length) { found = extractQiangzhiCourses(doc); if (found.length) matchedAdapter = 'qiangzhi'; }
          if (!found.length) { found = extractZFOldCourses(doc); if (found.length) matchedAdapter = 'zfOld'; }
          if (!found.length) { found = extractGenericCourses(doc); if (found.length) matchedAdapter = 'generic'; }
        }
        if (found.length) courses = courses.concat(found);
      }

      if (mode === 'exams' || mode === 'both') {
        const foundExams = extractExams(doc);
        if (foundExams.length) exams = exams.concat(foundExams);
      }
    }

    return { adapter: matchedAdapter, courses: courses, exams: exams };
  }

  globalObj.__PH_EDU_EXTRACT__ = function(mode, adapter) {
    const docs = [];
    const visited = [];
    collectDocuments(globalObj, visited, docs);
    if (!docs.length && typeof document !== 'undefined') docs.push(document);
    return JSON.stringify(extractFromDocumentList(docs, mode || 'courses', adapter || 'auto'));
  };
})();
"""#
}

private struct RawPortalPayload: Decodable {
    let adapter: String
    let courses: [RawPortalCourse]
    let exams: [RawPortalExam]
}

private struct RawPortalCourse: Decodable {
    let name: String
    let teacher: String
    let classroom: String
    let dayOfWeek: Int
    let startSection: Int
    let endSection: Int
    let weeksRaw: String
    let source: String
}

private struct RawPortalExam: Decodable {
    let courseName: String
    let timeRaw: String
    let location: String
    let seatNumber: String
    let examType: String
    let source: String
}

private final class EduPortalWebController: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var currentURLString = ""
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var pageTitle = ""

    fileprivate weak var webView: WKWebView?

    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private static let mobileUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    func applyUserAgent(desktop: Bool) {
        webView?.customUserAgent = desktop ? Self.desktopUA : Self.mobileUA
    }

    func load(rawAddress: String) {
        var text = rawAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if !text.lowercased().hasPrefix("http://") && !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text) else { return }
        webView?.load(URLRequest(url: url))
    }

    func reload() { webView?.reload() }
    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }

    func extract(mode: String, adapter: EduPortalAdapter, semester: SemesterConfig) async throws -> AcademicImportResult {
        guard let webView else {
            throw NSError(domain: "EduPortal", code: 1, userInfo: [NSLocalizedDescriptionKey: "网页尚未初始化"])
        }
        let callJS = "\(EduPortalJSExtractor.script)\nwindow.__PH_EDU_EXTRACT__('\(mode)', '\(adapter.rawValue)');"
        let raw = try await webView.evaluateJavaScript(callJS)
        guard let jsonString = raw as? String,
              let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(RawPortalPayload.self, from: data) else {
            throw NSError(domain: "EduPortal", code: 2, userInfo: [NSLocalizedDescriptionKey: "未能解析页面返回结果，请确认已进入课表或考试查询页"])
        }

        var courses: [CourseItem] = []
        for item in payload.courses {
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let weekSpec = AcademicTextTokenizer.parseWeeks(item.weeksRaw, defaultEnd: semester.totalWeeks)
            courses.append(CourseItem(
                name: name,
                teacher: item.teacher,
                classroom: item.classroom,
                dayOfWeek: max(1, min(7, item.dayOfWeek)),
                startSection: max(1, item.startSection),
                endSection: max(item.startSection, item.endSection),
                startWeek: weekSpec.startWeek,
                endWeek: weekSpec.endWeek,
                weekRule: weekSpec.weekRule,
                customWeeks: weekSpec.customWeeks,
                source: item.source
            ))
        }

        var exams: [ExamItem] = []
        var warnings: [String] = []
        for item in payload.exams {
            let name = item.courseName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            guard let range = AcademicTextTokenizer.parseExamDateTimeRange(item.timeRaw) else {
                warnings.append("跳过无法识别时间的考试：\(name)（\(item.timeRaw)）")
                continue
            }
            exams.append(ExamItem(
                courseName: name,
                examDate: range.start,
                endDate: range.end,
                location: item.location,
                seatNumber: item.seatNumber,
                examType: item.examType,
                source: item.source
            ))
        }

        return AcademicImportResult(
            courses: courses,
            exams: exams,
            inferredSemesterStart: nil,
            inferredSectionTimes: nil,
            warnings: warnings,
            formatName: "教务网页同步"
        )
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = true
            self.syncState(webView)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.syncState(webView)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.syncState(webView)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.syncState(webView)
        }
    }

    private func syncState(_ webView: WKWebView) {
        currentURLString = webView.url?.absoluteString ?? ""
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        pageTitle = webView.title ?? ""
    }
}

private struct EduPortalWebViewContainer: UIViewRepresentable {
    @ObservedObject var controller: EduPortalWebController
    let desktopUA: Bool
    let initialURL: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = controller
        webView.allowsBackForwardNavigationGestures = true
        controller.webView = webView
        controller.applyUserAgent(desktop: desktopUA)
        if !initialURL.isEmpty {
            controller.load(rawAddress: initialURL)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        controller.applyUserAgent(desktop: desktopUA)
    }
}

struct EduPortalSyncView: View {
    @EnvironmentObject private var academicStore: AcademicStore
    @Environment(\.dismiss) private var dismiss

    @StateObject private var controller = EduPortalWebController()
    @State private var urlInput = ""
    @State private var desktopMode = true
    @State private var adapter: EduPortalAdapter = .auto
    @State private var extracting = false
    @State private var statusNotice: String?
    @State private var pendingResult: AcademicImportResult?
    @State private var selectedCourseIDs: Set<String> = []
    @State private var selectedExamIDs: Set<String> = []
    @State private var replaceExisting = false
    @State private var showPreview = false
    @State private var importedToast: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Address & Controls Bar
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Button { controller.goBack() } label: {
                            Image(systemName: "chevron.left")
                        }.disabled(!controller.canGoBack)

                        Button { controller.goForward() } label: {
                            Image(systemName: "chevron.right")
                        }.disabled(!controller.canGoForward)

                        TextField("输入学校教务网址（支持 http / https）", text: $urlInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                            .onSubmit { go() }

                        Button { go() } label: {
                            Text("前往").font(.subheadline.weight(.semibold))
                        }

                        Button { controller.reload() } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }

                    HStack(spacing: 10) {
                        Menu {
                            Picker("适配模式", selection: $adapter) {
                                ForEach(EduPortalAdapter.allCases) { item in
                                    Text(item.label).tag(item)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                Text(adapter.label)
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppTheme.accent.opacity(0.12), in: Capsule())
                        }

                        Toggle("桌面版网页", isOn: $desktopMode)
                            .labelsHidden()
                        Text(desktopMode ? "桌面版UA" : "手机版UA")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if controller.isLoading {
                            ProgressView().controlSize(.small)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemGroupedBackground))

                Divider()

                // Web Content
                ZStack {
                    EduPortalWebViewContainer(
                        controller: controller,
                        desktopUA: desktopMode,
                        initialURL: academicStore.snapshot.savedPortalURL
                    )
                    if urlInput.isEmpty && controller.currentURLString.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "globe")
                                .font(.system(size: 40))
                                .foregroundStyle(.secondary)
                            Text("请输入你们学校的教务系统网址")
                                .font(.headline)
                            Text("在下方网页中自行登录账号（如遇验证码请手动输入），进入「个人课表」或「考试安排」页面后，点击底部提取按钮即可。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)
                        }
                        .padding(24)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                        .padding()
                    }
                }

                Divider()

                // Bottom Extract Bar
                HStack(spacing: 12) {
                    Button {
                        runExtract(mode: "courses")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.plus")
                            Text("提取当前页课表")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.white)
                        .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(extracting || controller.currentURLString.isEmpty)

                    Button {
                        runExtract(mode: "exams")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text.magnifyingglass")
                            Text("提取当前页考试")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(AppTheme.accent)
                        .background(AppTheme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .disabled(extracting || controller.currentURLString.isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemGroupedBackground))
            }
            .navigationTitle("教务网页同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                urlInput = academicStore.snapshot.savedPortalURL
                if let saved = EduPortalAdapter(rawValue: academicStore.snapshot.savedPortalType) {
                    adapter = saved
                }
            }
            .onChange(of: controller.currentURLString) { _, newValue in
                if !newValue.isEmpty { urlInput = newValue }
            }
            .onChange(of: desktopMode) { _, _ in
                controller.reload()
            }
            .sheet(isPresented: $showPreview) {
                previewSheet
            }
            .alert("提示", isPresented: Binding(
                get: { statusNotice != nil },
                set: { if !$0 { statusNotice = nil } }
            )) {
                Button("确定", role: .cancel) { statusNotice = nil }
            } message: {
                Text(statusNotice ?? "")
            }
            .alert("导入完成", isPresented: Binding(
                get: { importedToast != nil },
                set: { if !$0 { importedToast = nil } }
            )) {
                Button("完成") {
                    importedToast = nil
                    dismiss()
                }
            } message: {
                Text(importedToast ?? "")
            }
        }
    }

    private func go() {
        academicStore.savePortalPreference(url: urlInput, type: adapter.rawValue)
        controller.load(rawAddress: urlInput)
    }

    private func runExtract(mode: String) {
        extracting = true
        academicStore.savePortalPreference(url: controller.currentURLString, type: adapter.rawValue)
        Task {
            defer { extracting = false }
            do {
                let result = try await controller.extract(
                    mode: mode,
                    adapter: adapter,
                    semester: academicStore.snapshot.semester
                )
                if result.isEmpty {
                    statusNotice = mode == "courses"
                        ? "当前页面未识别到课表。请确认已打开「学生课表」完整页面，或尝试在上方切换「桌面版网页 / 适配模式」。"
                        : "当前页面未识别到考试安排。请确认已进入「考试信息查询」表格页。"
                    return
                }
                pendingResult = result
                selectedCourseIDs = Set(result.courses.map(\.id))
                selectedExamIDs = Set(result.exams.map(\.id))
                showPreview = true
            } catch {
                statusNotice = error.localizedDescription
            }
        }
    }

    private var previewSheet: some View {
        NavigationStack {
            List {
                if let result = pendingResult {
                    Section {
                        Toggle("覆盖现有同类数据（关闭则增量合并去重）", isOn: $replaceExisting)
                    }
                    if !result.courses.isEmpty {
                        Section("识别到课程（已选 \(selectedCourseIDs.count)/\(result.courses.count)）") {
                            ForEach(result.courses) { course in
                                Button {
                                    if selectedCourseIDs.contains(course.id) {
                                        selectedCourseIDs.remove(course.id)
                                    } else {
                                        selectedCourseIDs.insert(course.id)
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: selectedCourseIDs.contains(course.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(selectedCourseIDs.contains(course.id) ? AppTheme.accent : .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(course.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                            Text("\(course.weekdayShortName) \(course.sectionSummary) · \(course.weeksSummary) · \(course.classroom)")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !result.exams.isEmpty {
                        Section("识别到考试（已选 \(selectedExamIDs.count)/\(result.exams.count)）") {
                            ForEach(result.exams) { exam in
                                Button {
                                    if selectedExamIDs.contains(exam.id) {
                                        selectedExamIDs.remove(exam.id)
                                    } else {
                                        selectedExamIDs.insert(exam.id)
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: selectedExamIDs.contains(exam.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(selectedExamIDs.contains(exam.id) ? AppTheme.accent : .secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(exam.courseName).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                            Text("\(exam.formattedTimeRange()) · \(exam.location)\(exam.seatNumber.isEmpty ? "" : "（座 \(exam.seatNumber)）")")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !result.warnings.isEmpty {
                        Section("注意事项") {
                            ForEach(result.warnings, id: \.self) { warning in
                                Text(warning).font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
            .navigationTitle("预览提取结果")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showPreview = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认导入") {
                        guard let result = pendingResult else { return }
                        let filtered = AcademicImportResult(
                            courses: result.courses.filter { selectedCourseIDs.contains($0.id) },
                            exams: result.exams.filter { selectedExamIDs.contains($0.id) },
                            inferredSemesterStart: result.inferredSemesterStart,
                            inferredSectionTimes: result.inferredSectionTimes,
                            warnings: result.warnings,
                            formatName: result.formatName
                        )
                        let stats = academicStore.importResult(
                            filtered,
                            replaceExistingCourses: replaceExisting && !filtered.courses.isEmpty,
                            replaceExistingExams: replaceExisting && !filtered.exams.isEmpty
                        )
                        showPreview = false
                        importedToast = "已导入 \(stats.addedCourses) 门课程、\(stats.addedExams) 场考试。"
                    }
                    .disabled(selectedCourseIDs.isEmpty && selectedExamIDs.isEmpty)
                }
            }
        }
    }
}
