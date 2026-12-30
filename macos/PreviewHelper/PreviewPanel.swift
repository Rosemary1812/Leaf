import AppKit

@MainActor final class PreviewPanel: NSPanel {
    let reader = MarkdownPreview(frame: .zero)
    let filename = NSTextField(labelWithString: "")
    let search = NSSearchField()
    private(set) lazy var closeButton = button("xmark", "关闭预览", #selector(exitPreview))
    private lazy var findButton = button("magnifyingglass", "查找本文", #selector(toggleFind))
    private var previousQuery = ""
    private let status = NSTextField(labelWithString: "")
    private let searchBar = NSStackView()
    private(set) var document: URL?
    private(set) var ready = false
    private var fontSize = MarkdownPreview.defaultPoints
    private var watch: PinnedWatch? {
        didSet {
            let hint = watch == nil ? "松开修饰键即可关闭预览" : "关闭预览 · Esc"
            closeButton.toolTip = hint
            closeButton.setAccessibilityLabel(hint)
            findButton.toolTip = watch == nil ? "查找本文" : "查找本文 · ⌘F"
        }
    }
    private var revision = 0
    var dismiss: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 708, height: 533),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace]
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        let root = NSView()
        root.wantsLayer = true
        root.layer?.cornerRadius = 14
        root.layer?.masksToBounds = true
        contentView = root
        let left = NSStackView(views: [
            closeButton,
            button("arrow.up.left.and.arrow.down.right", "在 Bloodslide 中继续阅读", #selector(expand))
        ])
        let right = NSStackView(views: [
            button("list.bullet", "本文目录", #selector(outline(_:))),
            findButton,
            button("textformat", "阅读设置", #selector(settings(_:)))
        ])
        for stack in [left, right] {
            stack.spacing = 3
            stack.orientation = .horizontal
        }
        filename.alignment = .center
        filename.maximumNumberOfLines = 1
        filename.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        filename.lineBreakMode = .byTruncatingMiddle
        filename.textColor = .secondaryLabelColor
        filename.font = .systemFont(ofSize: 13, weight: .medium)
        search.placeholderString = "查找本文"
        search.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        search.target = self
        search.action = #selector(nextMatch)
        search.sendsSearchStringImmediately = true
        status.textColor = .secondaryLabelColor
        status.font = .systemFont(ofSize: 12)
        searchBar.orientation = .horizontal
        searchBar.spacing = 4
        [search, status,
         button("chevron.up", "上一处 · ⇧⌘G", #selector(previousMatch)),
         button("chevron.down", "下一处 · ⌘G", #selector(nextMatch)),
         button("xmark", "结束查找", #selector(toggleFind))].forEach(searchBar.addArrangedSubview)
        searchBar.isHidden = true
        let column = NSStackView(views: [searchBar, reader])
        column.orientation = .vertical
        column.spacing = 6
        column.alignment = .centerX
        for view in [left, right, filename, column] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let centered = filename.centerXAnchor.constraint(equalTo: root.centerXAnchor)
        centered.priority = .init(249)
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            left.centerYAnchor.constraint(equalTo: root.topAnchor, constant: 22),
            right.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            right.centerYAnchor.constraint(equalTo: left.centerYAnchor),
            centered,
            filename.centerYAnchor.constraint(equalTo: left.centerYAnchor),
            filename.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 6),
            filename.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -6),
            column.topAnchor.constraint(equalTo: root.topAnchor, constant: 44),
            column.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            column.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            reader.widthAnchor.constraint(equalTo: column.widthAnchor),
            searchBar.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -32),
        ])
        applyAppearance()
    }

    private func button(_ symbol: String, _ title: String, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage()
        let item = NSButton(image: image, target: self, action: action)
        item.isBordered = false
        item.contentTintColor = .secondaryLabelColor
        item.toolTip = title
        item.widthAnchor.constraint(equalToConstant: 30).isActive = true
        item.heightAnchor.constraint(equalToConstant: 30).isActive = true
        return item
    }

    private func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            contentView?.layer?.backgroundColor = reader.backgroundColor.cgColor
        }
    }

    func prepare(_ file: URL, at frame: CGRect) {
        guard document != file else { return }
        reset()
        document = file
        filename.stringValue = file.lastPathComponent
        filename.toolTip = file.lastPathComponent
        setFrame(frame, display: false)
        load(file)
    }

    private func load(_ file: URL) {
        revision += 1
        reader.load(file, preservingPosition: ready) { [weak self, revision] error in
            guard let self, self.revision == revision else { return }
            if error == nil {
                ready = true
                filename.stringValue = file.lastPathComponent
                status.stringValue = ""
            } else if ready {
                refreshFailed()
            }
        }
    }

    private func refreshFailed() {
        filename.stringValue = ready ? "刷新失败，仍显示上次内容" : "暂时无法读取文档"
    }

    func watchPinnedFile() {
        guard let file = document, watch == nil else { return }
        watch = PinnedWatch(file) { [weak self] available in
            guard let self, self.document == file else { return }
            if available { load(file) }
            else { refreshFailed() }
        }
    }

    func show(_ file: URL, at frame: CGRect, pinned: Bool) {
        let fromHover = ready && document == file && watch == nil
        prepare(file, at: frame)
        if pinned {
            makeKeyAndOrderFront(nil)
            makeFirstResponder(reader.textView)
            if isVisible {
                watchPinnedFile()
                if fromHover { load(file) }
            }
        } else {
            watch = nil
            orderFrontRegardless()
        }
    }

    override func orderOut(_ sender: Any?) {
        let notify = document != nil
        clearDocument()
        super.orderOut(sender)
        if notify { dismiss() }
    }

    override func close() {
        if document != nil { orderOut(nil) }
        super.close()
    }

    // Internal switches must not invalidate the Finder gesture for the next file.
    func reset() {
        clearDocument()
        super.orderOut(nil)
    }

    private func clearDocument() {
        watch = nil
        revision += 1
        document = nil
        filename.stringValue = ""
        filename.toolTip = nil
        ready = false
        reader.cancel()
        search.stringValue = ""
        previousQuery = ""
        status.stringValue = ""
        searchBar.isHidden = true
    }

    @objc private func exitPreview() { dismiss() }

    @objc func expand() {
        guard let file = document, ready else { return }
        guard reader.canExpand else {
            filename.stringValue = "文档超出阅读器排版上限，可继续预览"
            return
        }
        guard FinderFile.canPreview(file) else { refreshFailed(); return }
        let outer = Bundle.main.bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard Bundle(url: outer)?.bundleIdentifier == "org.rosemary1812.Bloodslide" else { return }
        let options = NSWorkspace.OpenConfiguration()
        options.createsNewApplicationInstance = true
        options.arguments = ["--reveal-block", String(reader.firstVisibleBlock), file.path]
        NSWorkspace.shared.openApplication(at: outer, configuration: options) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self, self.document == file else { return }
                if error == nil { self.dismiss() }
                else { self.filename.stringValue = "无法打开 Bloodslide" }
            }
        }
    }

    @objc func toggleFind() {
        searchBar.isHidden.toggle()
        if searchBar.isHidden {
            makeFirstResponder(reader.textView)
        } else {
            makeFirstResponder(search)
            search.selectText(nil)
        }
    }

    private func match(backwards: Bool) {
        let query = search.stringValue
        let incremental = query != previousQuery && !backwards
        let found = !query.isEmpty && reader.find(query, backwards: backwards, incremental: incremental)
        if !found && !previousQuery.isEmpty {
            let start = reader.textView.selectedRange().location
            reader.textView.setSelectedRange(NSRange(location: start, length: 0))
        }
        previousQuery = query
        status.stringValue = query.isEmpty || found ? "" : "未找到"
    }

    @objc func previousMatch() { match(backwards: true) }
    @objc func nextMatch() { match(backwards: false) }

    private func option(_ menu: NSMenu, _ name: String, _ action: Selector, _ tag: Int) -> NSMenuItem {
        let item = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
        item.target = self
        item.tag = tag
        return item
    }

    @objc private func outline(_ button: NSButton) {
        let menu = NSMenu()
        for heading in reader.headings {
            _ = option(menu, String(heading.title.prefix(64)), #selector(jump(_:)), heading.block)
        }
        if menu.items.isEmpty {
            menu.addItem(withTitle: "本文没有标题", action: nil, keyEquivalent: "")
        }
        menu.popUp(positioning: nil, at: .zero, in: button)
    }

    @objc func jump(_ item: NSMenuItem) { reader.scroll(toBlock: item.tag) }

    @objc private func settings(_ button: NSButton) {
        let menu = NSMenu()
        _ = option(menu, "放大文字", #selector(changeFont(_:)), 1)
        _ = option(menu, "缩小文字", #selector(changeFont(_:)), -1)
        _ = option(menu, "恢复字号（\(MarkdownPreview.defaultPoints) pt）", #selector(changeFont(_:)), 0)
        menu.addItem(.separator())
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for (i, name) in ["浅色", "深色"].enumerated() {
            let item = option(menu, name, #selector(theme(_:)), i)
            item.state = dark == (i == 1) ? .on : .off
        }
        menu.popUp(positioning: nil, at: .zero, in: button)
    }

    @objc func changeFont(_ item: NSMenuItem) {
        fontSize = item.tag == 0 ? MarkdownPreview.defaultPoints : min(26, max(14, fontSize + item.tag))
        reader.setFontSize(fontSize)
    }

    @objc func theme(_ item: NSMenuItem) {
        appearance = NSAppearance(named: item.tag == 0 ? .aqua : .darkAqua)
        applyAppearance()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            if event.keyCode == 53 {
                if searchBar.isHidden { dismiss() } else { toggleFind() }
                return
            }
            if event.modifierFlags.intersection([.command, .control, .option]) == .command {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "f":
                    if searchBar.isHidden { toggleFind() } else { search.selectText(nil) }
                    return
                case "g": match(backwards: event.modifierFlags.contains(.shift)); return
                case "c": if firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: nil) == true { return }
                default: break
                }
            }
        }
        super.sendEvent(event)
    }
}
