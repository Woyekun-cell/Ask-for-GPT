"""Exercise draft repair and independent review without requesting a model."""

import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import paper_html_workflow as workflow


class PaperHTMLRecoveryTests(unittest.TestCase):
    def test_workbook_table_keeps_headers_cells_and_keyboard_access(self):
        source = {"supplementTables": {"workbook-1": {"name": "source.xlsx", "title": "Table S1",
                   "sheet": "Counts", "range": "A1:B3",
                   "rows": [["Gene", "P-value"], ["ab<c", "2.02e-24"], ["x", "12.34"]]}}}
        fragment = '<div data-paper-table="workbook-1"></div>'
        draft = {"supplement_tables": [{"ref": "workbook-1", "zh": "比较表达", "en": "Compare expression"}]}
        result = workflow.render_workbooks(fragment, draft, source)
        self.assertIn('tabindex="0" aria-labelledby="paper-sheet-workbook-1"', result)
        self.assertIn('<thead><tr><th scope="col">Gene</th><th scope="col">P-value</th></tr></thead>', result)
        self.assertIn('<tbody><tr><td>ab&lt;c</td><td class="numeric-cell">2.02e-24</td>', result)
        self.assertEqual(workflow.workbook_rows({"rows": [["2", "4"], ["3", "5"]]}),
                         '<tbody><tr><td class="numeric-cell">2</td><td class="numeric-cell">4</td></tr>'
                         '<tr><td class="numeric-cell">3</td><td class="numeric-cell">5</td></tr></tbody>')

    def test_figure_preview_is_bounded_and_uses_short_zoom_title(self):
        figure = workflow.figure_html(
            ([("AAAA", 1800, 400, 4)], "Figure 1. Exact source caption."),
            {"zh": "图 1 概述流程", "en": "Figure 1 outlines the workflow",
             "caption_zh": "图 1。作者的完整图注。", "panels": [{
                "label": "B–C", "title_zh": "比较两图", "title_en": "Compare two panels",
                "zh": "说明原图。", "en": "Read the original panels.",
            }]},
        )
        self.assertIn("--preview-width: 380px", figure)
        self.assertIn('<details class="panel-note" open>', figure)
        self.assertIn('class="panel-letter panel-group">B–C', figure)
        self.assertIn('data-figure-title="图 1" data-figure-title-en="Fig. 1"', figure)
        self.assertIn('<details class="original-figure-caption">', figure)
        self.assertIn('<p lang="en">Figure 1. Exact source caption.</p>', figure)
        self.assertIn('<p lang="zh-CN">图 1。作者的完整图注。</p>', figure)
        self.assertIn('<figcaption class="panel-notes"><p class="figure-caption">', figure)
        self.assertNotIn("Exact source caption.", figure.split("</button>", 1)[0])
        self.assertNotIn("PDF 4", figure)
        self.assertNotIn('class="figure-id"', figure)
        self.assertNotIn("Figure 1 outlines", figure)
        self.assertEqual(figure.count('class="figure-number"'), 2)
        self.assertIn('class="figure-number">图 1</span> 概述流程', figure)
        self.assertIn('class="figure-number">Fig. 1</span> outlines the workflow', figure)

    def test_figure_needs_a_chinese_legend_before_publishing(self):
        with self.assertRaisesRegex(ValueError, "caption_zh"):
            workflow.figure_html(([("AAAA", 250, 250, 2)], "Figure 1. Original source."),
                                 {"zh": "比较结果", "en": "The comparison"})

    def test_numeric_witness_uses_the_actual_contiguous_original(self):
        text = "The first input returned 3 pairs. The second input returned 38 pairs."
        document = {"texts": [{"orig": text}]}
        record = {"source": {"docling_ref": "#/texts/0", "text": "3 pairs; 38 pairs"}}
        workflow.restore_numeric_witnesses([record], document)
        self.assertEqual(record["source"]["text"], "3 pairs. The second input returned 38 pairs")
        missing = {"source": {"docling_ref": "#/texts/0", "text": "3 pairs; 39 pairs"}}
        workflow.restore_numeric_witnesses([missing], document)
        self.assertEqual(missing["source"]["text"], "3 pairs; 39 pairs")

    def test_bad_review_json_retries_review_with_same_source_and_draft(self):
        valid_review = {"status": "pass", "issues": []}
        model_input = {"source": {"sourceUnits": {}}, "draft": {"title": "Fixture"}}
        with patch.object(workflow, "command", side_effect=[
            json.dumps({"text": '{"status":"pass","issues":["still inconsistent"]}'}),
            json.dumps({"text": json.dumps(valid_review)}),
        ]) as command:
            result = workflow.model("model-helper", None, None, {}, "Audit", model_input, validate=workflow.review_issues)
        self.assertEqual(result, valid_review)
        first, second = [json.loads(call.kwargs["data"]) for call in command.call_args_list]
        self.assertEqual(json.loads(first["input"]), model_input)
        self.assertEqual(second["input"], first["input"])
        self.assertIn("required JSON", second["instructions"])

    def test_transient_model_timeout_retries_same_stage_once(self):
        with patch.object(workflow, "command", side_effect=[
            '{"error":"gpt_timeout"}', '{"text":"{\\"title\\":\\"Fixture\\"}"}',
        ]) as command:
            result = workflow.model("model-helper", None, None, {}, "Draft", {"sourceUnits": {}})
        self.assertEqual(result, {"title": "Fixture"})
        self.assertEqual(command.call_count, 2)
        self.assertEqual(command.call_args_list[0], command.call_args_list[1])

    def test_separate_supplement_legend_groups_multiple_image_crops(self):
        def record(ref, label, page, text="", bottom=400):
            return {"ref": ref, "label": label, "text": text, "provenance": [{
                "page_no": page, "bbox": {"l": 30, "r": 350, "t": 720, "b": bottom,
                                         "coord_origin": "BOTTOMLEFT"}
            }]}
        rows = [
            record("a", "picture", 2),
            record("b", "picture", 2),
            record("legend", "text", 3, "Figure S1. Details."),
            record("comment", "list_item", 3, "(A) Author's caption."),
        ]
        captions = workflow.figure_captions(rows, {2: {"name": "mmc1.pdf"}, 3: {"name": "mmc1.pdf"}})
        self.assertEqual(set(captions), {"a"})
        self.assertEqual(captions["a"]["caption"], "Figure S1. Details. (A) Author's caption.")
        self.assertEqual(len(captions["a"]["provenance"]), 2)

    def test_connection_failure_does_not_repeat_the_model_call(self):
        with patch.object(workflow, "command", return_value='{"error":"gpt_unavailable"}') as command:
            with self.assertRaisesRegex(workflow.PaperHTMLFailure, "^html_model_unavailable$"):
                workflow.model("model-helper", None, None, {}, "Draft", {})
        command.assert_called_once()

    def test_repeated_problems_are_repaired_before_any_output_is_approved(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            pdf = root / "input.pdf"
            pdf.write_bytes(b"%PDF-fixture")
            stages, calls = [], []

            def command(argv, work, env, error, **options):
                if options.get("browser_check"):
                    self.assertFalse(list(root.glob("*/verified-reader.html")))
                    return "browser verified"
                extraction = work / "extraction" / "fixture"
                extraction.mkdir(parents=True)
                (extraction / "provenance.json").write_text("{}")
                (extraction / "paper.json").write_text("{}")
                return json.dumps({"output_dir": str(extraction)})

            def model(_translator, _route, _work, _env, instructions, data, validate=None):
                calls.append(data)
                if validate:
                    result = ({"status": "repair", "issues": ["Qualify the comparison in results"]}
                              if data["draft"]["revision"] == 2 else {"status": "pass", "issues": []})
                    validate(result)
                    return result
                revision = data["draft"]["revision"] + 1 if "draft" in data else 0
                return {"revision": revision}

            html = "<!doctype html><html><p>Verified fixture</p></html>"
            source = {"sourceUnits": {}, "requiredCoverage": [], "figureRefs": []}
            with (
                patch.object(workflow, "load_paperlens", return_value=(root, "Draft", "Audit", None, None)),
                patch.object(workflow, "runtime", return_value=("python", "models", "node", {})),
                patch.object(workflow, "command", side_effect=command),
                patch.object(workflow, "model", side_effect=model),
                patch.object(workflow, "source_material", return_value=(source, {})),
                patch.object(workflow, "render_figures", return_value={}),
                patch.object(workflow, "build", side_effect=[
                    ValueError("Use the exact title"), ValueError("Repair the evidence link"), (html, {}), (html, {}),
                ]),
            ):
                output = workflow.run(pdf, root, pdf, None, stages.append)

            self.assertEqual(stages, [
                "extracting", "writing", "repairing", "repairing", "checking", "reviewing",
                "repairing", "checking", "reviewing",
            ])
            self.assertEqual([call["issues"] for call in calls if "issues" in call], [
                ["Use the exact title"], ["Repair the evidence link"], ["Qualify the comparison in results"],
            ])
            self.assertEqual(calls[-1]["previousReviewIssues"], ["Qualify the comparison in results"])
            self.assertEqual(output.read_text(), html)
            review = json.loads(output.with_name("review.json").read_text())
            self.assertEqual(review["semanticReview"], {"status": "pass", "issues": []})
