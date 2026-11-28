import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const input = process.argv[2];
if (!input || process.argv.length !== 3) {
  console.error('Usage: node verify_browser.mjs final.html');
  process.exit(2);
}
const require = createRequire(resolve('package.json'));
let chromium;
try {
  ({ chromium } = require(process.env.PLAYWRIGHT_MODULE || 'playwright'));
} catch (error) {
  console.error(`Playwright unavailable: ${error.message}`);
  process.exit(2);
}
const launchOptions = process.env.CHROME_PATH
  ? { executablePath: process.env.CHROME_PATH, headless: true }
  : { channel: 'chrome', headless: true };
const browser = await chromium.launch(launchOptions);
const fileUrl = pathToFileURL(resolve(input)).href;

async function checkReadingLayout(page, language) {
  const headings = await page.locator('main > :is(.chapter, #background, #conclusion, #limitations)').evaluateAll((sections) =>
    sections.flatMap((section) => {
      const heading = section.querySelector(':scope > h2');
      if (!heading || !heading.getClientRects().length) return [];
      const after = heading.nextElementSibling;
      const rect = heading.getBoundingClientRect();
      const prose = after?.matches('p, ul, ol') ? after.getBoundingClientRect() : null;
      return [{
        section: section.id,
        top: rect.top - section.getBoundingClientRect().top,
        below: prose ? prose.top - rect.bottom : null,
      }];
    }));
  for (const { section, top, below } of headings) {
    assert.ok(top >= 12, `#${section} has breathing room above the heading in ${language}`);
    if (below !== null) assert.ok(below >= 6, `#${section} separates its heading from the text in ${language}`);
  }

  const tables = await page.locator('main :is(.table-scroll, .supplement-table-scroll)').evaluateAll((regions) =>
    regions.flatMap((region) => {
      const table = region.querySelector('table');
      if (!table) return [];
      const details = region.closest('details');
      const wasOpen = details?.open;
      if (details) details.open = true;
      const measured = region.getClientRects().length;
      const width = region.getBoundingClientRect().width;
      const limit = region.parentElement.getBoundingClientRect().width;
      const atomic = [...table.querySelectorAll(':is(th, td):not(.table-prose)')];
      const unwrapped = atomic.every((cell) => getComputedStyle(cell).whiteSpace === 'nowrap');
      const rules = getComputedStyle(table);
      const headerRule = table.tHead && getComputedStyle(table.tHead).borderBlockEndWidth;
      const scrollable = region.scrollWidth > region.clientWidth + 1;
      region.scrollLeft = region.scrollWidth;
      const canReachEnd = !scrollable || region.scrollLeft + region.clientWidth >= region.scrollWidth - 1;
      region.scrollLeft = 0;
      if (details) details.open = wasOpen;
      return measured ? [{ width, limit, unwrapped, rules: [rules.borderBlockStartWidth, rules.borderBlockEndWidth],
        headerRule, canReachEnd }] : [];
    }));
  for (const table of tables) {
    assert.ok(table.width <= table.limit + 1 && table.canReachEnd, `Tables scroll within the reading column in ${language}`);
    assert.ok(table.unwrapped, `Numeric and short table cells stay intact in ${language}`);
    assert.deepEqual(table.rules, ['1px', '1px'], `Tables have top and bottom rules in ${language}`);
    if (table.headerRule) assert.equal(table.headerRule, '1px', `Headers have a separate rule in ${language}`);
  }
}

