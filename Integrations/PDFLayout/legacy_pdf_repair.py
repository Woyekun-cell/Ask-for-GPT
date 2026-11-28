"""Create a read-only-cache PDF derivative using source-bound vector repairs."""

from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import unicodedata

import pymupdf

from layout_quality import _PUBLICATION_FOOTER
from pdf_glyph_unicode import repair_verified_font_unicode


_HEADER = re.compile(r"llOPENACCESS|iScience(?:Article)?", re.I)
_THRESHOLD = re.compile(
    r"(?P<op>[<>≤≥])\s*(?P<extra>0\s*(?=0\.\d))?(?P<value>\d+(?:\.\d+)?)(?![\d.])"
)
_GLYPH = re.compile(
    rb"BT\s*/(?P<font>[^\s<>/]+)\s+(?P<size>[\d.]+)\s+Tf\s+"
    rb"(?P<x>-?[\d.]+)\s+(?P<y>-?[\d.]+)\s+TD\s*"
    rb"(?P<glyph><[0-9A-Fa-f]+>|\(0\))\s*Tj\s+ET"
)
_SYMBOL_FONT = "AskGPTLegacySymbol"


def _sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def _norm(value):
    return "".join(unicodedata.normalize("NFKC", value).replace("‐", "-").split())


def _page_geometry(page):
    return (tuple(page.rect), tuple(page.mediabox), tuple(page.cropbox), page.rotation)


def _glyphs(page):
    for block in page.get_text("rawdict")["blocks"]:
        for line in block.get("lines", ()):
            for span in line["spans"]:
                for char in span["chars"]:
                    yield char, span["font"], span["size"]
            yield None


def _characters_in_row(glyphs, boxes):
    text, references = [], []
    for item in glyphs:
        if item is None:
            if references and references[-1] is not None:
                text.append("\n")
                references.append(None)
            continue
        character = item[0]
        box = pymupdf.Rect(character["bbox"])
        if not any(region.contains((box.tl + box.br) * .5) for region in boxes):
            continue
        value = character["c"]
        text.append(value)
        references.extend([item] * len(value))
    return "".join(text), references


def _normalized_thresholds(matches, include_extra=False):
    return [(m["op"], ("0" if include_extra and m["extra"] else "") + m["value"]) for m in matches]


def _duplicated_zero_glyphs(source, target, rendered, refs):
    old = list(_THRESHOLD.finditer(target))
    if not any(match["extra"] for match in old):
        return []
    actual = list(_THRESHOLD.finditer(rendered))
    if (_normalized_thresholds(old) != _normalized_thresholds(_THRESHOLD.finditer(source), True)
            or _normalized_thresholds(old, True) != _normalized_thresholds(actual, True)):
        raise ValueError("Comparison thresholds could not be verified against both PDFs")
    changed = []
    for match in actual:
        if not match["extra"]:
            continue
        first, second = refs[match.start("extra")], refs[match.start("value")]
        operator = refs[match.start("op")]
        if (not first or not second or not operator or first[0]["synthetic"] or
                first[1] != operator[1] or second[1] == first[1]):
            raise ValueError("Duplicated zero is not a proven formula/text boundary")
        changed.append((first, ""))
    return changed


def _comparator_glyphs(source_rendered, target, target_rendered, refs):
    # The legacy source ToUnicode maps the comparison's visual glyph as R.
    # Apply only after the caller explicitly supplies the visually confirmed
    # source value and this output has that same exact, unique literal count.
    changes = []
    for number, expected in source_rendered.items():
        old = re.compile(rf"(?<![\w])R{re.escape(number)}(?![\d.])")
        actual = list(old.finditer(target_rendered))
        if len(actual) != expected or len(list(old.finditer(target))) != expected:
            raise ValueError("Confirmed legacy comparator could not be located precisely")
        for match in actual:
            item = refs[match.start()]
            if not item or item[0]["synthetic"] or not item[1].startswith("Source Han Serif CN"):
                raise ValueError("Unexpected font for legacy comparison glyph")
            changes.append((item, "≥"))
    return changes


def _symbol_font(page, path):
    symbol_font = pymupdf.Font(fontfile=str(path))
    cid = symbol_font.has_glyph(ord("≥"))
    if not cid:
        raise ValueError("Comparator font has no greater-than-or-equal glyph")
    page.insert_font(fontname=_SYMBOL_FONT, fontbuffer=symbol_font.buffer, set_simple=False)
    return cid, symbol_font.glyph_advance(ord("≥"))


