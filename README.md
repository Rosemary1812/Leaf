# Leaf · 本地 Markdown 阅读器

Leaf 是一个用 Blood 0.0.22 编写的只读桌面实验，名称暂定。这个版本面向 **Linux x86-64**。窗口、文字、滚动和文件对话框使用系统原生控件。没有浏览器、WebView、网页资源、JavaScript 或本地服务器。

| 黑白灰 | 紫红色 |
| --- | --- |
| [![黑白灰主题下的阅读页](docs/screenshots/mono.png)](docs/screenshots/mono.png) | [![紫红色主题下的阅读页](docs/screenshots/plum.png)](docs/screenshots/plum.png) |

两张截图均来自 Linux 桌面版的同一篇内置示例，窗口大小和滚动位置相同。点击可查看原图。

## 快速启动

请先准备 [构建工具](#从源码构建) 和系统运行库。在仓库根目录执行下列命令即可构建并打开示例文集。

```sh
sh build.sh
./dist/Leaf
```

也可以直接打开一篇 Markdown 或整个示例目录。

```sh
./dist/Leaf "examples/溪谷漫步.md"
./dist/Leaf examples
```

无参数启动时只打开六篇内置示例。选择一个文件只会载入该文件，选择一个目录才会递归读取其下的 Markdown。新文集成功打开后替换旧文集。按 Ctrl+Q 退出。

需要兼容的 64 位 Linux 图形环境、GTK 3.24、Pango 1.50 以上、GLib、glibc 和中文字体。云端实测环境为 Debian 13 x86-64、glibc 2.41、GTK 3.24、Pango 1.56、Inter 与 Noto Sans CJK SC。建议使用较新的发行版与 Haswell / Zen 或更新的处理器。生成的程序动态链接系统库，内置六篇示例。运行已编译的程序无须安装 Blood。

## 阅读操作

| 操作 | 使用方法 |
| --- | --- |
| 选择文件或文件夹 | 工具栏中的「打开文件」和「文件夹」，也可按 Ctrl+O 和 Ctrl+Shift+O |
| 按标题跳转 | 点右边「本文目录」。长标题悬停可看全文，重名标题分别定位 |
| 搜索文集 | Ctrl+K 或 Ctrl+F，输入文件名或正文。按段落匹配，当前篇没有结果时按回车打开首个匹配文件 |
| 切换命中 | 回车或向下按钮到下一段，向上按钮到上一段。Esc 清除搜索和提示 |
| 调字号 | A− 和 A+，或 Ctrl+- 与 Ctrl+=。范围为 14 至 26 像素 |
| 切换外观 | 左下角「黑白灰」「紫红色」两套主题。工具栏月亮或太阳按钮单独切换深浅 |
| 专心阅读 | 点两边的侧栏图标收起或展开。缩窄窗口会自动折叠目录、文档栏 |
| 复制文字 | 选中单个段落或表格单元格内的文字并按 Ctrl+C |

仅在当前进程保留搜索索引、阅读位置和外观。系统文件选择器可能维护操作系统自己的最近文件列表。

## 实现

- `app/*.blood` 定义窗口、控件布局、状态机、目录与滚动位置、正文排版、搜索、主题、字号和文件切换。通过 Blood 的 `extern service` 调用 GTK 3 和 Pango。字体优先使用可用的系统字体，包含 SF Pro Text、Inter、PingFang SC、Microsoft YaHei UI 与 Noto Sans CJK SC。没有分发商业字体。
- `book/book.blood` 使用官方 [pkg/md](https://github.com/anomalyco/blood/tree/v0.0.22/pkg/md) 的 `md.parse_events(source, .Gfm, …)` 和行内事件构造文本块、单元格和经过转义的 Pango 标记，直接交给原生标签。没有调用 HTML 渲染器。官方包中未使用的其他后端源码随包保留。
- `reader/reader.blood` 负责文件描述符、逐级禁止跟随符号链接的目录遍历、编码检查和相对链接解析。链接仅在已选文集的逻辑路径表中查找，不会触发新的文件读取。
- `app/signals.c` 是 97 行 GTK ABI 桥接代码，用于原生回调队列、键盘事件、可变参数对话框、坐标和字符串传递。文档处理和界面逻辑在 Blood。测试里的 Python、Shell 都不参与程序运行。
- `vendor/` 包含 v0.0.22 的 md、ansi 所需源码和上游版权、许可声明。`examples/` 为合成文档，内置副本在 `app/samples.blood`。

### 为什么用 GTK

在同一台 Linux 云机上实测了 Blood 官方 `ui.checklist.main` 和 `ui.smoke.main`。配好 XCB 和 wgpu-native 后窗口、点击、字体和输入可用，中文需要显式选择 CJK 字体。但此版本的 [ui.desktop](https://github.com/anomalyco/blood/tree/v0.0.22/pkg/ui/desktop) 在 Linux 上为文件选择器链接了 [Unsupported 桩实现](https://github.com/anomalyco/blood/blob/v0.0.22/pkg/ui/desktop/desktop_stub.c)，上游测试也验证了这个结果。因此当前程序直接从 Blood 调用 Linux 系统控件，以获得可用的原生文件选择器和文字排版。它没有链接 Blood 的 pkg/ui。

Windows 上游有 Win32 和 IFileOpenDialog，macOS 有 AppKit 和 NSOpenPanel。[上游 Windows 指引](https://github.com/anomalyco/blood/blob/v0.0.22/docs/windows-bootstrap.md) 标注了实验状态与 Windows SDK 要求。此应用依赖 Linux GTK 链接配置和 POSIX 文件访问，尚未移植或在 Windows、macOS、WSLg 上运行。目前只提供 Linux x86-64 构建方式。

## 范围与限制

- 支持标题、强调、删除线、代码、引用、列表、只读任务项、基础 GFM 表格和本地链接。列表缩进简化，表格为等宽列，超过八列回退为文本。没有语法着色、编辑、自动重载或跨会话历史。
- 正文块内只启用第一个符合条件且目标已在文集内的相对链接。支持简单的标题片段和重名后缀 `-1` 等。没有完整的 GitHub 锚点或 URL 解码规则。表格里的链接显示为文字。
- 原始 HTML 显示为文本，图片仅显示替代文字，不访问远程网址。看不到的文档不会因点击链接而被载入。
- 只读取非空的 UTF-8 `.md` 和 `.markdown`。跳过隐藏项、符号链接、多重硬链接、非普通文件、包含 NUL 或超出单文件上限的文件。显式路径不接受隐藏分量、上级目录分量或文件系统根目录。
- 单篇 1 MiB，扫描合计 16 MiB，最多 256 篇，最多 12 层子目录和 4096 个目录项。先列出每一级目录再检查条目总数。大的目录和文件会占用内存并同步处理。文本块与表格单元格合计每篇最多 4096 个，整个文集最多 65536 个。全局超限、读取失败或没有合适文档时保留原文集。
- 这是小型实验，尚未做完整的安全审计、中文输入法联调、Wayland、高 DPI 或跨发行版验证。

## 从源码构建

使用 [Blood v0.0.22 Linux x86-64](https://github.com/anomalyco/blood/releases/tag/v0.0.22)，下载文件 `blood-0.0.22-linux-x86_64.tar.gz` 的实测 SHA-256 为 `f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b`。将解压后的 blood、Clang 19 与 lld 放入 PATH，系统需要 cc、常规 C 构建环境和上述运行库。实测 blood 0.0.22 (#22a8a91f)，Clang 19.1.7。

在源代码根目录运行以下命令。构建脚本只在 dist 下准备系统库链接名和编译器包装脚本。依赖源代码已附带。

```sh
export BLOOD_OFFLINE=1
sh build.sh
export BLOOD_CC="$PWD/dist/leaf-cc"
blood check
blood lint app reader book
blood test --engine native
sh tests/reader_check.sh
./dist/Leaf
```

快速开发构建可用 `sh build.sh --dev`。仓库不包含工具链、系统库、编译缓存或编译好的程序。

## 界面回归

需要 Xvfb、xauth、xdotool、ImageMagick 的 import、Python 3、Pillow 和 xclip。请在独立的虚拟显示器中运行，脚本会模拟键鼠并用虚拟剪贴板粘贴合成中文。坐标和截图断言针对 Adwaita、96 dpi、1440×960、1 倍缩放、上述字体、无窗口管理器的 X11 环境。两个脚本都接受待测可执行文件的绝对路径作为首个参数。

```sh
xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' bash tests/dialogs.sh
xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' python3 tests/gui.py
python3 tests/contrast.py dist/gui/*.png
```

云端使用等效的隔离 Xvfb 启动脚本。原生工作区测试通过 15/15，临时文件系统套件通过 7/7，其中五项是重复执行的 reader 单元测试。实测从系统对话框载入文件和文件夹、打开相对链接、侧栏切换、中文粘贴搜索、段落跳转、长标题和同名目录项、表格、代码、两套主题、深浅切换、键盘焦点、字号和窄窗口收起。调色板 116 个文字与背景组合最低 5.34∶1。该比值按样式颜色计算，未测量每个抗锯齿像素。

## 第三方许可

`vendor/md` 与 `vendor/ansi` 中的源码来自 [Blood v0.0.22](https://github.com/anomalyco/blood/tree/v0.0.22/pkg)。随附 [上游 MIT 许可证](vendor/LICENSE)、[第三方声明](vendor/THIRD-PARTY-NOTICES.md) 和 [Unicode 许可证](vendor/UNICODE-LICENSE.txt)。这些条款适用于相应上游组件。Leaf 自有代码尚未指定开源许可证。
