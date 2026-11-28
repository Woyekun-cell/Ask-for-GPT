"""Add extraction mappings for specifically verified, single-code embedded fonts."""

from hashlib import sha256


# These Type 1 CFF subsets in 10.1016/j.isci.2023.107309 have no ToUnicode
# and disagree with WinAnsi and their own glyph names. The PDF's rendered
# outlines, rather than the font names or words around the glyphs, prove the mapping.
_VERIFIED_FONTS = {
    "AdvPS4731B1": ("f255673bdbac8b9f9cbd9af1478ef8b7895a273be635c6741073ed620447b1b3", 0x52, "≥"),
    "AdvP4C4E74": ("2a51c6f77fb8345f910bbc93ba473b7ebeb8a87cd269c888b9cf94381ebc892b", 0x30, "′"),
}


def _to_unicode_cmap(code, character):
    unicode_value = character.encode("utf-16-be").hex().upper()
    return f"""/CIDInit /ProcSet findresource begin
12 dict begin
begincmap
/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
/CMapName /AskGPTVerifiedGlyph def
/CMapType 2 def
1 begincodespacerange
<00> <FF>
endcodespacerange
1 beginbfchar
<{code:02X}> <{unicode_value}>
endbfchar
endcmap
CMapName currentdict /CMap defineresource pop
end
end
""".encode("ascii")


def repair_verified_font_unicode(document, pages=None):
    """Update extraction metadata in an open scratch document, without saving it."""
    seen = set()
    repaired = 0
    for page in document if pages is None else (document[index] for index in pages):
        for xref, _, font_type, name, *_ in page.get_fonts():
            if xref <= 0 or xref in seen:
                continue
            seen.add(xref)
            match = _VERIFIED_FONTS.get(name.rsplit("+", 1)[-1])
            if not match or font_type != "Type1":
                continue
            checksum, code, character = match
            if (document.xref_get_key(xref, "Encoding") != ("name", "/WinAnsiEncoding")
                    or document.xref_get_key(xref, "ToUnicode")[0] != "null"
                    or document.xref_get_key(xref, "FirstChar") != ("int", str(code))
                    or document.xref_get_key(xref, "LastChar") != ("int", str(code))):
                continue
            _, extension, _, program = document.extract_font(xref)
            if extension != "cff" or sha256(program).hexdigest() != checksum:
                continue
            cmap = document.get_new_xref()
            document.update_object(cmap, "<<>>")
            document.update_stream(cmap, _to_unicode_cmap(code, character))
            document.xref_set_key(xref, "ToUnicode", f"{cmap} 0 R")
            repaired += 1
    return repaired
