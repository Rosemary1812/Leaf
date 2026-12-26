<div align="center">

<img src="docs/bloodslide.svg" width="124" alt="透明载玻片上的一滴暗红色血液">

# Bloodslide

*Every page leaves a trace.*<br>
每一页，都留下痕迹。

一款用 [Blood](https://github.com/anomalyco/blood/tree/v0.0.22) 和 GTK 3 编写的本地 Markdown 阅读器。

[平台与下载](#download) · [功能](#features) · [路线图](#roadmap) · [名字的由来](#behind-the-name) · [使用指南](#启动)

</div>

## About

打开一篇文章，或者选中存放笔记的整个文件夹。左边是文档，右边是目录，中间留给正文。想安静读完一篇长文时，可以把两边都收起来。

Bloodslide 只读原文。搜索、公式排版和流程图绘制都在本机完成，无需账户或网络服务。

| 黑白灰 | 紫红色 |
| --- | --- |
| [![黑白灰 · 浅色](docs/screenshots/mono.png)](docs/screenshots/mono.png) | [![紫红色 · 浅色](docs/screenshots/plum.png)](docs/screenshots/plum.png) |
| [![黑白灰 · 深色](docs/screenshots/mono-dark.png)](docs/screenshots/mono-dark.png) | [![紫红色 · 深色](docs/screenshots/plum-dark.png)](docs/screenshots/plum-dark.png) |

以上为更名前的 Leaf 界面。四张图来自同一篇技术手记，使用相同的窗口尺寸和阅读位置。也可以查看 [书库、公式、表格与本地图片](docs/screenshots/library.png) 或 [排版面板](docs/screenshots/settings.png)。

## Download

| 平台 | 当前状态 |
| --- | --- |
| Linux x86-64 | 可[从源码构建](#从源码构建)，生成 `dist/Bloodslide` |
| Windows x64 | 移植中，本分支尚未包含 Windows 安装包 |
| macOS | 计划适配 |

## Features

- **文集搜索**　按 Ctrl+K 搜索文件名和正文，按回车在匹配段落间跳转。
- **继续阅读**　从最近记录重新打开文章，回到上次阅读的位置。按 Ctrl+D 收藏。
- **阅读排版**　按 Ctrl+T 调整字号、行距和栏宽，支持浅色与深色主题。
- **技术文档**　支持代码高亮与复制、表格、本地图片、部分 TeX 公式和 Mermaid 流程图。详见 [Markdown 范围](#markdown-范围)。
- **自动刷新**　在编辑器里保存文件，阅读窗口随之更新。

## Roadmap

| 阶段 | 计划 |
| --- | --- |
| v0.1 · First Slide | Windows 便携版、高 DPI 适配、系统打开方式 |
| v0.2 · The Collection | 多标签阅读、大文集加载与滚动优化 |
| v0.3 · Beyond | macOS 适配、系统快速预览、PDF 导出 |

## Behind the Name

名字来自《Dexter》里的血液玻片，也向编写这款阅读器的编程语言 Blood 致意。

一片玻璃保存一段故事。读完一页，留下的可能是一句话、一个问题，或是许多年后才想起的某个细节。

---

## 启动

在 Linux 构建产物所在目录运行 `./Bloodslide` 即可打开六篇内置示例。无需安装 Blood。也可以直接指定文档或目录。

```sh
./Bloodslide "examples/技术手记/本地搜索.md"
./Bloodslide "examples/技术手记"
```

从源代码使用时，先按下文构建，把上述命令中的 `./Bloodslide` 换成 `./dist/Bloodslide`。要复现截图，在「技术手记」里点「本地搜索」，按 Ctrl+D 收藏。点右栏的「衡量检索质量」可看到公式和图片。

程序动态链接 GTK 3.24、GLib、GDK、GdkPixbuf、Pango 1.50 以上、PangoCairo、Cairo、SQLite 3 和 glibc。需要 Linux 图形会话、可用的 GTK 符号图标和中文字体。建议使用 Adwaita、Inter 和 Noto Sans CJK SC。云端实测环境为 Debian 13 x86-64、glibc 2.41、GTK 3.24、Pango 1.56.3、Cairo 1.18.4、SQLite 3.46.1。较旧的系统或处理器可能无法运行这个二进制文件。

为兼容旧版 Leaf，书库仍使用原有的 `leaf` 目录，已有收藏、阅读进度和设置可继续使用。

## 阅读与书库

| 操作 | 使用方法 |
| --- | --- |
| 打开 | Ctrl+O 选择单篇，Ctrl+Shift+O 选择整个文件夹。新文集加载成功后会替换当前列表 |
| 找文章 | Ctrl+K 或 Ctrl+F 搜文件名和正文，支持中英文子串。按回车切换匹配段落，当前篇无结果时打开第一篇匹配文档。Esc 清空搜索 |
| 换页与跳转 | Page Up、Page Down 翻页。Ctrl+Home、Ctrl+End 到首尾。Ctrl+←、Ctrl+→ 切换文档。右栏按标题跳转，长标题悬停可看全文 |
| 收藏与最近 | Ctrl+D 添加或移除收藏。Ctrl+1、Ctrl+2、Ctrl+3 切换文档、最近、收藏。点击记录重新打开相应文集和文章 |
| 调整排版 | Aa 或 Ctrl+T 打开面板。字号 14–26 px，行距倍率 1.00–1.50，最大栏宽 500–900 px。Ctrl+-、Ctrl+= 缩放文字，Ctrl+0 恢复 17 px、1.20 和 700 px |
| 阅读视图 | 左下角选黑白灰或紫红色，月亮与太阳切换深浅。Ctrl+B 收起文档栏，右上角切换目录。缩小窗口时侧栏自动折叠 |
| 复制 | 在单个段落或表格单元格中选中文字并按 Ctrl+C。代码块右上角的按钮复制原始代码 |
| 更新与退出 | 保存文档后自动刷新，也可以按 Ctrl+R 重读。Ctrl+Q 正常退出 |

位置按文集路径和相对文件名分别保存。切换文档或正常退出时记录可滚动区域的比例。原文或窗口变化后定位为近似值。单独打开文件和从文集中打开同一篇会有各自的记录。启动时不自动读取历史里的路径。最近列表展示 32 条，收藏展示最多 256 条。

### 本地数据和隐私

- 书库存放在 `$XDG_STATE_HOME/leaf/library.sqlite3`，默认使用 `~/.local/state/leaf/library.sqlite3`。它以**未加密**形式保存路径、收藏、阅读进度、外观设置以及最近一次载入的本地文件或目录的可搜索文字。不会修改 Markdown 或图片。若无法安全打开目录或数据库，会尝试用内存保存，界面显示「仅本次会话」。
- 新的本地文集会替换上一个全文索引。再次载入时从磁盘重新解析。SQLite 支持 FTS5 trigram 时以它筛选三个及以上字符的查询，再核对原文。短查询和不支持 FTS5 的环境使用字面子串匹配，索引不可用时直接搜索内存中的内容。
- 在「最近」点「清空阅读记录」会移除历史、进度和检索索引，保留收藏路径和偏好。已经打开的内容仍然可读。再次主动打开文集会创建索引。这项操作不保证清除系统备份或磁盘残留。文件选择器还可能记录系统自己的最近文件。

## Markdown 范围

- 使用官方 `pkg/md` 的 GFM 块级和行内事件。支持标题、强调、删除线、列表、引用、任务项、代码、表格和本地链接。表格最多八列，更多列以文字显示。每个正文块只启用第一个符合条件、且目标已在文集内的相对链接。支持简单标题片段和重复标题后缀。原始 HTML 显示为文字，不加载外部内容。
- 代码按语言进行词法高亮，覆盖 Blood、Python、Rust、Go、JavaScript、TypeScript、Shell、JSON 和常见 C 系语言。每块最多着色 4096 个标记，超过 64 KiB 或语言未知时按纯文本显示。
- 独立图片段落可加载文档所在目录及其子目录内的相对 PNG、JPEG。即使只选择单篇，也会读取它引用的合规本地图片。拒绝绝对路径、上级目录、隐藏项、链接、特殊文件与外部 URI。单图最多 8 MiB 和 1600 万像素。视图合计保留不超过 1200 万像素，每篇最多尝试绘制 12 个图片或流程图，超过限制显示说明或源码。
- Mermaid 支持 `graph` 或 `flowchart` 的 LR、TD、TB 无环流程图，可用分支、带标签的连线与矩形、圆角、菱形节点。上限为 8 KiB、24 个节点、40 条边和 128 字节标签。其他图种、循环或布局无法容纳的图回退到可复制源码。
- 数学支持行内 `$…$` 和独立 `$$…$$` 的 TeX 子集，包含上下标、希腊字母、分式、根式与常见算符。用原生字形排版，分式采用斜线。公式最多 4096 字节，嵌套深度上限 16，解析步数上限 1024。无法解析时保留转义后的源码。不会运行 TeX、脚本或外部转换器。

### 选择范围与刷新

只读取非空 UTF-8 `.md` 和 `.markdown`。跳过隐藏项、符号链接、多重硬链接、非普通文件、含 NUL 或过大的文件。显式路径不接受隐藏分量、上级目录或文件系统根目录。单篇 1 MiB，扫描合计 16 MiB，最多 256 篇、12 层子目录和 4096 个目录项。每一级先列出目录再检查总数。文本块与表格单元格合计每篇上限 4096 个，文集上限 65536 个。

每 400 毫秒检查元数据，变化稳定一轮后刷新。单篇模式只监测选中的文档，图片单独变化时按 Ctrl+R。目录模式同时监测子目录、文档与本地位图。无法完整读取文集时保留上次内容。若当前文档已从文件夹移除但其他文件仍可用，会打开第一篇并提示。载入和索引在主线程处理，大文集可能短暂停顿。

## 实现和平台

- `app/*.blood` 管理原生控件、状态、排版、搜索、SQLite 语句、Mermaid 解析与布局。`app/signals.c`、`storage.c`、`media.c` 桥接 GTK 回调、系统文件与数据库接口、图像解码、Cairo 绘制和文件监测。
- `book/` 使用官方 [pkg/md](https://github.com/anomalyco/blood/tree/v0.0.22/pkg/md) 的 `md.parse_events` 与行内事件生成文字、表格和转义的 Pango 标记，另有高亮和公式解析。`reader/` 逐级打开目录并禁止跟随符号链接。`examples/` 全部是合成文档，图表数值也为示例。Python 和 Shell 用于构建或测试。
- Blood 0.0.22 的 [Linux 文件选择器](https://github.com/anomalyco/blood/blob/v0.0.22/pkg/ui/desktop/desktop_stub.c) 仍返回 Unsupported，因此 Bloodslide 从 Blood 直接调用 GTK 3。系统字体栈包含 SF Pro Text、Inter、PingFang SC、Microsoft YaHei UI 和 Noto Sans CJK SC。包内不分发商业字体。
- 目前依赖 Linux 和 POSIX 文件接口。本分支尚未包含 macOS 和 Windows 移植，未实测 WSLg，也未完整验证 Wayland、高 DPI、中文输入法或多种发行版。应用尚未做完整安全审计。

## 从源码构建

下载 [Blood v0.0.22 Linux x86-64](https://github.com/anomalyco/blood/releases/tag/v0.0.22) 的 `blood-0.0.22-linux-x86_64.tar.gz`。已核对 SHA-256 为 `f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b`。将解压后的 blood、Clang 和 lld 加入 PATH，准备 cc、常规 C 构建环境和前述系统运行库。实测 blood 0.0.22 (#22a8a91f) 和 Clang 19.1.7。

```sh
export BLOOD_OFFLINE=1
sh build.sh
export BLOOD_CC="$PWD/dist/leaf-cc"
blood check
blood lint app reader book
blood test --engine native
sh tests/reader_check.sh
./dist/Bloodslide "examples/技术手记"
```

开发构建可用 `sh build.sh --dev`。构建脚本只在 dist 下准备本机系统库链接名和编译器包装脚本。依赖包源码已附带。

### 原生窗口回归

需要 Xvfb、xauth、xdotool、xclip、ImageMagick 的 import、Python 3、SQLite 模块和 Pillow。请用独立虚拟显示器运行。脚本在临时数据目录内启动实际可执行文件，发送键鼠操作并使用虚拟显示器的剪贴板。坐标基于 Adwaita、Inter、Noto Sans CJK SC、96 dpi、1440×960、1 倍缩放、无窗口管理器的 X11。四个交互套件均接受待测可执行文件的绝对路径作为首个参数。

```sh
xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' bash tests/dialogs.sh
xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' python3 tests/gui.py
xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' python3 tests/media.py
xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' python3 tests/reading.py
python3 tests/contrast.py dist/gui/*.png dist/reading/*.png
```

云端使用等效的隔离 Xvfb 启动脚本。工作区含 32 个原生测试。临时文件系统套件另跑 7 项，包含 5 项复用的 reader 单元测试。窗口回归覆盖系统对话框、中文搜索、同名与长标题、窄窗、焦点、主题、排版、实际剪贴板、进度恢复、书库清理、媒体边界与磁盘更新。对比度测试按 156 组样式文字与背景计算，最低为 5.17∶1。截图另行检查有无绿色占优的像素。

## 第三方许可

`vendor/md` 与 `vendor/ansi` 来自 [Blood v0.0.22](https://github.com/anomalyco/blood/tree/v0.0.22/pkg)。随附 [上游 MIT 许可证](vendor/LICENSE)、[第三方声明](vendor/THIRD-PARTY-NOTICES.md) 和 [Unicode 许可证](vendor/UNICODE-LICENSE.txt)。这些条款适用于相应上游组件。Bloodslide 自有代码尚未指定开源许可证。
