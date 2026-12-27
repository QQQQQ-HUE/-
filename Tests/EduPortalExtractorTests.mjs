import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const source = fs.readFileSync('App/EduPortalSyncView.swift', 'utf8');
const match = source.match(/static let script = #"""([\s\S]*?)"""#/);
assert.ok(match, 'Could not find EduPortalJSExtractor.script in App/EduPortalSyncView.swift');
const extractorScript = match[1];

function makeEl({ text = '', html = '', attrs = {}, children = {}, queryMap = {}, parentElement = null } = {}) {
  const el = {
    textContent: text || html.replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, ''),
    innerHTML: html || text,
    parentElement,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attrs, name) ? attrs[name] : null;
    },
    querySelector(sel) {
      const list = el.querySelectorAll(sel);
      return list.length ? list[0] : null;
    },
    querySelectorAll(sel) {
      if (Object.prototype.hasOwnProperty.call(queryMap, sel)) {
        return queryMap[sel];
      }
      const keys = sel.split(',').map((s) => s.trim());
      let out = [];
      for (const k of keys) {
        if (Object.prototype.hasOwnProperty.call(queryMap, k)) {
          out = out.concat(queryMap[k]);
        }
      }
      return out;
    },
    closest(tag) {
      let cur = el;
      while (cur) {
        if (cur._tag === tag) return cur;
        cur = cur.parentElement;
      }
      return null;
    },
  };
  el.children = children;
  return el;
}

function runExtractor(doc, mode, adapter = 'auto', iframeDocs = []) {
  const frames = iframeDocs.map((d) => ({ document: d, frames: [] }));
  const sandbox = {
    document: doc,
    frames,
    window: null,
  };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(extractorScript, sandbox);
  const raw = sandbox.__PH_EDU_EXTRACT__(mode, adapter);
  return JSON.parse(raw);
}

// 1. 新正方 (jwglxt) grid course fixture
{
  const p1 = makeEl({
    text: '(1-2节)1-16周(单)',
    queryMap: { 'span[title], .glyphicon': [makeEl({ attrs: { title: '节/周' } })] },
  });
  const p2 = makeEl({
    text: '教A-101',
    queryMap: { 'span[title], .glyphicon': [makeEl({ attrs: { title: '上课地点' } })] },
  });
  const p3 = makeEl({
    text: '张老师',
    queryMap: { 'span[title], .glyphicon': [makeEl({ attrs: { title: '教师' } })] },
  });
  const blk = makeEl({
    queryMap: {
      '.title': [makeEl({ text: '高等数学A' })],
      p: [p1, p2, p3],
    },
  });
  const td = makeEl({ attrs: { id: '2-1' }, queryMap: { '.timetable_con': [blk] } });
  const doc = makeEl({ queryMap: { '#kbgrid_table_0 td': [td] } });
  const res = runExtractor(doc, 'courses', 'auto');
  assert.equal(res.adapter, 'zfNew');
  assert.equal(res.courses.length, 1);
  assert.equal(res.courses[0].name, '高等数学A');
  assert.equal(res.courses[0].dayOfWeek, 2);
  assert.equal(res.courses[0].startSection, 1);
  assert.equal(res.courses[0].endSection, 2);
  assert.equal(res.courses[0].classroom, '教A-101');
  assert.equal(res.courses[0].teacher, '张老师');
  assert.ok(res.courses[0].weeksRaw.includes('单'));
}

// 2. 旧正方 (#Table1) inside a same-origin iframe
{
  const cell = makeEl({
    html: '数据结构<br>周三第3,4节{第1-16周|双周}<br>王老师<br>计院302',
  });
  const tr = makeEl({ queryMap: { 'td, th': [makeEl({ text: '第3节' }), cell] } });
  const table = makeEl({ queryMap: { tr: [tr] } });
  const iframeDoc = makeEl({ queryMap: { '#Table1': [table], 'table.blacktab': [] } });
  const topDoc = makeEl({ queryMap: {} });
  const res = runExtractor(topDoc, 'courses', 'auto', [iframeDoc]);
  assert.equal(res.adapter, 'zfOld');
  assert.equal(res.courses.length, 1);
  assert.equal(res.courses[0].name, '数据结构');
  assert.equal(res.courses[0].dayOfWeek, 3);
  assert.equal(res.courses[0].startSection, 3);
  assert.equal(res.courses[0].endSection, 4);
  assert.equal(res.courses[0].weeksRaw, '第1-16周|双周');
  assert.equal(res.courses[0].classroom, '计院302');
}

