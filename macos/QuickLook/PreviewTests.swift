import AppKit
import QuickLookUI

// Exercise the extension entry point without registering it or opening Finder.
@main @MainActor
struct PreviewTests {
    static func prepare(_ controller: PreviewController, _ url: URL) async -> Error? {
        await withCheckedContinuation { done in
            controller.preparePreviewOfFile(at: url) { done.resume(returning: $0) }
        }
    }

    static func refresh(_ view: MarkdownPreview, _ url: URL) async -> Error? {
        await withCheckedContinuation { done in
            let previous = view.textView.string
            view.load(url, preservingPosition: true) { done.resume(returning: $0) }
            precondition(previous == view.textView.string)
        }
    }

    static func snapshot(_ preview: MarkdownPreview, _ mode: NSAppearance.Name, _ name: String) throws -> Data {
        preview.appearance = NSAppearance(named: mode)
        preview.layoutSubtreeIfNeeded()
        let rep = preview.bitmapImageRepForCachingDisplay(in: preview.bounds)!
        preview.cacheDisplay(in: preview.bounds, to: rep)
        let image = rep.representation(using: .png, properties: [:])!
        precondition(image.count > 10_000)
        try image.write(to: URL(fileURLWithPath: "dist/quicklook-\(name).png"))
        verifyExampleLayout(preview)
        return image
    }

    static func testTableColumns(_ controller: PreviewController, file: URL) async throws {
        let tables = [
            ["指标\t优化前\t优化后", "整组测试峰值内存\t170 MiB\t133 MiB", "平均耗时\t1.43 ms\t0.31 ms"],
            ["项目\t验证范围\t状态", "A 1\t中文和 ASCII 数字 123\t通过", "B 2\t标题\t完成"]
        ]
        let markdown = tables.map { rows in
            var lines = rows.map { "| " + $0.replacingOccurrences(of: "\t", with: " | ") + " |" }
            lines.insert("| --- | --- | --- |", at: 1)
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n## 另一组\n\n")
        try markdown.write(to: file, atomically: true, encoding: .utf8)
        let error = await prepare(controller, file)
        precondition(error == nil)
        let view = controller.view as! MarkdownPreview
        let text = view.textView
        let layout = text.layoutManager!
        for points in [17, 20, 16] {
            let compact = points == 16
            if compact { view.frame.size.width = 360 }
            view.setFontSize(points)
            view.layoutSubtreeIfNeeded()
            layout.ensureLayout(for: text.textContainer!)
            for rows in tables.prefix(compact ? 1 : tables.count) {
                let expected = rows.joined(separator: "\n")
                let range = (text.string as NSString).range(of: expected)
                precondition(range.location != NSNotFound)
                text.setSelectedRange(range)
                precondition(text.selectedText == expected)
                if compact {
                    let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                    var lines = 0
                    layout.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, _, _ in lines += 1 }
                    precondition(lines == rows.count, "Unexpected table wrapping in a narrow preview")
                }
                var offset = range.location
                let starts = rows.map { row in
                    row.components(separatedBy: "\t").map { cell -> CGFloat in
                        let glyph = layout.glyphIndexForCharacter(at: offset)
                        offset += cell.utf16.count + 1
                        return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX
                            + layout.location(forGlyphAt: glyph).x
                    }
                }
                for row in starts {
                    precondition(row[0] < row[1] && row[1] < row[2])
                    precondition(zip(starts[0], row).allSatisfy { abs($0 - $1) < 1 }, "\(points) pt: \(starts)")
                }
            }
        }
    }

