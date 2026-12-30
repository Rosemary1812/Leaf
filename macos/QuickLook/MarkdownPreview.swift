import AppKit
import CoreText

private enum PreviewError: LocalizedError {
    case file, size, text, changed

    var errorDescription: String? {
        switch self {
        case .file: return "请选择本机的 Markdown 文档。"
        case .size: return "文档超过 1 MiB，无法预览。"
        case .text: return "文档为空，或不是 UTF-8 文本。"
        case .changed: return "文档正在更新，请稍后再试。"
        }
    }
}

// Both the Finder panel and the sandboxed extension only read the requested
// descriptor. No directory enumeration, network content, or library writes.
private actor PreviewLoader {
    func load(_ url: URL) throws -> PreviewDocument {
        try Task.checkCancellation()
        guard url.isFileURL, (url.host ?? "").isEmpty,
              ["md", "markdown"].contains(url.pathExtension.lowercased()),
              !url.path.utf8.contains(0), !url.pathComponents.contains(where: { $0.hasPrefix(".") })
        else { throw PreviewError.file }
        let fd = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK) } ?? -1
        }
        guard fd >= 0 else { throw PreviewError.file }
        defer { close(fd) }
        var before = stat(), volume = statfs()
        guard fstat(fd, &before) == 0, (before.st_mode & S_IFMT) == S_IFREG,
              before.st_nlink == 1, before.st_flags & UInt32(UF_HIDDEN) == 0,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0
        else { throw PreviewError.file }
        guard before.st_size <= 1_048_576 else { throw PreviewError.size }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data = try handle.read(upToCount: Int(before.st_size)) ?? Data()
        var after = stat()
        guard fstat(fd, &after) == 0, data.count == before.st_size, before.st_size == after.st_size,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
        else { throw PreviewError.changed }
        try Task.checkCancellation()
        return try PreviewDocument(data: data)
    }
}

private struct PreviewDocument {
    let text: String
    let runs: [ql_PreviewRun]
    let breaks: [Int]
    let expandable: Bool

    init(data: Data) throws {
        guard !data.contains(0), let source = String(data: data, encoding: .utf8),
              !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw PreviewError.text }
        // Pathological block counts use selectable plain text instead of
        // allocating unbounded layout metadata in the extension process.
        var output = [UInt8](repeating: 0, count: 3 * data.count + 1024)
        var buffer = [ql_PreviewRun](repeating: ql_PreviewRun(), count: min(32_768, data.count + 1))
        guard blood_thread_enter() == 0 else { throw PreviewError.file }
        defer { blood_thread_leave() }
        let size = data.withUnsafeBytes { bytes in
            bloodslide_preview(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count,
                               &output, output.count, &buffer, buffer.count)
        }
        expandable = blood_last_trap_code() == 0 && size.expandable
        if !expandable || size.runs == 0 {
            text = source
            var plain = ql_PreviewRun()
            plain.end_utf16 = UInt32(source.utf16.count)
            runs = [plain]
        } else {
            text = String(decoding: output.prefix(Int(size.bytes)), as: UTF8.self)
            runs = Array(buffer.prefix(Int(size.runs)))
        }
        breaks = Self.layoutBreaks(in: text as NSString)
    }

    // TextKit shapes an entire paragraph before drawing even its first glyph.
    // Split only long lines, at grapheme boundaries. All offsets are UTF-16.
    private static func layoutBreaks(in text: NSString) -> [Int] {
        var points: [Int] = []
        var start = 0, end = 0, last = 0
        while text.length - start > 4096 {
            text.getLineStart(nil, end: &end, contentsEnd: &last, for: NSRange(location: start, length: 0))
            while last - start > 4096 {
                let cluster = text.rangeOfComposedCharacterSequence(at: start + 4096)
                start = cluster.location == start ? NSMaxRange(cluster) : cluster.location
                if start < last { points.append(start) }
            }
            start = end
        }
        return points
    }

    func displayIndex(_ index: Int) -> Int {
        index + breaks.prefix(while: { $0 <= index }).count
    }

    func originalRange(_ range: NSRange) -> NSRange {
        func original(_ index: Int) -> Int {
            var source = index
            for point in breaks {
                if point >= source { break }
                source -= 1
            }
            return source
        }
        let start = original(range.location)
        return NSRange(location: start, length: original(NSMaxRange(range)) - start)
    }
}

