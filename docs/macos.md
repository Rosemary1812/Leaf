# 在 Mac 上使用 Bloodslide

测试版适用于 **Apple Silicon（M 系列）和 macOS 15 或更高版本**。当前没有 Intel 安装包。应用使用系统框架和 SQLite，阅读时无需安装 Homebrew 或 Blood。

## 打开应用

1. 在 [macOS 构建记录](https://github.com/Rosemary1812/bloodslide/actions/workflows/desktop.yml) 里选一次绿色通过的运行。登录 GitHub 后，在 Artifacts 中下载 `Bloodslide-macos-15`。
2. 解压构建产物。如果里面还有 `Bloodslide-macos-arm64.zip`，再解压一次。把 `Bloodslide.app` 拖入「应用程序」。
3. 双击应用阅读内置指南，或在访达中右键单个 `.md` 或 `.markdown` 文件，用「打开方式」选择 Bloodslide。阅读整个目录时用「文件 → 打开文件夹」。

这是临时签名（ad hoc）的测试版，尚无 Developer ID 签名和 Apple 公证。macOS 可能阻止首次启动。请先核对下载来源和构建记录，按 [Apple 的安全提示](https://support.apple.com/zh-cn/102445) 处理。也可以使用下方命令在本机编译。

## 常用操作

| 操作 | 快捷键 |
| --- | --- |
| 打开文件、打开文件夹 | ⌘O、⇧⌘O |
| 新建文稿 | ⌘N |
| 保存、另存为新文件 | ⌘S、⇧⌘S |
| 查找本文、下一处、上一处 | ⌘F、⌘G、⇧⌘G |
| 搜索框内全选、剪切、复制、粘贴 | ⌘A、⌘X、⌘C、⌘V |
| 搜索文集、重新加载 | ⌘K、⌘R |
| 收藏或取消收藏 | ⌘D |
| 文档、最近、收藏 | ⌘1、⌘2、⌘3 |
| 后退、前进 | `⌘[`、`⌘]` |
| 阅读设置、恢复默认排版 | ⌘T、⌘0 |
| 放大或缩小文字 | ⌘=、⌘−，或按住 ⌘ 滚动鼠标或触控板 |
| 显示或隐藏文档栏、切换全屏 | ⌘B、⌃⌘F |
| 退出 | ⌘Q |

按 ⌘N 可从空白页开始，首次保存时再选择文件名。点正文就能编辑当前段的 Markdown。回车分段，⇧回车在段内换行。将光标移到另一段或按 Esc 恢复排版，按 ⌘S 保存。内置示例只能另存为新文件。若检测到原文件已被修改、替换或删除，请用 ⇧⌘S 选择未占用的文件名。

有未保存的修改时，自动刷新会暂停。切换文档、重新加载或退出时选「取消」，即可留在当前文档继续编辑。

文件名和正文支持中文。请选择非空白的本地 UTF-8 `.md` 或 `.markdown` 文件，单篇上限 1 MiB。阅读器跳过隐藏项、符号链接和多重硬链接。命令行指定临时目录时，使用真实路径，例如 `/private/tmp`。

书库默认保存在 `~/Library/Application Support/Bloodslide/library.sqlite3`。显式设置 `XDG_STATE_HOME` 时，改用 `$XDG_STATE_HOME/leaf/library.sqlite3`。数据库以明文保存路径、进度、收藏、偏好和最近一次载入的全文索引。出现「仅本次会话」时，退出后本次阅读记录不会保留。

## 从源码构建

准备 Xcode 命令行工具、Git 和 [Blood 0.0.22 arm64](https://github.com/anomalyco/blood/releases/tag/v0.0.22)。从仓库根目录执行。

```sh
export BLOOD_TOOLCHAIN=local
cd setup
blood run setup.main
cd ..
blood check app reader book tools
blood run tools.main -- build
BLOODSLIDE_MEDIA_TEST=1 blood test leaf reader book tools --engine native
blood run tools.main -- package
blood run tools.main -- verify
blood run tools.main -- benchmark
```

`dist/Bloodslide` 是可执行文件，`dist/Bloodslide.app` 是临时签名的应用，`dist/Bloodslide-macos-arm64.zip` 用于分发测试。打包会检查系统库路径和实际最低系统版本，生成图标、写入许可声明并检查签名。本机编译所需的最低系统版本可能高于 15，以应用内 `Info.plist` 为准。再次打包前请先移走旧的 `dist/`。

[桌面验证](../.github/workflows/desktop.yml) 在 macOS 15 上构建，然后把同一个 ZIP 带到 macOS 26 再验收。常规验证会解压到含中文与空格的目录，检查签名，并通过实际渲染器输出阅读、查找和深色场景。仅在隔离的 macOS CI 中运行 `mac-open`，验证系统首次打开、再次打开其他文件、外部保存与正常退出。
