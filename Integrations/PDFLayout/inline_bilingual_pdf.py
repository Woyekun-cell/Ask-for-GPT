"""Build a searchable bilingual derivative from an existing bound translation.

Keep the source width and original painting commands. Insert vertical room at
clear horizontal cuts and draw cached Chinese as live text in that room.
"""

import argparse
from bisect import bisect_left, bisect_right
from collections import defaultdict
import hashlib
from itertools import pairwise
import json
from math import ceil
from pathlib import Path
import re
import unicodedata

import pymupdf

if "repair_verified_font_unicode" not in globals():
    from pdf_glyph_unicode import repair_verified_font_unicode
if "back_matter_regions" not in globals():
    from pdf_back_matter import back_matter_regions, in_back_matter


ORDERS = ("source-first", "target-first")
CHINESE = re.compile(r"[\u3400-\u9fff\uf900-\ufaff\U00020000-\U000323af]")
TARGET_COLOR = (0.06, 0.31, 0.56)
DEFAULT_FONT = Path.home() / ".cache/babeldoc/fonts/SourceHanSansCN-Regular.ttf"
TOKEN = re.compile(r"[^\W\d_][A-Za-z0-9./_+\-]*|[0-9][A-Za-z0-9.,%/+−\-]*|.", re.ASCII)
END_OF_LINE = "([{（《〈【「『“‘"
START_OF_LINE = ")]}），。．：；、！？％》〉】」』”’.,:;!?%"


