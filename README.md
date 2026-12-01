<div align="center">

**中文 · [English](README.en.md)**

<img src="Resources/AppIcon.png" width="96" alt="Ask for GPT 图标">

# 📖 Ask for GPT

**读论文时，少切几个窗口。**

划词查词、随手提问、网页和 PDF 双语阅读；阅读笔记留在 Zotero。

[![下载 macOS DMG](https://img.shields.io/badge/下载_macOS-DMG-28527A?style=for-the-badge&logo=apple)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.dmg)
[![下载 ZIP](https://img.shields.io/badge/下载-ZIP-4F8F8A?style=for-the-badge)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.zip)

[![下载 Windows](https://img.shields.io/badge/下载_Windows-x64-0078D4?style=for-the-badge&logo=windows)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.1.38/Ask-for-GPT-0.1.0-preview.1-Windows-x64-Setup.exe)

**macOS v1.2.8 · Apple Silicon · macOS 15+ | Windows x64 v0.1.0-preview.1**

[macOS 安装](docs/INSTALL.macOS.zh-CN.md) · [Windows 安装](docs/INSTALL.Windows.zh-CN.md) · [Zotero 阅读指南](docs/ZOTERO.zh-CN.md) · [翻译后端配置](docs/TRANSLATION-BACKENDS.zh-CN.md) · [界面图廊](docs/GALLERY.md) · [发行记录](https://github.com/Woyekun-cell/Ask-for-GPT/releases) · [反馈问题](https://github.com/Woyekun-cell/Ask-for-GPT/issues)

</div>

Ask for GPT 提供 Windows 和 macOS 两个版本，把划词查词、带着选段提问、网页和 PDF 对照阅读接在一起，标注和笔记留在 Zotero。

它保留你熟悉的工作环境，包括 Zotero 的文献标签和标注、以及 Chrome 中正在阅读的网页。英文单词优先查本地词典。

## 1.2.8 首次使用引导

首次打开 macOS 版时，先选择 English 或简体中文，再依次练习划词、连接模型、配置 Chrome 和 Zotero。点 **开始使用** 关闭引导，之后可从菜单栏或设置里的 **Quick Start…** 再次打开。

## 1.2.7 主要更新

macOS 1.2.7 随附 Zotero 插件 **0.3.143**，集中更新了论文导航、问答、笔记和翻译。Windows x64 继续提供独立预览版。

- **多级论文目录**。从 PDF 书签和可提取的原文标题建立目录。章节按灰阶和缩进分级，可折叠，点标题跳到原文。
- **逐篇续聊与原文证据**。每篇论文有自己的可移动问答面板、草稿、历史和会话搜索。长对话压缩较早的上下文。出处跟在对应结论后，点一下定位原句并短暂高亮。
- **用对话写入 Zotero**。可以要求高亮、划线、写随文批注，或把回答存为论文子笔记。支持撤销本次操作。阅读卡可以预览和编辑后再保存。
- **PDF 译文与页内双语**。支持同一窗格上下对照、切换中英顺序和复用已有译本。翻译按页保留已完成工作，并恢复可重试的任务。可识别的页眉页脚、参考文献和文末声明留在原文，排版尽量保留原有字体样式和格式。
- **PaperLens 与补充材料**。在 Zotero 生成可离线浏览的中英 HTML 阅读版，查看原图、图注和带原句的证据。生成进度显示在顶栏，HTML 与两种 PDF 版本保存在同一论文下。补充材料可按需查找、下载和预览。
- **模型与更新入口**。PDF 翻译和论文问答沿用应用的模型连接，可用 Codex 订阅或 API。macOS 发现新版时会弹出更新窗口，可直接下载并重启。

## 1.1.55 版演示视频

[![Ask for GPT 1.1.55 演示](docs/images/feature-overview-cover.png)](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.1.55/Ask-for-GPT-feature-overview-en.mp4)

**[▶ 点击观看完整视频 · 英文旁白 · 约 3 分钟](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.1.55/Ask-for-GPT-feature-overview-en.mp4)**

这段历史视频演示段落翻译与上下文提问、Chrome 网页翻译、Zotero 双语阅读、词组对应、原生标注、联动/独立滚动和图表预览。写作建议是旧版功能。视频结合实机截图、录屏和明确标注的原生界面预览，按完整使用流程介绍产品。[英文稿与素材说明](docs/GALLERY.md#feature-overview)。

## 下载与安装

**Windows版（x64）：** [Windows 安装包与便携版](https://github.com/Woyekun-cell/Ask-for-GPT/releases/tag/v1.1.38) · [安装与配置](docs/INSTALL.Windows.zh-CN.md)。提供划词、离线词典、段落翻译与提问、Chrome/Zotero 阅读集成、PDF 对照及可配置翻译后端。[构建与检查记录](https://github.com/Woyekun-cell/Ask-for-GPT/actions/workflows/windows-preview.yml)见工作流。下方界面展示使用 macOS版。

Windows 预览版为独立验证的 `0.1.0-preview.1` 构建（源码 `05348ad`）。macOS 安装包包含约 40 万条英文词条和 Chrome/Zotero 插件。

| 下载 | 适合怎样安装 |
| --- | --- |
| [DMG 安装包](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.dmg) | 推荐。打开磁盘映像，将应用拖入“应用程序”，按随包指引完成首次设置 |
| [ZIP 压缩包](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/Ask-for-GPT-1.2.8-macOS-arm64.zip) | 解压后安装；包含相同应用和准备脚本 |
| [Zotero 插件 0.3.143](https://github.com/Woyekun-cell/Ask-for-GPT/releases/download/v1.2.8/AskGPT-Zotero-0.3.143.xpi) | 已安装 Ask for GPT 时，可在 Zotero 插件管理器单独更新插件 |
| [源码](https://github.com/Woyekun-cell/Ask-for-GPT/archive/refs/heads/main.zip) | 自行构建、阅读实现或修改集成；开发步骤见[源码手册](docs/HANDBOOK.zh-CN.md) |

macOS 首次设置分四步：

1. **安装应用。** 将 Ask for GPT 放入“应用程序”并打开。当前版本未经 Apple 公证；若 macOS 阻止首次打开，在“系统设置 → 隐私与安全性”中按系统提示确认。
2. **配置模型连接。** 通过 Codex 连接时，运行随包的 `01-登录ChatGPT.command`，在浏览器登录 ChatGPT。把提供的 CLI 路径复制到设置，点击 **Save & use**。也可在 **Add profile** 中添加 API 服务。
3. **按需准备 PDF 翻译。** 运行 `02-准备PDF翻译.command`，自动准备固定版本的 uv、Python 3.12.15、预编译依赖，以及排版需要的公开字体和模型。首次需要联网，完成后本地占用约 1 GB；准备过程无需编译。日常 PDF 翻译仍需联网调用模型。
4. **连接阅读软件。** 在应用菜单栏打开 **Page Translation…**，安装 Zotero 插件或加载 Chrome 扩展。之后即可在原来的阅读页面使用。

每一步的界面、权限与常见问题见[macOS 安装指南](docs/INSTALL.macOS.zh-CN.md)。只查英文单词时，本地词典可以离线使用。

### 模型连接与切换

点击问答窗口底部的模型名称，可切换连接、选择模型，并在模型支持时调整 **Reasoning**。

- **Codex (ChatGPT)** 沿用已登录的 Codex CLI，自动读取当前订阅可用的模型。选好后点击 **Use model**。
- **API 连接**可在 **Settings… → Add profile** 中添加。选厂商、填入 API Key 后点击 **Save & use**。同一连接内的多个模型共用一个 Key。用 **Fetch models** 获取服务返回的列表，也可手动输入模型 ID。

厂商预设、自定义接口和 Windows 预览版的配置见[模型与翻译后端指南](docs/TRANSLATION-BACKENDS.zh-CN.md)。

## 在 Zotero 中精读一篇论文

### 带着当前 PDF 提问、总结和续聊

在 Zotero PDF 划选文字后按 **⌥X**，或左键点顶栏 **Ask GPT**，即可在阅读器里问当前论文。收起后再按 **⌥X**，可在原位继续。每个 PDF 标签保留自己的面板和草稿。

| 范围 | 问答和总结使用的正文 |
| --- | --- |
| **Nearby** | 当前页或选段所在页，以及前后各一页 |
| **Whole paper** | 已从整篇 PDF 提取到的正文。悬停范围控件可查看覆盖页数 |

选好范围后，点击 **Summarize** 即可提交总结请求。也可以自己输入问题，再点击 **Send**。提交时，当前范围的可用材料和续聊所需的上下文会发送到所选模型。

已完成的问答按 PDF 附件、范围和模型连接分别保存在这台 Mac。原文出处跟在对应的结论后。同处有多个依据时，可选具体原句。点选后会定位到原文并高亮三秒。

### 用论文目录跳到原文

在 Ask GPT 面板点 **目录**。插件会读取 PDF 书签，并在有可提取文字时补充可识别的原文标题。论文标题用最深的字色，Abstract、Results、Methods 等一级章节和下面的小节逐级变浅，并用缩进和折叠区分。点标题可以跳到 PDF 中的对应位置，再切回 **对话**可继续编辑草稿。

### 生成 HTML 阅读版

右键点原文 PDF 顶栏的 **Ask GPT**，选择 **Generate HTML Version**。顶栏显示进度和完成状态。生成的 HTML 存在对应论文下，并用默认浏览器阅读，可切换中英版本、放大原图、查阅关键说法的原句和页码。每次生成使用本机 PaperLens 和已选模型。详见 [Zotero 阅读指南](docs/ZOTERO.zh-CN.md#生成-html-阅读版)。

### 先翻一页，再决定是否读完整篇

在 Zotero 打开 PDF，右侧 **PDF 翻译**面板提供 **范围、显示、方向**三个选择。先用 **当前页 + 中英对照 + EN → 中**阅读摘要或关键结果，确认文章相关，再把范围改为 **整篇**继续处理。中文文献也可以选 **中 → EN**。

![Zotero 双语阅读：英文原文与中文译文并排显示](docs/images/zotero/live-bilingual.jpg)

*Zotero 双语阅读 · Liao 等，[A draft human pangenome reference](https://doi.org/10.1038/s41586-023-05896-x)（Nature, 2023；[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)）。右侧为 Ask for GPT 生成的中文机器译文与排版。*

翻译就在当前文献标签里显示。页数进度会留在侧栏和顶部工具栏，你可以继续看原文，或者切换到另一篇论文。各篇任务独立，最多同时处理两篇文档，并可分别停止。

### 原文、译文、对照，按阅读节奏切换

顶部的 **原文 / 译文 / 对照**适合三种阅读方式：看原句、连贯读译文，或左右核对。译文重新排入 PDF 页面，保留图表与正文的布局关系；对照视图左侧原文、右侧译文，使用两个原生 PDF 阅读窗格。

点 **页内双语**可在一个 PDF 窗格中上下阅读中英文，也可以切换上下顺序。有段落对齐数据时逐段对照，旧译文缺少对齐数据时，可用缓存进行整页上下对照。可识别的参考文献和文末声明保留原文。

![Zotero 译文视图：已完成的第一页](docs/images/zotero/live-translated.jpg)

读一节内容时可以先用译文，遇到术语、公式或关键结论再切回对照。切换显示方式会复用完成结果；原 PDF、文献身份和阅读进度继续沿用原附件。

### 选中词组，查看另一侧的对应表达

在对照视图任意一侧划选词语，另一侧会显示已经建立的对应选区。可以从英文查看中文意思，也可以从中文回看英文用词。专业术语、动词搭配和句中修饰关系，都能放在上下文中核对。

![真实论文双向划词与 Zotero 原生八色面板](docs/images/zotero/live-word-palette.jpg)

*真实操作：英文 “pangenome” 与中文“泛基因组”显示对应选区，原生八色面板同时打开；此图展示临时选区，尚未保存标注。*

词语对应会处理两种语言的词长与顺序差异。有可靠对应时，中文的部分选区可以关联到完整英文词，同时保留你实际选中的中文范围。只想查词或复制文本时，选中后继续操作即可；普通划选不会自动创建标注。

### 用原生八色标注留下自己的阅读记录

选择正文后，使用 Zotero 原生八色浮层手动保存高亮或下划线。译文侧保存的标注会关联到原 PDF 的相应文字位置，并保留译文摘录。之后仍可在 Zotero 标注列表中添加评论、改色和定位。

再次切回原文或重开对照视图，已有标注会按对应关系重新显示。你可以把颜色留给自己的阅读习惯：疑问、方法、证据、结论，由你决定如何整理。

### 一起滚动，或把一侧留在当前段落

**联动**适合顺着文章连续读：在任意一侧滚动，另一侧跟随。点击后切为 **独立**，就能把一侧停在结果段，另一侧向前查方法或术语。准备继续时，再恢复联动，以当前阅读侧重新对齐。

![实机独立滚动：原文 Fig. 1 与中文第一页](docs/images/zotero/live-independent.jpg)

*左侧查看原文 Fig. 1，右侧保留已完成的中文第一页。论文来源同上。*

![联动与独立滚动，以及更多菜单中的同步大小](docs/images/zotero/live-reading-tools.jpg)

两侧大小不一致时，用 **⋯ → 同步大小**把另一侧缩放比例调整到当前侧。更多菜单还提供 **本页 / 整份**、停止、重试、缩小、适合宽度和放大；按住 **Option** 单击段落，可以聚焦正在读的部分。若词语对应仍在准备，页面可以继续阅读；已有译本时，重试会优先补齐需要的对应信息。

### 图表跳到一侧，结果段留在另一侧

点击 **图表**打开图表索引，按编号、页次和标题摘录查找。选择 **左侧**或 **右侧**后再点击条目，所选窗格跳到图表，另一侧保留当前位置。读到“见 Fig. 3”时，可以一边看图，一边保留结果段。

![图表索引选择跳转侧，保留另一侧阅读位置](docs/images/zotero/live-navigation.jpg)

图表跳转会切为独立滚动。查看结束后，恢复联动即可继续精读。单击论文图片，或悬停后按 **空格**，可以打开独立预览窗口，缩放、适合窗口或导出 PNG。

![真实 Fig. 1 独立预览与 PNG 导出成功状态](docs/images/zotero/live-figure-export.jpg)

*同一论文 Fig. 1 的独立窗口实拍：可放大、缩小、适合窗口及导出 PNG；图中 “PNG exported” 为本次实际导出完成状态。[放大前后示例](docs/GALLERY.md#独立放大图片并导出-png)。*

侧栏可分别开启 **悬停释义**和 **重开时提示阅读位置**：快速查一个词，或下次打开时接着读。完成译本长期保存在本机，按文献内容、范围、方向和后端配置匹配复用；已有整篇结果也能取用相应的本页。与源文献匹配的完整本地译本，还可以作为普通 PDF 附件管理。图表索引在当前 PDF 会话内复用。

完整按钮说明、后台任务和标注操作见 **[Zotero 阅读指南](docs/ZOTERO.zh-CN.md)**。

## 遇到一个生词，随手查清

在可读取选区的应用里选中文字，按 `⌥D`打开翻译浮窗。单个英文词优先查本地词典，显示音标、词性、释义和词形；段落可在 **Local / GPT / Explain** 三种方式中继续阅读。

![划词翻译浮窗](docs/images/translation.png)

**Local** 使用 macOS 的 Apple 本机翻译；主动点击 **GPT** 时精译当前选段，点击 **Explain** 时解释选段中的术语、逻辑和限定条件。展开原文核对，结果支持选中后使用系统复制；任务进行中可停止，再用重试继续。

方向可选 **EN→中 / 中→EN / Auto**；Auto 自动识别源语言后译成中文。没有选区时，可以在 **Paste text** 中粘贴并点击 **Translate**。文字颜色、自动划词和 **Ask GPT** 提问入口也在小窗中，便于顺着当前选段继续阅读。

## 带着选段提问，把问题问具体

选中难懂的句子，按 `⌥X`进入提问。选段会作为上下文，你可以问“这里的条件指什么”“这个术语与前文有什么关系”，也可以要求解释句子结构。回答逐步显示，之后继续追问，无需反复复制原句。

需要补充外部资料时，Codex 的普通问答支持网页检索与来源链接。输入框中 **Enter** 发送，**Shift+Enter** 换行。

## 在网页原来的位置读翻译

点击 Chrome 扩展图标，立即开始翻译当前网页的可读正文，再点一次恢复原文。译文逐段放在原文下方，先翻眼前内容，再继续处理页面中其余段落。底部可以切换方向和文字颜色、暂停或继续。

Chrome PDF 在当前标签中保版阅读，提供 **Page / Document** 范围、原文/译文/对照视图、页码与进度，以及翻译和 **Cancel** 操作。默认快捷键 `⌥⇧X`用于页面翻译或恢复；本机 PDF 需要在扩展设置中允许访问文件网址。插件安装步骤放在[安装指南](docs/INSTALL.macOS.zh-CN.md)中。

macOS 上在 Preview 或 WPS 阅读 PDF 时，可从菜单 **PDF · 原阅读器** 选择本页或整份、只看译文或原文＋译文，以及 **EN→中 / 中→EN**。译本会交回原应用打开；菜单也提供最近译文、恢复原文和取消翻译，原 PDF 保留。

## 设置与快捷键

macOS 当前使用英文界面。下方设置截图来自历史版本，模型配置以本页的[模型连接与切换](#模型连接与切换)为准。

![设置：Codex 路径、翻译配置、自动划词和快捷键](docs/images/settings.png)

| 默认快捷键 | 操作 |
| --- | --- |
| `⌥D` | 翻译选中文字，可在设置中修改 |
| `⌥X` | 围绕选段提问，在 Zotero 中同时带入当前 PDF |
| `⌥⇧X` | Chrome / Zotero 页面翻译或恢复 |
| `⌘,` | 打开设置 |
| `Enter` / `Shift+Enter` | 问答中发送 / 换行 |

macOS 发现新版时会显示更新内容。点 **Update & Restart** 下载并重启，或点 **Later** 稍后处理。**Quick Translate** 和 **Ask GPT** 标题栏也可打开更新入口。已安装最初发布的 1.2.7 时，请下载本页安装包覆盖安装一次。 [安装与更新指南](docs/INSTALL.macOS.zh-CN.md)

## 兼容性与数据处理

| 项目 | 当前范围 |
| --- | --- |
| macOS版 | Apple Silicon Mac；完整 PDF 环境要求 macOS 15+；当前未经 Apple 公证 |
| Windows版 | Windows x64；提供划词、翻译、提问及 Chrome/Zotero PDF 对照；安装与平台范围见[Windows 指南](docs/INSTALL.Windows.zh-CN.md) |
| Apple 本机短段翻译 | macOS 26+，需安装相应语言包 |
| AI 连接（macOS） | Codex CLI 的个人 ChatGPT 登录或 API 服务 |
| Zotero | Zotero 9.x 或 10.0.x（9.0.6 已验证启用；10.0.6、10.0.7 已验证 PDF 翻译）；PDF 翻译需要准备随包 PDF 环境 |
| Chrome | Chrome 106+；本机 PDF 需文件网址访问权限 |
| PDF 内容 | 面向有文字层的 PDF；扫描件需先 OCR，图片内文字保留原样；复杂竖排图内文字可能缺少精确词语对应 |

词典查询、Apple 本机翻译、PDF 提取与排版在设备上处理。AI 翻译、句词映射和问答会把任务需要的文字和上下文发给所选服务。请使用有权交由相应服务处理的内容。

原 PDF 文件不被覆盖；手动保存的 Zotero 标注写入原附件的标注记录。完成译本长期保留，未完成任务的临时文件另行清理。使用译文撰写或引用前，应核对术语、数字、公式与原意。物理修饰键滚轮手势、实际显示帧率和全新 Mac 的完整安装仍需进一步实机检查。

阅读界面与功能演示的图片来源见[界面图廊](docs/GALLERY.md)。

## 源码与开发

主程序使用 Swift、AppKit 和 SwiftUI；阅读集成和 PDF 引擎源码一并提供。

```text
Sources/       macOS 应用与核心逻辑
Integrations/  Chrome、Zotero 与 PDF 引擎
Resources/     图标与本地词典
Tests/         Swift 核心测试
scripts/       构建、安装、打包与检查
docs/          使用指南、界面来源与发行清单
```

自行构建、运行测试和配置开发环境见[源码手册](docs/HANDBOOK.zh-CN.md)。公开文件的校验值见[发行清单](docs/release-manifest.json)。

本地词典来自 [ECDICT](https://github.com/skywind3000/ECDICT)，PDF 排版集成使用 [BabelDOC](https://github.com/funstory-ai/BabelDOC)。各组件的许可证、固定版本与来源声明见 [NOTICE](NOTICE.md)。

欢迎提交 [Issue](https://github.com/Woyekun-cell/Ask-for-GPT/issues)。附上系统、宿主与插件版本、复现步骤，以及不含私人内容的截图，会更方便定位问题。
