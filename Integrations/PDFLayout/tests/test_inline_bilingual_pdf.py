import hashlib
import json
from pathlib import Path
import sys
import tempfile
import unittest

import pymupdf

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from inline_bilingual_pdf import build_inline_bilingual


class InlineBilingualTests(unittest.TestCase):
    def make_input(self, directory):
        source_path = directory / "source.pdf"
        target_path = directory / "target.pdf"
        rows = []
        with pymupdf.open() as source, pymupdf.open() as target:
            for index in range(3):
                source_page, target_page = source.new_page(), target.new_page()
                rows.append({"sourcePage": index, "outputPage": index, "paragraphs": []})
                if index == 2:
                    source_page.insert_text((48, 72), "References", fontname="hebo")
                    source_page.insert_text((48, 105), "1. Miller, A. Prior measurements (2023).")
                    target_page.insert_text((48, 72), "参考文献", fontname="china-s")
                    continue
                for number, y in enumerate((75, 210)):
                    text = f"Evidence paragraph {number + 1} on page {index + 1}."
                    translated = f"第{index + 1}页的第{number + 1}段证据和详细结果。"
                    source_page.insert_text((48, y), text)
                    target_page.insert_text((48, y), translated, fontname="china-s")
                    matrix = ~source_page.transformation_matrix
                    rows[-1]["paragraphs"].append({
                        "id": str(number),
                        "source": {"text": text, "rects": [list(rect * matrix) for rect in source_page.search_for(text)]},
                        "target": {"text": translated, "rects": []},
                    })
            source.save(source_path)
            target.save(target_path)
        alignment = {
            "schema": 1, "coordinateSpace": "pdf", "pageCount": 3, "sourcePages": [0, 1, 2],
            "sourceSHA256": hashlib.sha256(source_path.read_bytes()).hexdigest(),
            "targetSHA256": hashlib.sha256(target_path.read_bytes()).hexdigest(),
            "pages": rows,
        }
        return source_path, target_path, alignment

    def test_output_page_index_is_independent_of_inserted_bands(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder)
            source, target, alignment = self.make_input(directory)
            plan, output = directory / "alignment.json", directory / "output.pdf"
            plan.write_text(json.dumps(alignment), encoding="utf-8")
            result = build_inline_bilingual(source, target, plan, output)
            self.assertGreater(len(result["pages"][0]["bands"]), 1)
            self.assertEqual([row["outputPage"] for row in result["pages"]], [0, 1, 2])
            with pymupdf.open(output) as pdf:
                self.assertEqual(len(pdf), 3)
                self.assertIn("Evidence paragraph 1", pdf[0].get_text())
                self.assertIn("段证据", pdf[0].get_text())
                self.assertIn("Prior measurements", pdf[2].get_text())
                self.assertNotIn("参考文献", pdf[2].get_text())

    def test_missing_alignment_keeps_cached_pages_usable_in_both_orders(self):
        with tempfile.TemporaryDirectory() as folder:
            directory = Path(folder)
            source, target, alignment = self.make_input(directory)
            for row in alignment["pages"]:
                row["paragraphs"] = []
            plan, output = directory / "alignment.json", directory / "output.pdf"
            plan.write_text(json.dumps(alignment), encoding="utf-8")
            for order in ("source-first", "target-first"):
                with self.subTest(order=order):
                    result = build_inline_bilingual(source, target, plan, output, order=order)
                    self.assertEqual([row["paired"] for row in result["pages"]], [True, True, False])
                    first = result["pages"][0]
                    top = first["bands"][0]["outputTop"]
                    self.assertEqual(top, 0 if order == "source-first" else first["sourceHeight"] + 8)
                    with pymupdf.open(output) as pdf:
                        original = pdf[0].search_for("Evidence paragraph 1")[0]
                        translated = pdf[0].search_for("证据和详细结果")[0]
                        self.assertEqual(original.y0 < translated.y0, order == "source-first")
                        self.assertIn("References", pdf[2].get_text())
                        self.assertNotIn("参考文献", pdf[2].get_text())


if __name__ == "__main__":
    unittest.main()