def _sha256(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def _free_cuts(page, boxes, order):
    height = page.rect.height
    occupied = list(boxes)
    for kind, box, *_ in page.get_bboxlog():
        if not kind.endswith("-text"):
            occupied.append(pymupdf.Rect(box))
    flags = pymupdf.TEXTFLAGS_RAWDICT & ~pymupdf.TEXT_PRESERVE_IMAGES
    for block in page.get_text("rawdict", flags=flags)["blocks"]:
        for line in block.get("lines", []):
            for span in line["spans"]:
                occupied.extend(pymupdf.Rect(char["bbox"]) for char in span["chars"]
                                if char["c"].strip())
    for link in page.get_links():
        occupied.append(link["from"])
    # Merge table components vertically, including their otherwise empty rows.
    tables = sorted(
        (pymupdf.Rect(t.bbox) for t in page.find_tables().tables if t.col_count >= 2),
        key=lambda rect: rect.y0,
    )
    merged_tables = []
    for table in tables:
        if merged_tables and table.y0 - merged_tables[-1].y1 <= 18:
            merged_tables[-1] |= table
        else:
            merged_tables.append(table)
    occupied.extend(merged_tables)
    blocked = sorted((max(0, r.y0 - 0.35), min(height, r.y1 + 0.35))
                     for r in occupied if r.is_valid and r.y1 > 0 and r.y0 < height)
    lower, cuts = 0, [0]
    for start, end in [*blocked, (height, height)]:
        if start - lower >= 0.4:
            margin = min(1.25, (start - lower) / 2)
            cuts.append(lower + margin if order == "source-first" else start - margin)
        lower = max(lower, end)
    cuts.append(height)
    return cuts


def _wrap(text, measure, width):
    tokens = TOKEN.findall(text)
    lines, line = [], ""
    for token in tokens:
        if not line and token.isspace():
            continue
        if line and measure(line + token) > width:
            carry = ""
            if line[-1] in END_OF_LINE or token[0] in START_OF_LINE:
                carry, line = line[-1], line[:-1]
            if line.strip():
                lines.append(line.rstrip())
            line = carry + token.lstrip()
        else:
            line += token
        while line and measure(line) > width:
            end = 1
            while end < len(line) and measure(line[:end + 1]) <= width:
                end += 1
            lines.append(line[:end])
            line = line[end:]
    if line.strip():
        lines.append(line.rstrip())
    return lines


def _bound_box(rows, matrix, page):
    box = pymupdf.Rect(rows[0]) * matrix
    for rect in rows[1:]:
        box |= pymupdf.Rect(rect) * matrix
    return box if box.is_valid and not box.is_empty and page.rect.contains(box) else None


def _comparison_text(value):
    dash_types = str.maketrans("‐‑‒–—", "-----")
    return "".join(unicodedata.normalize("NFKC", value).translate(dash_types).split())


def _sentence_units(row, page):
    sentences = row.get("sentences", [])
    if len(sentences) < 2 or not all(
        _comparison_text("".join(s[side]["text"] for s in sentences)) == _comparison_text(row[side]["text"])
        for side in ("source", "target")
    ):
        return []
    boxes = [_bound_box(s["source"]["rects"], page.transformation_matrix, page)
             if s["source"]["rects"] else None for s in sentences]
    if any(box is None for box in boxes):
        return []
    if any(a.y0 > b.y1 for a, b in pairwise(boxes)):
        return []
    return [(s["id"], box, s["target"]["text"]) for s, box in zip(sentences, boxes)]


def _translations(page, paragraphs, references, font, order):
    matrix = page.transformation_matrix
    rows, boxes, lanes = [], [], []
    sentence_count = 0
    for row in paragraphs:
        source, target = row["source"], row["target"]
        if not source["rects"]:
            continue
        box = _bound_box(source["rects"], matrix, page)
        if box is None:
            continue
        lanes.append(box)
        if (row["id"] in references or
                not (CHINESE.search(source["text"]) or CHINESE.search(target["text"])) or
                _comparison_text(source["text"]) == _comparison_text(target["text"])):
            boxes.append(box)
            continue
        sentences = _sentence_units(row, page)
        units = sentences or [(row["id"], box, target["text"])]
        sentence_count += len(sentences)
        size = min(18, max(9, 0.84 * (pymupdf.Rect(source["rects"][0]) * matrix).height))
        for index, (identifier, unit_box, text) in enumerate(units):
            boxes.append(unit_box)
            # NFC preserves the single prime symbol in scientific labels.
            text = " ".join(unicodedata.normalize("NFC", text).split())
            rows.append(((box.y0, box.x0, row["id"], index), identifier, unit_box, text, size))
    cuts = _free_cuts(page, boxes, order) if rows else [0, page.rect.height]
    inserted = defaultdict(list)
    for position, identifier, box, text, size in sorted(rows, key=lambda row: row[0]):
        page_x = position[1]
        left = max(8, page_x)
        lane_end = max(r.x1 for r in lanes if abs(r.x0 - page_x) < 13)
        right = min(page.rect.width - 8, max(lane_end, left + 58))
        if right - left < 15:
            continue
        lines = _wrap(text, lambda value: font.text_length(value, fontsize=size), right - left)
        if order == "source-first":
            cut = cuts[bisect_left(cuts, box.y1)]
        else:
            cut = cuts[bisect_right(cuts, box.y0) - 1]
        inserted[cut].append((identifier, left, size, lines))
    return inserted, sentence_count


def _band_positions(inserted, height):
    bands, shift = [], 0
    for top, bottom in pairwise(sorted({0, height, *inserted})):
        translations = inserted.get(top, [])
        shift += _translation_height(translations)
        bands.append({"sourceTop": top, "sourceBottom": bottom, "outputTop": top + shift})
    return bands, height + shift + _translation_height(inserted.get(height, []))


def _translation_height(rows):
    if not rows:
        return 0
    return 6 + sum(ceil(len(lines) * size * 1.35) + 5 for _, _, size, lines in rows)


def _isolate_band(page, top, bottom):
    """Keep out-of-band text out of PDF.js search, extraction and selection."""
    if top:
        page.add_redact_annot((0, 0, page.rect.width, top), fill=False, cross_out=False)
    if bottom < page.rect.height:
        page.add_redact_annot((0, bottom, page.rect.width, page.rect.height), fill=False, cross_out=False)
    if top or bottom < page.rect.height:
        page.apply_redactions(images=pymupdf.PDF_REDACT_IMAGE_NONE,
                              graphics=pymupdf.PDF_REDACT_LINE_ART_NONE,
                              text=pymupdf.PDF_REDACT_TEXT_REMOVE)


def _paint_translations(page, rows, top, font):
    if not rows:
        return
    writer = pymupdf.TextWriter(page.rect)
    top += 3
    for _, left, size, lines in rows:
        for line_index, line in enumerate(lines):
            writer.append((left, top + (line_index * 1.35 + 1) * size), line, font=font, fontsize=size)
        top += ceil(len(lines) * size * 1.35) + 5
    writer.write_text(page, color=TARGET_COLOR)


def _whole_page_pair(output, source, target, physical, target_index, order):
    """Keep two verified page streams together when no paragraph match is available."""
    with pymupdf.open() as pair:
        pair.insert_pdf(source, from_page=physical, to_page=physical, links=False, annots=False, widgets=False)
        pair.insert_pdf(target, from_page=target_index, to_page=target_index, links=False, annots=False, widgets=False)
        for page in pair:
            if page.rotation:
                crop = pymupdf.Rect(page.cropbox)
                page.set_cropbox(page.mediabox)
                crop = crop * page.rotation_matrix
                page.remove_rotation()
                page.set_cropbox(crop)
        original, translated = (pair[i].rect for i in (0, 1))
        height = original.height + translated.height + 8
        if height > 14400:
            return None
        source_top = 0 if order == "source-first" else translated.height + 8
        target_top = original.height + 8 if order == "source-first" else 0
        page = output.new_page(width=max(original.width, translated.width), height=height)
        for index, (rect, top) in enumerate(((original, source_top), (translated, target_top))):
            if pair[index].get_contents():
                page.show_pdf_page(pymupdf.Rect(0, top, rect.width, top + rect.height), pair, index)
        return [{"sourceTop": 0, "sourceBottom": original.height, "outputTop": source_top}], height


def _offset_at(page_mapping, top):
    bands = page_mapping["bands"]
    index = max(0, bisect_right([band["sourceTop"] for band in bands], top) - 1)
    return bands[index]["outputTop"] - bands[index]["sourceTop"]


def _copy_links(source, output, pages):
    by_source = {page["sourcePage"]: page for page in pages}
    total = 0
    for mapping in pages:
        input_page = source[mapping["sourcePage"]]
        output_page = output[mapping["outputPage"]]
        for original in input_page.get_links():
            link = {key: value for key, value in original.items() if key not in {"xref", "id"}}
            if link["kind"] == pymupdf.LINK_NAMED:
                destination = link.get("page", -1)
                if destination not in by_source or link.get("to") is None:
                    continue
                # Named XYZ destinations are reported in PDF coordinates.
                link["to"] *= source[destination].transformation_matrix
                link["kind"] = pymupdf.LINK_GOTO
                link.pop("nameddest", None)
            if link["kind"] == pymupdf.LINK_GOTO:
                destination = by_source.get(link["page"])
                if destination is None:
                    continue
                point = link["to"]
                link["to"] = pymupdf.Point(point.x, point.y + _offset_at(destination, point.y))
                link["page"] = destination["outputPage"]
            if link["kind"] not in (pymupdf.LINK_URI, pymupdf.LINK_GOTO):
                continue
            rectangle = link["from"]
            dy = _offset_at(mapping, rectangle.y0)
            link["from"] = rectangle + (0, dy, 0, dy)
            output_page.insert_link(link)
            total += 1
    return total


def build_inline_bilingual(source_path, target_path, alignment_path, output_path, *,
                           order="source-first", font_path=None):
    """Return a source-to-output piecewise vertical map and verified input hashes."""
    paths = [Path(p).resolve() for p in (source_path, target_path, alignment_path, output_path)]
    source_path, target_path, alignment_path, output_path = paths
    if order not in ORDERS or output_path in paths[:3]:
        raise ValueError("invalid language order or output aliases an input")
    source_sha, target_sha, alignment_sha = map(_sha256, paths[:3])
    alignment = json.loads(alignment_path.read_text(encoding="utf-8"))
    if (alignment.get("sourceSHA256"), alignment.get("targetSHA256")) != (source_sha, target_sha):
        raise ValueError("translation does not match the source and target PDFs")
    if alignment.get("schema") != 1 or alignment.get("coordinateSpace") != "pdf":
        raise ValueError("unsupported alignment format")
    font_path = Path(font_path) if font_path else DEFAULT_FONT
    font = (pymupdf.Font(fontfile=str(font_path)) if font_path.is_file()
            else pymupdf.Font("cjk", ordering=0))
    pages = []
    quiet_table_search = getattr(pymupdf, "no_recommend_layout", None)
    if quiet_table_search:
        quiet_table_search()
    with pymupdf.open(source_path) as source, pymupdf.open(target_path) as target, pymupdf.open() as output:
        # Only extraction metadata on this private open copy changes. The
        # original PDF's glyph shapes, page content, and SHA stay intact.
        repair_verified_font_unicode(source)
        rows = alignment["pages"]
        selected = alignment["sourcePages"]
        if (not 0 < len(target) == len(rows) == len(selected) <= 2000 or
                alignment["pageCount"] != len(source) or len(set(selected)) != len(selected) or
                any(type(index) is not int or not 0 <= index < len(source) for index in selected)):
            raise ValueError("inline bilingual requires matching source and target page maps")
        back_matter = back_matter_regions(source)
        for index, physical in enumerate(selected):
            row, page = rows[index], source[physical]
            original_height = page.rect.height
            if row["sourcePage"] != physical or row["outputPage"] != index or original_height > 14400:
                raise ValueError("inline bilingual requires matching source and target page maps")
            compatible_geometry = (not page.rotation and not target[index].rotation
                and max(abs(a - b) for a, b in zip(page.rect, target[index].rect)) <= 0.02)
            regions = back_matter.get(physical, ())
            references = {
                item["id"] for item in row["paragraphs"]
                if regions is None or any(in_back_matter(rect, regions) for rect in item["source"]["rects"])
            }
            insertions, sentence_count = _translations(page, row["paragraphs"], references, font, order) \
                if compatible_geometry else ({}, 0)
            bands, output_height = _band_positions(insertions, original_height)
            if output_height > 14400:
                insertions, sentence_count = {}, 0
                bands, output_height = _band_positions(insertions, original_height)
            paired = False
            if not insertions:
                # A whole translated page may contain old translations of
                # references, so that fallback is only safe on body pages.
                pair = None
                if regions == () and (not compatible_geometry or
                        _comparison_text(page.get_text()) != _comparison_text(target[index].get_text())):
                    pair = _whole_page_pair(output, source, target, physical, index, order)
                if pair:
                    bands, output_height = pair
                    paired = True
                else:
                    output.insert_pdf(source, from_page=physical, to_page=physical, links=False,
                                      annots=False, widgets=False)
            else:
                translated = output.new_page(width=page.rect.width, height=output_height)
                with pymupdf.open() as isolated:
                    for band in bands:
                        isolated.insert_pdf(source, from_page=physical, to_page=physical, links=False,
                                            annots=False, widgets=False, final=0)
                        _isolate_band(isolated[-1], band["sourceTop"], band["sourceBottom"])
                    # PyMuPDF's graft map binds the source object's count on
                    # first use. Finish inserting pages before reusing it.
                    for band_index, band in enumerate(bands):
                        top, bottom, output_top = band.values()
                        replacements = insertions.get(top, [])
                        _paint_translations(translated, replacements, output_top - _translation_height(replacements), font)
                        # Adjacent bands have identical width and unchanged height.
                        clip = pymupdf.Rect(0, top, page.rect.width, bottom)
                        rectangle = clip + (0, output_top - top, 0, output_top - top)
                        translated.show_pdf_page(rectangle, isolated, band_index, clip=clip)
                    _paint_translations(translated, insertions.get(original_height, []),
                                        original_height + bands[-1]["outputTop"] - bands[-1]["sourceTop"], font)
            pages.append({
                "sourcePage": physical, "outputPage": index, "sourceHeight": original_height,
                "outputHeight": output_height, "sourceWidth": page.rect.width,
                "sourceRotation": page.rotation, "bands": bands,
                "translations": sum(map(len, insertions.values())), "sentenceUnits": sentence_count,
                "paired": paired,
                "referenceRowsPreserved": len(references),
                "translationBands": len(insertions),
            })
        copied_links = _copy_links(source, output, pages)
        output.set_metadata({key: value for key, value in source.metadata.items()
                             if key not in {"format", "encryption"}})
        if selected == list(range(len(source))):
            output.set_toc(source.get_toc())
        output.subset_fonts()
        output.save(output_path, garbage=4, deflate=True)
    return {
        "schema": 1, "coordinateSpace": "top-down-points", "order": order,
        "sourceSHA256": source_sha, "targetSHA256": target_sha, "alignmentSHA256": alignment_sha,
        "outputSHA256": _sha256(output_path), "pages": pages,
        "translations": sum(page["translations"] for page in pages),
        "sentenceUnits": sum(page["sentenceUnits"] for page in pages), "linksRetained": copied_links,
        "referenceRowsPreserved": sum(page["referenceRowsPreserved"] for page in pages),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source")
    parser.add_argument("target")
    parser.add_argument("alignment")
    parser.add_argument("output")
    parser.add_argument("--order", choices=ORDERS, default=ORDERS[0])
    parser.add_argument("--font")
    parser.add_argument("--metadata")
    arguments = parser.parse_args()
    result = build_inline_bilingual(arguments.source, arguments.target, arguments.alignment, arguments.output,
                                    order=arguments.order, font_path=arguments.font)
    message = json.dumps(result, ensure_ascii=False)
    if arguments.metadata:
        Path(arguments.metadata).write_text(message + "\n", encoding="utf-8")
    else:
        print(message)


if __name__ == "__main__":
    main()
