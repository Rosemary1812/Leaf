import AppKit
import ApplicationServices

enum FinderFile {
    // Only accept a path provided by the hit item itself. Finder can show files
    // from many folders in one window (search, groups, expanded subfolders).
    static func path(_ value: Any?) -> URL? {
        let url: URL
        if let file = value as? URL {
            url = file
        } else if let raw = value as? String, !raw.utf8.contains(0) {
            if raw.hasPrefix("/") {
                url = URL(fileURLWithPath: raw, isDirectory: false)
            } else if let file = URL(string: raw) {
                url = file
            } else {
                return nil
            }
        } else {
            return nil
        }
        guard url.isFileURL, ["", "localhost"].contains(url.host ?? ""),
              url.port == nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, !url.hasDirectoryPath,
              url.path.hasPrefix("/"), !url.path.utf8.contains(0),
              !url.pathComponents.contains(where: { $0.hasPrefix(".") }),
              ["md", "markdown"].contains(url.pathExtension.lowercased()) else { return nil }
        return url.host == "localhost" ? URL(fileURLWithPath: url.path, isDirectory: false) : url
    }

    static func canPreview(_ file: URL) -> Bool {
        guard path(file) != nil else { return false }
        let fd = open(file.path, O_EVTONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        var volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_flags & UInt32(UF_HIDDEN) == 0, info.st_size > 0, info.st_size <= 1 << 20,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0,
              let meta = try? file.resourceValues(forKeys: [.isAliasFileKey,
                 .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]),
              meta.isAliasFile == false else { return false }
        return meta.isUbiquitousItem != true ||
            meta.ubiquitousItemDownloadingStatus == .current ||
            meta.ubiquitousItemDownloadingStatus == .downloaded
    }

    private static func read(_ item: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(item, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func itemPath(_ item: AXUIElement) -> URL? {
        AXUIElementSetMessagingTimeout(item, 0.10)
        for name in [kAXURLAttribute, kAXFilenameAttribute, kAXDocumentAttribute] {
            if let file = path(read(item, name)) { return file }
        }
        return nil
    }

    static func resolve(_ point: CGPoint, in finder: pid_t) -> URL? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.10)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }
        let start = ProcessInfo.processInfo.systemUptime
        for _ in 0..<7 {
            var pid: pid_t = 0
            AXUIElementSetMessagingTimeout(element, 0.10)
            guard AXUIElementGetPid(element, &pid) == .success, pid == finder,
                  ProcessInfo.processInfo.systemUptime - start < 0.30,
                  let role = read(element, kAXRoleAttribute) as? String,
                  ![kAXApplicationRole, kAXWindowRole, kAXTableRole, kAXListRole,
                    kAXScrollAreaRole, kAXOutlineRole, kAXBrowserRole].contains(role) else { break }
            if let file = itemPath(element) { return canPreview(file) ? file : nil }
            // The mouse can be over the text in a cell whose sibling icon owns AXURL.
            if role == kAXCellRole || role == kAXRowRole {
                var cells: CFArray?
                if AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString,
                                                   0, 8, &cells) == .success,
                   let children = cells as? [AXUIElement] {
                    for child in children {
                        if let file = itemPath(child) { return canPreview(file) ? file : nil }
                    }
                }
            }
            guard let parent = read(element, kAXParentAttribute),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = parent as! AXUIElement
        }
        return nil
    }
}
