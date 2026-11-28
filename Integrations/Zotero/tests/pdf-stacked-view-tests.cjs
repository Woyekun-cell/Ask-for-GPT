const assert = require('node:assert/strict');
const { test } = require('node:test');
const { validatePages, mapVertical } = require('../content/pdf-stacked-view.js');

const page = { sourcePage: 6, outputPage: 0, sourceHeight: 780, outputHeight: 900, bands: [
  { sourceTop: 0, sourceBottom: 650, outputTop: 0 },
  { sourceTop: 650, sourceBottom: 780, outputTop: 770 },
] };

test('bilingual page bands preserve the original page mapping and snap a translation gap to its source anchor', () => {
  const [valid] = validatePages([page], [6]);
  assert.equal(mapVertical(valid, 610, false), 610);
  assert.equal(mapVertical(valid, 710, false), 830);
  assert.equal(mapVertical(valid, 830, true), 710);
  assert.equal(mapVertical(valid, 721, true), 650);
});

test('rejects missing pages, reordered physical pages, and overlapping or truncated painting bands', () => {
  assert.throws(() => validatePages([], [6]), { code: 'bilingual_layout' });
  assert.throws(() => validatePages([page], [5]), { code: 'bilingual_layout' });
  const overlap = { ...page, bands: [page.bands[0], { ...page.bands[1], outputTop: 646 }] };
  assert.throws(() => validatePages([overlap], [6]), { code: 'bilingual_layout' });
  const truncated = { ...page, bands: [page.bands[0]] };
  assert.throws(() => validatePages([truncated], [6]), { code: 'bilingual_layout' });
});