// 3. 强智教务 (#kbtable .kbcontent) fixture
{
  const mockDivFactory = () => {
    let html = '';
    const d = {
      set innerHTML(v) {
        html = v;
        d.textContent = v.replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, '');
      },
      get innerHTML() { return html; },
      textContent: '',
      querySelector(sel) {
        if (sel.includes('老师')) return makeEl({ text: '李教授' });
        if (sel.includes('周次')) return makeEl({ text: '2-16(周)[05-06节]' });
        if (sel.includes('教室')) return makeEl({ text: '实验楼B204' });
        return null;
      },
    };
    return d;
  };
  const tr = makeEl({ _tag: 'tr', queryMap: { 'th, td': [makeEl({ text: '第5-6节' })] } });
  const td0 = makeEl({ text: '第5-6节', parentElement: tr });
  const td = makeEl({ _tag: 'td', parentElement: tr });
  tr.children = [td0, td, makeEl(), makeEl(), td];
  const blk = makeEl({
    html: '大学物理<br><font title="老师">李教授</font><br><font title="周次">2-16(周)[05-06节]</font><br><font title="教室">实验楼B204</font>',
    parentElement: td,
  });
  const doc = makeEl({
    queryMap: { '#kbtable .kbcontent': [blk] },
  });
  doc.createElement = mockDivFactory;
  const res = runExtractor(doc, 'courses', 'auto');
  assert.equal(res.adapter, 'qiangzhi');
  assert.equal(res.courses.length, 1);
  assert.equal(res.courses[0].name, '大学物理');
  assert.equal(res.courses[0].teacher, '李教授');
  assert.equal(res.courses[0].classroom, '实验楼B204');
  assert.equal(res.courses[0].startSection, 5);
  assert.equal(res.courses[0].endSection, 6);
}

// 4. 新正方 exam table (#tabGrid tr.jqgrow) fixture
{
  const mkCol = (val) => makeEl({ text: val });
  const row = makeEl({
    queryMap: {
      '[aria-describedby$="_kcmc"]': [mkCol('离散数学')],
      '[aria-describedby$="_kssj"]': [mkCol('2027-01-18 14:00-16:00')],
      '[aria-describedby$="_cdmc"]': [mkCol('教B-201')],
      '[aria-describedby$="_zwh"]': [mkCol('27')],
      '[aria-describedby$="_ksfs"]': [mkCol('闭卷')],
    },
  });
  const doc = makeEl({ queryMap: { '#tabGrid tr.jqgrow': [row] } });
  const res = runExtractor(doc, 'exams', 'auto');
  assert.equal(res.exams.length, 1);
  assert.equal(res.exams[0].courseName, '离散数学');
  assert.equal(res.exams[0].timeRaw, '2027-01-18 14:00-16:00');
  assert.equal(res.exams[0].location, '教B-201');
  assert.equal(res.exams[0].seatNumber, '27');
}

// 5. Generic exam table (#DataGrid1 / generic HTML table) fixture
{
  const headerRow = makeEl({
    queryMap: {
      'th, td': [
        makeEl({ text: '课程名称' }),
        makeEl({ text: '考试时间' }),
        makeEl({ text: '考试地点' }),
        makeEl({ text: '座位号' }),
      ],
    },
  });
  const dataRow = makeEl({
    queryMap: {
      td: [
        makeEl({ text: '概率论与数理统计' }),
        makeEl({ text: '2027-01-20 09:00-11:00' }),
        makeEl({ text: '逸夫楼305' }),
        makeEl({ text: '14' }),
      ],
    },
  });
  const table = makeEl({ queryMap: { tr: [headerRow, dataRow] } });
  const doc = makeEl({ queryMap: { '#DataGrid1': [table] } });
  const res = runExtractor(doc, 'exams', 'auto');
  assert.equal(res.exams.length, 1);
  assert.equal(res.exams[0].courseName, '概率论与数理统计');
  assert.equal(res.exams[0].seatNumber, '14');
}

console.log('PASS: EduPortal JS DOM extractors (新正方 / 旧正方 iframe / 强智 / 考试表)');
