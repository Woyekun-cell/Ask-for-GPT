#!/usr/bin/env python3
"""Check the delivery manifest, source excerpts, and offline reader markup."""

from __future__ import annotations

import argparse
from collections import Counter
from dataclasses import dataclass, field
from decimal import Decimal
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import sys
from urllib.parse import unquote


VOID = set('area base br col embed hr img input link meta param source track wbr'.split())
RESOURCE_ATTRS = {
    'audio': ('src',), 'embed': ('src',), 'iframe': ('src',),
    'image': ('href', 'xlink:href'), 'img': ('src',), 'input': ('src',),
    'object': ('data',), 'script': ('src',), 'source': ('src',),
    'track': ('src',), 'use': ('href', 'xlink:href'), 'video': ('src', 'poster'),
}
RESOURCE_LINKS = set('stylesheet preload modulepreload prefetch preconnect dns-prefetch icon manifest'.split())
TYPOGRAPHY = str.maketrans({'–': '-', '—': '-', '‐': '-', '‑': '-', '−': '-', '∼': '~', '～': '~'})
NUMBER_RE = re.compile(r'(?<![\d.])[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?(?!\d|\.\d)')
ENGLISH_CARDINALS = dict(zip(
    'zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen'.split(),
    range(20),
))
ENGLISH_CARDINAL_RE = re.compile(r'(?<![\w-])(?:' + '|'.join(ENGLISH_CARDINALS) + r')(?![\w-])', re.I)


@dataclass
class Node:
    tag: str
    attrs: dict[str, str]
    parent: Node | None = None
    children: list[Node | str] = field(default_factory=list)

    def nodes(self):
        yield self
        for child in self.children:
            if isinstance(child, Node):
                yield from child.nodes()

    def contains_class(self, name):
        return name in self.attrs.get('class', '').split()

    def text(self):
        return ''.join(c.text() if isinstance(c, Node) else c for c in self.children)

    def editorial_text(self, lang, inherited=''):
        if self.tag in {'script', 'style', 'template', 'button'} or self.attrs.get('data-evidence'):
            return ''
        node_lang = inherited or self.attrs.get('lang', '').lower().split('-')[0]
        if node_lang and node_lang != lang:
            return ''
        return ''.join(c.editorial_text(lang, node_lang) if isinstance(c, Node) else c for c in self.children)

    def is_within(self, ancestor):
        node = self
        while node is not None:
            if node is ancestor:
                return True
            node = node.parent
        return False


class Document(HTMLParser):
    def __init__(self, html):
        super().__init__(convert_charrefs=True)
        self.root = Node('document', {})
        self.stack = [self.root]
        self.feed(html)
        self.close()

    def start(self, tag, attrs, closes=False):
        node = Node(tag, {key: value or '' for key, value in attrs}, self.stack[-1])
        self.stack[-1].children.append(node)
        if not closes and tag not in VOID:
            self.stack.append(node)

    def handle_starttag(self, tag, attrs):
        self.start(tag, attrs)

    def handle_startendtag(self, tag, attrs):
        self.start(tag, attrs, closes=True)

    def handle_endtag(self, tag):
        for index in range(len(self.stack) - 1, 0, -1):
            if self.stack[index].tag == tag:
                del self.stack[index:]
                break

    def handle_data(self, data):
        self.stack[-1].children.append(data)


def canonical(text):
    return re.sub(r'\s+', ' ', text.translate(TYPOGRAPHY)).strip()


def quote_start_positions(haystack, quote):
    # Preserve offsets so a multi-page source item can't validate a wrong page.
    normalized, offsets = [], []
    for index, char in enumerate(haystack):
        if char.isspace():
            if normalized and normalized[-1] != ' ':
                normalized.append(' ')
                offsets.append(index)
        else:
            normalized.append(char.translate(TYPOGRAPHY))
            offsets.append(index)
    pattern = quote.strip()
    text = ''.join(normalized)
    return [offsets[match.start()] for match in re.finditer(re.escape(pattern), text)]


