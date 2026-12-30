# 在 Mac 上使用 Bloodslide

测试版适用于 **Apple Silicon（M 系列）和 macOS 15 或更高版本**。当前没有 Intel 安装包。应用使用系统框架和 SQLite，阅读时无需安装 Homebrew 或 Blood。

## 打开应用

1. 在 [macOS 构建记录](https://github.com/Rosemary1812/bloodslide/actions/workflows/desktop.yml) 里选一次绿色通过的运行。登录 GitHub 后，在 Artifacts 中下载 `Bloodslide-macos-15`。
2. 解压构建产物。如果里面还有 `Bloodslide-macos-arm64.zip`，再解压一次。把 `Bloodslide.app` 拖入「应用程序」。
3. 双击应用阅读内置指南，或在访达中右键单个 `.md` 或 `.markdown` 文件，用「打开方式」选择 Bloodslide。阅读整个目录时用「文件 → 打开文件夹」。

这是临时签名（ad hoc）的测试版，尚无 Developer ID 签名和 Apple 公证。macOS 可能阻止首次启动。请先核对下载来源和构建记录，按 [Apple 的安全提示](https://support.apple.com/zh-cn/102445) 处理。也可以使用下方命令在本机编译。

## 访达快速预览

**选中再按空格**。系统快速查看会自行选择可用的扩展。安装应用后，可在系统设置的「登录项与扩展」中检查快速查看扩展是否启用。系统可能选择其他已安装的 Markdown 预览器，尤其是临时签名构建。再按空格或 Esc 返回访达。这条路径无需启动菜单栏辅助程序。

**按住快捷键并单击**。在 Bloodslide 的「阅读」菜单中点「访达快捷预览…」。首次使用点菜单栏眼睛图标，选「请求辅助功能权限…」。为 **Bloodslide Preview** 开启权限，再点「已授权，重新检测」。如未出现提示，可从系统设置的「隐私与安全性 → 辅助功能」中检查。按住 ⌥，在前台访达窗口内对本地 Markdown 文件执行以下操作。

| 操作 | 效果 |
| --- | --- |
| 停在文件上约 180 毫秒 | 临时预览，松开 ⌥ 就关闭 |
| 单击文件，再松开 ⌥ | 固定浮窗。按 Esc、点关闭图标或点窗外即可收起 |
| 在浮窗内按 ⌘F | 查找本文，按 ⌘G 或 ⇧⌘G 切换匹配。Esc 先关闭查找 |
| 选中文字按 ⌘C | 复制选区。浮窗只读 |
| 点左上角展开图标 | 在新阅读窗口中打开当前文件，定位到预览对应的段落 |

菜单栏可选择 ⌥、⇧⌥ 或 ⌘⌥，也可关闭悬停，仅保留单击。访达仍会收到原来的鼠标操作，组合键可能改变选择。程序不会改动默认打开方式或自行设置开机启动。点「暂停预览」即可停止监听，点「退出快捷预览」结束辅助程序。

快捷预览按需读取访达指针下的本地文件。仅在辅助程序开启并获授权后检测修饰键状态，触发预览时使用辅助功能确认命中的文件。无法确认目标、未下载的云端文件、远程卷或链接文件会跳过。固定时跟随原地写入与文件替换。读取失败会保留上一次成功的内容并提示，关闭时停止跟踪。预览不写入主阅读器的最近记录。图像显示替代文本，Mermaid 保留代码，超出排版预算时可退回纯文本。文档块和表格单元格合计超过 4096 个时可继续预览，无法展开到主阅读器。

[快速查看的浅色与深色](screenshots/quicklook.png) · [浮窗实测](screenshots/finder-window.png) · [查找和文件变化 GIF](screenshots/finder-window.gif)。使用示例文档，快速查看为控制器离屏渲染，浮窗为独立虚拟屏上的测试窗口。测试程序直接传入文件，未验证访达实际调用或用户设备上的授权流程。

## 常用操作

| 操作 | 快捷键 |
| --- | --- |
| 打开文件、打开文件夹 | ⌘O、⇧⌘O |
| 开始或结束编辑 | ⌘E，Esc 返回阅读 |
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

按 ⌘N 可从空白页开始，首次保存时再选择文件名。单击正文不会改字。按 ⌘E 或点铅笔编辑当前段的 Markdown。回车分段，⇧回车在段内换行。将光标移到另一段或按 Esc 恢复排版，按 ⌘S 保存。内置示例只能另存为新文件。若检测到原文件已被修改、替换或删除，请用 ⇧⌘S 选择未占用的文件名。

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
blood check app reader book tools ql
blood run tools.main -- build
BLOODSLIDE_MEDIA_TEST=1 blood test leaf reader book tools ql --engine native
blood run tools.main -- package
blood run tools.main -- verify
blood run tools.main -- verify-previews
blood run tools.main -- benchmark
```

`dist/Bloodslide` 是可执行文件，`dist/Bloodslide.app` 是临时签名的应用，`dist/Bloodslide-macos-arm64.zip` 用于分发测试。打包会检查系统库路径和实际最低系统版本，生成图标、写入许可声明并检查签名。本机编译所需的最低系统版本可能高于 15，以应用内 `Info.plist` 为准。再次打包前请先移走旧的 `dist/`。

[桌面验证](../.github/workflows/desktop.yml) 在 macOS 15 上构建，然后把同一个 ZIP 带到 macOS 26 再验收。常规验证会解压到含中文与空格的目录，检查签名，并通过实际渲染器输出阅读、查找和深色场景。仅在隔离的 macOS CI 中运行 `mac-open`，验证系统首次打开、再次打开其他文件、外部保存与正常退出。