    static func testReadingStyle(_ controller: PreviewController, file: URL) async throws {
        let rows = ["项目\t数量\t比率", "甲\t3\t0.25", "乙\t1024\t1"]
        let body = """
        正文

        > 引用

        ~~~
        a
        b
        ~~~

        | 项目 | 数量 | 比率 |
        | --- | --- | --- |
        | 甲 | 3 | 0.25 |
        | 乙 | 1024 | 1 |
        """
        try body.write(to: file, atomically: true, encoding: .utf8)
        let result = await prepare(controller, file)
        precondition(result == nil)
        let view = controller.view as! MarkdownPreview
        let text = view.textView
        let storage = text.textStorage!
        let layout = text.layoutManager!
        let container = text.textContainer!
        let string = text.string as NSString
        for (label, size, height) in [("正文", 16.0, 26.0), ("a", 14.0, 22.0)] {
            let index = string.range(of: label).location
            let attrs = storage.attributes(at: index, effectiveRange: nil)
            precondition((attrs[.font] as? NSFont)?.pointSize == CGFloat(size))
            precondition((attrs[.paragraphStyle] as? NSParagraphStyle)?.minimumLineHeight == CGFloat(height))
        }
        let quote = storage.attributes(at: string.range(of: "引用").location, effectiveRange: nil)
        precondition(quote[PreviewText.quote] != nil && quote[.obliqueness] == nil)
        let table = rows.joined(separator: "\n")
        let range = string.range(of: table)
        precondition(range.location != NSNotFound)
        text.setSelectedRange(range)
        for width: CGFloat in [1000, 360, 720] {
            view.frame.size.width = width
            view.layoutSubtreeIfNeeded()
            layout.ensureLayout(for: container)
            let available = container.size.width - 2 * container.lineFragmentPadding
            precondition(available <= 640.5 && text.selectedText == table)
            var index = range.location
            let ends = rows.map { line in
                line.components(separatedBy: "\t").map { cell -> CGFloat in
                    let chars = NSRange(location: index, length: cell.utf16.count)
                    index = NSMaxRange(chars) + 1
                    let glyphs = layout.glyphRange(forCharacterRange: chars, actualCharacterRange: nil)
                    return layout.boundingRect(forGlyphRange: glyphs, in: container).maxX
                }
            }
            for row in ends {
                precondition(abs(row[1] - ends[0][1]) < 2 && abs(row[2] - ends[0][2]) < 2, "\(ends)")
                precondition(row[2] > available - 12 && row[2] <= container.size.width, "\(available) pt: \(ends)")
            }
        }
    }

    static func testExplicitAlignment(_ controller: PreviewController, file: URL) async throws {
        let rows = ["序号\t左列\t居中\t右列", "1\t1\t2222\tA", "351\t1234\t3\tText"]
        let body = """
        | 序号 | 左列 | 居中 | 右列 |
        | ---: | :--- | :---: | ---: |
        | 1 | 1 | 2222 | A |
        | 351 | 1234 | 3 | Text |
        """
        try body.write(to: file, atomically: true, encoding: .utf8)
        let result = await prepare(controller, file)
        precondition(result == nil)
        let view = controller.view as! MarkdownPreview
        let text = view.textView
        let layout = text.layoutManager!
        let container = text.textContainer!
        let expected = rows.joined(separator: "\n")
        let range = (text.string as NSString).range(of: expected)
        precondition(range.location != NSNotFound)
        text.setSelectedRange(range)
        for width: CGFloat in [720, 360] {
            view.frame.size.width = width
            view.layoutSubtreeIfNeeded()
            layout.ensureLayout(for: container)
            precondition(text.selectedText == expected)
            var index = range.location
            let anchors = rows.map { line in
                line.components(separatedBy: "\t").enumerated().map { column, cell -> CGFloat in
                    let chars = NSRange(location: index, length: cell.utf16.count)
                    index = NSMaxRange(chars) + 1
                    let glyphs = layout.glyphRange(forCharacterRange: chars, actualCharacterRange: nil)
                    let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
                    return column == 1 ? rect.minX : column == 2 ? rect.midX : rect.maxX
                }
            }
            for row in anchors {
                precondition(zip(row, anchors[0]).allSatisfy { abs($0 - $1) < 2 }, "\(width)pt: \(anchors)")
            }
        }
    }

