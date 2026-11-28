'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const Outline = require('../content/paper-outline.js');

const item = (str, y, fontName = 'body', height = 10, x = 42) => ({
  str, transform: [height, 0, 0, height, x, y], width: str.length * 5, height, fontName, hasEOL: true,
});
const out = (title, dest, items = []) => ({title, dest, items});

test('the embedded outline keeps its nested labels and opens a named destination', async () => {
  const reference = {num: 43, gen: 0};
  let jumped;
  const pdfDocument = {
    numPages: 4,
    async getOutline() { return [out('Abstract', [0, {name: 'Fit'}]), out('Results', [0, {name: 'Fit'}], [
      out('2.1 Cohorts', 'cohorts', [out('2.1.1 External cohort', 'extern')]),
    ])]; },
    async getPage(page) {
      assert.equal(page, 3);
      return {async getTextContent() { return {items: []}; }};
    },
    async getDestination(name) { assert.equal(name, 'extern'); return [reference, {name: 'XYZ'}, 41, 615, null]; },
    async getPageIndex(ref) { assert.deepEqual(ref, reference); return 2; },
  };
  const controller = Outline.create({
    readPDF: () => ({pdfDocument, viewer: {scrollPageIntoView: value => { jumped = value; }}}),
    isCurrent: () => true,
  });
  const first = controller.load();
  assert.equal(controller.load(), first);
  const result = await first;
  const child = result[1].items[0].items[0];
  assert.equal(child.title, '2.1.1 External cohort');
  assert.equal(await controller.jump(child), true);
  assert.deepEqual(jumped, {pageNumber: 3, destArray: [null, {name: 'XYZ'}, 41, 615, null], ignoreDestinationZoom: true});
});

test('without bookmarks, text heading numbers and font hierarchy stay in source order', async () => {
  const sample = 'The ordinary paragraph describes observations and is intentionally much longer than a heading. '.repeat(14);
  const doc = {numPages: 2, async getOutline() { return null; }, async getPage(page) {
    return {async getTextContent() { return {items: page === 1 ? [
      item('Abstract', 740, 'bold', 14), item(sample, 710),
      item('Introduction', 650, 'bold', 14), item(sample, 620),
      item('2. Results', 555, 'bold', 14), item(sample, 531),
      item('2.1 Discovery cohorts', 458, 'bold', 12), item(sample, 435),
      item('2.1.1 External cohort', 361, 'bold', 11), item(sample, 330),
      item('Figure 1. A figure caption', 251, 'bold', 12),
    ] : [
      item('2.2 Validation cohorts', 750, 'bold', 12), item(sample, 730),
      item('Discussion', 655, 'bold', 14), item(sample, 610),
    ]}; }};
  }};
  const sections = await Outline.build(doc);
  assert.deepEqual(sections.map(n => n.title), ['Abstract', 'Introduction', '2. Results', 'Discussion']);
  const results = sections[2];
  assert.deepEqual(results.items.map(n => n.title), ['2.1 Discovery cohorts', '2.2 Validation cohorts']);
  assert.equal(results.items[0].items[0].title, '2.1.1 External cohort');
  assert.equal(results.items[1].pageIndex, 1);
});

test('tagged H1–H3 resolve to marked text with the original coordinates', async () => {
  const headings = [['H1', 'Results', 721], ['H2', 'Analysis setup', 630], ['H3', 'Validation cohort', 500]];
  const page = {async getStructTree() {
    return {role: 'Document', children: headings.map(([role], index) => ({
      role, children: [{type: 'content', id: 'p0_mcid' + index}],
    }))};
  }, async getTextContent(options) {
    assert.equal(options.includeMarkedContent, true);
    return {items: headings.flatMap(([, title, top], index) => [
      {type: 'beginMarkedContentProps', id: 'p0_mcid' + index}, item(title, top), {type: 'endMarkedContent'},
    ])};
  }};
  const sections = await Outline.build({numPages: 1, async getPage() { return page; }});
  const child = sections[0].items[0].items[0];
  assert.deepEqual([child.title, child.pageIndex, child.left, child.top], ['Validation cohort', 0, 42, 510]);
});

test('a stale destination cannot navigate after switching documents', async () => {
  let resolve, current = true;
  const pdfDocument = {numPages: 1, getDestination: () => new Promise(done => { resolve = done; }),
    async getOutline() { return [out('Abstract', 'abstract')]; }};
  const controller = Outline.create({
    readPDF: () => ({pdfDocument, viewer: {scrollPageIntoView: () => assert.fail('stale destination moved the reader')}}),
    isCurrent: () => current,
  });
  const rows = await controller.load();
  const click = controller.jump(rows[0]);
  current = false;
  resolve([0, {name: 'Fit'}]);
  assert.equal(await click, false);
});

test('a flat section bookmark picks up missing subsections and a precise heading coordinate', async () => {
  const body = 'The paragraph has enough text to distinguish its font and size from headings.';
  const pdfDocument = {
    numPages: 1,
    async getOutline() { return [out('Active Content List', 'wrapper', [out('Results', [0, {name: 'XYZ'}, 0, 780, null])])]; },
    async getPage() { return {async getTextContent() { return {items: [
      item('Abstract | ' + body, 740), item('Results', 650, 'bold', 14), item(body, 623),
      item('2.1 Discovery cohorts', 552, 'bold', 12), item(body, 525),
      item('2.1.1 External cohort', 460, 'bold', 11), item(body, 434),
    ]}; }}; },
  };
  let jump;
  const controller = Outline.create({
    readPDF: () => ({pdfDocument, viewer: {scrollPageIntoView: value => { jump = value; }}}),
    isCurrent: () => true,
  });
  const entries = await controller.load();
  assert.deepEqual(entries.map(entry => entry.title), ['Abstract', 'Results']);
  assert.equal(entries[1].items[0].items[0].title, '2.1.1 External cohort');
  assert.equal(await controller.jump(entries[1]), true);
  assert.deepEqual(jump.destArray, [null, {name: 'XYZ'}, 42, 664, null]);
});
