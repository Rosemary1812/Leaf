import AppKit
import ApplicationServices

@main @MainActor final class PreviewHelper: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let defaults = UserDefaults.standard
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let panel = PreviewPanel()
    private let resolver = DispatchQueue(label: "Bloodslide.FinderHit", qos: .userInitiated)
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var mouseMonitor: Any?
    private var pending: DispatchWorkItem?
    private var timer: Timer?
    private var gestures = Gestures()
    private var shortcut = Shortcut.option
    private var hover = true
    private var enabled = true

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let helper = PreviewHelper()
        app.delegate = helper
        withExtendedLifetime(helper) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.dismiss = { [weak self] in self?.dismiss() }
        shortcut = Shortcut(rawValue: defaults.string(forKey: "shortcut") ?? "") ?? .option
        hover = !defaults.bool(forKey: "clickOnly")
        enabled = !defaults.bool(forKey: "paused")
        menu.delegate = self
        menu.autoenablesItems = false
        status.menu = menu
        status.button?.toolTip = "Bloodslide · 访达快捷预览"
        let notifications = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification] {
            notifications.addObserver(self, selector: #selector(contextChanged(_:)), name: name, object: nil)
        }
        configure()
        status.button?.performClick(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        status.button?.performClick(nil)
        return true
    }

    @objc private func contextChanged(_ note: Notification) {
        if note.name == NSWorkspace.didActivateApplicationNotification {
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { return }
                if app.processIdentifier == finderPID {
                    if globalMonitor != nil && shortcut.matches(NSEvent.modifierFlags) { arm() }
                    return
                }
            }
        }
        dismiss()
    }

    private var finderPID: pid_t? {
        guard let finder = NSWorkspace.shared.frontmostApplication,
              finder.bundleIdentifier == "com.apple.finder",
              finder.bundleURL?.path == "/System/Library/CoreServices/Finder.app"
        else { return nil }
        return finder.processIdentifier
    }

    private func configure() {
        let active = enabled && AXIsProcessTrusted()
        if !active {
            dismiss()
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            globalMonitor = nil
            localMonitor = nil
        } else if globalMonitor == nil {
            // Passive observation only. Keyboard input stays in the local panel.
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.observe(event)
            }
            if globalMonitor != nil {
                localMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                    self?.observe(event)
                    return event
                }
            }
        }
        let name = globalMonitor == nil ? "eye.slash" : "eye"
        status.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "Bloodslide 访达预览")
    }

    private func item(_ label: String, _ action: Selector? = nil) -> NSMenuItem {
        let entry = menu.addItem(withTitle: label, action: action, keyEquivalent: "")
        entry.target = self
        entry.isEnabled = action != nil
        return entry
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        configure()
        menu.removeAllItems()
        _ = item("Bloodslide · 访达快捷预览")
        if !AXIsProcessTrusted() {
            _ = item("请为 Bloodslide Preview 打开辅助功能权限")
            _ = item("前往辅助功能设置…", #selector(permission))
            _ = item("已授权，重新检测", #selector(retry))
        } else if enabled && globalMonitor == nil {
            _ = item("未能启用，重试", #selector(retry))
        } else {
            _ = item(hover ? "按住修饰键悬停，单击固定" : "按住修饰键单击 Markdown 文档")
        }
        menu.addItem(.separator())
        _ = item(enabled ? "暂停预览" : "启用预览", #selector(toggle))
        item("悬停预览", #selector(toggleHover)).state = hover ? .on : .off
        menu.addItem(.separator())
        for (i, key) in Shortcut.allCases.enumerated() {
            let choice = item(key.rawValue, #selector(choose(_:)))
            choice.tag = i
            choice.state = key == shortcut ? .on : .off
        }
        menu.addItem(.separator())
        _ = item("退出快捷预览", #selector(quit))
    }

    @objc private func permission() {
        let option = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([option: true] as CFDictionary)
    }

    @objc private func retry() { configure() }

    @objc private func toggle() {
        enabled.toggle()
        defaults.set(!enabled, forKey: "paused")
        configure()
    }

    @objc private func toggleHover() {
        hover.toggle()
        defaults.set(!hover, forKey: "clickOnly")
        dismiss()
    }

    @objc private func choose(_ item: NSMenuItem) {
        shortcut = Shortcut.allCases[item.tag]
        defaults.set(shortcut.rawValue, forKey: "shortcut")
        dismiss()
    }

    @objc private func quit() {
        enabled = false
        configure()
        NSApp.terminate(nil)
    }

    private func stopHover() {
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        pending = nil
    }

    private func dismiss() {
        stopHover()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        gestures.reset()
        if panel.document != nil { panel.reset() }
    }

    // The global flags monitor arms mouse handling only while Finder is active.
    private func arm() {
        guard mouseMonitor == nil, finderPID != nil else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .leftMouseDragged,
                                             .rightMouseDown, .otherMouseDown, .scrollWheel]
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            self?.observe(event)
        }
        if hover && mouseMonitor != nil {
            timer = Timer.scheduledTimer(timeInterval: 0.06, target: self,
                selector: #selector(sample), userInfo: nil, repeats: true)
            timer?.tolerance = 0.01
            sample()
        }
    }

    private var pointer: CGPoint {
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - location.y)
    }

    private func observe(_ event: NSEvent) {
        let held = shortcut.matches(event.modifierFlags)
        switch event.type {
        case .flagsChanged:
            if held { arm() }
            else if !gestures.trackingClick { dismiss() }
        case .leftMouseDown:
            guard held else { dismiss(); return }
            stopHover()
            gestures.beginClick(at: event.cgEvent?.location ?? pointer)
        case .leftMouseDragged:
            if gestures.dragged(to: event.cgEvent?.location ?? pointer) { dismiss() }
        case .leftMouseUp:
            guard let probe = gestures.finishClick(at: event.cgEvent?.location ?? pointer)
            else { dismiss(); return }
            resolve(probe)
        case .scrollWheel:
            if timer != nil { gestures.release() }
        default:
            dismiss()
        }
    }

    @objc private func sample() {
        guard shortcut.matches(NSEvent.modifierFlags) else {
            dismiss()
            return
        }
        if NSEvent.pressedMouseButtons != 0 { return }
        if panel.isVisible && panel.frame.contains(NSEvent.mouseLocation) { return }
        if let probe = gestures.sample(at: pointer, time: ProcessInfo.processInfo.systemUptime) {
            resolve(probe)
        }
    }

    private func resolve(_ probe: Gestures.Probe) {
        guard let pid = finderPID, AXIsProcessTrusted() else {
            dismiss()
            return
        }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            let file = FinderFile.resolve(probe.point, in: pid)
            DispatchQueue.main.async {
                guard let self, self.gestures.accepts(probe, at: self.pointer),
                      self.finderPID == pid, self.globalMonitor != nil else { return }
                guard let file else {
                    if probe.pinned { self.dismiss() }
                    else if self.panel.document != nil { self.panel.reset() }
                    return
                }
                if !probe.pinned && !self.shortcut.matches(NSEvent.modifierFlags) { return }
                let point = CGPoint(x: probe.point.x,
                    y: (NSScreen.screens.first?.frame.maxY ?? 0) - probe.point.y)
                guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
                self.panel.show(file, at: previewFrame(at: point, within: screen.visibleFrame), pinned: probe.pinned)
            }
        }
        pending = work
        resolver.async(execute: work)
    }
}
