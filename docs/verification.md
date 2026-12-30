# Blood 桌面版迁移与验证

[迁移计划 #4](https://github.com/Rosemary1812/bloodslide/issues/4) · [变更 #6](https://github.com/Rosemary1812/bloodslide/pull/6) · [原版 6b02e7c](https://github.com/Rosemary1812/bloodslide/tree/6b02e7c)

迁移完成时，主应用、构建、打包、基准和回归测试都由 Blood 实现。新增的 macOS 预览使用 Blood 解析和 Swift 系统界面。移除了原来的 9 个 C 源文件、1 个头文件、2 个 Objective-C 文件、20 个 Python 文件和 3 个 Shell 脚本。GitHub Actions 负责准备编译器和操作系统依赖、运行 Blood 命令、传递构建产物。

## 迁移时保留的边界

- **窗口和文字**　[阅读器](../app/desktop.blood)使用官方 UI，借助可变高度列表绘制可见区。重排时保留阅读位置或刚跳转的标题。查找、复制与字数使用同一份可见文本。例如示例中的分式变成斜线分数，计数由 603 变为 595。
- **文件和书库**　[导入](../reader/reader.blood)按用户选择的单篇或目录逐级检查路径。原子保存、保存中暂时为空和删除是不同事件。加载旧 SQLite 库时补充范围字段，保留收藏、进度和偏好。新索引建立失败会回滚，当前文集可在内存搜索。若旧库依赖系统 SQLite 缺失的全文检索模块，旧索引可能保留，清空失败时会提示。
- **依赖**　Blood 通过平台接口访问 SQLite、文件系统、窗口、菜单和拖放。官方 UI 自带原生后端。[准备工具](../setup/src/main.blood)按固定提交取出未经修改的上游包。Linux 随包提供 wgpu，图形文件对话框调用 Zenity 或 KDialog。签名、图标处理和部分归档使用系统工具。

## 验证路径

按[源码构建说明](../README.md#从源码构建)安装 Blood 0.0.22 并准备 SDK，然后在项目根目录运行。打包和解压验证使用新建的 `dist/`，重复验证前先移走上次的输出。

```sh
blood check app reader book tools ql
blood lint app reader book tools ql
blood run tools.main -- build
BLOOD_NO_VERDICT_CACHE=1 BLOODSLIDE_MEDIA_TEST=1 blood test leaf reader book tools ql --engine native --timeout 60
blood run tools.main -- package
blood run tools.main -- verify
blood run tools.main -- benchmark
```

上面的环境变量写法适用于 POSIX Shell。Windows 请按 [Desktop 工作流](../.github/workflows/desktop.yml) 设置环境。Linux 上的验证还需 sqlite3 命令行工具。默认套件中受环境开关保护的窗口测试会提前返回，真实系统交互以工作流里的独立步骤为准。

| 验收面 | 如何判断 |
| --- | --- |
| 阅读与交互 | [事件测试](../app/workflow_tests.blood)按真实布局定位按钮，覆盖选择文集、中文搜索、重复标题、历史跳转、收藏、恢复进度、刷新和清空。文件选择与剪贴板在该组离屏测试中使用模拟服务。 |
| 编辑与保存 | [保存测试](../reader/save_tests.blood)覆盖中文与换行、连续保存、同名替换、文件删除、只读文件、链接和另存时的同名冲突。[文件属性测试](../reader/save_metadata_tests.blood)核对保存前后的属主、属组和权限，并在 macOS 上检查扩展属性。手动验证时，修改示例后切换文档，选「取消」核对修改仍在。另存为新文件，在窗口里继续改但不保存。用其他程序改写该文件，再回到 Bloodslide 保存，核对磁盘上的外部改动和窗口里的草稿都保留。 |
| 文件和书库 | [读取测试](../reader/filesystem_tests.blood)和[书库测试](../app/library_tests.blood)使用临时目录与独立库，覆盖旧结构升级、文件与同名目录互换、多窗口索引隔离、链接与异常输入。 |
| 正文编辑 | [新建与首次保存](../app/inline_new_tests.blood)和[分段](../app/inline_break_tests.blood)通过原生窗口事件验证点选、输入、换行、撤销和保存后继续写。[保存测试](../reader/save_tests.blood)核对原文件身份、内容、外部修改与写入结果。 |
| 选区与光标 | [拖选替换](../app/inline_markup_tests.blood)会保存并重读链接、粗体、实体和跨段文本。把链接名改成另一个已有的引用名，重开文集再点击，应仍能跳转到原来的文件。[源码范围](../book/selection_tests.blood)区分同名链接、代码及表格。组合用例遍历 6,078 个选区，所有允许替换的范围都要重新解析并比对显示文字。选区割裂不兼容的标记时保留原文。[保存时的选区](../app/inline_saved_selection_tests.blood)覆盖首次保存、取消、同名和外部改动冲突、文集刷新及粘贴后拆段。[上下键](../app/inline_offsets_tests.blood)跨越短段后应回到原来的列，按住 Shift 仍保持选区方向。[窄窗工具栏](../app/inline_toolbar_tests.blood)连续改变窗口宽度，核对按钮、标题与未保存提示。 |
| 段落边界 | [跨段编辑](../app/inline_boundary_tests.blood)覆盖正反向拖选、退格、向前删除和剪切。选区夹有不可见的引用定义时，修改应被阻止，原文和跳转目标都保留。另核对代码块中按回车只换一行，正文中按回车正常分段。 |
| 中文输入 | [输入事件](../app/inline_ime_tests.blood)覆盖预编辑、选区和取消。macOS 开启媒体测试后还在[离屏 AppKit 文本视图](../app/ime_native_tests.blood)上按顺序提交中文并保存。输入拼音时点新建，在确认框里直接保存或取消后再保存，文件只应包含已上屏的文字。[组词前后截图](screenshots/inline-ime.png)和[动图](screenshots/inline-ime.gif)记录了在正文中间组词及取消新建后保存的过程。[光标测试](../app/inline_offsets_tests.blood)对比点击、跨段拖选、输入和缩放后的字形位置，覆盖中文标点、英文和组合字符。候选窗位置、真实输入法和系统剪贴板需要单独交互验收。 |
| 图像与长文 | 启用 `BLOODSLIDE_MEDIA_TEST=1` 后使用真实渲染后端。[图像测试](../app/media_window_tests.blood)检查图片更新、图表和窄窗。[长文测试](../app/anchor_window_tests.blood)让目标之前的内容增高超过 300 逻辑点，再检查目标标题仍距正文顶部 20 逻辑点，允许 1 点绘制误差。 |
| 三端归档 | 在含空格和中文的不同路径重新解压，启动归档内程序，检查三幅场景 PNG 有效且内容不同。真实窗口分别验证翻页、篇内查找、文集搜索、收藏和字号。[系统剪贴板回归](../app/incoming_window_tests.blood)检查正文粘贴中文、保存后读回、新建、剪切和撤销。仅使用 GitHub 托管的临时桌面和示例文本。 |
| Windows x64 | 检查 PerMonitorV2、居中、滚轮累积和 ZIP 文件清单。向测试窗口发送系统文件拖放消息，验证中文文件、目录和多选处理。[独立进程](../tools/windows_acceptance.blood)打开中文文件，确认标题、大小窗口图标和消息响应，按 End 后正常关闭，重新读取进度和窗口偏好。 |
| Linux x86-64 | 确认实际加载包内 wgpu。在 Xvfb 下检查 XDND、Zenity、链接与侧栏。用独立 XCB 连接模拟窗口管理器响应，核对全屏和最大化请求。另用未映射的私有窗口树验证客户端列表过时的情况。[独立进程](../tools/linux_acceptance.blood)翻页、收藏后退出，再核对索引、进度和偏好。 |
| macOS arm64 | macOS 15 构建，核对系统库、最低版本与临时签名。macOS 26 再验同一 ZIP。检查菜单快捷键与紧随其后的文字能否在同一批事件中按序处理。[LaunchServices](../tools/mac_acceptance.blood)打开两篇中文文件，验证复用同一个进程、外部原子保存后更新索引、正常退出后保存偏好。 |

### 阅读和预览

- [阅读事件](../app/reading_flow_tests.blood)按实际布局点击控件，核对左侧目录、查找、进度、编辑、退出、保存和浮窗展开的段落位置。[刷新测试](../app/reading_refresh_tests.blood)检查前插内容后查找计数、标题、菜单和编辑插入点。[前后截图](screenshots/reading-first.png)和[步骤对照](screenshots/reading-first.gif)来自改前 `45d57d5` 和改后的离屏原生窗口，使用相同示例数据。
- macOS 上先打包，再运行 `blood run tools.main -- verify-previews`。此命令编译并运行 [Quick Look 控制器](../macos/QuickLook/PreviewTests.swift)与[访达浮窗](../macos/PreviewHelper/PreviewHelperTests.swift)的测试。两者共用 `dist/libBloodslidePreview.a`，不注册扩展，不开启全局监听。另在解压后核实 .app、.appex 及辅助程序的签名。
- [浮窗实测 GIF](screenshots/finder-window.gif)为虚拟屏上的真实窗口，使用示例文件，测试宿主直接传入 URL。查找、下一个匹配和滚动使用窗口级输入。后半段依次原地写入、原子替换、写入无效内容和恢复。[黑白预览](screenshots/quicklook.png)使用控制器离屏渲染。
- 仍需在已授权的独立 Mac 环境核实系统是否选中该扩展、访达图标和列表命中、修饰键冲突、真实复制和关闭后焦点。操作步骤见 [Mac 使用说明](macos.md#访达快速预览)。
- [macOS 15 叠行修复对照](screenshots/preview-macos15.png)和[三种状态](screenshots/preview-macos15.gif)来自同一份示例，左为开发中版本 `dc6b354`，右为 `7ecc621`。两种预览现在都[逐行检查高度和滚动范围](../macos/PreviewGeometry.swift)，macOS 26 复验同一份 macOS 15 产物。
- [表格前后对照](screenshots/preview-tables.png)和[字号与窄窗 GIF](screenshots/preview-tables.gif)来自预览控件直接渲染验收文档。左为 `141cbcc`，右为当前版。[测试](../macos/QuickLook/PreviewTests.swift)实际测量各列首字形的横坐标，检查 17、20 点字号和 360 点宽的浮窗，并逐字核对选区原文。

#### 阅读改版性能

Apple M5、macOS 27.2.1、Blood 0.0.22。分别预热一次，交替交换运行顺序，取 14 对独立进程的中位数。用 `dist/Bloodslide --benchmark` 渲染 170 KiB、866 块的示例文稿，每次滚动 120 帧。首屏从初始化书库计到回读像素，窗口为 992 × 621 逻辑点、1× 缩放。峰值内存包含后续文集基准。

| 版本 | 长文首屏 | 滚动 P50 | 滚动 P95 | 峰值内存 |
| --- | ---: | ---: | ---: | ---: |
| 改前 `45d57d5` | 37.74 ms | 1.46 ms | 2.17 ms | 60.20 MiB |
| 阅读优先 | 37.21 ms | 1.20 ms | 2.01 ms | 59.09 MiB |

另计短文从创建进程到 `--headless-render` 写完 PNG，两版均约 56.2 ms。首屏差异很小，这些离屏结果无法推算从访达点击到看见正文的总耗时。

浮窗和快速查看共用一个预览控件。用同一份 Blood 静态库源码和 Swift 优化构建，在 720 × 560 逻辑点下计时，从读取文件到生成首屏位图。短文为 [本地搜索](../examples/技术手记/本地搜索.md)，长文为重复 102 次的 173,196 字节示例。9 个新进程的中位数为首次短文 29 ms，预热后短文 3 ms、长文 35 ms、1 MiB 无换行 ASCII 单段 18 ms。未计入系统加载扩展、识别文件与悬停等待。

预览按表格测量各列，单次排版复用至多 128 项同样文字和样式的测量值。与 `141cbcc` 固定制表位的实现交错对照，长文为 31 → 35 ms。另用三列、每行内容不同的表格测试，120 行为 5 → 8 ms，1,000 行为 9 → 32 ms。密集表格用更多时间换取列对齐。特别宽的表格或超长单元格仍可能换行，超过测量上限会沿用系统制表位。

### 长文延迟排版

编辑时只重排当前段。正文分段、撤销、保存和切换段落时重新解析文稿，长文继续按可见范围排版。[长段输入测试](../app/inline_measure_tests.blood)逐字形比对缓存与完整重排的结果。达到 32,768 字节的活动段落最多缓存 16,384 个文本区间的宽度，只复用编辑点以前未变化的部分，窗口重排后清空。

超过 32 块或 32,768 个非空白字符的文章，打开或更改排版时先按字宽、栏宽和硬换行估高。阅读器在绘制和文字命中前精排可见块，并在上下半屏范围内各预排至多一个相邻块。滚动后保留已完成的排版。重排时重新估高。文章解析、全文索引和图片读取仍在打开时完成。

- [长文与翻页](../app/deferred_window_tests.blood)检查首帧前后的远处段落仍未换行、可见块已排至最后一个字、标题跳转后改字号保持 20 点间距、文末重排仍在底部。向上翻页或滚轮返回时，先前段落增高也不能跳过文字。超长单段不会触发远处下一段的预排。
- [选择、查找与滑块](../app/deferred_input_tests.blood)从第 2 块拖到第 256 块，逐字检查复制内容，再跳到第 512 块的搜索结果。另测滑块松手、回拖、点击轨道和高度估计不足一屏的窗口。
- [进度恢复](../app/deferred_progress_tests.blood)先逐页读完开头的 64 个多行代码块，再检查后退与关闭书库重开。真实行高保存在可变高度列表中，进度按视口上下两端对应的原始估高计算，沿用书库的万分比格式。

[首屏截图对照](screenshots/long-layout.png) · [滚动、跳转、缩放及首尾定位 GIF](screenshots/long-layout.gif)。左侧为 [a38ff42](https://github.com/Rosemary1812/bloodslide/tree/a38ff42)，右侧已启用延迟排版。使用 170 KiB 示例文章。上方数字按当前已有换行结果的块数统计。首屏从 866 块降至 7 块，跳到小节 87 后连续放大字号，每次重排 8 块。28 对原始离屏画面逐帧一致。

在 Apple M5、macOS 27.2.1、Blood 0.0.22 上分别构建两版，使用 992 × 621 逻辑点、1× 缩放。运行 `dist/Bloodslide --benchmark`，两批各预热一次，再分别取 12 和 36 对独立进程，逐对交换新旧版运行顺序。下表为每版 48 次的中位数。每次滚动 120 帧，采样像素校验值全部一致。首帧从初始化书库和渲染器计至像素回读，峰值内存包含后续文集基准。

| 版本 | 长文首帧 ms | 滚动 P50 ms | 滚动 P95 ms | 峰值 MiB |
| --- | ---: | ---: | ---: | ---: |
| a38ff42 | 57.64 | 0.860 | 1.856 | 62.06 |
| 延迟排版 | 36.20 | 0.882 | 1.865 | 58.30 |

### 审查回归

以下对照使用示例数据，GIF 由各操作的真实关键帧组成。前五项在 macOS 上离屏渲染，左侧为修复前的 [b3f9863](https://github.com/Rosemary1812/bloodslide/tree/b3f9863)，右侧为修复后。根式和交叉线以第一轮排版修复后的版本为起点。Ubuntu 和 Windows 采用托管环境中的实际渲染，Windows 一项对照同一版本拖放前后的状态。

| 场景 | 预期结果 | 图像证据 |
| --- | --- | --- |
| [窄窗重载](../app/compact_refresh_tests.blood) | 隐藏正文时手动重读或新增文件，重开后仍在 40% 的原段落。480 点窗口下重新查找时正文宽 432 点。 | [截图](screenshots/fix6-narrow.png) · [GIF](screenshots/fix6-narrow.gif) |
| [拖动与定位](../app/workflow_tests.blood) | 按住滑块原位松手，不跳页且保留定位段落。偏心抓取、拖出轨道和最小滑块均可定位。回车按输入焦点选择文集或篇内结果。 | [截图](screenshots/fix6-scroll.png) · [GIF](screenshots/fix6-scroll.gif) |
| [公式](../app/rich_window_tests.blood) | 嵌套指数和相邻数字的渲染有别。Linux 使用普通斜线，查找、复制与显示保持一致。 | [截图](screenshots/fix6-math.png) · [GIF](screenshots/fix6-math.gif) |
| [流程图](../app/rich_window_tests.blood) | 三条边汇入同一节点时，各自标签可读。横向和纵向分别验证。 | [截图](screenshots/fix6-flow.png) · [GIF](screenshots/fix6-flow.gif) |
| [macOS 连续输入](../app/incoming_menu_tests.blood) | 对查找和搜索的菜单回调，在同一轮输入 abc，文本框收到完整文字。另测队列已满和窗口解绑。 | [截图](screenshots/fix6-input.png) · [GIF](screenshots/fix6-input.gif) |
| [根式与上划线](../app/math_window_tests.blood) | 14、17、26 点字号下，横线均高于内部最高的指数。 | [截图](screenshots/fix6-roots.png) · [GIF](screenshots/fix6-roots.gif) |
| [交叉线](../app/rich_window_tests.blood) | 无标签连线避开其他线的文字。排不下时显示可复制的源码。 | [截图](screenshots/fix6-cross.png) · [GIF](screenshots/fix6-cross.gif) |
| Ubuntu 分式 | 示例《本地搜索》中的 8 和 10 之间显示斜线。 | [截图](screenshots/fix6-linux.png) · [GIF](screenshots/fix6-linux.gif) |
| Windows 多项拖入 | 保留文集和当前文档，按 Esc 收起提示后恢复拖放前的画面。 | [截图](screenshots/fix6-drop.png) · [GIF](screenshots/fix6-drop.gif) |

[目录监控](../app/monitor_tests.blood)在连续写日志时改动 Markdown，要求在日志停止前刷新一次，停止后不再重复刷新。Windows 的[系统拖放](../app/windows_drop_tests.blood)检查多选提示、原文集与当前文章、Esc 收起提示和后续单文件拖放。工作流的 `screenshots-windows-2025` 保存拖入前、提示出现及收起后的三个画面。

## 性能样本

以下数据取三轮独立进程的中位数，时间单位为毫秒。使用解压后程序、992 × 621、1× 缩放。各 runner 的图形设备和调度条件不同，结果用于同一环境内复验。没有清空操作系统文件缓存。

| 环境 | 进程至示例 PNG | 长文首帧 | 滚动 P50 / P95 | 256 篇读取和索引 | 峰值 MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| [本机 Apple M5，macOS 27.2.1](https://github.com/Rosemary1812/bloodslide/tree/adf744f) | 53.30 | 60.32 | 0.87 / 1.92 | 25.41 | 64.6 |
| [macOS 15 arm64](https://github.com/Rosemary1812/bloodslide/actions/runs/52111657025/job/161135847087) | 363.65 | 374.25 | 2.59 / 3.24 | 47.64 | 51.9 |
| [Ubuntu 24.04，Mesa](https://github.com/Rosemary1812/bloodslide/actions/runs/52111657025/job/161135846799) | 223.64 | 209.76 | 9.98 / 10.48 | 60.41 | 272.7 |
| [Windows Server 2025，WARP](https://github.com/Rosemary1812/bloodslide/actions/runs/52111657025/job/161135847153) | 155.27 | 395.76 | 44.64 / 62.02 | 172.13 | 62.5 |

1. [进程至 PNG](../tools/main.blood)包括程序启动、示例文章渲染、PNG 编码和写盘、进程退出。计时不涵盖用户交互。
2. [长文](../app/benchmark.blood)复用 #2 的 174,178 字节样本，含 866 块和 97 个标题。从新建私有书库及渲染器开始，读入、解析、索引至首帧像素回读。进程创建与样本生成在计时外。接着每帧下滚 64 逻辑点，共 120 帧。逐帧读回像素，不等待显示器刷新，不能由此推算实机帧率。
3. [文集](../app/benchmark_collection.blood)含 256 篇中文文章，共 1,879,954 字节。分别用「中文」「图书馆」「图书馆中文」「无此匹配」查询 100 次，逐次比对内存结果。峰值为整个基准进程的驻留内存或 Windows 峰值工作集，包含渲染器与书库。

另外从独立归档启动实际窗口，各记录一次。Windows 从创建进程至窗口可应答为 149 ms。Linux 从创建进程至窗口可见为 202 ms，至翻页和收藏落库为 548 ms。macOS 15 从系统打开请求至文档索引可读为 393 ms，含每次 150 ms 的轮询间隔。这三项的计时终点各不相同。

## 对照与限制

- [阅读截图](screenshots/blood-ui.png)和[场景 GIF](screenshots/blood-ui.gif)使用同一篇《本地搜索》，左侧是原 macOS 15 窗口，右侧是新版 macOS 实际离屏渲染。GIF 依次展示正文、查找和深色模式。
- [长文截图](screenshots/blood-anchor.png)和[跳转 GIF](screenshots/blood-anchor.gif)对照 Windows 640 × 420 的原 GTK 回归窗口和新版离屏阅读器。开头、增高段和目标相同，新样本在目标后补了段落让目标标题有足够的滚动空间。GIF 是真实帧组成的场景对照，不用于测量流畅度。
- 尚未覆盖不同物理显示器之间的缩放切换、中文输入法候选窗、首次启动权限提示和真实桌面环境下的全部拖放路径。X11 使用隔离显示服务器，Wayland 的输入法、拖放和状态回报受宿主限制。macOS 产物仅临时签名，尚未公证。
- 如需回退，先退出应用并备份书库，再使用原版提交的构建。不要让两版同时写同一书库。旧版没有新加的范围字段，恢复旧版行为时优先使用升级前备份。
