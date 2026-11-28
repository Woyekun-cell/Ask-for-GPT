#!/usr/bin/env python3
"""Extract a local PDF with Docling and reuse a verified, content-addressed export."""

import argparse
import hashlib
import json
import logging
import os
from importlib.metadata import PackageNotFoundError, version
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


CACHE_SCHEMA = 1
EXIT_PARTIAL = 2


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open("rb") as file:
        for chunk in iter(lambda: file.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def digest_json(value):
    payload = json.dumps(value, sort_keys=True, ensure_ascii=False).encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def distribution_versions():
    versions = {}
    for name in ("docling", "docling-slim", "docling-core", "docling-parse"):
        try:
            versions[name] = version(name)
        except PackageNotFoundError:
            if name == "docling":
                raise ValueError("Use the Python interpreter from a local Docling environment.") from None
    return versions


def model_snapshot(directory):
    files = []
    for path in sorted(directory.rglob("*")):
        if path.is_file():
            info = path.stat()
            files.append((path.relative_to(directory).as_posix(), info.st_size, info.st_mtime_ns))
    if not files:
        raise ValueError("The local Docling model directory is empty. Prefetch the official artifacts first.")
    return digest_json(files)


def local_ocr_settings(languages):
    executable = shutil.which("tesseract")
    if not executable:
        raise ValueError("--ocr requires a local Tesseract executable and installed language data.")
    info = subprocess.run([executable, "--version"], text=True, capture_output=True, check=True, timeout=10)
    listing = subprocess.run([executable, "--list-langs"], text=True, capture_output=True, check=True, timeout=10)
    installed = listing.stdout.splitlines()
    missing = [language for language in languages if language not in installed]
    if missing:
        raise ValueError("Tesseract language data missing: " + ", ".join(missing))
    return {
        "command": executable,
        "version": info.stdout.splitlines()[0],
        "languages": languages,
        "languages_listing": installed,
        "data_prefix": os.environ.get("TESSDATA_PREFIX", ""),
    }


def verified_cache(directory, key):
    try:
        manifest = json.loads((directory / "provenance.json").read_text(encoding="utf-8"))
        files = manifest["output_sha256"]
        if manifest["cache_key"] != key or digest_json(manifest["fingerprint"]) != key:
            raise ValueError("cache key mismatch")
        if manifest["status"] not in {"success", "partial_success"}:
            raise ValueError("unexpected extraction status")
        if manifest["source_sha256"] != manifest["fingerprint"]["source_sha256"]:
            raise ValueError("source fingerprint mismatch")
        if len(manifest["pages"]) != manifest["page_count"] or not isinstance(manifest["missing_pages"], list):
            raise ValueError("invalid page coverage")
        if not {"paper.md", "paper.json"}.issubset(files):
            raise ValueError("missing export files")
        tables = {record["csv"] for record in manifest["records"] if "csv" in record}
        if set(files) != {"paper.md", "paper.json"} | tables:
            raise ValueError("table export inventory mismatch")
        for name, expected in files.items():
            if Path(name).name != name or sha256_file(directory / name) != expected:
                raise ValueError(f"export fingerprint mismatch: {name}")
        return manifest
    except (OSError, ValueError, TypeError, KeyError) as error:
        raise ValueError(f"Invalid extraction cache at {directory}: {error}. Use a fresh cache directory.") from error


def extract(pdf, models, temp, threads, ocr):
    os.environ["HF_HUB_OFFLINE"] = "1"
    os.environ["TRANSFORMERS_OFFLINE"] = "1"
    os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"
    from docling.datamodel.accelerator_options import AcceleratorDevice, AcceleratorOptions
    from docling.datamodel.base_models import InputFormat
    from docling.datamodel.pipeline_options import PdfPipelineOptions, TesseractCliOcrOptions
    from docling.document_converter import DocumentConverter, PdfFormatOption
    from docling_core.types.doc import PictureItem, TableItem, TextItem

    options = PdfPipelineOptions(
        artifacts_path=models,
        accelerator_options=AcceleratorOptions(device=AcceleratorDevice.CPU, num_threads=threads),
        do_ocr=bool(ocr),
        do_table_structure=True,
        do_code_enrichment=False,
        do_formula_enrichment=False,
        enable_remote_services=False,
        allow_external_plugins=False,
        generate_page_images=False,
        generate_picture_images=False,
    )
    if ocr:
        options.ocr_options = TesseractCliOcrOptions(
            tesseract_cmd=ocr["command"], lang=ocr["languages"], force_full_page_ocr=True
        )
    converter = DocumentConverter(format_options={InputFormat.PDF: PdfFormatOption(pipeline_options=options)})
    result = converter.convert(pdf, raises_on_error=False)
    docling_status = result.status.value
    errors = [str(error.error_message) for error in result.errors]
    if docling_status not in {"success", "partial_success"}:
        reason = "; ".join(errors[:3]) or "no converted pages"
        raise ValueError(f"Docling returned {docling_status}: {reason}")
    document = result.document
    pages = sorted(document.pages)
    if not pages:
        raise ValueError("Docling returned no converted pages.")

    (temp / "paper.md").write_text(document.export_to_markdown(), encoding="utf-8")
    document.save_as_json(temp / "paper.json")
    records = []
    text_pages = set()
    tables = 0
    for item, level in document.iterate_items():
        if not isinstance(item, (TextItem, PictureItem, TableItem)):
            continue
        record = {
            "ref": item.self_ref,
            "label": item.label.value,
            "level": level,
            "provenance": [source.model_dump(mode="json") for source in item.prov],
        }
        if isinstance(item, TextItem):
            record["text"] = item.text
            if item.text.strip() and record["label"] not in {"page_header", "page_footer"}:
                text_pages.update(source.page_no for source in item.prov)
        else:
            record["caption"] = item.caption_text(document)
        if isinstance(item, TableItem):
            tables += 1
            csv = f"table-{tables}.csv"
            item.export_to_dataframe(doc=document).to_csv(temp / csv, index=False)
            record.update(csv=csv, rows=item.data.num_rows, columns=item.data.num_cols)
        records.append(record)

    expected = getattr(result.input, "page_count", None)
    missing = sorted(set(range(1, (expected or max(pages)) + 1)) - set(pages))
    status = "partial_success" if docling_status == "partial_success" or missing or not text_pages else "success"
    return {
        "status": status,
        "docling_status": docling_status,
        "page_count": len(pages),
        "expected_pages": expected,
        "pages": pages,
        "missing_pages": missing,
        "pages_without_body_text": sorted(set(pages) - text_pages),
        "errors": errors,
        "records": records,
    }


def report(directory, manifest, cache_hit):
    summary = {key: manifest[key] for key in ("status", "cache_key", "source_sha256", "page_count", "missing_pages")}
    summary.update(output_dir=str(directory), cache_hit=cache_hit)
    print(json.dumps(summary, ensure_ascii=False))
    if manifest["status"] == "partial_success":
        print("Review the page coverage in provenance.json before using this extraction as evidence.", file=sys.stderr)
        return EXIT_PARTIAL
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pdf", type=Path, help="Local source PDF, opened read-only")
    parser.add_argument("cache", type=Path, help="Extraction cache root")
    parser.add_argument("--models", required=True, type=Path, help="Pre-fetched official Docling artifacts")
    parser.add_argument("--ocr", action="store_true", help="Use local Tesseract full-page OCR for scanned PDFs")
    parser.add_argument("--ocr-language", action="append", help="Installed Tesseract language code, repeatable (default eng)")
    parser.add_argument("--threads", type=int, default=3, help="CPU threads (default 3)")
    args = parser.parse_args()
    if args.threads < 1:
        parser.error("--threads must be positive")
    if args.ocr_language and not args.ocr:
        parser.error("--ocr-language requires --ocr")
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    try:
        pdf = args.pdf.resolve(strict=True)
        if not pdf.is_file() or pdf.suffix.lower() != ".pdf":
            raise ValueError("The source must be a local .pdf file.")
        models = args.models.resolve(strict=True)
        if not models.is_dir():
            raise ValueError("--models must point to a local directory of official Docling artifacts.")
        source_sha256 = sha256_file(pdf)
        versions = distribution_versions()
        ocr = local_ocr_settings(args.ocr_language or ["eng"]) if args.ocr else None
        fingerprint = {
            "schema": CACHE_SCHEMA,
            "source_sha256": source_sha256,
            "versions": versions,
            "model_artifacts_snapshot": model_snapshot(models),
            "options": {"device": "cpu", "threads": args.threads, "ocr": ocr, "table_structure": True},
        }
        key = digest_json(fingerprint)
        root = args.cache.resolve()
        target = root / key
        if target.exists():
            return report(target, verified_cache(target, key), cache_hit=True)

        root.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix=".extract-", dir=root) as temporary:
            scratch = Path(temporary)
            manifest = extract(pdf, models, scratch, args.threads, ocr)
            if sha256_file(pdf) != source_sha256:
                raise ValueError("The source PDF changed during conversion. Rerun against the final file.")
            manifest.update(
                cache_key=key,
                fingerprint=fingerprint,
                source_sha256=source_sha256,
                source_filename=pdf.name,
                docling=versions["docling"],
                docling_slim=versions.get("docling-slim"),
                output_sha256={path.name: sha256_file(path) for path in sorted(scratch.iterdir()) if path.is_file()},
            )
            (scratch / "provenance.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            try:
                scratch.rename(target)
            except OSError:
                if target.is_dir():
                    return report(target, verified_cache(target, key), cache_hit=True)
                raise
        return report(target, manifest, cache_hit=False)
    except (OSError, ValueError, ImportError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Extraction blocked: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
