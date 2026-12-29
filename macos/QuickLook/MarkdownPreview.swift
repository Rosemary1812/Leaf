import AppKit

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
        if blood_last_trap_code() != 0 || size.runs == 0 {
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
        storage.enumerateAttribute(Self.fence, in: range) { value, chars, _ in
            guard value != nil else { return }
            let span = layout.glyphRange(forCharacterRange: chars, actualCharacterRange: nil)
            let bounds = layout.boundingRect(forGlyphRange: span, in: container)
            let box = NSRect(x: origin.x, y: origin.y + bounds.minY - 8,
                             width: container.size.width, height: bounds.height + 14)
            MarkdownPreview.code.setFill()
            NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
        }
    }
}

@MainActor
final class MarkdownPreview: NSScrollView {
    let textView = PreviewText(frame: .zero)
    private let loader = PreviewLoader()
    private var pending: Task<Void, Never>?
    private var displayedURL: URL?
    private var points = 17
    private var offsets: [Int] = []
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
    fileprivate static let code = gray(0.95, 0.18)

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
        textView.textContainer?.widthTracksTextView = true
        textView.layoutManager?.allowsNonContiguousLayout = true
        documentView = textView
        tile()
    }

    required init?(coder: NSCoder) { nil }

    override func tile() {
        super.tile()
        let width = contentSize.width
        let margin = max(min(0.07 * width, 52), (width - 700) / 2)
        textView.textContainerInset = NSSize(width: margin, height: 24)
        if textView.frame.width != width {
            textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        displayedURL = nil
        textView.document = nil
        headings = []
        offsets = []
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
                let block = refreshing ? firstVisibleBlock : 0
                let anchor = refreshing ? blockText(block) : nil
                textView.document = next
                displayedURL = url
                render()
                let target = anchor.flatMap { self.nearestBlock(matching: $0, to: block) } ?? block
                if !offsets.isEmpty { scroll(toBlock: min(target, offsets.count - 1)) }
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

    private func blockText(_ block: Int) -> String? {
        guard offsets.indices.contains(block) else { return nil }
        let text = textView.string as NSString
        let range = blockRange(block, length: text.length)
        return range.length > 0 ? text.substring(with: range) : nil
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

    private func render() {
        guard let document = textView.document else { return }
        let content = NSMutableAttributedString(string: document.text)
        let text = document.text as NSString
        let normal = NSMutableParagraphStyle()
        normal.lineSpacing = CGFloat(points) * 0.4
        normal.paragraphSpacing = 16
        normal.defaultTabInterval = 128
        normal.tabStops = []
        let compact = normal.mutableCopy() as! NSMutableParagraphStyle
        compact.paragraphSpacing = 3
        let heading = normal.mutableCopy() as! NSMutableParagraphStyle
        heading.paragraphSpacingBefore = 22
        heading.paragraphSpacing = 8
        let code = normal.mutableCopy() as! NSMutableParagraphStyle
        code.lineSpacing = 5
        code.paragraphSpacing = 0
        code.headIndent = 12
        code.firstLineHeadIndent = 12

        offsets = []
        headings = []
        var start = 0
        content.beginEditing()
        for run in document.runs {
            let end = Int(run.end_utf16)
            if Int(run.block) == offsets.count {
                offsets.append(document.displayIndex(start))
                if run.heading != 0 {
                    let line = text.lineRange(for: NSRange(location: start, length: 0))
                    let title = text.substring(with: line).trimmingCharacters(in: .newlines)
                    headings.append((Int(run.block), title))
                }
            }
            let scale = run.baseline == 0 ? 1.0 : 0.76
            let delta = run.heading == 1 ? 14 : run.heading == 2 ? 6 : run.heading > 2 ? 3 : run.mono ? -2 : 0
            let pt = CGFloat(points + delta) * scale
            let weight: NSFont.Weight = run.heading > 0 || run.bold ? .semibold : .regular
            let font: NSFont = run.mono ? .monospacedSystemFont(ofSize: pt, weight: weight)
                                        : .systemFont(ofSize: pt, weight: weight)
            var style: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: run.muted ? Self.secondary : Self.ink,
                .paragraphStyle: run.heading > 0 ? heading : run.code ? code : run.compact ? compact : normal
            ]
            if run.code { style[PreviewText.fence] = run.block }
            else if run.mono { style[.backgroundColor] = Self.code }
            if run.italic { style[.obliqueness] = 0.16 }
            if run.strike { style[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if run.baseline != 0 { style[.baselineOffset] = CGFloat(run.baseline) * pt * 0.3 }
            content.setAttributes(style, range: NSRange(location: start, length: end - start))
            start = end
        }
        for index in document.breaks.reversed() {
            content.replaceCharacters(in: NSRange(location: index, length: 0), with: "\n")
        }
        content.endEditing()
        textView.textStorage?.setAttributedString(content)
    }

    var firstVisibleBlock: Int {
        guard !offsets.isEmpty else { return 0 }
        func character(at y: CGFloat) -> Int {
            let origin = textView.textContainerOrigin
            return textView.characterIndexForInsertion(at: NSPoint(x: origin.x + 6, y: y + origin.y + 8))
        }
        let y = textView.visibleRect.minY
        var index = character(at: y)
        // A hit test can settle lazy layout and shift the clip view after a reload.
        if textView.visibleRect.minY != y { index = character(at: textView.visibleRect.minY) }
        return offsets.lastIndex(where: { $0 <= index }) ?? 0
    }

    func scroll(toBlock block: Int) {
        guard offsets.indices.contains(block), let layout = textView.layoutManager,
              let container = textView.textContainer else { return }
        if block == 0 {
            contentView.scroll(to: .zero)
            reflectScrolledClipView(contentView)
            return
        }
        let range = NSRange(location: offsets[block], length: 1)
        textView.scrollRangeToVisible(range)
        layout.ensureLayout(forCharacterRange: range)
        let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let box = layout.boundingRect(forGlyphRange: glyphs, in: container)
        let maxY = textView.frame.height - contentSize.height
        contentView.scroll(to: NSPoint(x: 0, y: max(0, min(maxY, box.minY))))
        reflectScrolledClipView(contentView)
    }

    func setFontSize(_ requested: Int) {
        let next = min(26, max(14, requested))
        guard next != points else { return }
        let block = firstVisibleBlock
        points = next
        render()
        scroll(toBlock: block)
    }

    @discardableResult
    func find(_ query: String, backwards: Bool = false) -> Bool {
        guard !query.isEmpty, let document = textView.document else { return false }
        let text = document.text as NSString
        let start = document.originalRange(textView.selectedRange())
        let part = backwards ? NSRange(location: 0, length: start.location)
                             : NSRange(location: NSMaxRange(start), length: text.length - NSMaxRange(start))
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
