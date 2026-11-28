# 本地提取与离线构建

## 源文件与提取

在 Zotero 等来源只读确认原始文件与版本。把实际输入、提取物和工作稿放在当前任务范围内。优先使用已安装的官方 Docling。缺失时，在任务目录用独立 Python 环境准备官方包和模型，参照安装版本的 CLI 帮助与上游文档。模型权重可预先下载，转换在本机完成。PDF 不进入模型下载命令。

```sh
python <skill-root>/scripts/extract_pdf.py article.pdf .paper-cache --models /path/to/docling-models
```

读取脚本返回的 `output_dir` 下的 `paper.md`、`paper.json` 和 `provenance.json`。表格还可有单独 CSV。优先定位结果标题、图注、表格和证据块，按需读小范围。对扫描件或选择文字不足的页，先确认解析异常，再用 `--ocr` 重试，核对受影响段落。部分提取或分页错误须验证缺失页后才使用对应断言。原文、图注和表格从同一版本交叉核对。必要的补充工作簿可单独经本地 Docling 提取，再逐项核对实际单元格。

- [官方 Docling 项目与安装指南](https://github.com/docling-project/docling)
- [官方 Visual Explainer 及其 Codex 加载方式](https://github.com/nicobailon/visual-explainer)

## 组装、优化与交付

沿用已验收的 Paper 模板和局部动效。仅在修改模板时用 Impeccable 复核版式、交互和减弱动态效果；逐篇生成时复用模板并运行离线浏览器校验。

按 [复核标准](review.md) 保留任务级证据记录。为精读 HTML 写语义化正文片段。把原图从稿件按版面裁出并核对边界、轴、单位、图注和全部面板。保留足够原始分辨率供缩放，用 `data:` URL 嵌入。标明作者、图号、许可和来源。按源材料许可及用户的私人阅读用途选择素材。

```sh
python3 <skill-root>/scripts/prepare_html.py \
  --content article-fragment.html --title '论文阅读页' \
  --description '研究问题与主要发现' --output reader.src.html
node <visual-explainer-skill-root>/kit/render.mjs reader.src.html
python3 <skill-root>/scripts/prepare_html.py --offline reader.html --output final.html
```

先确认 Visual Explainer 实际可用和来源。从受支持的本机 Skill 或官方源码加载 `SKILL.md`、Paper 版式与 renderer，保持 `.src.html` 可小幅迭代。修改阅读模板后，重新检查层级、间距和响应式。逐篇生成时按模板渲染并校验离线文件。记录实际提取、渲染和设计方式。若某项不可用，明确区分回退做法和所用工具。

### 开篇题名、首页和摘要

根据原 PDF 的题名、作者与正文确认文章实际开始的页面，跳过下载封面和平台包装页。可见标签用「文章首页」或「First page」。用 `figure.paper-front` 和 `data-paper-page` 记录从 1 起算的原 PDF 页码，核对到印刷页码时也登记。先展示经核对的标题和作者摘要，再进入导读。

### 正文片段的接口

左侧目录用短主题名。要点和关键数据可用少量粗体及 `strong.key-number` 标出。省去贡献声明、致谢等出版附注。

- **开篇。** 作者题名、首页与书目信息之后先呈现作者摘要。随后用 `#overview` 简述论文问什么、怎样回答，再列少量不同的主要发现或综述要点。给出理解文章所需的具体结果，避免把作者摘要换词重写一遍。
- **展开。** `#background` 从读者需要知道的背景进入论文问题。把读者设为有科学常识、第一次读这篇论文的人。每段解决一个具体疑问，先点明比较对象与发现，再解释读者需要知道的实验、样本、阈值或假设。术语首次出现时贴着用途解释。遇到关键图表，指出从哪一行、哪个组或哪项指标读出结论，说清推理的中间一步。综述按领域问题、方法分歧及证据质量组织，交代证据来自哪项研究。
- **收束。** `#conclusion` 回答开篇提出的问题，概括最重要的支持证据。随后用 `#limitations` 分别写实际局限及其解释后果。必要的条件保留在相关结果句里。
- **双语结构。** 顶层 `header` 或 `section` 用唯一 `id`、中文 `data-nav` 和英文 `data-nav-en`。成对文字使用 `<span class="language-pair"><span lang="zh-CN">…</span><span lang="en">…</span></span>`。单语模式连同图号、图注、折叠标题、证据入口和出处都用当前语言。保留 DOI、通用缩写、基因符号和原图本身。
- **图表。** 用 `figure.paper-figure` 承载 `.figure-visual` 和 `figcaption.panel-notes`，紧跟它支持的段落。宽屏允许读图说明在图侧，局部留白来自真实图文比例，窄屏按阅读顺序叠放。图解讲清面板、组别、方向或统计量怎样支持该结论，省去「先看模型、再看图例」等空泛指令。作者图注用英文原文和完整中文译文，保留分图字母、阈值、单位和统计条件。应用 JSON 中以 `caption_zh` 提供中文译注，原文由本地渲染器嵌入。图像用 `.zoom-trigger`，带无障碍名称和原像素尺寸。证据相关的补图和补表放在同一论点附近。
- **表格。** 原表与补表共用三线表版式。优先使用可核对的源表头，以 `thead`、`th scope="col"` 和 `tbody` 表达表头与数据。分组表头维持原有分组关系。节选保留原始单元格、组别、单位、数值符号及行列对应，注明工作表或范围。短标签、数值及其单位、标识符保持同一行。长备注按自然词界折行。窄屏由 `.table-scroll` 容器横向滚动，正文留在浏览器宽度内。
- **句旁证据。** `.evidence-anchor[data-evidence]` 紧跟主张，`.evidence-trigger` 使用图标并保留无障碍名称及 `aria-controls`。面板直接显示摘句和出处，无独立的「Original quote」标题。证据记录的 `quote_zh` 是中文译文，`quote` 始终留作精确原句。引文、页码和章节在面板中呈现，正文不重复页码。

出图后复看典型密集图、最窄手机的双语切换及原句出现的位置。用最终文件跑 [验收命令](review.md)，再保存完整离线 HTML。临时源文件、验证截图或工作记录可留在当前任务工作区供回归。
