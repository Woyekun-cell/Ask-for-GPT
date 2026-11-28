import hashlib
from http.client import HTTPConnection
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import threading
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import paper_html_jobs
import paper_html_workflow
from server import JobManager, create_server

ROUTE = paper_html_jobs.PAPER_HTML_UPLOAD
TOKEN = "a" * 64
ORIGIN = "chrome-extension://" + "a" * 32
WORKFLOW = """
import json
import time

def run(input_pdf, directory, translator, model_route, report):
    report("extracting")
    kind = input_pdf.read_bytes()
    if kind == b"%PDF-timeout":
        time.sleep(60)
    if kind == b"%PDF-rejected":
        report("reviewing")
        raise ValueError("html_review_failed")
    if kind == b"%PDF-repair":
        report("writing")
        report("reviewing")
        report("repairing")
        while not (directory / "resume").exists():
            time.sleep(.02)
        report("reviewing")
    if kind == b"%PDF-pause":
        while not (directory / "resume").exists():
            time.sleep(.02)
    time.sleep(.3)
    report("checking")
    model = json.loads(model_route.read_text())["model"]
    output = directory / "verified-reader.html"
    output.write_text(f"<!doctype html><html><body>{model}</body></html>")
    return output
"""


class PaperHTMLHTTPTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.model_route = root / "model-route.json"
        self.set_model("pinned-model")
        self.manager = JobManager(root / "cache", Path(sys.executable), model_route_file=self.model_route)
        self.html = self.manager.paper_html_jobs
        worker = root / "paper_html_jobs.py"
        shutil.copyfile(ROOT / worker.name, worker)
        (root / "paper_html_workflow.py").write_text(WORKFLOW)
        worker_patch = patch.object(paper_html_jobs, "__file__", str(worker))
        worker_patch.start()
        self.addCleanup(worker_patch.stop)
        env_patch = patch.dict(os.environ, {"PYTHONPATH": str(ROOT)})
        env_patch.start()
        self.addCleanup(env_patch.stop)
        self.server = create_server(self.manager, TOKEN, port=0, extension_origin=ORIGIN)
        self.thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": .02})
        self.thread.start()
        self.addCleanup(self.shutdown)

    def shutdown(self):
        self.server.shutdown()
        self.manager.shutdown()
        self.server.server_close()
        self.thread.join(2)

    def set_model(self, model):
        self.model_route.write_text(json.dumps({"cliPath": "/native-codex", "model": model, "reasoningEffort": "high"}))
        self.model_route.chmod(0o600)

    def request(self, method, path, body=None, **overrides):
        port = self.server.server_address[1]
        conn = HTTPConnection("127.0.0.1", port, timeout=4)
        headers = {"Host": f"127.0.0.1:{port}", "Authorization": f"Bearer {TOKEN}"}
        if body is not None:
            headers["Content-Type"] = "application/pdf"
        headers.update(overrides)
        try:
            conn.request(method, path, body=body, headers=headers)
            response = conn.getresponse()
            return response.status, response.read(), dict(response.getheaders())
        finally:
            conn.close()

    def start(self, variant=b"verified"):
        status, body, _ = self.request("POST", ROUTE, b"%PDF-" + variant)
        self.assertEqual(status, 202, body)
        value = json.loads(body)
        self.assertEqual(value["state"], "queued")
        return f"{ROUTE}/{value['id']}", self.html.root / value["id"]

    def wait_for(self, path, condition):
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            status, body, _ = self.request("GET", path)
            self.assertEqual(status, 200, body)
            state = json.loads(body)
            if condition(state):
                return state
            time.sleep(.02)
        self.fail(f"Paper HTML did not reach expected state: {state}")

    def test_model_is_snapshot_and_output_is_private_and_checksum_sealed(self):
        path, directory = self.start()
        self.set_model("new-model")
        self.assertEqual(self.request("GET", path + "/output")[0], 409)
        self.assertEqual(self.request("POST", ROUTE, b"%PDF-busy")[0], 409)
        self.wait_for(path, lambda state: state.get("stage") == "extracting")
        result = self.wait_for(path, lambda state: state["state"] == "complete")
        self.assertNotIn("limitSeconds", result)
        self.assertGreaterEqual(result["elapsedSeconds"], 0)
        self.assertNotIn("_started", result)
        status, data, headers = self.request("GET", path + "/output")
        self.assertEqual(status, 200)
        self.assertIn(b"pinned-model", data)
        self.assertNotIn(b"new-model", data)
        self.assertEqual(hashlib.sha256(data).hexdigest(), result["sha256"])
        self.assertEqual(len(data), result["bytes"])
        self.assertEqual(headers["Content-Type"], "text/html; charset=utf-8")
        self.assertEqual(headers["Cache-Control"], "no-store")
        self.assertIn("sandbox", headers["Content-Security-Policy"])
        self.assertEqual(sorted(p.name for p in directory.iterdir()), ["approved.html"])
        output = directory / "approved.html"
        if not paper_html_jobs.platform.IS_WINDOWS:
            self.assertEqual(output.stat().st_mode & 0o777, 0o600)
        output.write_bytes(data.replace(b"pinned-model", b"unsafe-model"))
        self.assertEqual(self.request("GET", path + "/output")[0], 404)

    def test_upload_keeps_original_pdf_and_supplement_file_boundaries(self):
        status, data, _ = self.request("GET", ROUTE + "/capabilities")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(data), {"supplementUpload": 1})
        pdf, extra = b"%PDF-pause", b"%PDF-supplement"
        manifest = [{"name": "mmc1.pdf", "title": "补图 S1", "bytes": len(extra)}]
        def upload():
            return self.request("POST", ROUTE, pdf + extra, **{"X-AskGPT-Supplements": quote(json.dumps(manifest))})
        manifest[0]["name"] = "../mmc1.pdf"
        self.assertEqual(upload()[0], 400)
        manifest[0]["name"] = "mmc1.pdf"
        status, data, _ = upload()
        self.assertEqual(status, 202, data)
        work = self.html.root / json.loads(data)["id"] / "work"
        self.assertEqual((work / "input.pdf").read_bytes(), pdf)
        self.assertEqual((work / "supplements/0.pdf").read_bytes(), extra)
        self.assertEqual(json.loads((work / "supplements/manifest.json").read_text()), {"files": manifest})
        (work / "resume").touch()

    def test_review_failure_is_not_downloadable_and_releases_worker(self):
        path, directory = self.start(b"rejected")
        state = self.wait_for(path, lambda state: state["state"] == "failed")
        self.assertEqual(state["error"], "html_review_failed")
        self.assertEqual(set(state["phaseTimingsMs"]), {"extracting", "reviewing"})
        self.assertEqual(self.request("GET", path + "/output")[0], 409)
        self.assertFalse(directory.exists())
        self.start()

    def test_repair_reports_a_compatible_stage_and_retains_phase_timings(self):
        path, directory = self.start(b"repair")
        state = self.wait_for(path, lambda state: state.get("phase") == "repairing")
        self.assertEqual(state["stage"], "reviewing")
        completed = state["phaseTimingsMs"]
        self.assertEqual(set(completed), {"extracting", "writing", "reviewing"})
        (directory / "work/resume").touch()
        final = self.wait_for(path, lambda state: state["state"] == "complete")
        self.assertEqual(set(final["phaseTimingsMs"]), {*completed, "repairing", "checking"})
        for phase, duration in completed.items():
            self.assertGreaterEqual(final["phaseTimingsMs"][phase], duration)
        self.assertEqual(json.loads(self.request("GET", path)[1]), final)

    def test_job_can_finish_and_publish_after_the_former_deadline(self):
        clock = [0]
        with patch.object(paper_html_jobs, "time", SimpleNamespace(monotonic=lambda: clock[0])):
            path, directory = self.start(b"pause")
            self.wait_for(path, lambda state: state.get("stage") == "extracting")
            clock[0] = 3600
            state = self.wait_for(path, lambda state: state["elapsedSeconds"] == 3600)
            self.assertEqual(state["state"], "running")
            self.assertEqual(self.request("GET", path + "/output")[0], 409)
            (directory / "work/resume").touch()
            result = self.wait_for(path, lambda state: state["state"] == "complete")
            self.assertEqual(result["elapsedSeconds"], 3600)
            self.assertEqual(self.request("GET", path + "/output")[0], 200)
        self.assertEqual({p.name for p in directory.iterdir()}, {"approved.html"})

    def test_shutdown_terminates_active_work_and_removes_spool(self):
        path, directory = self.start(b"timeout")
        self.wait_for(path, lambda state: state.get("stage") == "extracting")
        self.html.shutdown()
        self.assertFalse(directory.exists())
        self.assertFalse(self.html.thread.is_alive())
        self.assertEqual(self.request("POST", ROUTE, b"%PDF-test")[0], 503)

    def test_origin_auth_input_and_path_are_held_at_boundary(self):
        status, _, headers = self.request("POST", ROUTE, b"%PDF-test", Origin=ORIGIN)
        self.assertEqual(status, 403)
        self.assertNotIn("Access-Control-Allow-Origin", headers)
        self.assertEqual(self.request("OPTIONS", ROUTE, Origin=ORIGIN)[0], 403)
        self.assertEqual(self.request("POST", ROUTE, b"%PDF-test", Authorization="Bearer invalid")[0], 401)
        self.assertEqual(self.request("POST", ROUTE, b"abcdef")[0], 400)
        self.assertEqual(self.request("POST", ROUTE, b"%PDF-test", **{"Content-Type": "text/plain"})[0], 415)
        self.assertEqual(self.request("POST", ROUTE, b"%PDF-test",
            **{"Content-Length": str(paper_html_jobs.MAX_PAPER_HTML_PDF_BYTES + 1)})[0], 413)
        self.assertEqual(self.request("GET", ROUTE + "/../../secret/output")[0], 404)
        self.assertEqual(self.request("GET", ROUTE + "/" + "a" * 32 + "/output")[0], 404)
        self.model_route.write_text('{"invalid": true}')
        self.assertEqual(self.request("POST", ROUTE, b"%PDF-test")[0], 503)
        self.assertEqual(list(self.html.root.iterdir()), [])