def contains_phrase(text, phrase):
    text, phrase = canonical(text), canonical(phrase)
    before = r'(?<![\d.])' if phrase[:1].isdigit() else ''
    after = r'(?![\d.]\d|\d)' if phrase[-1:].isdigit() else ''
    return re.search(before + re.escape(phrase) + after, text) is not None


def numeric_values(phrase):
    return {Decimal(m.group().replace(',', '')) for m in NUMBER_RE.finditer(canonical(phrase))}


def witness_numeric_values(phrase):
    # Keep the exact witness for source matching. Its small English cardinals
    # can correspond to digits in either displayed language.
    values = numeric_values(phrase)
    values.update(Decimal(ENGLISH_CARDINALS[m.group().lower()]) for m in ENGLISH_CARDINAL_RE.finditer(canonical(phrase)))
    return values


def embedded(url):
    url = url.strip().lower()
    return not url or url.startswith(('#', 'data:'))


def external_asset_errors(nodes):
    for node in nodes:
        attrs = RESOURCE_ATTRS.get(node.tag, ())
        if node.tag == 'link' and RESOURCE_LINKS.intersection(node.attrs.get('rel', '').lower().split()):
            attrs = ('href',)
        for attr in attrs:
            url = node.attrs.get(attr, '')
            if not embedded(url):
                yield f'non-embedded resource on <{node.tag} {attr}>: {url[:140]}'
        if node.attrs.get('srcset'):
            yield f'<{node.tag}> uses srcset; use an embedded src in the single-file reader'
        if node.tag == 'base' and node.attrs.get('href'):
            yield 'external base URL is incompatible with an offline reader'
        css = node.text() if node.tag == 'style' else node.attrs.get('style', '')
        css = re.sub(r'/\*.*?\*/', '', css, flags=re.S)
        for resource in re.finditer(r'''url\(\s*(['"]?)(.*?)\1\s*\)|@import\s+(['"])(.*?)\3''', css, flags=re.I):
            url = resource.group(2) if resource.group(1) is not None else resource.group(4)
            if not embedded(url):
                yield f'non-embedded CSS resource: {url[:140]}'


def get_source(docling, reference):
    if not isinstance(reference, str) or not re.fullmatch(r'#/[^/]+/\d+', reference):
        return None
    _, kind, index = reference.split('/')
    items = docling.get(kind)
    index = int(index)
    if not isinstance(items, list) or index >= len(items):
        return None
    return items[index]


def source_text(item):
    if isinstance(item.get('orig'), str):
        return item['orig']
    cells = item.get('data', {}).get('table_cells', [])
    return ' '.join(str(cell.get('text', '')) for cell in cells)


def source_order(docling):
    order = {}

    def visit(container):
        for child in container.get('children', []):
            ref = child.get('$ref')
            if ref in order:
                continue
            item = get_source(docling, ref)
            if item:
                order[ref] = len(order)
                visit(item)

    visit(docling.get('body', {}))
    return order


def exact_quote_pages(item, starts):
    spans = item.get('prov', [])
    pages = {entry.get('page_no') for entry in spans}
    if len(pages) <= 1:
        return pages
    return {
        entry.get('page_no') for entry in spans
        if isinstance(entry.get('charspan'), list) and len(entry['charspan']) == 2
        and any(entry['charspan'][0] <= start < entry['charspan'][1] for start in starts)
    }


def check_locator(locator, pdf_page, print_page, labels):
    pdf_re = rf'PDF\s*(?:第\s*|p\.\s*){pdf_page}(?!\d)'
    if not re.search(pdf_re, locator, re.I):
        return False
    if print_page is not None:
        print_re = rf'(?:印刷页\s*|Print\s+p\.\s*){re.escape(str(print_page))}(?!\d)'
        if not re.search(print_re, locator, re.I):
            return False
    return all(canonical(label) in locator for label in labels if label)


