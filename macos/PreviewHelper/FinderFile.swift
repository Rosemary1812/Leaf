import AppKit
import ApplicationServices

enum FinderFile {
    // Only accept a path provided by the hit item itself. Finder can show files
    // from many folders in one window (search, groups, expanded subfolders).
    static func path(_ value: Any?) -> URL? {
        var url: URL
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
        if (url as NSURL).isFileReferenceURL() {
            guard let path = (url as NSURL).filePathURL else { return nil }
            url = path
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

    private struct Item {
        let role: String
        let file: URL?
        let parent: AXUIElement?

        // Fetch the properties in a single AX round trip. Missing attributes are
        // reported independently, e.g. an icon may expose only AXURL.
        init?(_ element: AXUIElement, finder: pid_t, until deadline: TimeInterval) {
            var pid: pid_t = 0
            var values: CFArray?
            let keys = [kAXRoleAttribute, kAXURLAttribute, kAXFilenameAttribute,
                        kAXDocumentAttribute, kAXParentAttribute]
            guard ProcessInfo.processInfo.systemUptime < deadline,
                  AXUIElementGetPid(element, &pid) == .success, pid == finder else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.10)
            guard AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &values) == .success,
                  let attributes = values as? [Any], attributes.count == keys.count,
                  let role = attributes[0] as? String,
                  ![kAXApplicationRole, kAXWindowRole, kAXTableRole, kAXListRole,
                    kAXScrollAreaRole, kAXOutlineRole, kAXBrowserRole].contains(role) else { return nil }
            self.role = role
            file = path(attributes[1]) ?? path(attributes[2]) ?? path(attributes[3])
            let candidate = attributes[4] as AnyObject
            parent = CFGetTypeID(candidate) == AXUIElementGetTypeID() ? (candidate as! AXUIElement) : nil
        }
    }

    static func resolve(_ point: CGPoint, in finder: pid_t) -> URL? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.10)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.30
        for _ in 0..<7 {
            guard let item = Item(element, finder: finder, until: deadline) else { break }
            if let file = item.file { return canPreview(file) ? file : nil }
            // The mouse can be over the text in a cell whose sibling icon owns AXURL.
            if item.role == kAXCellRole || item.role == kAXRowRole {
                var cells: CFArray?
                if AXUIElementCopyAttributeValues(element, kAXChildrenAttribute as CFString,
                                                   0, 8, &cells) == .success,
                   let children = cells as? [AXUIElement] {
                    for child in children {
                        if let file = Item(child, finder: finder, until: deadline)?.file {
                            return canPreview(file) ? file : nil
                        }
                    }
                }
            }
            guard let parent = item.parent else { break }
            element = parent
        }
        return nil
    }
}