class PaperHTMLWorkflowTests(unittest.TestCase):
    def test_model_source_excludes_bibliography_and_administrative_sections(self):
        workflow = paper_html_workflow
        contents = [
            ("section_header", "Results"),
            ("text", "The observers recorded four events."),
            ("section_header", "References"),
            ("list_item", "A reference entry."),
            ("section_header", "Lee et al."),
            ("list_item", "Another reference after the running header."),
            ("section_header", "Appendix A: Measurements"),
            ("text", "Original sampling details."),
            ("text", "Author contributions: Sample author roles."),
            ("section_header", "Competing interest statement"),
            ("text", "The authors disclosed nothing."),
            ("section_header", "Appendix B: Control"),
            ("text", "The control design is still available."),
        ]
        records = [
            {"ref": f"#/texts/{index}", "label": label, "text": text,
             "provenance": [{"page_no": 1}]}
            for index, (label, text) in enumerate(contents)
        ]
        with (
            patch.object(workflow.bundled_evidence, "source_order", return_value={r["ref"]: i for i, r in enumerate(records)}),
            patch.object(workflow.bundled_evidence, "get_source", side_effect=lambda _, ref: records[int(ref.split("/")[-1])]),
        ):
            source, _ = workflow.source_material({}, {"records": records}, workflow.bundled_evidence)
        self.assertEqual(list(source["sourceUnits"]), [
            "#/texts/0", "#/texts/1", "#/texts/6", "#/texts/7", "#/texts/11", "#/texts/12",
        ])
        self.assertEqual(source["requiredCoverage"], ["#/texts/0"])

    def test_front_hints_prefer_the_article_title_after_a_recognizable_wrapper(self):
        rows = [
            (1, "section_header", 450, "to sound Listening"),
            (1, "text", 450, "Access the most recent version of this article"),
            (1, "text", 450, "To subscribe to this journal"),
            (2, "section_header", 470, "Listening to sound"),
            (2, "text", 450, "Casey Lee"),
            (2, "text", 450, "The author abstract."),
            (2, "text", 190, "[Supplemental material is available for this article.]"),
            (2, "text", 230, "The article introduction."),
        ]
        texts, records = [], []
        for index, (page, label, width, text) in enumerate(rows):
            ref = f"#/texts/{index}"
            positions = [{"page_no": page, "bbox": {"l": 60, "r": 60 + width}}]
            texts.append({"orig": text, "prov": positions})
            records.append({"ref": ref, "label": label, "text": text, "provenance": positions})
        document = {"texts": texts, "body": {"children": [{"$ref": r["ref"]} for r in records]},
                    "pages": {"2": {"size": {"width": 612}}}}
        verify = paper_html_workflow.bundled_evidence
        source, _ = paper_html_workflow.source_material(document, {"records": records}, verify)
        self.assertEqual(source["articleFront"],
                         {"pdfPage": 2, "titleRef": "#/texts/3", "abstractRefs": ["#/texts/5"]})
        self.assertEqual(source["requiredCoverage"], ["#/texts/3"])
        self.assertNotIn("#/texts/0", source["sourceUnits"])
        records[-1]["provenance"][0]["bbox"]["r"] = 490
        source, _ = paper_html_workflow.source_material(document, {"records": records}, verify)
        self.assertEqual(source["articleFront"], {"pdfPage": 2, "titleRef": "#/texts/3"})
        texts[2]["orig"] = "An ordinary article page"
        source, _ = paper_html_workflow.source_material(document, {"records": records}, verify)
        self.assertNotIn("articleFront", source)

    def test_repair_and_second_audit_run_without_time_constraints(self):
        workflow = paper_html_workflow
        calls = []
        stages = []

        def extract(argv, *args, **kwargs):
            self.assertNotIn("timeout", kwargs)
            if kwargs.get("browser_check"):
                return "PaperLens browser check passed"
            directory = Path(argv[3]) / "digest"
            directory.mkdir(parents=True)
            for name in ("paper.json", "provenance.json"):
                (directory / name).write_text("{}")
            return json.dumps({"output_dir": str(directory)})

        def model(*args, validate=None):
            calls.append(args[-2])
            reply = [
                {},
                {"status": "repair", "issues": ["Check claim against source."]},
                {},
                {"status": "pass", "issues": []},
            ][len(calls) - 1]
            if validate:
                validate(reply)
            return reply

        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            source = directory / "paper.pdf"
            source.write_bytes(b"%PDF-test")
            with (
                patch.object(workflow, "load_paperlens",
                             return_value=(Path("/fixture/paperlens"), "Current PaperLens rule.",
                                           "Current PaperLens rule.", None, None)),
                patch.object(workflow, "runtime", return_value=(Path(sys.executable), directory, "node", {})),
                patch.object(workflow, "command", side_effect=extract),
                patch.object(workflow, "source_material", return_value=({}, {})),
                patch.object(workflow, "render_figures", return_value={}),
                patch.object(workflow, "build", return_value=("<!doctype html>", {})),
                patch.object(workflow, "model", side_effect=model),
            ):
                result = workflow.run(source, directory, Path(sys.executable), None, stages.append)
            self.assertEqual(result.name, "verified-reader.html")
            self.assertEqual(result.read_text(), "<!doctype html>")
        self.assertEqual(len(calls), 4)
        self.assertTrue(all(prompt.startswith("Current PaperLens rule.") for prompt in calls))
        self.assertEqual(stages, ["extracting", "writing", "checking", "reviewing", "repairing", "checking", "reviewing"])


if __name__ == "__main__":
    unittest.main()
