"""Find sections to preserve using the original PDF, before selecting pages."""

import re

import pymupdf


_REFERENCES = re.compile(r"(?:references(?: and notes)?|bibliography|literature cited|works cited|参考文献|引用文献)", re.I)
_ADMIN = re.compile(
    r"acknowledg(?:e)?ments?|author(?:s['’]?)? contributions?(?: statement)?|credit authorship contribution statement|"
    r"(?:declaration of |disclosure of |statement of )?(?:competing |conflicts? of )?interests?"
    r"(?: statement| disclosures?)?|declarations?(?: and statements)?|conflicts? of interest(?: statement)?|"
    r"(?:funding|financial disclosure)(?: statement| information)?|peer[- ]review(?: information| history| reports?)?|"
    r"data(?: and code)? availability(?: statement)?|code availability(?: statement)?|"
    r"ethics(?: statement| approval(?: and consent to participate)?)?|consent for publication|"
    r"(?:supplemental|supplementary) (?:information|materials?)|additional information|"
    r"inclusion and diversity|publisher['’]s note|rights and permissions|"
    r"致谢|作者贡献|利益冲突(?:声明)?|同行评审(?:信息|报告)?|基金资助|数据(?:与代码)?可用性|出版商声明",
    re.I,
)
_BODY_HEADING = re.compile(
    r"abstract|summary|introduction|background|results|discussion|results and discussion|"
    r"conclusions?|limitations(?: of the study)?|(?:materials and |star.? ?)?methods|method details|"
    r"摘要|引言|背景|结果|讨论|结论|方法|材料与方法|研究局限", re.I,
)
_ENTRY = re.compile(r"^(\d{1,4})[.)]\s+[^\W\d_][^,;:.\d]{0,45},?\s+[A-Z]\.", re.UNICODE)
_YEAR = re.compile(r"\b(?:18|19|20)\d{2}[a-z]?\b")


def _heading(text):
    text = " ".join(text.strip().split())
    return re.sub(r"^(?:\d+(?:\.\d+)*\.?\s+)", "", text).rstrip(".:：")


def _text_blocks(page):
    flags = pymupdf.TEXTFLAGS_DICT & ~pymupdf.TEXT_PRESERVE_IMAGES
    blocks = []
    for block in page.get_text("dict", flags=flags, sort=False)["blocks"]:
        lines = ["".join(span["text"] for span in line["spans"]).strip() for line in block.get("lines", ())]
        if lines := [line for line in lines if line]:
            blocks.append((block["bbox"], lines))
    return blocks


def _reference_entries(blocks):
    entries = []
    lines = [(index, text) for index, (_, block) in enumerate(blocks) for text in block]
    for line, (index, text) in enumerate(lines):
        neighbours = [value for _, value in lines[line:line + 5]]
        candidate = " ".join(neighbours[:2]) if re.fullmatch(r"\d{1,4}[.)]", text) else text
        match = _ENTRY.match(candidate)
        if match and _YEAR.search(" ".join(neighbours)):
            entries.append((int(match[1]), index))
    return entries


def back_matter_regions(document):
    """Map physical page indices to original PDF rectangles, or None for a whole tail page."""
    reference_pages = {page - 1 for _, title, page in document.get_toc()
                       if _REFERENCES.fullmatch(_heading(title))}
    protected = {}
    bibliography = administrative = False
    for page in document:
        if bibliography:
            protected[page.number] = None
            continue
        blocks = _text_blocks(page)
        headings = [_heading(lines[0]) for _, lines in blocks]
        entries = _reference_entries(blocks)
        next_entries = None
        numbered = None
        for index, (number, block) in enumerate(entries):
            if number != 1: continue
            sequence = entries[index:index + 3]
            if len(sequence) < 3 and page.number + 1 < len(document):
                if next_entries is None:
                    next_entries = _reference_entries(_text_blocks(document[page.number + 1]))
                sequence += next_entries[:3 - len(sequence)]
            if [entry[0] for entry in sequence] == [1, 2, 3]:
                numbered = block
                break
        ref = next((index for index, title in enumerate(headings) if _REFERENCES.fullmatch(title)), None)
        # A publisher's cover can have a “References” link above the article.
        # A real first-page bibliography needs supporting entries or a bookmark.
        if ref is not None and page.number == 0 and len(document) > 1 and numbered is None \
                and page.number not in reference_pages and not any(_BODY_HEADING.fullmatch(h) for h in headings[:ref]):
            ref = None
        tail = min((index for index in (ref, numbered) if index is not None), default=None)
        if tail == 0:
            protected[page.number] = None
            bibliography = True
            continue
        areas = []
        for index, ((box, lines), title) in enumerate(zip(blocks, headings)):
            if index == tail:
                bibliography = True
            if _BODY_HEADING.fullmatch(title):
                administrative = False
            if _ADMIN.fullmatch(title):
                administrative = True
            inline = re.split(r"\s*[:：]\s*", lines[0], maxsplit=1)
            if bibliography or administrative or (len(inline) > 1 and _ADMIN.fullmatch(_heading(inline[0]))):
                areas.append(tuple(pymupdf.Rect(box) * ~page.transformation_matrix))
        if areas:
            protected[page.number] = tuple(areas)
    return protected


def in_back_matter(bounds, areas):
    if areas is None:
        return True
    if bounds is None:
        return False
    x, y = (bounds[0] + bounds[2]) / 2, (bounds[1] + bounds[3]) / 2
    return any(left - 1 <= x <= right + 1 and bottom - 1 <= y <= top + 1
               for left, bottom, right, top in areas)