def validate(html, coverage, docling):
    nodes = list(Document(html).root.nodes())
    ids = Counter(n.attrs['id'] for n in nodes if n.attrs.get('id'))
    targets = {n.attrs['id']: n for n in nodes if n.attrs.get('id')}
    evidence_counts = Counter(n.attrs['data-evidence'] for n in nodes if n.attrs.get('data-evidence'))
    evidence_nodes = {n.attrs['data-evidence']: n for n in nodes if n.attrs.get('data-evidence')}
    errors = [f'duplicate HTML id: {key}' for key, count in ids.items() if count != 1]
    errors += [f'duplicate evidence anchor: {key}' for key, count in evidence_counts.items() if count != 1]
    for node in nodes:
        href = node.attrs.get('href', '')
        if node.tag == 'a' and href.startswith('#') and len(href) > 1 and unquote(href[1:]) not in targets:
            errors.append(f'broken local link: {href}')
    errors.extend(external_asset_errors(nodes))
    order = source_order(docling)
    seen_order = []
    for item in coverage['source_units']:
        name = item['id']
        ref, status = item['docling_ref'], item['status']
        if not get_source(docling, ref) or ref not in order:
            errors.append(f'{name}: source unit is absent from Docling reading order: {ref}')
        else:
            seen_order.append(order[ref])
        if status not in {'covered', 'condensed', 'excluded'}:
            errors.append(f'{name}: unrecognized or unresolved coverage status: {status}')
        if status != 'excluded' and item.get('target') not in targets:
            errors.append(f'{name}: coverage target is absent from reader: {item.get("target")}')
        if status in {'condensed', 'excluded'} and not item.get('reason', '').strip():
            errors.append(f'{name}: {status} coverage requires a reason')
    if seen_order != sorted(set(seen_order)):
        errors.append('source_units must list each surveyed source block once, in Docling reading order')

    for item in coverage['numbers']:
        name = item['id']
        target = targets.get(item['target'])
        src = item['source']
        block = get_source(docling, src['docling_ref'])
        if not block or not contains_phrase(source_text(block), src['text']):
            errors.append(f'{name}: numeric witness was not found in the cited source block')
        if not target:
            errors.append(f'{name}: numeric comparison target is absent from reader')
            continue
        for language in ('zh', 'en'):
            if not contains_phrase(target.editorial_text(language), item[language]):
                errors.append(f'{name}: expected {language} value is absent from reader copy near #{item["target"]}')
        zh, en = (numeric_values(item[language]) for language in ('zh', 'en'))
        original = witness_numeric_values(src['text'])
        if not item.get('conversion', '').strip():
            if zh and en and zh != en:
                errors.append(f'{name}: Chinese and English numeric values differ')
            if not (zh | en).issubset(original):
                errors.append(f'{name}: display numbers differ from the source witness; document any valid conversion')

    for item in coverage['evidence']:
        name, pdf_page = item['id'], item['pdfPage']
        quote = canonical(item['quote'])
        block = get_source(docling, item['doclingRef'])
        starts = quote_start_positions(source_text(block), quote) if quote and block else []
        if not starts:
            errors.append(f'{name}: quote does not match the original Docling text')
        elif pdf_page not in exact_quote_pages(block, starts):
            errors.append(f'{name}: PDF page {pdf_page} does not match the source location of the excerpt')
        anchor = evidence_nodes.get(name)
        target = targets.get(item['anchor'])
        if not anchor or not target or not anchor.is_within(target):
            errors.append(f'{name}: missing or misplaced reader evidence anchor near #{item["anchor"]}')
            continue
        html_quotes = [n for n in anchor.nodes() if n.tag == 'q']
        if len(html_quotes) != 1 or canonical(html_quotes[0].text()) != quote:
            errors.append(f'{name}: rendered evidence excerpt differs from the manifest')
        locator = [n for n in anchor.nodes() if n.contains_class('quote-locator')]
        labels = [item.get(key) for key in ('section', 'figure', 'supplement')]
        if len(locator) != 1 or not check_locator(canonical(locator[0].text()), pdf_page, item.get('printPage'), labels):
            errors.append(f'{name}: rendered evidence locator differs from the manifest')
        if item.get('match') and anchor.parent and not contains_phrase(anchor.parent.editorial_text('zh'), item['match']):
            errors.append(f'{name}: evidence is not adjacent to the declared claim text')
        buttons = [n for n in anchor.nodes() if n.tag == 'button']
        if len(buttons) != 1 or not buttons[0].attrs.get('aria-controls'):
            errors.append(f'{name}: evidence button has no accessible control relationship')
        else:
            popover = targets.get(buttons[0].attrs['aria-controls'])
            if not popover or not popover.is_within(anchor) or not all(n.is_within(popover) for n in html_quotes + locator):
                errors.append(f'{name}: evidence button controls the wrong element')
    for extra in sorted(evidence_nodes.keys() - {item['id'] for item in coverage['evidence']}):
        errors.append(f'{extra}: unchecked evidence anchor missing from manifest')
    return errors