final class PreviewText: NSTextView {
    static let fence = NSAttributedString.Key("BloodslideFence")
    static let quote = NSAttributedString.Key("BloodslideQuote")
    static let tableRow = NSAttributedString.Key("BloodslideTableRow")
    fileprivate var document: PreviewDocument?

    var selectedText: String {
        guard let document else { return (string as NSString).substring(with: selectedRange()) }
        return (document.text as NSString).substring(with: document.originalRange(selectedRange()))
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        document?.breaks.isEmpty == false ? [.string] : super.writablePasteboardTypes
    }

    override func writeSelection(to board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if document?.breaks.isEmpty == false && type == .string {
            return board.setString(selectedText, forType: .string)
        }
        return super.writeSelection(to: board, type: type)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let storage = textStorage, let layout = layoutManager, let container = textContainer else { return }
        let origin = textContainerOrigin
        let visible = rect.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: 0, dy: -10)
        let glyphs = layout.glyphRange(forBoundingRect: visible, in: container)
        let range = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        for key in [Self.fence, Self.tableRow, Self.quote] {
            storage.enumerateAttribute(key, in: range) { value, chars, _ in
                guard value != nil else { return }
                let span = layout.glyphRange(forCharacterRange: chars, actualCharacterRange: nil)
                let bounds = layout.boundingRect(forGlyphRange: span, in: container)
                let x = origin.x + container.lineFragmentPadding
                let y = origin.y + bounds.minY
                let width = container.size.width - 2 * container.lineFragmentPadding
                if key == Self.fence {
                    let box = NSRect(x: x, y: y - 8, width: width, height: bounds.height + 16)
                    MarkdownPreview.code.setFill()
                    NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
                } else if key == Self.quote {
                    MarkdownPreview.rule.setFill()
                    NSRect(x: x, y: y, width: 2, height: bounds.height).fill()
                } else {
                    MarkdownPreview.rule.setFill()
                    NSRect(x: x, y: floor(y + bounds.height + 4), width: width, height: 1).fill()
                }
            }
        }
    }
}

@MainActor
final class MarkdownPreview: NSScrollView {
    let textView = PreviewText(frame: .zero)
    private let loader = PreviewLoader()
    private var pending: Task<Void, Never>?
    private var displayedURL: URL?
    static let defaultPoints = 16
    private var points = MarkdownPreview.defaultPoints
    private var offsets: [Int] = []
    private var tableLayouts: [TableLayout] = []
    private var tabWidth: CGFloat = 0
    private(set) var headings: [(block: Int, title: String)] = []

