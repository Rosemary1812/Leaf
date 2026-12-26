# 在 Mac 上使用 Bloodslide

测试版适用于 **Apple Silicon（M 系列）和 macOS 15 或更高版本**。当前没有 Intel 安装包。应用内含 GTK 3、图标和输入法模块，阅读时无需安装 Homebrew 或 Blood。

## 打开应用

1. 在 [macOS 构建记录](https://github.com/Rosemary1812/bloodslide/actions/workflows/macos.yml?query=branch%3Afeat%2Fmacos-desktop) 里选一次绿色通过的运行。登录 GitHub 后，在 Artifacts 中下载 `Bloodslide-macos-arm64`。
2. 解压构建产物。如果里面还有 `Bloodslide-macos-arm64.zip`，再解压一次。把 `Bloodslide.app` 拖入「应用程序」。
3. 双击应用阅读内置指南，或在访达中右键单个 `.md` 或 `.markdown` 文件，用「打开方式」选择 Bloodslide。阅读整个目录时用「文件 → 打开文件夹」。

这是临时签名（ad hoc）的测试版，尚无 Developer ID 签名和 Apple 公证。macOS 可能阻止首次启动。请先核对下载来源和构建记录，按 [Apple 的安全提示](https://support.apple.com/zh-cn/102445) 处理。也可以使用下方命令在本机编译。

## 常用操作

| 操作 | 快捷键 |
| --- | --- |
| 打开文件、打开文件夹 | ⌘O、⇧⌘O |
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

文件名和正文支持中文。请选用普通的本地 UTF-8 文件。阅读器跳过隐藏项、符号链接和多重硬链接。命令行指定临时目录时，使用真实路径，例如 `/private/tmp`。

书库默认保存在 `~/Library/Application Support/Bloodslide/library.sqlite3`。显式设置 `XDG_STATE_HOME` 时，改用 `$XDG_STATE_HOME/leaf/library.sqlite3`。数据库以明文保存路径、进度、收藏、偏好和最近一次载入的全文索引。应用不会修改原文。出现「仅本次会话」时，退出后本次阅读记录不会保留。

## 从源码构建

在 Apple Silicon Mac 上使用原生 arm64 终端、Xcode 命令行工具、Python 3.9+ 和位于 `/opt/homebrew` 的 Homebrew。以下命令从仓库根目录执行，下载并校验 [Blood 0.0.22](https://github.com/anomalyco/blood/releases/tag/v0.0.22)。

```sh
set -eu
brew install gtk+3 adwaita-icon-theme librsvg pkgconf
sdk="$(mktemp -d)"
curl -fL --retry 3 -o "$sdk/blood.tgz" https://github.com/anomalyco/blood/releases/download/v0.0.22/blood-0.0.22-macos-arm64.tar.gz
echo "c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4  $sdk/blood.tgz" | shasum -a 256 -c -
tar -xzf "$sdk/blood.tgz" -C "$sdk"
export PATH="$sdk:$PATH" BLOOD_OFFLINE=1
sh build.sh
blood check
blood lint app reader book
blood test --engine native
sh tests/reader_check.sh
python3 -B -m unittest discover -s tests/macos -p 'test_bundle.py' -v
python3 macos/bundle.py
codesign --verify --deep --strict dist/Bloodslide.app
open -a "$PWD/dist/Bloodslide.app" "$PWD/examples/技术手记/本地搜索.md"
```

`dist/Bloodslide` 是开发用的可执行文件，依赖本机的 GTK。打包脚本把依赖、图标和许可说明放进应用，重写动态库路径并临时签名。再次打包前，请先移走已有的 `dist/Bloodslide.app`。在较新系统上本地构建时，以应用内 `Info.plist` 的 `LSMinimumSystemVersion` 为准。

要保留应用目录结构和执行权限，可在 macOS 上压缩。

```sh
ditto -c -k --keepParent dist/Bloodslide.app dist/Bloodslide-macos-arm64.zip
```

[测试流程](../.github/workflows/macos.yml) 在 macOS 15 上构建，将同一个压缩包移到 macOS 15 和 26 的新环境中，复验签名，通过系统打开中文文档并验证自动刷新和历史记录。窗口测试使用单独编译的测试模块，截图只包含应用内容。模块和测试数据均不随应用分发。