async function checkWidth(width) {
  const phone = width < 500;
  const context = await browser.newContext({
    viewport: { width, height: 850 }, offline: true, reducedMotion: 'reduce', isMobile: phone, hasTouch: phone,
  });
  try {
    const page = await context.newPage();
    const errors = [];
    const remoteRequests = [];
    page.on('pageerror', (error) => errors.push(error.message));
    page.on('console', (message) => {
      if (message.type() === 'error') errors.push(message.text());
    });
    page.on('request', (request) => {
      if (/^https?:/i.test(request.url())) remoteRequests.push(request.url());
    });
    await page.goto(fileUrl);
    assert.ok(await page.locator('main h1').first().isVisible(), 'The article title is visible');
    const noscroll = () => page.evaluate(() => document.documentElement.scrollWidth <= innerWidth);
    assert.ok(await noscroll(), 'The article fits the viewport');

    const caption = page.locator('main .original-figure-caption:has(.language-pair > p[lang])').first();
    const captionHasLanguages = await caption.count() > 0;
    const evidence = page.locator('.evidence-anchor').first();
    const evidenceHasLanguages = await evidence.locator('.evidence-copy').count() > 0;
    if (captionHasLanguages) await caption.locator('summary').click();

    const language = (id) => page.locator(`[data-lang-choice="${id}"]`);
    for (const id of ['en', 'both', 'zh']) {
      await language(id).click();
      assert.equal(await page.locator('html').getAttribute('data-language'), id);
      assert.equal(await language(id).getAttribute('aria-pressed'), 'true');
      assert.equal(await page.locator('main h1 [lang|="zh"]').first().isVisible(), id !== 'en');
      assert.equal(await page.locator('main h1 [lang="en"]').first().isVisible(), id !== 'zh');
      if (captionHasLanguages) {
        assert.equal(await caption.locator('p[lang|="zh"]').isVisible(), id !== 'en', 'Chinese figure legend follows the reader language');
        assert.equal(await caption.locator('p[lang="en"]').isVisible(), id !== 'zh', 'Author figure legend follows the reader language');
      }
      if (evidenceHasLanguages) {
        for (const [lang, visible] of [['zh', id !== 'en'], ['en', id !== 'zh']]) {
          const block = evidence.locator(`.evidence-copy > [lang|="${lang}"]`);
          assert.ok((await block.textContent()).trim(), 'Evidence has text in both languages');
          assert.equal(await block.evaluate((item) => getComputedStyle(item).display !== 'none'), visible,
            'Evidence text follows the reader language');
        }
        assert.doesNotMatch(await evidence.locator('.evidence-trigger').innerText(), /原句|original quote/i,
          'The evidence button uses a mark without a repeated label');
      }
      assert.ok(await noscroll(), `The article fits in the ${id} language mode`);
      await checkReadingLayout(page, id);
    }

    if (captionHasLanguages) await caption.locator('summary').click();

    const links = page.locator('.reader-nav nav a[href^="#"]');
    assert.ok(await links.count() > 0, 'The article has a linked table of contents');
    const jump = links.last();
    if (!(await jump.isVisible())) await page.locator('.menu-toggle').click();
    const destination = await jump.getAttribute('href');
    await jump.click();
    assert.equal(new URL(page.url()).hash, destination);
    assert.equal(await page.locator(destination).count(), 1, 'The table of contents points to an existing section');

    if (await evidence.count()) {
      const trigger = evidence.locator('.evidence-trigger');
      const quote = evidence.locator('.evidence-quote');
      if (phone) await trigger.tap();
      else await trigger.hover();
      await quote.waitFor({ state: 'visible', timeout: 5000 });
      const displayed = quote.locator(evidenceHasLanguages ? '.evidence-copy > [lang|=zh]' : 'q');
      assert.ok(await displayed.isVisible(), 'Evidence appears in the selected language');
      assert.ok((await displayed.innerText()).trim(), 'Evidence text is visible');
      const position = await quote.boundingBox();
      assert.ok(position.x >= 0 && position.x + position.width <= width, 'The quotation fits the viewport');
      await page.keyboard.press('Escape');
      await quote.waitFor({ state: 'hidden', timeout: 5000 });
      if (!phone) {
        await page.mouse.move(0, 0);
        await page.keyboard.press('Tab');
        await trigger.focus();
        await quote.waitFor({ state: 'visible', timeout: 5000 });
        await page.keyboard.press('Escape');
        await quote.waitFor({ state: 'hidden', timeout: 5000 });
      }
    }

    const figures = page.locator('main img');
    await figures.evaluateAll(async (images) => {
      for (const image of images) image.loading = 'eager';
      await Promise.all(images.map((image) => image.decode()));
    });
    const preview = page.locator('main .zoom-trigger img').first();
    if (await preview.count()) {
      await preview.click();
      const dialog = page.locator('dialog:modal');
      await dialog.waitFor({ state: 'visible', timeout: 5000 });
      assert.equal(await dialog.locator('figcaption, .panel-notes, .evidence-quote').count(), 0,
        'The image viewer contains no reading notes or captions');
      assert.ok((await dialog.locator('#viewer-title').innerText()).trim().length <= 64,
        'The image viewer title is brief');
      const fullImage = dialog.locator('img');
      await fullImage.evaluate((image) => image.decode());
      const initial = (await fullImage.boundingBox()).width;
      await dialog.locator('[data-zoom="in"]').click();
      assert.ok((await fullImage.boundingBox()).width > initial, 'Zoom enlarges the original image');
      await page.keyboard.press('Escape');
      await dialog.waitFor({ state: 'hidden', timeout: 5000 });
      assert.equal(await preview.evaluate((image) => document.activeElement === image.closest('button')), true);
    }

    const responsiveFigures = await page.locator('main .paper-figure').evaluateAll((items) =>
      items.filter((item) => getComputedStyle(item).display === 'flex').map((item) => {
        const visual = item.querySelector(':scope > .figure-visual');
        const notes = item.querySelector(':scope > .panel-notes');
        if (!visual || !notes) return null;
        const art = visual.getBoundingClientRect();
        const copy = notes.getBoundingClientRect();
        return { sideBySide: copy.left >= art.right - 1, below: copy.top >= art.bottom - 1,
          measured: Math.round(item.getBoundingClientRect().width) };
      }).filter(Boolean));
    for (const placement of responsiveFigures) {
      if (width <= 720) assert.ok(placement.below, 'Figure explanation stacks beneath the image on narrow screens');
      if (placement.measured >= 800) assert.ok(placement.sideBySide, 'Figure explanation sits beside the image when the reading column is wide');
    }
    const panels = await page.locator('main .panel-note').evaluateAll((notes) => notes.every((note) => note.open));
    assert.ok(panels, 'Panel explanations start expanded');
    assert.deepEqual(errors, [], 'The final HTML has no browser errors');
    assert.deepEqual(remoteRequests, [], 'The final HTML has no remote requests');
    console.log(`PASS ${width}px offline: language, navigation, ${await figures.count()} images, table geometry, available excerpts and figure zoom`);
  } finally {
    await context.close();
  }
}

try {
  for (const width of [1440, 390, 320]) await checkWidth(width);
} finally {
  await browser.close();
}
