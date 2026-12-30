<div align="center">

<img src="docs/bloodslide.svg" width="124" alt="白色磨砂玻璃上的红色指印">

# Bloodslide

*Every page leaves a trace.*<br>
每一页，都留下痕迹。

一款用 [Blood](https://github.com/anomalyco/blood/tree/v0.0.22) 编写的本地 Markdown 阅读与编辑工具。

[平台与下载](#download) · [功能](#features) · [路线图](#roadmap) · [名字的由来](#behind-the-name) · [编辑与保存](#编辑与保存) · [阅读与书库](#阅读与书库)

</div>

## About

打开 Markdown 就能阅读。选中文字可以复制，点铅笔或按 **Ctrl+E** 才开始修改。文集和目录共用左侧空间。按 **Ctrl+F** 找正文，按 **Ctrl+K** 找文件，点 **Aa** 调整排版和黑白主题。Mac 上用 ⌘ 代替 Ctrl。

在 Mac 上，选中文件按空格可使用系统快速查看。还可从「阅读 → 访达快捷预览」单独启用 **⌥ 悬停** 和 **⌥ 单击**。[查看设置和权限](docs/macos.md#访达快速预览)。

外部编辑器或 Agent 直接改本地文件即可。Bloodslide 会跟随更新，尽量保留正在读的段落。有草稿时暂停刷新，保存前核对磁盘版本。无需账户、网络或模型。

![同一篇示例文档，左侧为改前，右侧为改后](docs/screenshots/reading-first.png)

[阅读与轻编辑对照 GIF](docs/screenshots/reading-first.gif) · [Mac 浮窗查找和刷新 GIF](docs/screenshots/finder-window.gif) · [示例文档《本地搜索》](examples/技术手记/本地搜索.md)

早期版本的阅读界面　[浅色](docs/screenshots/blood-reading.png) · [深色](docs/screenshots/blood-dark.png) · [迁移前后截图](docs/screenshots/blood-ui.png) · [交互对照 GIF](docs/screenshots/blood-ui.gif)

## Download

在 [Desktop 构建记录](https://github.com/Rosemary1812/bloodslide/actions/workflows/desktop.yml) 选择对应版本的绿色运行，登录 GitHub 后下载 Artifacts。解开外层压缩包，再解压其中的应用归档。这些是测试构建。

| 平台 | 构建产物 | 启动 |
| --- | --- | --- |
| Windows x64 | `Bloodslide-windows-2025` | 完整解压 ZIP，运行 `Bloodslide.exe` |
| macOS 15+ · Apple Silicon | `Bloodslide-macos-15` | 把 `Bloodslide.app` 移入「应用程序」。见 [Mac 使用说明](docs/macos.md) |
| Linux x86-64 | `Bloodslide-ubuntu-24.04` | 解开 tar.gz，保留相邻的 `lib/`，运行 `./Bloodslide` |

启动不需要安装 Blood。首次打开会显示《阅读指南》。如果已有阅读记录，左侧会列出最近文档，选中后才读取原文件。

## Features

- **查找与搜索**　Ctrl+F 查找当前文章，Ctrl+K 搜索文集，支持匹配词高亮与段落跳转。
- **继续阅读**　从最近记录重新打开文章，回到上次阅读的位置。按 Ctrl+D 收藏。
- **阅读排版**　按 Ctrl+T 调整字号、行高和栏宽，支持浅色与深色主题。Windows 可按住 Ctrl 滚动鼠标滚轮，Mac 可按住 ⌘ 滚动鼠标或触控板。
- **技术文档**　支持代码高亮与复制、表格、本地图片、部分 TeX 公式和 Mermaid 流程图。详见 [Markdown 范围](#markdown-范围)。
- **自动刷新**　其他程序保存文件后，Bloodslide 会重新加载。当前有未保存的修改时，自动刷新会暂停。
- **阅读导航**　按 Alt+← 或 Alt+→ 回到刚看过的位置，按 F11 切换全屏阅读。

## Roadmap

| 阶段 | 计划 |
| --- | --- |
| v0.1 · First Slide | Windows 便携版、高 DPI 适配、系统打开方式 |
| v0.2 · The Collection | 多标签阅读、大文集加载与滚动优化 |
| v0.3 · Beyond | macOS 正式版、预览扩展分发验证、PDF 导出 |

## Behind the Name

名字来自《Dexter》里的血液玻片，也向编写这款阅读器的编程语言 Blood 致意。

一片玻璃保存一段故事。读完一页，留下的可能是一句话、一个问题，或是许多年后才想起的某个细节。

---

## 启动与打开文档

点右上角的「… → 新建文稿」或按 Ctrl+N（Mac 上按 ⌘N）从空白页开始。用 Ctrl+O 打开一篇 Markdown，Ctrl+Shift+O 打开整个文件夹。macOS 对应 ⌘O 和 ⇧⌘O。也可从终端指定一个文件或目录。

```sh
./Bloodslide "/path/to/notes"
./Bloodslide "/path/to/notes/本地搜索.md"
```

- **Windows**　从资源管理器拖入单个文件或文件夹，也可通过「打开方式」选择 `Bloodslide.exe`。同时拖入多项时保留当前文集，按 Esc 可收起提示。便携版不会自动设置文件关联。推荐本地盘符路径。书库位置沿用 Leaf。
- **macOS**　支持访达的「打开方式」和窗口拖入。应用仅有临时签名，尚未公证。
- **Linux**　可在 X11 或 Wayland 会话中运行。需要 Vulkan 驱动、SQLite、Wayland 客户端库、XCB、XCB RandR、xkbcommon、FreeType、HarfBuzz 和 Fontconfig。中文字体建议安装 Noto Sans CJK SC。图形文件选择依次尝试 `/usr/bin/zenity` 和 `/usr/bin/kdialog`。取消选择会保留当前文档。X11 支持文件拖入，Wayland 下请使用文件选择器或命令行。此版本在 Linux 上不保证中文输入法可用，搜索时可以粘贴中文。

窗口缩小时会收起左侧面板。窄窗里打开列表后，选中条目即可回到正文。退出时保存普通窗口尺寸和侧栏偏好。Wayland 下无法可靠区分普通、最大化和全屏尺寸，全屏请再按 F11 退出。

## 编辑与保存

单击正文可定位，拖动可以选取文字。确认需要修改时，按 **Ctrl+E（⌘E）** 或点铅笔。当前段保留可编辑的 Markdown 标记。增减标题开头的 `#` 会立即更新字号和间距，常见的加粗、强调、删除线和行内代码也随输入更新。离开段落后隐藏标记。按 **Esc** 或点对勾返回阅读，草稿和修改标记留在窗口内，点保存或按 **Ctrl+S** 才写入文件。

- 正文中按 **Enter** 分段，上一段随即恢复排版。**Shift+Enter** 在段内换行。代码块中的 Enter 保留为普通换行。
- **Ctrl+Z** 撤销，**Ctrl+Shift+Z** 重做。Mac 上用 ⌘ 代替 Ctrl。保存后依然可以撤销，需再次保存才会改动文件。
- 进入编辑后，拖选链接文字或粗体文字可以直接替换。给简写引用链接改名时，会补上原来的引用名，例如把 `[地图]` 改为 `[路线图][地图]`，跳转目标保持不变。
- 选区截断格式标记时，可以点进段落直接改源码。若两段之间有隐藏的链接定义等内容，编辑器会保留原文并提示分段修改。
- **Ctrl+S（Mac 上按 ⌘S）** 保存当前文件。新文稿首次保存和内置示例都需要选择新文件名。从文集新建文章并保存进原目录时，会继续保留整个文集的搜索范围。
- **Ctrl+Shift+S（⇧⌘S）** 只创建新文件，不能覆盖同名文件。保存时如果检测到原文件已被修改、替换或删除，请用这个快捷键另存。
- 切换文档、重新加载或退出时，若有未保存的修改，请选择「保存」「不保存」或「取消」。选「取消」会留在当前文档，保留修改。

**Editing and saving** · Select text to copy it. Click the pencil or press Ctrl+E (⌘E on Mac) to edit, or press Ctrl+N (⌘N on Mac) for a blank document. Heading size and spacing update as you type, along with common emphasis, strikethrough and inline code. Markers stay editable until you leave the paragraph. Press Enter to start a paragraph or Esc to restore formatting and keep your edits in the window. Press Ctrl+S (⌘S on Mac) to save. Ctrl+Shift+S (⇧⌘S) creates a new file only. Undo and redo remain available after saving. Renaming a shortcut link keeps its original reference ID. Edit paragraphs separately when they contain hidden definitions between them. Click a paragraph to edit the Markdown directly if a selection would split formatting markers.

Save a copy for built-in samples or if Bloodslide detects that another program changed, replaced or deleted the original. Choose Cancel (取消) when switching documents, reloading or quitting to keep editing. Use nonblank UTF-8 `.md` or `.markdown` files up to 1 MiB each.

## 阅读与书库

| 操作 | 使用方法 |
| --- | --- |
| 打开 | Ctrl+O 选择单篇，Ctrl+Shift+O 选择整个文件夹。新文集加载成功后会替换当前列表 |
| 找文章 | Ctrl+K 搜文件名和正文，支持中英文子串。按回车切换匹配段落，当前篇无结果时打开第一篇匹配文档。Esc 清空搜索 |
| 查找本文 | Ctrl+F 在正文上方打开查找框，保留文集筛选。按段落计数，F3、Shift+F3 前后跳转，Esc 收起。当前段落的文字会标出匹配词 |
| 换页与跳转 | Page Up、Page Down 翻页。Ctrl+Home、Ctrl+End 到首尾。Ctrl+←、Ctrl+→ 切换文档。点左上角的目录图标按标题跳转。Alt+←、Alt+→ 在本次会话中后退、前进 |
| 收藏与最近 | Ctrl+D 添加或移除收藏。Ctrl+1、Ctrl+2、Ctrl+3 切换文档、最近、收藏。点击记录重新打开相应文集和文章 |
| 调整排版 | Aa 或 Ctrl+T 打开面板。字号 14–26 px，行高可调六档，面板显示取整后的像素值，最大栏宽 500–900 px。Ctrl 加滚轮、Ctrl+- 或 Ctrl+= 缩放正文，Ctrl+0 恢复 16 px 正文、26 px 行高和 640 px 栏宽 |
| 阅读视图 | 点 Aa，在阅读设置中用月亮或太阳切换浅色与深色。Ctrl+B 收起文档栏，左上角切换目录。F11 切换全屏阅读，Esc 可以退出 |
| 复制 | 拖选正文后按 Ctrl+C，可跨段并滚轮翻页。Ctrl+A 选中全文。代码块右上角的按钮复制原始代码 |
| 更新与退出 | Ctrl+R 重新加载，Ctrl+Q 正常退出 |

同时打开文集搜索和篇内查找时，回车按当前输入框中的关键词跳转，Shift+回车反向跳转。搜索框内的 Ctrl+方向键、Ctrl+Home 和 Ctrl+End 会移动输入光标。阅读时按 Esc 可先关闭本文查找或清空文集筛选，再按 Esc 退出全屏。

位置按文集路径和相对文件名分别保存。切换文档或正常退出时记录可滚动区域的比例。原文或窗口变化后定位为近似值。单独打开文件和从文集中打开同一篇会有各自的记录。启动时不自动读取历史里的路径。最近列表展示 32 条，收藏展示最多 256 条。

### 本地数据和隐私

- Windows 书库位于 `%LOCALAPPDATA%\Leaf\library.sqlite3`。macOS 书库默认位于 `~/Library/Application Support/Bloodslide/library.sqlite3`。Linux 书库位于 `$XDG_STATE_HOME/leaf/library.sqlite3`，默认使用 `~/.local/state/leaf/library.sqlite3`。它以**未加密**形式保存路径、收藏、阅读进度、外观设置以及最近一次载入的本地文件或目录的可搜索文字。只有执行保存操作时才写入 Markdown，图片文件保持不变。若无法安全打开目录或数据库，会尝试用内存保存，界面显示「仅本次会话」。
- 打开旧库时会为历史记录补充单篇与目录的类别字段。旧记录若无法判断范围，优先限制为单篇。可以通过文件夹选择器重新打开同名目录。新文集的索引建立成功后，会替换上一个全文索引。再次载入时从磁盘重新解析。SQLite 支持 FTS5 trigram 时以它筛选三个及以上字符的查询，再核对原文。短查询和不支持 FTS5 的环境使用字面子串匹配，如果旧索引无法移除，阅读器会保留原索引并提示，当前文集改用内存搜索。
- 在「最近」点「清空阅读记录」，确认后会一并移除历史、进度和检索索引，保留收藏路径和偏好。若数据库被占用或系统 SQLite 无法清理旧索引，操作会回滚并提示未清空。已经打开的内容仍然可读。再次主动打开文集会创建索引。这项操作不保证清除系统备份或磁盘残留。文件选择器还可能记录系统自己的最近文件。

## Markdown 范围

- 使用官方 `pkg/md` 的 GFM 块级和行内事件。支持标题、强调、删除线、列表、引用、任务项、代码、表格和本地链接。表格最多八列，更多列以文字显示。强调使用中等字重。普通正文块只尝试第一个语法合规的相对链接，且目标需在文集内。表格单元格里的链接显示为文字。支持简单标题片段和重复标题后缀。原始 HTML 显示为文字，不加载外部内容。
- 代码按语言进行词法高亮，覆盖 Blood、Python、Rust、Go、JavaScript、TypeScript、Shell、JSON 和常见 C 系语言。每块最多着色 4096 个标记，超过 64 KiB 或语言未知时按纯文本显示。
- 独立图片段落可加载文档所在目录及其子目录内的相对 PNG、JPEG。即使只选择单篇，也会读取它引用的合规本地图片。拒绝绝对路径、上级目录、隐藏项、链接、特殊文件与外部 URI。单图最多 8 MiB 和 1600 万像素。视图合计保留不超过 1200 万像素，每篇最多尝试绘制 12 个图片或流程图，超过限制显示说明或源码。
- Mermaid 支持 `graph` 或 `flowchart` 的 LR、TD、TB 无环流程图，可用分支、带标签的连线与矩形、圆角、菱形节点。上限为 8 KiB、24 个节点、40 条边和 128 字节标签。其他图种、循环或布局无法容纳的图回退到可复制源码。
- 数学支持行内 `$…$` 和独立 `$$…$$` 的 TeX 子集，包含上下标、希腊字母、分式、根式与常见算符。用原生字形排版，分式采用斜线。上下标可嵌套两层，分子、分母和根指数各占一层。更深的上下标或嵌套横线保留该式源码。公式最多 4096 字节，语法嵌套深度上限 16，解析步数上限 1024。查找、复制和字数统计使用排版后的可见文字。无法解析时保留源码。不会运行 TeX、脚本或外部转换器。

### 选择范围与刷新

仅支持打开和保存 UTF-8 `.md` 和 `.markdown` 文件，内容不能为空或只含空白。跳过隐藏项、符号链接、多重硬链接、非普通文件、含 NUL 或过大的文件。不接受点开头的路径分量、上级目录或文件系统根目录。在 Windows 上，隐藏属性的过滤范围从选中的文件或文件夹开始，上级目录可以带隐藏属性。单篇 1 MiB，扫描合计 16 MiB，最多 256 篇、12 层子目录和 4096 个目录项。Windows 扫描逐项累计，隐藏项与非文档也计入目录项总数。以 UTF-8 计，Windows 文件名和每一级目录名上限均为 255 字节，绝对路径上限为 4096 字节。文本块与表格单元格合计每篇上限 4096 个，文集上限 65536 个。

保存原文需要文件和所在目录可写。Bloodslide 先在同一目录写入临时文件，核对原文件后再替换。保存后会复核写入的内容。macOS 和 Linux 会保留原文件的属主和属组，macOS 还会复制自定义访问控制列表和扩展属性。系统不允许保留这些信息时，原文件和草稿都会保留，可以另存为新文件。其他平台的扩展属性与自定义访问控制列表可能改变。macOS 和 Linux 上另存为需要目标文件系统支持硬链接。

有未保存的修改时，Bloodslide 暂停自动刷新。单篇模式只监测选中的文件，图片单独变化时按 Ctrl+R。目录模式监测文集、子目录和本地位图。遇到连续文件通知时，从首条通知起最多等 500 毫秒就安排比对文档和图片的元数据。系统通知不可用时每 500 毫秒主动检查。文件保存期间暂时读不到有效内容时，阅读器保留上一版。如果当前文章已删除且文集还有其他文档，会切到第一篇并提示。载入和索引在主线程完成，大文集可能短暂停顿。

## 实现和平台

主阅读器、文档处理和构建工具使用 Blood。`app/` 使用官方 `ui.Window`、`ui.Scene` 和 `ui.VList`，在排版后只绘制可见区附近的内容。`book/` 解析 Markdown 并提供可选取的文本。`reader/` 负责目录遍历、路径检查和文件保存。`tools/` 编排构建、打包、跨目录验证和基准测试。

macOS 打包时，从 `ql/` 生成 Blood 静态库和头文件，复用 `book/` 的解析结果。`macos/QuickLook/` 和 `macos/PreviewHelper/` 使用 Swift、AppKit 与 Quick Look 实现系统预览、访达触发、只读排版及相关验收。Windows 和 Linux 的阅读器无需 Swift。

Blood 通过系统接口访问 SQLite、窗口和文件服务。上游 SDK 内含平台原生实现。仓库保留 CI 配置、清单、文档、示例与图标。迁移细节与实测结果见 [#4](https://github.com/Rosemary1812/bloodslide/issues/4) 和[验证记录](docs/verification.md)。

## 从源码构建

使用 [Blood 0.0.22](https://github.com/anomalyco/blood/releases/tag/v0.0.22)、Git 和 tar。三端的编译器压缩包、校验值、系统依赖和执行顺序见 [desktop.yml](.github/workflows/desktop.yml)。

- **Windows x64**　使用 Visual Studio x64 开发者终端，准备 Windows SDK、MSVC x64 运行库、LLVM 和 `editbin.exe`。保留开发者环境中的 `LIB`、`INCLUDE`、`VCToolsRedistDir`。
- **macOS arm64**　安装 Xcode 命令行工具，使用原生 arm64 终端。详见 [macOS 构建步骤](docs/macos.md#从源码构建)。
- **Linux x86-64**　使用 Clang 19 或更新版本、LLD、patchelf、SQLite、Wayland、XCB、XCB RandR、xkbcommon、FreeType、HarfBuzz 和 Fontconfig 的开发包。验证时另需 sqlite3 命令行工具。将 [wgpu-native v29.0.1.1](https://github.com/gfx-rs/wgpu-native/releases/tag/v29.0.1.1) 的 `include/webgpu` 和 `lib/libwgpu_native.so` 安装到 `/usr/local` 下对应目录，更新动态库缓存。打包后从应用旁边的 `lib/` 加载 wgpu。

在仓库根目录执行下列命令。首次准备会下载并校验 [SDK 提交](https://github.com/anomalyco/blood/tree/0d07ddcf89721ce27cff19f8a346029fc0f28937/pkg)，保留原始的 `pkg/` 目录结构。离线时可设置 `BLOODSLIDE_BLOOD_REPO` 为含有对应标签的本地 Git 仓库路径。准备工具不会覆盖未知的 `pkg/` 目录。

```sh
cd setup
blood run setup.main
cd ..
blood check app reader book tools ql
blood run tools.main -- build
blood test leaf reader book tools ql --engine native
blood run tools.main -- package
blood run tools.main -- verify
blood run tools.main -- benchmark
```

构建产物在 `dist/` 下。打包和搬移校验要求新的输出目录，重复运行前先移走旧的 `dist/`。测试命令只选中本项目的包，避免运行整个上游 SDK 的测试。默认测试不显示窗口。GPU 离屏、真实桌面输入、文件选择器和系统打开方式由 CI 分开运行。

## 第三方许可

`vendor/md` 与 `vendor/ansi` 以及准备步骤使用的 SDK 模块来自 [Blood v0.0.22](https://github.com/anomalyco/blood/tree/v0.0.22/pkg)。随附 [MIT 许可证](vendor/LICENSE)、[第三方声明](vendor/THIRD-PARTY-NOTICES.md) 和 [Unicode 许可证](vendor/UNICODE-LICENSE.txt)。Linux 包另附 [wgpu-native](linux/wgpu-native.LICENSE) 和 [wlr-layer-shell](linux/wlr-layer-shell.LICENSE) 声明。应用使用系统字体。Bloodslide 自有代码尚未指定开源许可证。
