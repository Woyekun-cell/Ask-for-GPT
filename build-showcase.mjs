// Build the offline landing page from its layout, styles and interactive scenes.
import { readFile, writeFile } from 'node:fs/promises';
const dir = new URL('./', import.meta.url);
const read = path => readFile(new URL(path, dir), 'utf8');
const [layout, css, reader, book] = await Promise.all(['source/layout.html.tmpl','source/showcase.css','source/reader.js','source/book.js'].map(read));
const escape = text => text.replaceAll('&','&amp;').replaceAll('"','&quot;').replaceAll('<','&lt;').replaceAll('>','&gt;');
const markup = layout.replace(/\[\[([^|\]\n]+)\|([^\]\n]+)\]\]/g, (_, en, zh) =>
  '<span data-zh="' + escape(zh) + '">' + escape(en) + '</span>');
const output = markup.replace('<!--STYLE-->', () => '<style>\n'+css+'\n</style>')
  .replace('<!--SCRIPT-->', () => '<script>\n'+reader+'\n'+book+'\n</script>');
await writeFile(new URL('index.html', dir), output);
console.log('Built index.html');