    private static func gray(_ light: CGFloat, _ dark: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let night = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(white: night ? dark : light, alpha: 1)
        }
    }

    private static let paper = gray(1, 0.09)
    private static let ink = gray(0.12, 0.94)
    private static let secondary = gray(0.38, 0.74)
    fileprivate static let code = gray(0.965, 0.14)
    fileprivate static let rule = gray(0.86, 0.25)

    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = true
        autohidesScrollers = true
        backgroundColor = Self.paper
        textView.backgroundColor = Self.paper
        textView.isEditable = false
        textView.isSelectable = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.containerSize = NSSize(width: max(1, frame.width),
                                                       height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.heightTracksTextView = false
        textView.textContainer?.widthTracksTextView = true
        // On macOS 15 disjoint TextKit fragments can overlap after measuring
        // an offscreen view. Use the same contiguous layout in both hosts.
        textView.layoutManager?.allowsNonContiguousLayout = false
        documentView = textView
        tile()
    }

    required init?(coder: NSCoder) { nil }

    override func tile() {
        super.tile()
        let width = contentSize.width
        let margin = max(min(0.06 * width, 36), (width - 640) / 2) - (textView.textContainer?.lineFragmentPadding ?? 0)
        guard width > 0 else { return }
        let inset = NSSize(width: max(0, margin), height: 20)
        if textView.textContainerInset != inset { textView.textContainerInset = inset }
        if textView.frame.width != width {
            textView.setFrameSize(NSSize(width: width, height: max(1, textView.frame.height)))
        }
        if !tableLayouts.isEmpty, tabWidth != columnWidth, let storage = textView.textStorage {
            storage.beginEditing()
            placeTables(in: storage)
            storage.endEditing()
        }
    }

    private var columnWidth: CGFloat {
        let inset = textView.textContainerInset.width + (textView.textContainer?.lineFragmentPadding ?? 0)
        return floor(contentSize.width - 2 * inset)
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        displayedURL = nil
        textView.document = nil
        headings = []
        offsets = []
        tableLayouts = []
        textView.string = ""
    }

    func load(_ url: URL, preservingPosition: Bool = false, completion: @escaping (Error?) -> Void) {
        let refreshing = preservingPosition && displayedURL == url
        if refreshing { pending?.cancel() } else { cancel() }
        pending = Task { [weak self, loader] in
            do {
                let next = try await loader.load(url)
                try Task.checkCancellation()
                guard let self else { throw CancellationError() }
                // Take the anchor at commit time so scrolling while loading still works.
                let position = refreshing ? readingPosition() : nil
                textView.document = next
                displayedURL = url
                render()
                restore(position)
                completion(nil)
            } catch {
                if !Task.isCancelled && !refreshing {
                    self?.textView.string = error.localizedDescription
                    self?.textView.font = .systemFont(ofSize: 16)
                    self?.textView.textColor = Self.secondary
                }
                completion(error)
            }
        }
    }

    private func blockRange(_ block: Int, length: Int) -> NSRange {
        let end = block + 1 < offsets.count ? offsets[block + 1] - 1 : length
        return NSRange(location: offsets[block], length: end - offsets[block])
    }

    private struct Anchor {
        let block: Int
        let offset: Int
        let text: String
    }

    private struct ReadingPosition {
        let top: Anchor
        let deltaY: CGFloat
        let selection: Anchor?
        let selectedText: String
    }

    private func readingPosition() -> ReadingPosition? {
        guard !offsets.isEmpty else { return nil }
        let text = textView.string as NSString
        func anchor(_ index: Int) -> Anchor {
            let block = offsets.lastIndex(where: { $0 <= index }) ?? 0
            let range = blockRange(block, length: text.length)
            return Anchor(block: block, offset: index - range.location, text: text.substring(with: range))
        }
        let first = firstVisibleCharacter
        let top = anchor(first)
        let deltaY = contentView.bounds.minY - lineY(at: first)
        let selection = textView.selectedRange()
        return ReadingPosition(top: top, deltaY: deltaY,
                               selection: selection.length > 0 ? anchor(selection.location) : nil,
                               selectedText: text.substring(with: selection))
    }

    private func restore(_ position: ReadingPosition?) {
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        guard let position, !offsets.isEmpty else { scroll(toBlock: 0); return }
        let top = position.top
        let target = nearestBlock(matching: top.text, to: top.block)
        if let anchor = position.selection {
            let block = anchor.block == top.block ? target : nearestBlock(matching: anchor.text, to: anchor.block)
            if let block {
                let range = NSRange(location: offsets[block] + anchor.offset, length: position.selectedText.utf16.count)
                let text = textView.string as NSString
                // A selection may span several blocks, only keep it if all of it survived.
                if NSMaxRange(range) <= text.length &&
                   text.compare(position.selectedText, options: .literal, range: range) == .orderedSame {
                    textView.setSelectedRange(range)
                }
            }
        }
        if let target {
            scroll(toCharacter: offsets[target] + top.offset, deltaY: position.deltaY)
        } else {
            scroll(toBlock: min(top.block, offsets.count - 1))
        }
    }

    private func nearestBlock(matching anchor: String, to old: Int) -> Int? {
        let text = textView.string as NSString
        let length = anchor.utf16.count
        var nearest: Int?
        for block in offsets.indices {
            if let nearest, abs(nearest - old) <= abs(block - old) { break }
            let range = blockRange(block, length: text.length)
            if range.length == length && text.compare(anchor, options: .literal, range: range) == .orderedSame {
                nearest = block
            }
        }
        return nearest
    }

    private struct TableLayout {
        let range: NSRange
        let widths: [CGFloat]
        let right: UInt32
        let center: UInt32
        let firstCells: [(range: NSRange, width: CGFloat)]
        let style: NSParagraphStyle
    }

    // Resizing a panel only moves the stops. Never reshape the entire table
    // or insert spaces into the user's selection to align the numbers.
    private func placeTables(in content: NSMutableAttributedString) {
        tabWidth = columnWidth
        for table in tableLayouts {
            let widths = table.widths
            let spare = tabWidth - widths.reduce(0, +) - 4
            let gap = max(ceil(CGFloat(points) * 0.65), floor(spare / CGFloat(widths.count - 1)))
            let row = table.style.mutableCopy() as! NSMutableParagraphStyle
            var x: CGFloat = 0
            row.tabStops = widths.indices.dropFirst().map { column in
                x += widths[column - 1] + gap
                let bit = UInt32(1) << column
                if table.right & bit != 0 {
                    return NSTextTab(textAlignment: .right, location: x + widths[column], options: [:])
                }
                if table.center & bit != 0 {
                    return NSTextTab(textAlignment: .center, location: x + widths[column] / 2, options: [:])
                }
                return NSTextTab(textAlignment: .left, location: x, options: [:])
            }
            content.addAttribute(.paragraphStyle, value: row, range: table.range)
            // TextKit has no leading tab for the first cell. Indent only
            // that row's first line, without changing its UTF-16 offsets.
            for cell in table.firstCells {
                let offset = widths[0] - cell.width
                guard offset > 0 else { continue }
                let indented = row.mutableCopy() as! NSMutableParagraphStyle
                indented.firstLineHeadIndent = table.right & 1 != 0 ? offset : offset / 2
                content.addAttribute(.paragraphStyle, value: indented, range: cell.range)
            }
        }
    }

    // Fixed tab intervals let a long label move only its own values one
    // column to the right. Set stops per table, keeping the selectable text
    // and every UTF-16 offset unchanged.
    private func measureTable(_ range: NSRange, in content: NSMutableAttributedString,
                              text: NSString, style: NSParagraphStyle, right: UInt32, center: UInt32,
                              widthsByCell: inout [NSAttributedString: CGFloat]) {
        let separators = CharacterSet(charactersIn: "\t\n")
        var widths: [CGFloat] = []
        var firstCells: [(range: NSRange, width: CGFloat)] = []
        var firstWidth: CGFloat = 0
        var column = 0
        var start = range.location
        var rowStart = start
        while start < NSMaxRange(range) {
            let next = text.rangeOfCharacter(from: separators, options: [],
                range: NSRange(location: start, length: NSMaxRange(range) - start))
            let end = next.location == NSNotFound ? NSMaxRange(range) : next.location
            let cell = NSRange(location: start, length: end - start)
            // Keep the shape and tab budgets bounded for untrusted files.
            guard cell.length <= 512 && column < 32 else { return }
            if widths.count == column { widths.append(0) }
            let value = content.attributedSubstring(from: cell)
            let width: CGFloat
            if let measured = widthsByCell[value] {
                width = measured
            } else {
                let line = CTLineCreateWithAttributedString(value)
                width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                if widthsByCell.count < 128 { widthsByCell[value] = width }
            }
            widths[column] = max(widths[column], ceil(width))
            if column == 0 { firstWidth = width }
            if end < NSMaxRange(range), text.character(at: end) == 9 {
                column += 1
            } else {
                column = 0
                // Add per-row identity only after measuring, so repeated cell
                // values in different rows share the same shape cache.
                let span = NSRange(location: rowStart, length: end - rowStart)
                content.addAttribute(PreviewText.tableRow, value: rowStart, range: span)
                if (right | center) & 1 != 0 {
                    let row = NSRange(location: rowStart, length: min(end + 1, NSMaxRange(range)) - rowStart)
                    firstCells.append((row, firstWidth))
                }
                rowStart = end + 1
            }
            start = end + 1
        }
        guard widths.count > 1 else { return }
        tableLayouts.append(TableLayout(range: range, widths: widths, right: right, center: center,
                                        firstCells: firstCells, style: style))
    }

    private func render() {
        guard let document = textView.document else { return }
        let content = NSMutableAttributedString(string: document.text)
        let text = document.text as NSString
        let normal = NSMutableParagraphStyle()
        normal.minimumLineHeight = ceil(CGFloat(points) * 1.625)
        normal.paragraphSpacing = 12
        normal.defaultTabInterval = 128
        normal.tabStops = []
        let compact = normal.mutableCopy() as! NSMutableParagraphStyle
        compact.paragraphSpacing = 3
        let table = compact.mutableCopy() as! NSMutableParagraphStyle
        table.paragraphSpacing = 10
        let heading = normal.mutableCopy() as! NSMutableParagraphStyle
        heading.paragraphSpacingBefore = 19
        heading.paragraphSpacing = 7
        let quote = normal.mutableCopy() as! NSMutableParagraphStyle
        quote.headIndent = 16
        quote.firstLineHeadIndent = 16
        let code = normal.mutableCopy() as! NSMutableParagraphStyle
        code.minimumLineHeight = ceil(CGFloat(points - 2) * 1.57)
        code.paragraphSpacing = 0
        code.headIndent = 16
        code.firstLineHeadIndent = 16
        code.tailIndent = -16
        let firstCode = code.mutableCopy() as! NSMutableParagraphStyle
        firstCode.paragraphSpacingBefore = 12

        offsets = []
        headings = []
        var tables: [(range: NSRange, right: UInt32, center: UInt32)] = []
        var codeStarts: [Int] = []
        var start = 0
        content.beginEditing()
        for run in document.runs {
            let end = Int(run.end_utf16)
            if Int(run.block) == offsets.count {
                offsets.append(document.displayIndex(start))
                if run.code { codeStarts.append(start) }
                if run.table_header {
                    tables.append((NSRange(location: start, length: 0), run.right_columns, run.center_columns))
                }
                if run.heading != 0 {
                    let line = text.lineRange(for: NSRange(location: start, length: 0))
                    let title = text.substring(with: line).trimmingCharacters(in: .newlines)
                    headings.append((Int(run.block), title))
                }
            }
            if run.table && !tables.isEmpty { tables[tables.count - 1].range.length += end - start }
            let scale = run.baseline == 0 ? 1.0 : 0.76
            let delta = run.heading == 1 ? 10 : run.heading == 2 ? 3 : run.mono ? -2 : 0
            let pt = CGFloat(points + delta) * scale
            let weight: NSFont.Weight = run.heading > 0 || run.bold ? .semibold : .regular
            let font: NSFont = run.mono ? .monospacedSystemFont(ofSize: pt, weight: weight)
                                        : .systemFont(ofSize: pt, weight: weight)
            var style: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: run.muted ? Self.secondary : Self.ink,
                .paragraphStyle: run.heading > 0 ? heading : run.code ? code : run.quote ? quote : run.compact ? compact : normal
            ]
            if run.quote { style[PreviewText.quote] = run.block }
            if run.code { style[PreviewText.fence] = run.block }
            else if run.mono { style[.backgroundColor] = Self.code }
            if run.italic { style[.obliqueness] = 0.16 }
            if run.strike { style[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if run.baseline != 0 { style[.baselineOffset] = CGFloat(run.baseline) * pt * 0.3 }
            content.setAttributes(style, range: NSRange(location: start, length: end - start))
            start = end
        }
        for offset in codeStarts {
            let line = text.lineRange(for: NSRange(location: offset, length: 0))
            content.addAttribute(.paragraphStyle, value: firstCode, range: line)
        }
        // Reuse measurements across rows with the same text and styling only
        // while rendering this document at this font size.
        var widthsByCell: [NSAttributedString: CGFloat] = [:]
        tableLayouts = []
        for index in document.breaks.reversed() {
            content.replaceCharacters(in: NSRange(location: index, length: 0), with: "\n")
        }
        layoutSubtreeIfNeeded()
        for (range, right, center) in tables {
            let location = document.displayIndex(range.location)
            let end = document.displayIndex(NSMaxRange(range))
            measureTable(NSRange(location: location, length: end - location), in: content,
                         text: content.mutableString, style: table, right: right, center: center,
                         widthsByCell: &widthsByCell)
        }
        placeTables(in: content)
        content.endEditing()
        textView.textStorage?.setAttributedString(content)
        // A newly created panel may not have been drawn yet. Settle short
        // documents before a heading jump needs a real scroll extent.
        if content.length <= 16_384, let manager = textView.layoutManager,
           let container = textView.textContainer, container.size.width > 0 {
            manager.ensureLayout(for: container)
            let height = ceil(manager.usedRect(for: container).maxY + 2 * textView.textContainerInset.height)
            textView.setFrameSize(NSSize(width: textView.frame.width, height: max(contentSize.height, height)))
        }
    }

    private var firstVisibleCharacter: Int {
        func character(at y: CGFloat) -> Int {
            let origin = textView.textContainerOrigin
            return textView.characterIndexForInsertion(at: NSPoint(x: origin.x + 6, y: y + origin.y + 8))
        }
        let y = contentView.bounds.minY
        var index = character(at: y)
        // A hit test can settle lazy layout and shift the clip view after a reload.
        if contentView.bounds.minY != y { index = character(at: contentView.bounds.minY) }
        return min(index, max(0, (textView.textStorage?.length ?? 0) - 1))
    }

    var canExpand: Bool { textView.document?.expandable == true }

    var firstVisibleBlock: Int {
        guard !offsets.isEmpty else { return 0 }
        let index = firstVisibleCharacter
        return offsets.lastIndex(where: { $0 <= index }) ?? 0
    }

    func scroll(toBlock block: Int) {
        guard offsets.indices.contains(block) else { return }
        scroll(toCharacter: offsets[block], deltaY: 0)
    }

    private func lineY(at index: Int) -> CGFloat {
        guard let layout = textView.layoutManager, let container = textView.textContainer else { return 0 }
        let range = NSRange(location: index, length: 1)
        layout.ensureLayout(forCharacterRange: range)
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        return layout.boundingRect(forGlyphRange: glyphs, in: container).minY
    }

    private func scroll(toCharacter index: Int, deltaY: CGFloat) {
        if index == 0 && deltaY == 0 {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
            return
        }
        let index = min(index, max(0, (textView.textStorage?.length ?? 0) - 1))
        textView.scrollRangeToVisible(NSRange(location: index, length: 1))
        let y = lineY(at: index) + deltaY
        let maxY = textView.frame.height - contentSize.height
        contentView.scroll(to: NSPoint(x: 0, y: max(0, min(maxY, y))))
        reflectScrolledClipView(contentView)
    }

    func setFontSize(_ requested: Int) {
        let next = min(26, max(14, requested))
        guard next != points else { return }
        let position = readingPosition()
        points = next
        render()
        restore(position)
    }

    @discardableResult
    func find(_ query: String, backwards: Bool = false, incremental: Bool = false) -> Bool {
        guard !query.isEmpty, let document = textView.document else { return false }
        let text = document.text as NSString
        let start = document.originalRange(textView.selectedRange())
        let from = incremental ? start.location : NSMaxRange(start)
        let part = backwards ? NSRange(location: 0, length: start.location)
                             : NSRange(location: from, length: text.length - from)
        let options: NSString.CompareOptions = backwards ? [.caseInsensitive, .backwards] : [.caseInsensitive]
        var hit = text.range(of: query, options: options, range: part)
        if hit.location == NSNotFound { hit = text.range(of: query, options: options) }
        guard hit.location != NSNotFound, hit.length > 0 else { return false }
        let lower = document.displayIndex(hit.location)
        let upper = document.displayIndex(NSMaxRange(hit) - 1) + 1
        let selection = NSRange(location: lower, length: upper - lower)
        textView.setSelectedRange(selection)
        textView.scrollRangeToVisible(selection)
        return true
    }
}
