(function (root) {
  'use strict';

  const major = /^(?:abstract|summary|introduction|background|(?:materials? and |star.?)?methods|methodology|results(?: and discussion)?|discussion|conclusions?|limitations(?: of the study)?|acknowledg(?:e)?ments?|references|bibliography|supplement(?:ary|al) (?:materials?|information)|摘要|引言|前言|背景|材料与方法|方法|结果|讨论|结论|致谢|参考文献)$/iu;
  const caption = /^(?:(?:extended data |supplementary )?(?:fig(?:ure)?\.?|table|scheme|chart|box)\s+[sA-Z]?\d|(?:补充)?[图表]\s*[sA-Z]?\d)/iu;
  const numbered = /^(\d{1,3}(?:\.\d{1,3}){0,5})[.)、]?\s+(\p{L}.*)$/u;
  const abstract = /^(Abstract|Summary|摘要)(?:\s*$|\s*[|:：]\s*)/iu;
  const destinations = new Set(['XYZ', 'Fit', 'FitB', 'FitH', 'FitBH', 'FitV', 'FitBV', 'FitR']);
  const limit = 1200;
  const clean = value => typeof value === 'string' ? value.replace(/[\u0000-\u001f\s]+/gu, ' ').trim().slice(0, 260) : '';
  const key = value => clean(value).normalize('NFKC').toLowerCase().replace(/^[\d.)\s]+/u, '').replace(/[:：]\s*$/u, '');
  const identity = value => value;
  const attempt = work => Promise.resolve().then(work).catch(() => null);
  const usableDest = dest => typeof dest === 'string' && dest.length > 0 && dest.length <= 1024
    || Array.isArray(dest) && dest.length >= 2 && dest.length <= 6 && destinations.has(dest[1]?.name);

  function embedded(nodes, budget, depth = 0) {
    if (!Array.isArray(nodes) || depth >= 12) return [];
    const result = [];
    for (const entry of nodes) {
      if (budget.remaining-- <= 0) break;
      const title = clean(entry?.title);
      const items = embedded(entry?.items, budget, depth + 1);
      const dest = usableDest(entry?.dest) ? entry.dest : null;
      if (title && (dest !== null || items.length)) result.push({title, dest, items});
      else result.push(...items);
    }
    return result;
  }

  function textLines(items) {
    const lines = [], marked = new Map(), stack = [];
    let line;
    for (const item of items || []) {
      if (item?.type === 'endMarkedContent') { stack.pop(); continue; }
      if (item?.type === 'beginMarkedContent' || item?.type === 'beginMarkedContentProps') {
        stack.push(item.id);
        continue;
      }
      const [left, baseline] = item?.transform?.slice(4, 6) || [];
      const size = Math.abs(item?.height) || Math.hypot(item?.transform?.[2], item?.transform?.[3]);
      if (!Number.isFinite(left) || !Number.isFinite(baseline) || !Number.isFinite(size)) continue;
      const str = item.str || '';
      const width = Math.abs(item.width) || 0;
      if (line && (Math.abs(line.baseline - baseline) > Math.max(2, line.size * .34)
          || left < line.left - 3 || left > line.right + Math.max(16, line.size * 2))) line = null;
      if (!line) {
        if (!str.trim()) continue;
        line = {title: '', left, baseline, size, top: baseline + size, right: left,
          font: item.fontName, ids: new Set()};
        lines.push(line);
      }
      const gap = left - line.right;
      const space = line.title && gap > size * .2 && !/\s$/u.test(line.title) && !/^\s/u.test(str) ? ' ' : '';
      line.title += space + str;
      line.right = Math.max(line.right, left + width);
      for (const id of stack) if (id && !line.ids.has(id)) {
        line.ids.add(id);
        if (!marked.has(id)) marked.set(id, []);
        marked.get(id).push(line);
      }
      if (item.hasEOL) line = null;
    }
    return {lines: lines.map(row => ({...row, title: clean(row.title)})).filter(row => row.title), marked};
  }

  function tagged(tree, marked, pageIndex) {
    const rows = [];
    function visit(node, depth) {
      if (depth > 32 || rows.length >= limit) return;
      const match = /^H([1-6])?$/u.exec(node?.role || '');
      if (match) {
        const text = new Set();
        function collect(value, remaining) {
          if (remaining < 1) return;
          for (const row of marked.get(value?.id) || []) text.add(row);
          for (const child of value?.children || []) collect(child, remaining - 1);
        }
        collect(node, 24);
        const first = text.values().next().value;
        const title = clean(Array.from(text, line => line.title).join(' '));
        if (first && title) rows.push({title, level: Number(match[1] || 1), pageIndex, left: first.left, top: first.top});
      } else {
        for (const child of node?.children || []) visit(child, depth + 1);
      }
    }
    visit(tree, 0);
    return rows;
  }

  function inferred(lines, pageIndex, view) {
    const frequencies = new Map();
    for (const row of lines) {
      const id = Math.round(row.size * 2) / 2;
      if (!frequencies.has(id)) frequencies.set(id, {weight: 0, fonts: new Map()});
      const {fonts} = frequencies.get(id), weight = Math.min(row.title.length, 100);
      frequencies.get(id).weight += weight;
      fonts.set(row.font, (fonts.get(row.font) || 0) + weight);
    }
    const body = [...frequencies].sort((a, b) => b[1].weight - a[1].weight)[0];
    const bodySize = body?.[0] || 10;
    const dominant = [...(body?.[1].fonts || [])].sort((a, b) => b[1] - a[1])[0]?.[0];
    const rows = [];
    for (let index = 0; index < lines.length; index++) {
      const row = lines[index];
      const normalized = row.title.normalize('NFKC');
      const abstractTitle = pageIndex < 3 && abstract.exec(normalized)?.[1];
      const explicit = numbered.exec(normalized);
      const section = abstractTitle || major.test(key(normalized));
      if (caption.test(normalized) || normalized.length > 180 || !/\p{L}/u.test(normalized)
          || /^(?:https?:|doi:|www\.|arxiv:)/iu.test(normalized)) continue;
      if (Array.isArray(view) && view.length === 4 &&
          (row.baseline < view[1] + 19 || row.top > view[3] - 14) && !section) continue;
      const previous = lines[index - 1], next = lines[index + 1];
      const separated = previous && previous.baseline - row.baseline > bodySize * 1.35;
      const followed = next && next.left >= row.left - 25 && row.baseline > next.baseline
        && row.baseline - next.baseline < bodySize * 4 && next.title.length >= 22;
      const emphasized = row.size >= bodySize * .97 &&
        (row.font !== dominant || row.size > bodySize * 1.12);
      const bibliography = explicit && (/^[\p{L}\p{M}-]+,\s+[A-Z]\./u.test(explicit[2])
        || /\b(?:18|19|20)\d{2}\b.{0,7}$/u.test(explicit[2]));
      if (!section && (bibliography || !emphasized && !(explicit && separated)
          || !explicit && (!separated || !followed || /[.!?,;。！？]$/u.test(normalized)))) continue;
      rows.push({title: abstractTitle || row.title, pageIndex, left: row.left, top: row.top, size: row.size,
        level: explicit ? explicit[1].split('.').length : section ? 1 : null});
    }
    return rows;
  }

  function hierarchy(rows) {
    const roots = [], ancestors = [];
    let afterReferences = false, rootSize = 0;
    const styles = [...new Set(rows.filter(row => !row.level).map(row => Math.round(row.size * 2) / 2))].sort((a, b) => b - a);
    for (const row of rows.slice(0, limit)) {
      if (afterReferences && !row.level) continue;
      if (['references', 'bibliography', '参考文献'].includes(key(row.title))) afterReferences = true;
      const level = row.level || (!rootSize || row.size >= rootSize * 1.05 ? 1
        : Math.min(5, 2 + styles.indexOf(Math.round(row.size * 2) / 2)));
      if (level === 1) rootSize = row.size || rootSize;
      while (ancestors.length && ancestors.at(-1).level >= level) ancestors.pop();
      const entry = {title: row.title, pageIndex: row.pageIndex, left: row.left, top: row.top, items: []};
      (ancestors.at(-1)?.entry.items || roots).push(entry);
      ancestors.push({level, entry});
    }
    return roots;
  }

  async function build(pdf, isAlive = () => true, {unwrap = identity, options = identity} = {}) {
    if (!Number.isSafeInteger(pdf?.numPages) || pdf.numPages < 1 || pdf.numPages > 2000) return [];
    const bookmarks = embedded(unwrap(await attempt(() => pdf.getOutline?.())), {remaining: limit});
    if (typeof pdf.getPage !== 'function') return bookmarks;
    const sections = bookmarks.length === 1 && bookmarks[0].items.length && !major.test(key(bookmarks[0].title))
      ? bookmarks[0].items : bookmarks;
    const enrichable = sections.filter(entry => !entry.items.length &&
      /^(?:introduction|background|(?:materials? and |star.?)?methods|methodology|results(?: and discussion)?|discussion|引言|背景|材料与方法|方法|结果|讨论)$/iu.test(key(entry.title)));
    if (bookmarks.length && !sections.some(entry => abstract.test(entry.title))) {
      for (let pageIndex = 0; pageIndex < Math.min(3, pdf.numPages) && isAlive(); pageIndex++) {
        const lines = await readLines(pdf, pageIndex, unwrap);
        const row = lines.find(line => abstract.test(line.title));
        if (!row) continue;
        sections.unshift({title: abstract.exec(row.title)[1], pageIndex, left: row.left, top: row.top, items: []});
        break;
      }
    }
    const authored = bookmarks.length === 1 && /^active content list$/iu.test(bookmarks[0].title) ? sections : bookmarks;
    if (bookmarks.length && !enrichable.length) return authored;
    const pages = [];
    let cursor = 0;
    await Promise.all(Array.from({length: Math.min(3, pdf.numPages)}, async () => {
      while (cursor < pdf.numPages && isAlive()) {
        const pageIndex = cursor++;
        pages[pageIndex] = await attempt(async () => {
          const page = unwrap(await pdf.getPage(pageIndex + 1));
          const [content, structure] = await Promise.all([
            attempt(() => page.getTextContent(options({includeMarkedContent: true}))),
            attempt(() => page.getStructTree?.()),
          ]);
          const fallback = content || await page.getTextContent();
          const {lines, marked} = textLines(unwrap(fallback)?.items);
          const tags = tagged(unwrap(structure), marked, pageIndex);
          return tags.length ? tags : inferred(lines, pageIndex, page.view);
        });
      }
    }));
    const extracted = hierarchy(pages.filter(Boolean).flat());
    if (!bookmarks.length) return extracted;
    // Add high-confidence children where the author supplied only a section
    // bookmark. Keep authored destinations and existing nesting.
    const collect = nodes => nodes.flatMap(entry => [entry, ...collect(entry.items)]);
    const extractedNodes = collect(extracted);
    const found = new Set(collect(bookmarks).map(entry => key(entry.title)));
    for (const entry of enrichable) {
      const candidates = extractedNodes.filter(row => key(row.title) === key(entry.title));
      if (candidates.length !== 1) continue;
      entry.items = candidates[0].items.filter(row => !found.has(key(row.title)));
    }
    return authored;
  }

  async function readLines(pdf, pageIndex, unwrap) {
    const content = await attempt(async () => unwrap(await pdf.getPage(pageIndex + 1)).getTextContent());
    return textLines(unwrap(content)?.items).lines;
  }

  function locateHeading(lines, title) {
    const normalize = value => key(value.replace(/[\u00ad\u200b]/gu, '')).replace(/[^\p{L}\p{N}]+/gu, '');
    const desired = normalize(title);
    if (desired.length < 4) return null;
    const matches = [];
    for (let index = 0; index < lines.length; index++) {
      const first = lines[index];
      let text = '';
      for (let offset = 0; offset < 3 && index + offset < lines.length; offset++) {
        const line = lines[index + offset];
        if (offset && (Math.abs(line.left - first.left) > 32 || Math.abs(line.baseline - first.baseline) > first.size * 4)) break;
        text += normalize(line.title);
        if (text === desired || text.startsWith(desired) && line.title.length <= title.length + 55) {
          matches.push(first);
          break;
        }
        if (!desired.startsWith(text)) break;
      }
    }
    return matches.length === 1 ? matches[0] : null;
  }

  function create({readPDF, isCurrent, isAlive = isCurrent, reveal, clone, unwrap = identity} = {}) {
    const indexes = new WeakMap(), owners = new WeakMap();
    let navigation = 0;
    function load() {
      const context = readPDF?.(), pdf = context?.pdfDocument;
      if (!pdf || !isAlive?.()) return Promise.resolve([]);
      if (!indexes.has(pdf)) indexes.set(pdf, build(pdf, () => isAlive() && readPDF()?.pdfDocument === pdf,
        {unwrap, options: value => clone ? clone(value, context.win) : value}).then(rows => {
        const bind = nodes => nodes.forEach(node => { owners.set(node, pdf); bind(node.items); });
        bind(rows);
        return rows;
      }));
      return indexes.get(pdf);
    }
    async function jump(entry) {
      const epoch = ++navigation;
      const pdf = owners.get(entry);
      const current = () => epoch === navigation && isCurrent?.() && readPDF()?.pdfDocument === pdf;
      if (!pdf || !current()) return false;
      let pageIndex = entry.pageIndex;
      let destArray = [null, {name: 'XYZ'}, entry.left ?? null, entry.top ?? null, null];
      if (entry.dest != null) {
        const dest = typeof entry.dest === 'string' ? unwrap(await pdf.getDestination?.(entry.dest)) : entry.dest;
        if (!Array.isArray(dest) || !usableDest(dest) || !current()) return false;
        pageIndex = Number.isInteger(dest[0]) ? dest[0] : await pdf.getPageIndex?.(dest[0]);
        destArray = [null, {name: dest[1].name}, ...dest.slice(2).map(value => Number.isFinite(value) ? value : null)];
      }
      if (!current() || !Number.isInteger(pageIndex) || pageIndex < 0 || pageIndex >= pdf.numPages) return false;
      if (entry.dest != null && typeof pdf.getPage === 'function') {
        const heading = locateHeading(await readLines(pdf, pageIndex, unwrap), entry.title);
        if (heading) destArray = [null, {name: 'XYZ'}, heading.left, heading.top, null];
      }
      if (!current()) return false;
      await reveal?.();
      if (!current()) return false;
      const {viewer, win} = readPDF();
      if (typeof viewer.scrollPageIntoView !== 'function') return false;
      const request = {pageNumber: pageIndex + 1, destArray, ignoreDestinationZoom: true};
      viewer.scrollPageIntoView(clone ? clone(request, win) : request);
      return true;
    }
    return {load, jump};
  }

  const api = {build, create};
  root.AskGPTPaperOutline = api;
  if (typeof module !== 'undefined') module.exports = api;
})(this);
