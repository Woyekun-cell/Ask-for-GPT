<div align="center">

**[中文](README.md) · English**

<img src="Resources/AppIcon.png" width="96" alt="Ask for GPT icon">

# 📖 Ask for GPT

**Read the paper. Switch fewer windows.**

Look up words, ask about a passage, and read web pages and PDFs in two languages. Keep your reading notes in Zotero.

[![Download macOS DMG](https://img.shields.io/badge/Download_macOS-DMG-28527A?style=for-the-badge&logo=apple)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.dmg)
[![Download ZIP](https://img.shields.io/badge/Download-ZIP-4F8F8A?style=for-the-badge)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.zip)

[![Download Windows](https://img.shields.io/badge/Download_Windows-x64-0078D4?style=for-the-badge&logo=windows)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.1.38/Ask-for-GPT-0.1.0-preview.1-Windows-x64-Setup.exe)

**macOS v1.2.8 · Apple Silicon · macOS 15+ | Windows x64 v0.1.0-preview.1**

[macOS setup (中文)](docs/INSTALL.macOS.zh-CN.md) · [Windows setup (中文)](docs/INSTALL.Windows.zh-CN.md) · [Zotero guide (中文)](docs/ZOTERO.zh-CN.md) · [Translation backends (中文)](docs/TRANSLATION-BACKENDS.zh-CN.md) · [Interface gallery](docs/GALLERY.md) · [Releases](https://github.com/Woyekun-cell/Ask-for-GPT/releases) · [Issues](https://github.com/Woyekun-cell/Ask-for-GPT/issues)

</div>

Ask for GPT comes in Windows and macOS versions, bringing word lookup, passage-based questions, and bilingual web and PDF reading together while keeping annotations and notes in Zotero.

The app works with your Zotero attachment and annotations or the page open in Chrome. English word lookup uses a local dictionary.

## New in 1.2.8

On first launch, choose English or Simplified Chinese. Quick Start walks you through selection shortcuts, model setup, Chrome, and Zotero. **Get Started** closes the guide. Reopen it any time from the menu bar or Settings.

## What's new in 1.2.7

macOS 1.2.7 includes Zotero add-on **0.3.143**, with updates to paper navigation, chat, notes, and translation. The Windows x64 preview remains a separate build.

- **Nested paper outline.** Build a collapsible outline from PDF bookmarks and headings identified in the text. Grayscale and indentation show the hierarchy. Click a heading to jump to the original PDF.
- **Per-paper chat and evidence.** Each paper keeps its movable chat panel, draft, history, and search. Long chats compact earlier context. Sources appear next to the claims they support. Click a source to jump to the passage and briefly highlight it.
- **Native Zotero edits from chat.** Ask for highlights, underlines, inline comments, or a child note under the current paper. You can undo recent edits and preview or edit a reading card before saving it.
- **PDF translation and stacked bilingual reading.** Read both languages in one pane, switch their order, and reuse existing translations. Completed work is retained by page so retriable tasks can resume. Recognized running headers, footers, references, and end matter keep their original text. Typesetting preserves the original styling where possible.
- **PaperLens and supplements.** Generate an offline bilingual HTML reading edition with figures, captions, and source quotations. Follow progress in the Zotero toolbar and find the HTML alongside the original and translated PDFs. Find, download, and preview supplements on demand.
- **Model selection and update alerts.** PDF translation and paper chat share the app's selected Codex or API connection. macOS shows an update window when a newer release is available.

## Version 1.1.55 walkthrough

[![Ask for GPT 1.1.55 walkthrough](docs/images/feature-overview-cover.png)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.1.55/Ask-for-GPT-feature-overview-en.mp4)

**[▶ Watch the full video · English narration · about 3 minutes](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.1.55/Ask-for-GPT-feature-overview-en.mp4)**

This earlier version shows word lookup, passage translation and contextual questions, Chrome translation, Zotero bilingual reading, phrase correspondence, native annotations, linked or independent scrolling and figure previews. The video also shows the retired writing review. Real captures and recordings are combined with clearly labeled native interface previews. [Transcript and capture details](docs/GALLERY.md#feature-overview).

## Download and install

The Windows preview is a separately validated `0.1.0-preview.1` build (source `05348ad`).

**Windows version (x64):** [Windows installer and portable ZIP](https://github.com/Woyekun-cell/Ask-for-GPT/releases/tag/v1.1.38) · [Setup guide (中文)](docs/INSTALL.Windows.zh-CN.md). Provides selection lookup, an offline dictionary, passage translation and questions, Chrome/Zotero reading integration, bilingual PDFs, and configurable translation backends. [Build and check records](https://github.com/Woyekun-cell/Ask-for-GPT/actions/workflows/windows-preview.yml) are available in the workflow. The interface examples below use the macOS version.

The macOS installer includes roughly 400,000 English dictionary entries, and the Chrome and Zotero integrations.

| Download | How to use it |
| --- | --- |
| [DMG installer](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.dmg) | Recommended. Open the disk image, drag the app to Applications, and follow the included setup instructions |
| [ZIP archive](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.zip) | Extract and install; contains the same app and setup scripts |
| [Zotero add-on 0.3.143](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/AskGPT-Zotero-0.3.143.xpi) | Update the add-on in Zotero when Ask for GPT is already installed |
| [Source code](https://github.com/Woyekun-cell/Ask-for-GPT/archive/refs/heads/main.zip) | Build the app, inspect the implementation, or adapt an integration; see the [developer handbook](docs/HANDBOOK.zh-CN.md) |

First setup on macOS takes four steps:

1. **Install the app.** Move Ask for GPT into Applications and open it. This release is not notarized by Apple. If macOS blocks the first launch, follow its confirmation in System Settings → Privacy & Security.
2. **Configure the model connection.** To use Codex, run the included **`01-登录ChatGPT.command`** and sign in to ChatGPT in your browser. Copy its CLI path into Settings and click **Save & use**. You can also add an API service under **Add profile**.
3. **Prepare PDF translation when needed.** Run **`02-准备PDF翻译.command`** to download pinned uv, Python 3.12.15, prebuilt dependencies, and the public fonts and models used for layout. This one-time preparation needs internet access and about 1 GB of local storage, with no compilation. Everyday PDF translation still needs a network connection for model requests.
4. **Connect your reader.** Open **Page Translation…** from the app's menu bar to install the Zotero add-on or load the Chrome extension.

The [macOS installation guide](docs/INSTALL.macOS.zh-CN.md) covers these steps, permissions, and common problems. The local English dictionary works offline.

### Model connections and switching

Click the model name at the bottom of the chat window to switch connections and models. You can also set **Reasoning** there for models that support it.

- **Codex (ChatGPT)** uses your existing Codex CLI login and lists the models available through your subscription. Choose a model, then select **Use model**.
- **API connections** can be added under **Settings… → Add profile**. Choose a provider, enter its API key, and select **Save & use**. Models in the same connection share a key. Use **Fetch models** to get the provider’s list or enter a model ID manually.

See the [model and translation backend guide](docs/TRANSLATION-BACKENDS.zh-CN.md) for provider presets, custom endpoints, and Windows preview configuration.

## Read a paper closely in Zotero

### Ask, summarize, and resume a chat with the current PDF

Select text in a Zotero PDF and press **⌥X** or left-click **Ask GPT** in the toolbar to open the chat with the current attachment and selection. After minimizing the panel, press **⌥X** to resume in the same position.

| Scope | Text used for questions and summaries |
| --- | --- |
| **Nearby** | The current page or the page containing the selection, plus one page on each side |
| **Whole paper** | Text extracted from the PDF. Hover over the scope control to see how many pages were read |

Choose a scope and click **Summarize** to submit a summary request. For a custom question, type it and click **Send**. Either action sends the available material for the selected scope and the context needed for the conversation to your chosen model.

Each PDF tab keeps its panel and draft when you switch tabs. Completed conversations stay on your Mac, separated by PDF attachment, scope, and model connection. Sources follow the claims they support. Choose a passage to jump to the original text and highlight it for three seconds.

### Jump to a section in the PDF

Click **Outline** in Ask GPT. The add-on reads PDF bookmarks and fills in headings it can identify from the text. The paper title has the strongest contrast, followed by sections such as Abstract, Results, and Methods. Indented, collapsible subsections use progressively softer shades. Click a heading to jump to its location in the PDF. Switch back to **Chat** to continue editing your draft.

### Generate an HTML reading edition

Right-click **Ask GPT** in the original PDF toolbar and choose **Generate HTML Version**. Progress and completion appear in the toolbar. The HTML is stored under the paper and opens in the default browser for language switching, image zoom, and source quotes. Each job uses your installed PaperLens skill and the selected model connection. See the [Zotero reading guide](docs/ZOTERO.zh-CN.md#生成-html-阅读版).

### Start with one page, then translate the document

Open a PDF in Zotero. The **PDF 翻译** sidebar offers scope, view, and language direction. Start with **当前页** (current page), **中英对照** (side by side), and **EN → 中** to read an abstract or key result. When the paper is relevant, choose **整篇** (whole document) to continue. **中 → EN** is also available for Chinese documents.

![Zotero bilingual reading with the English original and Chinese translation side by side](docs/images/zotero/live-bilingual.jpg)

*Zotero bilingual reading · Liao et al., [A draft human pangenome reference](https://doi.org/10.1038/s41586-023-05896-x) (Nature, 2023; [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)). Ask for GPT generated and typeset the Chinese machine translation on the right.*

The translation appears in the existing attachment tab. Progress stays visible in the sidebar and toolbar while you read the original or switch to another paper. Each document has its own task; up to two can run at once and can be stopped separately.

### Switch between the original, translation, and side-by-side views

The toolbar offers **原文 / 译文 / 对照**: original, translated, and side by side. Translated text is laid out within the PDF pages, preserving the relationship between text, figures, and tables. Side-by-side mode uses two native PDF panes, with the original on the left and the translation on the right.

Choose **页内双语** (stacked bilingual) to read both languages in one PDF pane. You can switch which language appears first. With paragraph alignment, the view pairs text paragraph by paragraph. Older cached translations can use whole-page pairs. Recognized references and end matter stay in the original language.

![Translated PDF view: the completed first page](docs/images/zotero/live-translated.jpg)

Use the translated view to follow a section, then switch to side by side for a term, equation, or important conclusion. View changes reuse completed results. The original attachment keeps its identity and reading progress.

### Select a phrase and find its counterpart

Select words in either pane to see an established counterpart in the other language. You can move from English to Chinese or use the translation to find the original wording. This helps with terminology, verb choices, and modifiers in context.

![Real pangenome selection and Chinese counterpart with the native eight-color palette](docs/images/zotero/live-word-palette.jpg)

*Live capture: “pangenome” and “泛基因组” are selected in their respective panes, with Zotero’s native color palette open. This is a temporary selection; no annotation was saved for the capture.*

Phrase mapping accounts for differences in word length and order. Where a reliable link exists, part of a Chinese selection can correspond to a complete English word while retaining the Chinese range you actually selected. Ordinary text selection does not automatically create an annotation, so you can look up or copy a phrase as you read.

Enable **悬停释义** (hover gloss) in the sidebar for quick word lookup while reading. For a longer passage, select it and press **`⌥D`** to open the reading panel.

### Keep reading notes with Zotero's eight native colors

After selecting text, use Zotero's native eight-color popup to save a highlight or underline. A mark made on the translated side is associated with the corresponding original PDF text and retains the translated excerpt. You can continue adding comments, changing colors, and navigating from Zotero's annotation list.

Saved marks are projected again when you return to the original or reopen the side-by-side view. Organize questions, methods, evidence, and conclusions using your own color scheme.

### Scroll together or keep one pane in place

**联动** (linked) scrolling follows your reading position from either pane. Switch to **独立** (independent) to leave one pane on the results while checking a method or definition in the other. Turn linked scrolling back on to align from the side you are reading.

![Live independent view: original Fig. 1 and the translated first page](docs/images/zotero/live-independent.jpg)

*The original Fig. 1 remains on the left; the completed Chinese first page stays on the right. Paper attribution as above.*

![Linked and independent scrolling, with Match pane zoom in the More menu](docs/images/zotero/live-reading-tools.jpg)

Use **⋯ → 同步大小** (match pane zoom) when the panes have different scales. The More menu also provides current-page and whole-document translation, stop, retry, zoom, and fit width. You can keep reading while phrase correspondence is being prepared; with a completed translation, retry prioritizes missing correspondence information.

**Option-click** a paragraph to focus on the passage you are reading.

### Open a figure in one pane and keep the results in the other

The **图表** (figures and tables) button opens an index with labels, page numbers, and caption excerpts. Choose the left or right pane, then select an entry. That pane jumps to the figure while the other stays where it was—useful when a results paragraph refers to Fig. 3.

![Figure and table index with a choice of target pane](docs/images/zotero/live-navigation.jpg)

A figure jump switches scrolling to independent mode. Restore linked scrolling when you are ready to continue. The caption index is reused within the current PDF session. Completed translations are stored locally for longer-term reuse, matched by document content, page range, language direction, translation revision, and a backend configuration digest. A completed whole-document result can also supply an individual page.

Click a figure, or hover over it and press **Space**, to open an independent preview. Zoom in to inspect labels, fit the image to the window, or export it as a PNG.

![Real Fig. 1 in its native Preview window after successful PNG export](docs/images/zotero/live-figure-export.jpg)

*Live Fig. 1 preview from the same paper. Zoom, Fit and Export PNG were exercised; “PNG exported” is the actual success status. [Preview and zoom examples](docs/GALLERY.md#独立放大图片并导出-png).*

### Return to your reading position

Enable **重开时提示阅读位置** in the PDF translation sidebar to receive a reading-position prompt when you reopen the paper. A completed local whole-document translation can be matched to its source and reused, or imported as a regular PDF attachment for separate reading.

See the **[Zotero reading guide](docs/ZOTERO.zh-CN.md)** for detailed controls, background tasks, and annotations.

## Look up a word without leaving your reading

Select text in an app that exposes its selection and press **`⌥D`** to open the translation panel. Single words use the local dictionary first, with pronunciation, parts of speech, meanings, and inflections. The macOS panel offers three ways to read a passage:

| Tab | Use it for |
| --- | --- |
| **Local** | Apple on-device translation of the selected text |
| **GPT** | A closer translation of the selected passage |
| **Explain** | The selected passage's terminology, reasoning, and qualifications |

**GPT** and **Explain** start a model request when you click them. Use **Stop / Retry** to control a request.

![Translation panel](docs/images/translation.png)

Choose **EN → 中** or **中 → EN** for the language direction. **Auto** detects the source language and translates into Chinese. Expand the original to compare wording, select result text and copy it with the system shortcut, or adjust the text color. You can also paste text into **Paste text** and click **Translate**. Enable automatic selection translation for continuous reading, or use the shortcut when needed.

## Ask a specific question with the passage attached

Choose **Ask GPT** in the reading panel, or select a difficult sentence and press **`⌥X`**. The passage becomes context for your question. Ask what a condition refers to, how a term relates to the previous paragraph, or how the sentence is structured. Replies stream into the panel, and you can follow up without copying the passage again.

General Codex chat supports web search and source links when you need supporting material. Press **Enter** to send and **Shift+Enter** for a new line.

## Follow translations on the original web page

Click the Chrome extension icon or press **`⌥⇧X`** to translate the current page. Click again to restore the original. Translations appear below each paragraph. The extension starts near the viewport and continues through the rest of the readable text. The reading controls offer language direction, text color, and pause and resume.

Chrome PDFs use a layout-preserving reader in the current tab, with **Page / Document** range and **Translation / Original + Translation / Original** display options. The toolbar keeps page numbers, language direction, progress, **Translate**, and **Cancel** together. Local PDFs require file URL access in the extension settings; see the [installation guide](docs/INSTALL.macOS.zh-CN.md).

On macOS, the **PDF · 原阅读器** menu supports PDFs open in Preview or WPS. Choose current-page or whole-document translation, translation-only or bilingual output, and either language direction. The generated PDF opens in the original reader; the menu also offers the most recent translation, a return to the original PDF, and cancellation.

## Settings and shortcuts

The current macOS interface uses English labels. The screenshot below is from an earlier version. For model setup, see [Model connections and switching](#model-connections-and-switching).

![Settings for CLI connection, translation, questions, and shortcuts](docs/images/settings.png)

| Default shortcut | Action |
| --- | --- |
| `⌥D` | Translate selected text; configurable |
| `⌥X` | Ask about selected text. In Zotero, this also attaches the open PDF |
| `⌥⇧X` | Translate or restore a page in Chrome / Zotero |
| `⌘,` | Open settings |
| `Enter` / `Shift+Enter` | Send / new line in questions |

When a newer macOS version is available, the app shows the release highlights. Choose **Update & Restart** to install, or **Later** to dismiss the prompt. The **Quick Translate** and **Ask GPT** title bars also provide access to updates. If you installed the original 1.2.7 build, download and reinstall this build once. [Installation and updates](docs/INSTALL.macOS.zh-CN.md)

## Compatibility and data handling

| Component | Current scope |
| --- | --- |
| macOS version | Apple Silicon Mac; the full PDF environment requires macOS 15+; this release is not Apple-notarized |
| Windows version | Windows x64; selection lookup, translation, questions, and Chrome/Zotero bilingual PDFs; see the [Windows guide (中文)](docs/INSTALL.Windows.zh-CN.md) for setup and platform scope |
| Apple on-device passage translation | macOS 26+ with the relevant language packs |
| AI connections (macOS) | Codex CLI with ChatGPT sign-in or an API service |
| Zotero | Zotero 9.x or 10.0.x (add-on activation verified on 9.0.6; PDF translation verified on 10.0.6 and 10.0.7); PDF translation requires the included PDF setup step |
| Chrome | Chrome 106+; local PDFs require file URL permission |
| PDF content | Requires a text layer; scans need OCR first, and image text stays unchanged; complex vertical figure text may lack exact phrase correspondence |

Dictionary lookup, Apple translation, PDF extraction, and layout run on your device. AI translation, sentence and phrase mapping, and chat send the relevant text and context to the selected service. Use content you have permission to submit to the selected service.

Original PDFs are preserved. Manually saved Zotero annotations belong to the original attachment. Completed translations remain stored locally, while unfinished working files have separate cleanup rules. Check terminology, numbers, equations, and meaning before quoting a translation. Physical modifier-wheel gestures, displayed frame rates, and a complete fresh-Mac installation still need further live testing.

Sources for the reading interface and feature demonstrations are linked in the [interface gallery](docs/GALLERY.md).

## Source and development

The app uses Swift, AppKit, and SwiftUI. Sources for the reading integrations and PDF engine are included.

```text
Sources/       macOS app and core logic
Integrations/  Chrome, Zotero, and the PDF engine
Resources/     Icons and local dictionary
Tests/         Swift core tests
scripts/       Build, install, package, and check tools
docs/          Guides, interface sources, and release manifest
```

See the [developer handbook](docs/HANDBOOK.zh-CN.md) to build the app, run tests, or configure a development environment. Public file checksums are listed in the [release manifest](docs/release-manifest.json).

The local dictionary comes from [ECDICT](https://github.com/skywind3000/ECDICT); PDF layout integration uses [BabelDOC](https://github.com/funstory-ai/BabelDOC). Component licenses, pinned versions, and source notices are retained in [NOTICE](NOTICE.md).

Please report problems through [Issues](https://github.com/Woyekun-cell/Ask-for-GPT/issues), with your system, host and extension versions, reproduction steps, and screenshots without private content.
