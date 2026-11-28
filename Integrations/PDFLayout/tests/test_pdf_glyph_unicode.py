from hashlib import sha256
from pathlib import Path
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import pdf_glyph_unicode


class FontPage:
    def __init__(self, refs):
        self.refs = refs

    def get_fonts(self):
        return [(xref, "cff", "Type1", "ABCXYZ+VerifiedFont", "F1", "WinAnsiEncoding")
                for xref in self.refs]


class FontDocument:
    def __init__(self):
        baseline = {"Encoding": ("name", "/WinAnsiEncoding"), "FirstChar": ("int", "82"),
                    "LastChar": ("int", "82")}
        self.fonts = {xref: dict(baseline) for xref in (1, 2, 3, 4, 5)}
        self.fonts[2]["FirstChar"] = ("int", "81")
        self.fonts[3]["ToUnicode"] = ("xref", "90 0 R")
        self.fonts[4]["Encoding"] = ("name", "/MacRomanEncoding")
        self.payload = b"fixture CFF program"
        self.extracted = []
        self.streams = {}

    def __iter__(self):
        return iter((FontPage((1, 2, 3)), FontPage((1, 4, 5))))

    def xref_get_key(self, xref, key):
        return self.fonts[xref].get(key, ("null", "null"))

    def extract_font(self, xref):
        self.extracted.append(xref)
        return ("VerifiedFont", "cff", "Type1", self.payload if xref == 1 else b"other font")

    def get_new_xref(self):
        return len(self.streams) + 100

    def update_object(self, xref, value):
        self.streams[xref] = None

    def update_stream(self, xref, value):
        self.streams[xref] = value

    def xref_set_key(self, xref, key, value):
        self.fonts[xref][key] = ("xref", value)


class PDFGlyphUnicodeTests(unittest.TestCase):
    def test_requires_the_exact_single_code_font_without_an_existing_map(self):
        document = FontDocument()
        known = {"VerifiedFont": (sha256(document.payload).hexdigest(), 0x52, "≥")}
        with patch.dict(pdf_glyph_unicode._VERIFIED_FONTS, known, clear=True):
            self.assertEqual(pdf_glyph_unicode.repair_verified_font_unicode(document), 1)
            self.assertEqual(pdf_glyph_unicode.repair_verified_font_unicode(document), 0)
        self.assertEqual(document.extracted, [1, 5, 5])
        self.assertEqual(document.fonts[1]["ToUnicode"], ("xref", "100 0 R"))
        self.assertEqual(document.fonts[3]["ToUnicode"], ("xref", "90 0 R"))
        self.assertEqual([xref for xref, font in document.fonts.items() if "ToUnicode" in font], [1, 3])
        stream, = document.streams.values()
        self.assertTrue(stream.startswith(b"/CIDInit /ProcSet"))
        self.assertIn(b"<00> <FF>", stream)
        self.assertIn(b"1 beginbfchar\n<52> <2265>\nendbfchar", stream)

    def test_accepts_a_separate_verified_single_code_prime(self):
        document = FontDocument()
        document.fonts[1]["FirstChar"] = document.fonts[1]["LastChar"] = ("int", "48")
        known = {"VerifiedFont": (sha256(document.payload).hexdigest(), 0x30, "′")}
        with patch.dict(pdf_glyph_unicode._VERIFIED_FONTS, known, clear=True):
            self.assertEqual(pdf_glyph_unicode.repair_verified_font_unicode(document), 1)
        stream, = document.streams.values()
        self.assertIn(b"<30> <2032>", stream)


if __name__ == "__main__":
    unittest.main()