def nonempty_fields(item, fields, group):
    for key in fields:
        if not isinstance(item.get(key), str) or not item[key].strip():
            raise ValueError(f'{group}: missing or empty {key!r} for {item.get("id", "unnamed record")}')


def check_manifest(data):
    if not isinstance(data, dict):
        raise ValueError('coverage manifest must be an object')
    rules = {
        'source_units': ('id', 'docling_ref', 'status'),
        'numbers': ('id', 'target', 'zh', 'en'),
        'evidence': ('id', 'doclingRef', 'anchor', 'quote'),
    }
    for group, fields in rules.items():
        records = data.get(group)
        if not isinstance(records, list) or (group == 'source_units' and not records):
            raise ValueError(f'coverage manifest requires a {group} array')
        seen = set()
        for item in records:
            if not isinstance(item, dict):
                raise ValueError(f'{group} records must be objects')
            nonempty_fields(item, fields, group)
            if item['id'] in seen:
                raise ValueError(f'{group}: duplicate id {item["id"]!r}')
            seen.add(item['id'])
            for key in ('reason', 'conversion', 'match', 'section', 'figure', 'supplement'):
                if key in item and not isinstance(item[key], str):
                    raise ValueError(f'{group}: {key!r} must be text')
            if group == 'numbers':
                source = item.get('source')
                if not isinstance(source, dict):
                    raise ValueError(f'{group}: {item["id"]!r} requires a source object')
                nonempty_fields(source, ('docling_ref', 'text'), group)
            if group == 'evidence' and (type(item.get('pdfPage')) is not int or item['pdfPage'] < 1):
                raise ValueError(f'{group}: {item["id"]!r} requires a positive integer pdfPage')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--html', type=Path, required=True)
    parser.add_argument('--coverage', type=Path, required=True)
    parser.add_argument('--docling', type=Path, required=True)
    args = parser.parse_args()
    try:
        coverage = json.loads(args.coverage.read_text(encoding='utf-8'))
        check_manifest(coverage)
        docling = json.loads(args.docling.read_text(encoding='utf-8'))
        if not isinstance(docling, dict) or not isinstance(docling.get('body'), dict):
            raise ValueError('expected a DoclingDocument JSON export with body reading order')
        failures = validate(args.html.read_text(encoding='utf-8'), coverage, docling)
    except (ValueError, OSError) as error:
        print(f'ERROR: {error}', file=sys.stderr)
        return 2
    for failure in failures:
        print(f'FAIL: {failure}', file=sys.stderr)
    if failures:
        return 1
    print(f'PASS: {len(coverage["source_units"])} source units, {len(coverage["numbers"])} quantitative checks, '
          f'{len(coverage["evidence"])} source excerpts, reader links and embedded assets.')
    print('Editorial completeness, scientific equivalence, and browser behavior require independent review.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
