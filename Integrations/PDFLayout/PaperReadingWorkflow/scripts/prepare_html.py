"""Assemble a Visual Explainer source file or finalize its offline render."""

import argparse
import re
from html import escape
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlsplit


TEMPLATE = Path(__file__).resolve().parents[1] / "assets" / "reader.src.html"
VOID_TAGS = set("area base br col embed hr img input link meta param source track wbr".split())
FONT_HOSTS = {"fonts.googleapis.com", "fonts.gstatic.com"}
CSS_URL = re.compile(r"""url\(\s*(['"]?)(.*?)\1\s*\)""", re.IGNORECASE | re.DOTALL)
CSP = (
    "default-src 'none'; img-src data: blob:; style-src 'unsafe-inline'; "
    "script-src 'unsafe-inline'; font-src data:; base-uri 'none'; form-action 'none'"
)


class SectionParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.stack = []
        self.sections = {}

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        if not self.stack and tag in {"header", "section", "article"} and "data-nav" in attributes:
            anchor = attributes.get("id", "")
            if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]*", anchor):
                raise ValueError("Each navigation section needs a stable ASCII id, such as methods-2")
            if anchor in self.sections:
                raise ValueError(f"Duplicate navigation section id: {anchor}")
            zh = (attributes.get("data-nav") or "").strip()
            en = (attributes.get("data-nav-en") or zh).strip()
            if not zh:
                raise ValueError(f"Empty data-nav label on {anchor}")
            self.sections[anchor] = (zh, en)
        if tag not in VOID_TAGS:
            self.stack.append(tag)

    def handle_endtag(self, tag):
        if tag in self.stack:
            index = len(self.stack) - 1 - self.stack[::-1].index(tag)
            del self.stack[index:]


class OfflineParser(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.line_starts = [0] + [match.end() for match in re.finditer("\n", source)]
        self.font_links = []
        self.problems = []
        self.in_style = False
        self.policies = []

    def check_url(self, value, where):
        if not value.strip().lower().startswith(("data:", "blob:", "#")):
            self.problems.append(f"{where} still refers to {value[:120]!r}")

    def check_css(self, css, where):
        if re.search(r"@import\b", css, re.IGNORECASE):
            self.problems.append(f"{where} has an @import; inline that stylesheet")
        for match in CSS_URL.finditer(css):
            self.check_url(match[2], f"{where} url()")

    def handle_starttag(self, tag, attrs):
        attributes = dict(attrs)
        line, column = self.getpos()
        where = f"<{tag}> at line {line}"
        if tag == "link":
            href = attributes.get("href") or ""
            if urlsplit(href).hostname in FONT_HOSTS:
                start = self.line_starts[line - 1] + column
                self.font_links.append((start, start + len(self.get_starttag_text())))
                return
        if tag == "style":
            self.in_style = True
        if tag == "meta" and (attributes.get("http-equiv") or "").lower() == "content-security-policy":
            self.policies.append(attributes.get("content"))
        if tag == "link" and "data-ve-kit" in attributes:
            self.problems.append(f"{where} still has data-ve-kit; run the Visual Explainer renderer first")
        if "srcset" in attributes:
            self.problems.append(f"{where} has srcset; use a single inline image src")
        for name in ("src", "poster", "data-full-src"):
            if attributes.get(name):
                self.check_url(attributes[name], f"{where} {name}")
        if tag in {"link", "use", "image", "feimage", "script"}:
            for name in ("href", "xlink:href"):
                if attributes.get(name):
                    self.check_url(attributes[name], f"{where} {name}")
        if tag == "object" and attributes.get("data"):
            self.check_url(attributes["data"], f"{where} data")
        if attributes.get("style"):
            self.check_css(attributes["style"], f"{where} style")

    def handle_endtag(self, tag):
        if tag == "style":
            self.in_style = False

    def handle_data(self, data):
        if self.in_style:
            self.check_css(data, f"<style> at line {self.getpos()[0]}")


def prepare(content, title, description):
    sections = SectionParser()
    sections.feed(content)
    sections.close()
    if not sections.sections:
        raise ValueError("The fragment needs a top-level section or header with id and data-nav")
    links = []
    for anchor, (zh, en) in sections.sections.items():
        labels = (
            f'<span class="language-pair"><span lang="zh-CN">{escape(zh)}</span>'
            f'<span lang="en">{escape(en)}</span></span>'
        )
        links.append(f'<a href="#{anchor}">{labels}</a>')
    fields = {
        "TITLE": escape(title),
        "DESCRIPTION": escape(description, quote=True),
        "FIRST_SECTION": next(iter(sections.sections)),
        "NAV": "\n".join(links),
        "CONTENT": content,
    }
    return re.sub(
        r"%%([A-Z_]+)%%",
        lambda match: fields[match[1]],
        TEMPLATE.read_text(encoding="utf-8"),
    )


def make_offline(document):
    parser = OfflineParser(document)
    parser.feed(document)
    parser.close()
    if parser.problems:
        raise ValueError("Offline asset check failed:\n  " + "\n  ".join(parser.problems))
    for start, end in reversed(parser.font_links):
        document = document[:start] + document[end:]
    if parser.policies:
        if parser.policies != [CSP]:
            raise ValueError("The rendered HTML has a different Content-Security-Policy")
        return document
    meta = f'<meta http-equiv="Content-Security-Policy" content="{CSP}">'
    document, count = re.subn(
        r"<head\b[^>]*>",
        lambda match: match[0] + "\n  " + meta,
        document,
        count=1,
        flags=re.IGNORECASE,
    )
    if not count:
        raise ValueError("The rendered HTML needs a head element")
    return document


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    inputs = parser.add_mutually_exclusive_group(required=True)
    inputs.add_argument("--content", type=Path, help="Bilingual article HTML fragment")
    inputs.add_argument("--offline", type=Path, help="Completed Visual Explainer render")
    parser.add_argument("--title", help="Page title, required with --content")
    parser.add_argument("--description", default="交互式双语论文精读")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.content and (not args.title or not args.output.name.endswith(".src.html")):
        parser.error("--content requires --title and a .src.html output")
    try:
        source = (args.content or args.offline).read_text(encoding="utf-8")
        result = prepare(source, args.title, args.description) if args.content else make_offline(source)
        args.output.write_text(result, encoding="utf-8")
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(args.output.resolve())


if __name__ == "__main__":
    main()
