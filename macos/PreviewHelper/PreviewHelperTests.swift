import AppKit

@main struct PreviewHelperTests {
    static func gestures() {
        precondition(Shortcut.option.matches([.capsLock, .option]))
        precondition(!Shortcut.option.matches([.option, .shift]))
        precondition(!Shortcut.option.matches(.command))
        precondition(Shortcut.commandOption.matches([.option, .command]))
        precondition(Shortcut.shiftOption.matches([.shift, .option]))
        let a = CGPoint(x: 100, y: 80), b = CGPoint(x: 100, y: 140)
        var state = Gestures()
        precondition(state.sample(at: a, time: 0) == nil)
        precondition(state.sample(at: b, time: 0.08) == nil)
        precondition(state.sample(at: b, time: 0.23) == nil)
        let first = state.sample(at: b, time: 0.31)!
        precondition(state.accepts(first, at: b) && !state.accepts(first, at: a))
        precondition(state.sample(at: b, time: 4) == nil)
        state.release()
        precondition(!state.accepts(first, at: b))
        precondition(state.sample(at: a, time: 5) == nil)
        let second = state.sample(at: a, time: 6)!
        precondition(state.sample(at: b, time: 6.1) == nil)
        precondition(!state.accepts(second, at: a))
        state.beginClick(at: a)
        precondition(state.trackingClick)
        precondition(!state.dragged(to: CGPoint(x: 102, y: 80)))
        precondition(state.dragged(to: b))
        precondition(state.finishClick(at: b) == nil)
        precondition(!state.trackingClick)
        state.beginClick(at: a)
        state.release()
        let pinned = state.finishClick(at: a)!
        state.release()
        precondition(state.accepts(pinned, at: b))
        precondition(state.sample(at: b, time: 8) == nil)
        state.reset()
        precondition(!state.accepts(pinned, at: a))
        for x in [-1512, 0, 2304] {
            let screen = CGRect(x: x, y: -600, width: 1024, height: 768)
            for dx in stride(from: 0, through: 1023, by: 31) {
                let pointer = CGPoint(x: x + dx, y: -410)
                let box = previewFrame(at: pointer, within: screen)
                precondition(screen.contains(box) && !box.contains(pointer))
            }
        }
    }

    static func files() throws {
        let folder = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let path = folder.appendingPathComponent("借阅 清单.MD")
        try Data("内容".utf8).write(to: path)
        precondition(FinderFile.path(path.absoluteString) == path)
        precondition(FinderFile.path(path.path)?.path == path.path)
        if let reference = (path as NSURL).fileReferenceURL() {
            precondition(FinderFile.path(reference)?.path == path.path)
        }
        precondition(FinderFile.canPreview(path))
        for rejected in ["https://host/file.md", "file://host/volume/book.md",
                         "book.md", "file:///Users/sample/.private/file.md",
                         "/private/tmp/.hidden.md", "/private/tmp/image.png",
                         "file:///private/tmp/abc.md?other", "/private/tmp/abc\0.md"] {
            precondition(FinderFile.path(rejected) == nil)
        }
        let alias = folder.appendingPathComponent("alias.md")
        try files.createSymbolicLink(at: alias, withDestinationURL: path)
        precondition(!FinderFile.canPreview(alias))
        let hard = folder.appendingPathComponent("duplicate.md")
        try files.linkItem(at: path, to: hard)
        precondition(!FinderFile.canPreview(path) && !FinderFile.canPreview(hard))
        try files.removeItem(at: hard)
        try Data(count: 1_048_577).write(to: path)
        precondition(!FinderFile.canPreview(path))
    }