def _change_vector_glyphs(page, changes, font_path):
    inverse = ~page.transformation_matrix
    streams = {xref: page.parent.xref_stream(xref) for xref in page.get_contents()}
    commands = [(xref, match) for xref, raw in streams.items() for match in _GLYPH.finditer(raw)]
    edits = {}
    symbol = None
    for (character, _, size), replacement in changes:
        x, y = pymupdf.Point(*character["origin"]) * inverse
        matches = [(xref, m) for xref, m in commands if abs(float(m["x"]) - x) < .015
                   and abs(float(m["y"]) - y) < .015 and abs(float(m["size"]) - size) < .015]
        if len(matches) != 1:
            raise ValueError("A changed glyph does not have a unique original PDF text command")
        xref, match = matches[0]
        target = edits.setdefault(xref, [])
        if any(existing.start() == match.start() for existing, _ in target):
            raise ValueError("More than one repair refers to the same PDF glyph")
        if replacement and symbol is None:
            if font_path is None:
                raise ValueError("An existing local Source Han Serif font is required")
            symbol = _symbol_font(page, font_path)
        start, end = match.span()
        old = streams[xref][start:end]
        glyph_start, glyph_end = match.span("glyph")
        glyph = f"<{symbol[0]:04X}>".encode() if replacement else b"<>"
        new = old[:glyph_start - start] + glyph + old[glyph_end - start:]
        if replacement:
            # The math glyph occupies one em in this face; the erroneous R
            # occupied less. Fit the comparator in the existing slot so the
            # following digits remain fixed and a measurable gap remains.
            available = character["bbox"][2] - character["bbox"][0] - .35
            scale = min(100., 100. * available / (symbol[1] * size))
            if scale < 55.:
                raise ValueError("Comparator cannot fit its original text slot")
            x_start = match.start("x") - start
            new = new[:x_start] + f"{scale:.3f} Tz ".encode() + new[x_start:]
            font_start, font_end = match.span("font")
            new = new[:font_start - start] + _SYMBOL_FONT.encode() + new[font_end - start:]
        target.append((match, new))
    for xref, target in edits.items():
        raw = streams[xref]
        for match, replacement in sorted(target, key=lambda edit: edit[0].start(), reverse=True):
            raw = raw[:match.start()] + replacement + raw[match.end():]
        page.parent.update_stream(xref, raw)


def _margin_regions(source, target, rows):
    if source.rotation:
        return []
    height, width = source.rect.height, source.rect.width
    candidates = [(pymupdf.Rect(0, 0, width, height * .12), True),
                  (pymupdf.Rect(0, height * .95, width, height), False)]
    result = []
    for region, is_header in candidates:
        original = source.get_text(clip=region)
        translated = target.get_text(clip=region)
        if not original.strip() or _norm(original) == _norm(translated):
            continue
        if is_header:
            if _HEADER.sub("", _norm(original)):
                continue
            matches = lambda text: bool(_HEADER.fullmatch(_norm(text)))
        else:
            if not _PUBLICATION_FOOTER.fullmatch(" ".join(original.split())):
                continue
            matches = lambda text: bool(_PUBLICATION_FOOTER.fullmatch(" ".join(text.split())))
        remainder = _norm(translated)
        for row in rows:
            src, tgt = row["source"], row["target"]
            boxes = [pymupdf.Rect(rect) * target.transformation_matrix for rect in tgt["rects"]]
            if boxes and all(region.contains(box) for box in boxes) and matches(src["text"]):
                remainder = remainder.replace(_norm(tgt["text"]), "", 1)
        if is_header:
            remainder = _HEADER.sub("", remainder)
        else:
            # Page numbers can occupy their own untouched text object.
            remainder = re.sub(r"^\d{1,4}$", "", remainder)
        if remainder or any(region.intersects(link["from"]) for link in target.get_links()):
            continue
        original_images = [img for img in source.get_image_info(hashes=True) if
                           region.intersects(pymupdf.Rect(img["bbox"]))]
        if original_images:
            target_images = target.get_image_info(hashes=True)
            for img in original_images:
                if (not region.contains(pymupdf.Rect(img["bbox"])) or
                        not any(img["bbox"] == found["bbox"] and img["digest"] == found["digest"]
                                for found in target_images)):
                    break
            else:
                result.append(region)
            continue
        result.append(region)
    return result


