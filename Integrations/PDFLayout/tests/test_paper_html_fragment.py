"""The model can supply PaperLens content without injecting active HTML."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from paper_html_fragment import normalize_reader_layout, render_evidence, render_evidence_locators, validate_fragment


class PaperHTMLFragmentTests(unittest.TestCase):
    def test_renders_language_specific_evidence_with_a_single_verifiable_original(self):
        placeholder = '<span data-paper-evidence="claim-one"></span>'
        evidence = {"id": "claim-one", "quote": "Threshold < 3.", "quote_zh": "阈值小于 3。",
                    "pdfPage": 4, "section": "Results", "section_zh": "结果"}
        result = render_evidence(f'<p>比较{placeholder}</p>', [evidence])
        self.assertIn('aria-controls="evidence-source-claim-one"', result)
        self.assertIn('lang="zh-CN">阈值小于 3。</span>', result)
        self.assertEqual(result.count('<q class="quote-text" lang="en">Threshold &lt; 3.</q>'), 1)
        self.assertIn('PDF 第 4 页 · 结果', result)
        self.assertIn('PDF p. 4 · Results', result)
        self.assertNotIn('Original quote', result)
        with self.assertRaisesRegex(ValueError, 'faithful Chinese translation'):
            render_evidence(placeholder, [{**evidence, "quote_zh": "English only"}])

    def test_accepts_paperlens_sections_evidence_tables_and_trusted_image_slots(self):
        validate_fragment('''
<header class="hero" id="paper" data-nav="论文">
  <h1><span lang="en" data-title-role="original">A &lt; B</span></h1>
</header>
<section id="abstract" class="paper-abstract" data-abstract-status="verified">
  <p class="abstract-copy" lang="en" data-abstract-role="original">Word &#60; 3.</p>
  <a href="#results">Read results</a>
</section>
<section id="results">
  <p><span class="evidence-anchor" data-evidence="e1"><button type="button" aria-controls="quote-1">Original</button>
  <span id="quote-1" class="evidence-quote" hidden><q lang="en">The original quote.</q></span></span></p>
  <details open><summary>Methods</summary><p>One<br/>Two</p></details>
  <div class="table-scroll" tabindex="0" role="region" aria-labelledby="table-title">
    <table><caption id="table-title">Results</caption><thead><tr><th scope="col">Result</th></tr></thead>
    <tbody><tr><td colspan="2">Results</td></tr></tbody></table>
  </div>
  <div data-paper-figure="#/pictures/0"></div>
</section>''')

    def test_rejects_active_tags_attributes_and_urls(self):
        for fragment in (
            '<p onClick="alert(1)">X</p>', '<section style="color:red">X</section>', '<img src="data:image/png;base64,AA">',
            '<script>alert(1)</script>', '<svg><script>alert(1)</script></svg>', '<link rel="prefetch" href="//example.org">',
            '<iframe srcdoc="X"></iframe>', '<a href="&#x6a;avascript:alert(1)">X</a>', '<a href="https://example.org/#ok">X</a>',
            '<a href="##double">X</a>', '<a href="#hello%20world">X</a>', '<button>X</button>',
            '<button type="submit">X</button>', '<p data-full-src="https://example.org/">X</p>',
        ):
            with self.subTest(fragment=fragment), self.assertRaises(ValueError):
                validate_fragment(fragment)

    def test_rejects_clobbering_malformed_markup_and_controls(self):
        for fragment in (
            '<p id="__proto__">X</p>', '<p id="constructor">X</p>', '<p id="reader">X</p>', '<p id="two spaces">X</p>',
            '<p id="same">X</p><div id="same">X</div>', '<p ID="one" id="two">X</p>', '<p class="bad&#x202e;rtl">X</p>',
            '<p data-constructor="no">X</p>', '<p title="&lt;p&gt;">X</p>', '<p title="line&#10;break">X</p>',
            '<p>Unclosed', '<p><em>wrong</p></em>', '<p/>', '<p>X</p><section', '<p>X < y</p>',
            '<!-- content --><p>X</p>', '<!DOCTYPE html><p>X</p>', '<?xml version="1.0"?><p>X</p>',
        ):
            with self.subTest(fragment=fragment), self.assertRaises(ValueError):
                validate_fragment(fragment)

    def test_renders_only_the_locator_text_from_manifest_metadata(self):
        fragment = '''
<p><span data-evidence="one"><button type="button" aria-controls="quote-one">Original</button>
<span id="quote-one" hidden><q lang="en">The exact excerpt &amp; punctuation.</q>
<small
  class="quiet quote-locator">PDF p. 91 &amp; wrong section</small></span></span>
<span data-evidence="two"><span class="quote-locator">PDF p. 98</span></span></p>'''
        records = [
            {'id': 'one', 'pdfPage': 3, 'printPage': 'e12', 'section': 'Methods & results',
             'figure': 'Fig. <2>', 'supplement': 'Supplement S1'},
            {'id': 'two', 'pdfPage': 4},
        ]
        expected = fragment.replace(
            'PDF p. 91 &amp; wrong section',
            'Print p. e12 · PDF p. 3 <span class="quote-source">'
            'Methods &amp; results · Fig. &lt;2&gt; · Supplement S1</span>',
        ).replace('PDF p. 98', 'PDF p. 4')
        rendered = render_evidence_locators(fragment, records)
        self.assertEqual(rendered, expected)
        self.assertEqual(render_evidence_locators(rendered, records), rendered)
        validate_fragment(rendered)

    def test_ambiguous_or_nested_locator_markup_is_preserved_for_verification(self):
        evidence = [{'id': 'one', 'pdfPage': 3}]
        locator = '<span class="quote-locator">PDF p. 99</span>'
        for fragment in (
            f'<p data-evidence="unknown">{locator}</p>',
            f'<p data-evidence="one">{locator}{locator}</p>',
            f'<p data-evidence="one">{locator}</p><p data-evidence="one">Sibling</p>',
            f'<p data-evidence="one"><q>{locator}</q></p>',
            '<p data-evidence="one"><span class="quote-locator"><span id="ref">PDF p. 99</span></span></p>',
        ):
            with self.subTest(fragment=fragment):
                self.assertEqual(render_evidence_locators(fragment, evidence), fragment)
        with self.assertRaises(ValueError):
            render_evidence_locators('<p data-evidence="one"><script>x</script></p>', evidence)

    def test_retains_language_pair_in_a_bilingual_locator(self):
        fragment = (
            '<p data-evidence="one"><q lang="en">Exact original.</q>'
            '<span class="quote-locator"><span class="language-pair">'
            '<span lang="zh-CN">结果，PDF 第 3 页，图 1C</span>'
            '<span lang="en">Results, PDF p. 3, Fig. 1C</span>'
            '</span></span></p>'
        )
        records = [{'id': 'one', 'pdfPage': 3, 'printPage': 12, 'section': 'Results', 'figure': 'Figure 1C'}]
        expected = fragment.replace(
            '结果，PDF 第 3 页，图 1C',
            '印刷页 12 · PDF 第 3 页 <span class="quote-source">Results · Figure 1C</span>',
        ).replace(
            'Results, PDF p. 3, Fig. 1C',
            'Print p. 12 · PDF p. 3 <span class="quote-source">Results · Figure 1C</span>',
        )
        rendered = render_evidence_locators(fragment, records)
        self.assertEqual(rendered, expected)
        self.assertEqual(render_evidence_locators(rendered, records), rendered)
        validate_fragment(rendered)

    def test_groups_opening_copy_when_original_page_preview_has_its_own_column(self):
        copy = '<h1 id="title">Paper &amp; results</h1>\n<p class="byline">Authors</p>\n<p class="paper-meta">Journal</p>'
        fragment = (
            f'<header id="paper" class="paper-heading">{copy}\n'
            '<figure class="paper-front"><div data-pdf-page="2"></div></figure></header>'
        )
        caption = ('<figcaption class="language-pair"><span lang="zh-CN">文章首页</span>'
                   '<span lang="en">First page</span></figcaption>')
        expected = fragment.replace(copy, f'<div class="hero-copy">{copy}</div>').replace('</figure>', caption + '</figure>')
        self.assertEqual(normalize_reader_layout(fragment), expected)
        self.assertEqual(normalize_reader_layout(expected), expected)
        validate_fragment(expected)

    def test_replaces_only_the_first_page_caption(self):
        fragment = ('<header class="paper-heading"><div class="hero-copy"><h1>Paper</h1></div>'
                    '<figure class="paper-front" data-paper-page="2"><div data-pdf-page="2"></div>'
                    '<figcaption>所选版本的文章首页</figcaption></figure></header>'
                    '<section><figure><figcaption>Original caption</figcaption></figure></section>')
        result = normalize_reader_layout(fragment)
        self.assertIn('<span lang="zh-CN">文章首页</span><span lang="en">First page</span>', result)
        self.assertIn('data-paper-page="2"', result)
        self.assertIn('<figcaption>Original caption</figcaption>', result)
        self.assertNotIn('所选版本', result)

    def test_strips_figure_prefixes_only_from_descriptive_navigation_titles(self):
        fragment = '''
<section id="fig1" class="chapter" data-nav="图 1｜研究设计" data-nav-en="Fig. 1 | Study design">
  <h2>图 1｜研究设计</h2>
  <figure><figcaption>Figure 1 | Study design</figcaption></figure>
  <div id="local" data-nav="图 2｜图内标签"></div>
</section>
<article id="fig2" data-nav="图 2A：分析流程" data-nav-en="Figure 2A — Analysis workflow"><p>Copy.</p></article>
<section id="bare" data-nav="图 2" data-nav-en="Fig. 3 shows tube lengths"><p>Copy.</p></section>
<section id="missing" data-nav="图 4｜" data-nav-en="Fig. 4 | 2026"><p>Copy.</p></section>'''
        expected = (
            fragment.replace('data-nav="图 1｜研究设计"', 'data-nav="研究设计"')
            .replace('data-nav-en="Fig. 1 | Study design"', 'data-nav-en="Study design"')
            .replace('data-nav="图 2A：分析流程"', 'data-nav="分析流程"')
            .replace('data-nav-en="Figure 2A — Analysis workflow"', 'data-nav-en="Analysis workflow"')
        )
        self.assertEqual(normalize_reader_layout(fragment), expected)
        self.assertEqual(normalize_reader_layout(expected), expected)
        validate_fragment(expected)

    def test_preserves_opening_copy_without_preview_or_with_ambiguous_siblings(self):
        for body in (
            '<h1>Title</h1><p class="paper-meta">Journal</p>',
            '<h1>Title</h1><figure class="paper-front"></figure><p class="paper-meta">Journal</p>',
            '<h1>Title</h1>Prose<p class="paper-meta">Journal</p><figure class="paper-front"></figure>',
        ):
            fragment = f'<header class="paper-heading">{body}</header>'
            with self.subTest(body=body):
                self.assertEqual(normalize_reader_layout(fragment), fragment)

    def test_demotes_misplaced_styles_and_keeps_intended_cards_and_asides(self):
        fragment = '''
<section id="guide" class="hero key-points"><div class="hero-copy"><h2>Overview</h2></div>
<div class="key-points"><p>Main result</p></div></section>
<section class="chapter interpretation" id="limits"><p class="interpretation" id="claim">Original claim.</p>
<div class="language-pair"><p class="interpretation lead" lang="en">Original translation.</p></div>
<aside class="interpretation"><p class="interpretation">Standalone note.</p></aside></section>
<section class="paper-abstract"><p class="interpretation">Unaffected.</p></section>'''
        expected = (
            fragment.replace('class="hero key-points"', 'class="hero"')
            .replace('class="chapter interpretation"', 'class="chapter"')
            .replace('<p class="interpretation" id="claim">', '<p id="claim">')
            .replace('<p class="interpretation lead"', '<p class="lead"')
        )
        self.assertEqual(normalize_reader_layout(fragment), expected)
        self.assertEqual(normalize_reader_layout(expected), expected)
        validate_fragment(expected)