    @MainActor static func capture(_ panel: PreviewPanel, _ name: String) throws {
        precondition(!panel.isVisible)
        let root = panel.contentView!
        root.layoutSubtreeIfNeeded()
        let image = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
        root.cacheDisplay(in: root.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: "dist/finder-\(name).png"))
    }

    @MainActor static func waitFor(_ label: String, _ done: () -> Bool) {
        let until = Date().addingTimeInterval(15)
        while !done() && Date() < until {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        precondition(done(), label)
    }

    @MainActor static func narrowPanel() throws {
        let folder = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let file = folder.appendingPathComponent("工作总结与次年计划 第一步 研究顺利进展.md")
        let body = (1...99).map { "本地搜索 第 \($0) 段的关键词" }.joined(separator: "\n\n")
        try Data(body.utf8).write(to: file)
        let panel = PreviewPanel()
        var dismissals = 0
        panel.dismiss = { dismissals += 1 }
        let text = panel.reader.textView
        for width: CGFloat in [390, 290] {
            panel.reset()
            panel.prepare(file, at: NSRect(x: 0, y: 0, width: width, height: 533))
            waitFor("long filename") { panel.ready }
            precondition(panel.closeButton.toolTip?.contains("松开") == true)
            panel.toggleFind()
            for query in ["本", "本地", "本地搜", "本地搜索"] {
                panel.search.stringValue = query
                precondition(panel.search.sendAction(panel.search.action, to: panel.search.target))
                precondition(text.selectedRange().location == 0 && text.selectedText == query)
            }
            panel.nextMatch()
            let second = text.selectedRange().location
            precondition(second > 0 && text.selectedText == "本地搜索")
            panel.search.stringValue = "本地"
            panel.nextMatch()
            precondition(text.selectedRange().location == second && text.selectedText == "本地")
            panel.previousMatch()
            precondition(text.selectedRange().location == 0)
            panel.search.stringValue = "无结果查询"
            panel.nextMatch()
            precondition(text.selectedRange().length == 0)
            panel.contentView?.layoutSubtreeIfNeeded()
            precondition(panel.frame.width == width && panel.reader.frame.width == width)
            precondition(panel.filename.frame.minX >= 75 && panel.filename.frame.maxX <= width - 106)
            precondition(panel.filename.frame.height < 24 && panel.search.frame.width >= 85)
            if width == 290 { try capture(panel, "compact") }
        }
        precondition(dismissals == 0)
        panel.watchPinnedFile()
        precondition(panel.closeButton.toolTip?.contains("Esc") == true)
        panel.close()
        precondition(!panel.ready && panel.document == nil && text.string.isEmpty && dismissals == 1)
        try Data("同名新版本".utf8).write(to: file, options: .atomic)
        panel.prepare(file, at: panel.frame)
        waitFor("reopen after external close") { panel.ready }
        precondition(text.string.contains("同名新版本") && panel.search.stringValue.isEmpty)
        panel.watchPinnedFile()
        panel.orderOut(nil)
        precondition(!panel.ready && panel.document == nil && text.string.isEmpty && dismissals == 2)
        try Data(String(repeating: "# 极密标题\n\n", count: 5000).utf8).write(to: file, options: .atomic)
        panel.prepare(file, at: panel.frame)
        waitFor("preview beyond the reader budget") { panel.ready }
        precondition(!panel.reader.canExpand)
        panel.expand()
        precondition(panel.filename.stringValue.contains("可继续预览") && panel.document == file)
        precondition(!text.string.isEmpty && dismissals == 2)
        panel.reset()
    }

    @MainActor static func refresh(_ panel: PreviewPanel) throws {
        let folder = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let path = folder.appendingPathComponent("阅读 进度.md")
        let body = (1...42).map { "章节 \($0) 的阅读笔记。" }.joined(separator: "\n\n")
        try Data(body.utf8).write(to: path)
        panel.prepare(path, at: panel.frame)
        waitFor("initial read") { panel.ready }
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.reader.scroll(toBlock: 9)
        let anchor = panel.reader.firstVisibleBlock
        precondition(anchor > 0)
        panel.watchPinnedFile()

        let handle = try FileHandle(forWritingTo: path)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("\n\n原地更新".utf8))
        try handle.close()
        waitFor("in-place write") { panel.reader.textView.string.contains("原地更新") }
        precondition(panel.reader.firstVisibleBlock == anchor)
        let updated = "# 新增标题\n\n" + body
        try Data(updated.utf8).write(to: path, options: .atomic)
        waitFor("atomic save") { panel.reader.textView.string.contains("新增标题") }
        precondition(panel.reader.firstVisibleBlock == anchor + 1)

        let before = panel.reader.textView.string
        try Data([0xff]).write(to: path, options: .atomic)
        waitFor("invalid replacement") { panel.filename.stringValue.contains("刷新失败") }
        precondition(panel.ready && panel.reader.textView.string == before)
        try capture(panel, "stale")
        try Data(body.utf8).write(to: path)
        waitFor("new descriptor") { panel.filename.stringValue == path.lastPathComponent }
        precondition(panel.reader.firstVisibleBlock == anchor)

        try files.removeItem(at: path)
        waitFor("file removed") { panel.filename.stringValue.contains("刷新失败") }
        let other = folder.appendingPathComponent("其他.md")
        try Data("不可替代原文".utf8).write(to: other)
        try files.createSymbolicLink(at: path, withDestinationURL: other)
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        precondition(!panel.reader.textView.string.contains("不可替代原文"))
        precondition(panel.filename.stringValue.contains("刷新失败"))
        try files.removeItem(at: path)
        try Data(updated.utf8).write(to: path)
        waitFor("file restored") { panel.reader.textView.string.contains("新增标题") }
        try Data(body.utf8).write(to: path, options: .atomic)
        RunLoop.current.run(until: Date().addingTimeInterval(0.03))
        panel.reset()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        precondition(panel.document == nil && panel.reader.textView.string.isEmpty)
        precondition(panel.filename.stringValue.isEmpty && !panel.ready)
    }

    @MainActor static func main() throws {
        gestures()
        try files()
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let panel = PreviewPanel()
        let url = URL(fileURLWithPath: "examples/技术手记/本地搜索.md").resolvingSymlinksInPath()
        panel.prepare(url, at: NSRect(x: 0, y: 0, width: 708, height: 533))
        waitFor("example") { panel.ready }
        precondition(panel.ready && !panel.isVisible)
        let item = NSMenuItem()
        panel.theme(item)
        try capture(panel, "preview")
        verifyExampleLayout(panel.reader)
        precondition(panel.reader.textView.string.contains("在本地搜索 Markdown"))
        precondition(panel.reader.headings.count >= 4)
        precondition(panel.reader.frame.width > 600 && panel.reader.frame.height > 430)
        panel.toggleFind()
        panel.search.stringValue = "索引"
        panel.nextMatch()
        precondition(panel.reader.textView.selectedRange().length == 2)
        try capture(panel, "find")
        panel.toggleFind()
        item.tag = 1
        panel.theme(item)
        try capture(panel, "dark")
        item.tag = panel.reader.headings[3].block
        panel.jump(item)
        let y = panel.reader.contentView.bounds.minY
        let block = panel.reader.firstVisibleBlock
        precondition(y > 0 && block > 0, "jump: y=\(y), block=\(block), frame=\(panel.reader.textView.frame)")
        try capture(panel, "jump")
        panel.reset()
        precondition(panel.document == nil && panel.reader.textView.string.isEmpty)
        try narrowPanel()
        try refresh(panel)
        print("Finder preview passed (gestures, file policy, offscreen panel, pinned edits and replacement)")
    }
}