    static func testNavigation(_ controller: PreviewController, file: URL) async throws {
        let view = controller.view as! MarkdownPreview
        let body = (1...99).map { "本地搜索 第 \($0) 段的关键词" }.joined(separator: "\n\n")
        try body.write(to: file, atomically: true, encoding: .utf8)
        let opened = await prepare(controller, file)
        precondition(opened == nil)
        for query in ["本", "本地", "本地搜", "本地搜索"] {
            precondition(view.find(query, incremental: true))
            precondition(view.textView.selectedRange().location == 0 && view.textView.selectedText == query)
        }
        precondition(view.find("本地搜索") && view.textView.selectedRange().location > 0)
        precondition(view.find("本地搜索", backwards: true) && view.textView.selectedRange().location == 0)
        view.scroll(toBlock: 43)
        precondition(view.find("第 44 段"))
        let selected = view.textView.selectedRange()
        try ("# 新标题\n\n" + body).write(to: file, atomically: true, encoding: .utf8)
        let prepended = await refresh(view, file)
        precondition(prepended == nil && view.firstVisibleBlock == 44)
        precondition(view.textView.selectedRange().location == selected.location + 4)
        view.scroll(toBlock: 45)
        view.setFontSize(22)
        precondition(view.firstVisibleBlock == 45 && view.textView.selectedText == "第 44 段")

        let lines = (1...300).map { "文档样本 \($0)" }.joined(separator: "\n")
        let long = "# 一级标题\n\n~~~\n" + lines + "\n~~~\n\n## 结束"
        try long.write(to: file, atomically: true, encoding: .utf8)
        let code = await prepare(controller, file)
        precondition(code == nil && view.find("文档样本 199"))
        let y = view.contentView.bounds.minY
        precondition(y > 3000 && view.firstVisibleBlock == 1)
        try (long + "\n\n新增小结").write(to: file, atomically: true, encoding: .utf8)
        let appended = await refresh(view, file)
        precondition(appended == nil && view.textView.selectedText == "文档样本 199")
        precondition(abs(view.contentView.bounds.minY - y) < 1)
        let changed = long.replacingOccurrences(of: "文档样本 199", with: "改写")
        try changed.write(to: file, atomically: true, encoding: .utf8)
        let replaced = await refresh(view, file)
        precondition(replaced == nil && view.textView.selectedRange().length == 0)
    }

    static func main() async throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let files = FileManager.default
        let folder = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        let source = URL(fileURLWithPath: "examples/技术手记/本地搜索.md")
        let file = folder.appendingPathComponent("本地 搜索.MARKDOWN")
        try files.copyItem(at: source, to: file)
        precondition(NSClassFromString("BloodslidePreviewController") == PreviewController.self)
        let controller = PreviewController()
        let error = await prepare(controller, file)
        precondition(error == nil)
        let view = controller.view as! MarkdownPreview
        precondition(view.headings.first?.title == "在本地搜索 Markdown" && view.headings.count >= 4)
        precondition(!view.textView.isEditable && view.textView.isSelectable)
        precondition(view.textView.string.contains("全文检索") && !view.textView.string.contains("**全文**"))
        let light = try snapshot(view, .aqua, "light")
        let dark = try snapshot(view, .darkAqua, "dark")
        precondition(light != dark)
        precondition(view.find("查询") && view.textView.selectedRange().length == 2)
        let first = view.textView.selectedRange()
        precondition(view.find("查询") && first != view.textView.selectedRange())
        precondition(view.find("查询", backwards: true) && first == view.textView.selectedRange())
        precondition(!view.find("没有这个词"))
        let target = view.headings[2].block
        view.scroll(toBlock: target)
        precondition(view.firstVisibleBlock == target)
        view.setFontSize(20)
        precondition(view.firstVisibleBlock == target)
        view.cancel()
        precondition(view.textView.string.isEmpty && view.headings.isEmpty)

