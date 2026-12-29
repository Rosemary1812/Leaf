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

    @MainActor static func main() throws {
        gestures()
        try files()
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let panel = PreviewPanel()
        let url = URL(fileURLWithPath: "examples/技术手记/本地搜索.md").resolvingSymlinksInPath()
        panel.prepare(url, at: NSRect(x: 0, y: 0, width: 708, height: 533))
        let until = Date().addingTimeInterval(15)
        while !panel.ready && Date() < until {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        precondition(panel.ready && !panel.isVisible)
        let item = NSMenuItem()
        panel.theme(item)
        try capture(panel, "preview")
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
        precondition(panel.reader.firstVisibleBlock > 0)
        try capture(panel, "jump")
        panel.reset()
        precondition(panel.document == nil && panel.reader.textView.string.isEmpty)
        print("Finder preview passed (isolated clock, file policy, offscreen Markdown panel)")
    }
}