def _restore_vector_margin(original, index, target, region):
    """Import only the visible band's searchable text into its own form."""
    with pymupdf.open() as isolated:
        isolated.insert_pdf(original, from_page=index, to_page=index,
                            links=False, annots=False, widgets=False)
        page = isolated[0]
        outside = pymupdf.Rect(0, region.y1, page.rect.width, page.rect.height)
        if region.y0 > 0:
            outside = pymupdf.Rect(0, 0, page.rect.width, region.y0)
        # A renderer clips the form, but a PDF text extractor may traverse
        # all its text commands regardless of the clipping rectangle.
        page.add_redact_annot(outside, fill=False, cross_out=False)
        page.apply_redactions(images=pymupdf.PDF_REDACT_IMAGE_NONE,
                              graphics=pymupdf.PDF_REDACT_LINE_ART_NONE,
                              text=pymupdf.PDF_REDACT_TEXT_REMOVE)
        target.show_pdf_page(region, isolated, 0, clip=region, overlay=True)


def repair_cached_mono(directory, output, *, confirmed_comparators=None, font_path=None):
    """Repair known v7 cache defects without changing source, cache or attachments.

    Comparator keys are verified old sidecar paragraph IDs. Values map exact
    numeric tails to their visually confirmed occurrence count in original.
    """
    directory, output = Path(directory), Path(output)
    if output.exists() or output.is_symlink() or output.resolve().is_relative_to(directory.resolve()):
        raise ValueError("Output must be a new path outside of the existing cache")
    info = json.loads((directory / "cache.json").read_text())
    name = info.get("alignmentFile", "alignment.json")
    if (info.get("revision", "").split("-backend-", 1)[0] != "pdf-layout-gpt-v7-context-paragraph"
            or info.get("state") != "complete" or
            not re.fullmatch(r"alignment(?:-[a-f0-9]{64})?\.json", name)):
        raise ValueError("Expected a completed legacy v7 job with a hash-verified sidecar")
    source, target, sidecar = (directory / inode for inode in ("selection-source.pdf", "mono.pdf", name))
    if (_sha(source) != info["sourceSHA256"] or _sha(target) != info["outputs"]["mono"]["sha256"]
            or _sha(sidecar) != info["alignment"]["sha256"]):
        raise ValueError("Source, translation or correspondence digest mismatch")
    alignment = json.loads(sidecar.read_text())
    wanted = confirmed_comparators or {}
    audited = set()
    fixes = Counter()
    with pymupdf.open(source) as original, pymupdf.open(target) as translated:
        if (len(original) != len(translated) or alignment.get("sourceSHA256") != info["sourceSHA256"]
                or alignment.get("sourcePages") != list(range(len(original))) or
                len(alignment.get("pages", [])) != len(original)):
            raise ValueError("Only complete, physically page-matched articles can be repaired")
        for index, record in enumerate(alignment["pages"]):
            left, right = original[index], translated[index]
            if record.get("sourcePage") != index or _page_geometry(left) != _page_geometry(right):
                raise ValueError("Original and legacy translation page geometry differs")
            rows, changes, glyphs = record["paragraphs"], [], None
            regions = _margin_regions(left, right, rows)
            for row in rows:
                plain_source, plain_target = row["source"]["text"], row["target"]["text"]
                if row["id"] not in wanted and not any(m["extra"] for m in _THRESHOLD.finditer(plain_target)):
                    continue
                if glyphs is None:
                    glyphs = list(_glyphs(right))
                boxes = [pymupdf.Rect(rect) * right.transformation_matrix for rect in row["target"]["rects"]]
                text, references = _characters_in_row(glyphs, boxes)
                numeric = _duplicated_zero_glyphs(plain_source, plain_target, text, references)
                if row["id"] in wanted:
                    compare = _comparator_glyphs(wanted[row["id"]], plain_target, text, references)
                    changes.extend(compare)
                    audited.add(row["id"])
                    fixes["comparators"] += len(compare)
                changes.extend(numeric)
                fixes["duplicatedZeroes"] += len(numeric)
            if changes:
                _change_vector_glyphs(right, changes, font_path)
            for region in regions:
                right.add_redact_annot(region, fill=(1, 1, 1), cross_out=False)
            if regions:
                right.apply_redactions(images=pymupdf.PDF_REDACT_IMAGE_NONE,
                                       graphics=pymupdf.PDF_REDACT_LINE_ART_NONE,
                                       text=pymupdf.PDF_REDACT_TEXT_REMOVE)
                for region in regions:
                    _restore_vector_margin(original, index, right, region)
                fixes["publisherRegions"] += len(regions)
        if audited != set(wanted):
            raise ValueError("A preconfirmed comparator paragraph could not be found")
        if fixes["comparators"]:
            translated.subset_fonts()
        fixes["unicodeFontMaps"] = repair_verified_font_unicode(translated)
        translated.save(output, deflate=True, garbage=3)
    return dict(fixes)
