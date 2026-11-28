from pathlib import Path
import sys
import tempfile
import unittest

import pymupdf

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from pdf_back_matter import back_matter_regions, in_back_matter
from worker import collect_source_context


class BackMatterTests(unittest.TestCase):
    def marked(self, document, regions, page, line):
        boxes = document[page].search_for(line)
        self.assertTrue(boxes, line)
        matrix = ~document[page].transformation_matrix
        return all(in_back_matter(box * matrix, regions.get(page, ())) for box in boxes)

    def test_mixed_page_and_gapped_neighbours_keep_only_body_as_context(self):
        with tempfile.TemporaryDirectory() as directory, pymupdf.open() as doc:
            cover = doc.new_page()
            cover.insert_text((45, 90), "References")
            cover.insert_text((45, 110), "Browse cited works on the publisher website.")
            body = doc.new_page()
            body.insert_text((55, 122), "Funding", fontname="hebo")
            body.insert_text((55, 143), "An external organisation supported this publication.")
            body.insert_text((55, 188), "Methods", fontname="hebo")
            body.insert_text((55, 209), "This material is ordinary body prose before the bibliography.")
            body.insert_text((55, 285), "References", fontname="hebo")
            body.insert_text((55, 315), "1. Smith, A. A description of previous work (2023).")
            body.insert_text((330, 108), "2. Kaur, K. Work on measurements (2021).", fontsize=9)
            end = doc.new_page()
            end.insert_text((55, 110), "Peer review information")
            doc.new_page().insert_text((55, 90), "Supplementary pages stay in their original language.")
            regions = back_matter_regions(doc)
            self.assertEqual(set(regions), {1, 2, 3})
            self.assertFalse(self.marked(doc, regions, 1, "ordinary body prose"))
            self.assertTrue(self.marked(doc, regions, 1, "organisation supported"))
            self.assertTrue(self.marked(doc, regions, 1, "Work on measurements"))
            self.assertIsNone(regions[2])
            self.assertIsNone(regions[3])
            original = Path(directory) / "document.pdf"
            doc.save(original)
            context = collect_source_context(original, [0, 2, 3])
            self.assertIn("ordinary body prose", context[0]["after"])
            self.assertNotIn("organisation supported", context[0]["after"])
            self.assertNotIn("description of previous work", context[0]["after"])
            self.assertEqual(context[3]["before"], "")

    def test_unlabelled_numbered_bibliography_starts_at_first_reference(self):
        with pymupdf.open() as doc:
            page = doc.new_page()
            page.insert_text((55, 100), "A numbered list without author initials is still body prose.")
            for index, text in enumerate(("1. First sample", "2. Second sample", "3. Third sample")):
                page.insert_text((55, 135 + 22 * index), text)
            for index, author in enumerate(("Smith, A.", "Kaur, K.", "Jones, M."), 1):
                y = 300 + 34 * index
                page.insert_text((55, y), f"{index}.")
                page.insert_text((75, y), f"{author} A short journal article (2020).")
            doc.new_page().insert_text((55, 95), "Continuation of the previous bibliography.")
            regions = back_matter_regions(doc)
            self.assertFalse(self.marked(doc, regions, 0, "Second sample"))
            self.assertTrue(self.marked(doc, regions, 0, "Smith, A."))
            self.assertIsNone(regions[1])
