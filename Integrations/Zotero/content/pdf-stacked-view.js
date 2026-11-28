(function (root) {
  'use strict';
  const PDF = root.AskGPTPDFLayout || (typeof require === 'function' ? require('./pdf-layout.js') : null);
  const close = (a, b) => Math.abs(a - b) < .12;

  function validatePages(value, sourcePages) {
    const invalid = () => { throw new PDF.PDFError('bilingual_layout'); };
    if (!Array.isArray(value) || value.length !== sourcePages.length) invalid();
    return value.map((page, index) => {
      if (page?.sourcePage !== sourcePages[index] || page.outputPage !== index
        || ![page.sourceHeight, page.outputHeight].every(n => Number.isFinite(n) && n > 0 && n <= 14400)
        || !Array.isArray(page.bands) || !page.bands.length || page.bands.length > 3000) invalid();
      let sourceEnd = 0, outputEnd = 0;
      const bands = page.bands.map(({ sourceTop, sourceBottom, outputTop }) => {
        if (![sourceTop, sourceBottom, outputTop].every(Number.isFinite) || !close(sourceTop, sourceEnd)
          || sourceBottom <= sourceTop || outputTop < outputEnd - .12) invalid();
        sourceEnd = sourceBottom;
        outputEnd = outputTop + sourceBottom - sourceTop;
        return { sourceTop, sourceBottom, outputTop };
      });
      if (!close(sourceEnd, page.sourceHeight) || outputEnd > page.outputHeight + .12) invalid();
      return { sourcePage: page.sourcePage, outputPage: index, sourceHeight: page.sourceHeight, outputHeight: page.outputHeight, bands };
    });
  }

  function mapVertical(page, top, toSource) {
    if (toSource) {
      for (const band of page.bands) {
        if (top < band.outputTop) return band.sourceTop;
        if (top < band.outputTop + band.sourceBottom - band.sourceTop) return band.sourceTop + top - band.outputTop;
      }
      return page.sourceHeight;
    }
    const end = page.bands.at(-1);
    const band = page.bands.find(row => top < row.sourceBottom) || end;
    return band.outputTop + Math.max(band.sourceTop, Math.min(band.sourceBottom, top)) - band.sourceTop;
  }

  function create({ Zotero, Services, Components, ChromeUtils, IOUtils, rootURI,
    setTimer = setTimeout, clearTimer = clearTimeout } = {}) {
    if (!Services?.dirsvc || !Components?.interfaces || !ChromeUtils?.importESModule || !IOUtils?.write
      || !Zotero?.File?.getResourceAsync || !rootURI || Services.appinfo?.OS !== 'Darwin') return null;
    const { nsIFile } = Components.interfaces;
    const runtime = Services.dirsvc.get('Home', nsIFile).clone();
    for (const part of ['Library', 'Application Support', 'AskGPTReader', 'PDFLayout', 'runtime', 'bin', 'python3']) runtime.append(part);
    let program;
    return async function build(source, target, alignment, sourcePages, order, setCancel) {
      if (!runtime.exists() || !runtime.isExecutable()) throw new PDF.PDFError('runtime_missing');
      let scratch, process, timeout, canceled = false, expired = false;
      const stop = () => { canceled = true; void process?.kill().catch(() => {}); };
      setCancel?.(stop);
      try {
        if (!program) {
          const parts = await Promise.all(['pdf-glyph-unicode.py', 'pdf-back-matter.py', 'inline-bilingual-pdf.py']
            .map(file => Zotero.File.getResourceAsync(rootURI + 'content/' + file)));
          program = parts.join('\n');
        }
        if (typeof program !== 'string' || !program.length || program.length > 100000 || !['source-first', 'target-first'].includes(order))
          throw new PDF.PDFError('bilingual_layout');
        if (canceled) throw new PDF.PDFError('stopped');
        scratch = Services.dirsvc.get('TmpD', nsIFile).clone();
        scratch.append('askgpt-bilingual');
        scratch.createUnique(nsIFile.DIRECTORY_TYPE, 0o700);
        const filename = name => { const file = scratch.clone(); file.append(name); return file.path; };
        const sourceFile = filename('source.pdf'), targetFile = filename('translated.pdf'), mapping = filename('alignment.json');
        const output = filename('bilingual.pdf'), metadata = filename('layout.json');
        const plain = buffer => ArrayBuffer.isView(buffer)
          ? new Uint8Array(buffer.buffer, buffer.byteOffset, buffer.byteLength) : new Uint8Array(buffer);
        const sourceBytes = plain(source), targetBytes = plain(target);
        const hex = async bytes => {
          const subtle = (Zotero.getMainWindow?.()?.crypto || Services.appShell?.hiddenDOMWindow?.crypto)?.subtle;
          if (!subtle) throw new PDF.PDFError('bilingual_layout');
          return Array.from(new Uint8Array(await subtle.digest('SHA-256', bytes)), byte => byte.toString(16).padStart(2, '0')).join('');
        };
        const bound = { ...alignment, sourceSHA256: alignment.sourceSHA256 || await hex(sourceBytes),
          targetSHA256: alignment.targetSHA256 || await hex(targetBytes) };
        await Promise.all([
          IOUtils.write(sourceFile, sourceBytes, { permissions: 0o600 }),
          IOUtils.write(targetFile, targetBytes, { permissions: 0o600 }),
          IOUtils.writeJSON(mapping, bound, { permissions: 0o600 }),
        ]);
        if (canceled) throw new PDF.PDFError('stopped');
        const { Subprocess } = ChromeUtils.importESModule('resource://gre/modules/Subprocess.sys.mjs');
        process = await Subprocess.call({ command: runtime.path, workdir: scratch.path, stderr: 'ignore',
          environment: { PATH: '/usr/bin:/bin', LANG: 'en_US.UTF-8' },
          arguments: ['-I', '-c', program, sourceFile, targetFile, mapping, output, '--order', order, '--metadata', metadata] });
        if (canceled) { await process.kill().catch(() => {}); throw new PDF.PDFError('stopped'); }
        timeout = setTimer(() => { expired = true; stop(); }, 90000);
        const result = await process.wait();
        if (expired) throw new PDF.PDFError('bilingual_layout');
        if (canceled) throw new PDF.PDFError('stopped');
        if (result.exitCode !== 0) throw new PDF.PDFError('bilingual_layout');
        const [meta, bytes] = await Promise.all([
          IOUtils.readJSON(metadata, { maxBytes: 4000000 }), IOUtils.read(output, { maxBytes: PDF.MAX_OUTPUT_BYTES + 1 }),
        ]);
        if (canceled) throw new PDF.PDFError('stopped');
        if (meta.schema !== 1 || meta.order !== order || meta.sourceSHA256 !== bound.sourceSHA256
          || meta.targetSHA256 !== bound.targetSHA256 || !Number.isInteger(meta.translations) || meta.translations < 0)
          throw new PDF.PDFError('bilingual_layout');
        return { bytes: PDF.validPDF(bytes, PDF.MAX_OUTPUT_BYTES), pages: validatePages(meta.pages, sourcePages),
          pairedPages: meta.pages.filter(page => page.paired === true).length };
      } catch (error) {
        throw error?.code === 'stopped' || error?.code === 'bilingual_layout' ? error : new PDF.PDFError('bilingual_layout');
      } finally {
        if (timeout !== undefined) clearTimer(timeout);
        if (scratch) try { await IOUtils.remove(scratch.path, { recursive: true }); } catch (_) {}
      }
    };
  }

  const api = { create, validatePages, mapVertical };
  root.AskGPTPDFStackedView = api;
  if (typeof module !== 'undefined') module.exports = api;
})(this);