        let link = folder.appendingPathComponent("别名.md")
        let hard = folder.appendingPathComponent("副本.md")
        try files.createSymbolicLink(at: link, withDestinationURL: file)
        try files.linkItem(at: file, to: hard)
        for invalid in [link, hard, file, folder, URL(string: "https://example.org/note.md")!] {
            let rejected = await prepare(controller, invalid)
            precondition(rejected != nil && view.headings.isEmpty)
        }
        try files.removeItem(at: hard)
        for variant in [".private.md", "file.txt", "empty.md", "bad.md", "binary.md", "long.md"] {
            let url = folder.appendingPathComponent(variant)
            let payload: Data
            switch variant {
            case "empty.md": payload = Data()
            case "bad.md": payload = Data([0xff])
            case "binary.md": payload = Data([65,0,66])
            case "long.md": payload = Data(repeating: 65, count: 1_048_577)
            default: payload = Data("有效正文".utf8)
            }
            try payload.write(to: url)
            let rejected = await prepare(controller, url)
            precondition(rejected != nil && view.headings.isEmpty)
        }
        let stale = await withCheckedContinuation { (done: CheckedContinuation<Error?, Never>) in
            view.load(file) { done.resume(returning: $0) }
            view.cancel()
        }
        precondition(stale is CancellationError && view.textView.string.isEmpty)

        // Keep an unusually dense document readable as a plain preview. Its
        // expansion must not open an empty reader or dismiss the preview.
        let dense = folder.appendingPathComponent("dense.md")
        let overBudget = String(repeating: "# 本地标题\n\n", count: 5000)
        try overBudget.write(to: dense, atomically: true, encoding: .utf8)
        let plain = await prepare(controller, dense)
        precondition(plain == nil && !view.canExpand && view.headings.isEmpty && view.textView.string == overBudget)

        try Data(repeating: 65, count: 1_048_576).write(to: dense)
        let accepted = await prepare(controller, dense)
        precondition(accepted == nil)
        let lines = view.textView.string.split(separator: "\n")
        precondition(lines.count == 256 && lines.allSatisfy { $0.utf16.count == 4096 })

        // A display break must not split a surrogate pair or leak into copied text.
        let boundary = String(repeating: "a", count: 4095) + "😀极光"
        let long = boundary + "\n\n## 后文\n\n" + String(repeating: "正文\n\n", count: 50)
        try long.write(to: dense, atomically: true, encoding: .utf8)
        let loaded = await prepare(controller, dense)
        precondition(loaded == nil && view.textView.string.contains("a\n😀极"))
        precondition(view.find("a😀极") && view.textView.selectedText == "a😀极")
        precondition(view.find("a😀极", backwards: true) && view.textView.selectedText == "a😀极")
        precondition(view.textView.writablePasteboardTypes == [.string])
        precondition(view.headings.first?.block == 1 && view.headings.first?.title == "后文")
        view.scroll(toBlock: 1)
        precondition(view.firstVisibleBlock == 1)

        let inserted = "# 引言\n\n新增正文\n\n" + long
        try inserted.write(to: dense, atomically: true, encoding: .utf8)
        let moved = await refresh(view, dense)
        precondition(moved == nil && view.firstVisibleBlock == 3)
        let lastGood = view.textView.string
        try Data().write(to: dense)
        let interrupted = await refresh(view, dense)
        precondition(interrupted != nil && view.firstVisibleBlock == 3 && view.textView.string == lastGood)
        let rewritten = inserted.replacingOccurrences(of: "后文", with: "改写")
        try rewritten.write(to: dense, atomically: false, encoding: .utf8)
        let changed = await refresh(view, dense)
        precondition(changed == nil && view.firstVisibleBlock == 3 && view.headings.last?.title == "改写")
        try "# 精简".write(to: dense, atomically: true, encoding: .utf8)
        let shorter = await refresh(view, dense)
        precondition(shorter == nil && view.firstVisibleBlock == 0 && view.headings.count == 1)
        let different = await withCheckedContinuation { (done: CheckedContinuation<Error?, Never>) in
            view.load(hard, preservingPosition: true) { done.resume(returning: $0) }
            precondition(view.textView.string.isEmpty && view.headings.isEmpty)
        }
        precondition(different != nil && !view.textView.string.contains("精简"))
        let again = await prepare(controller, file)
        precondition(again == nil && view.canExpand && view.headings.first?.block == 0)
        try await testNavigation(controller, file: file)
        try await testReadingStyle(PreviewController(), file: file)
        try await testExplicitAlignment(PreviewController(), file: file)
        try await testTableColumns(controller, file: file)
        print("Quick Look passed (Blood parser, AppKit light/dark, selection, scope, cancellation, long lines, reload, incremental search, table alignment)")
    }
}
