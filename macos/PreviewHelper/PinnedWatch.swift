import Foundation

// Watch a single local file. An editor's atomic save changes the inode, so the
// original descriptor can stop delivering events even though the path is valid.
@MainActor final class PinnedWatch {
    private let file: URL
    private let changed: (Bool) -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var missing = false

    init(_ file: URL, changed: @escaping (Bool) -> Void) {
        self.file = file
        self.changed = changed
        attach()
    }

    deinit {
        pending?.cancel()
        source?.cancel()
    }

    private func observe(_ url: URL, directory: Bool) -> DispatchSourceFileSystemObject? {
        let flags = O_EVTONLY | O_NONBLOCK | O_NOFOLLOW_ANY | O_CLOEXEC
        let fd = open(url.path, directory ? flags | O_DIRECTORY : flags)
        guard fd >= 0 else { return nil }
        var info = stat()
        var volume = statfs()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == (directory ? S_IFDIR : S_IFREG),
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0
        else { close(fd); return nil }
        var events: DispatchSource.FileSystemEvent = [.write, .delete, .rename, .revoke]
        if !directory { events.formUnion([.extend, .attrib, .link]) }
        let next = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
            eventMask: events, queue: .main)
        next.setEventHandler { [weak self] in self?.schedule() }
        next.setCancelHandler { close(fd) }
        next.activate()
        return next
    }

    private func attach() {
        let previous = source
        defer { previous?.cancel() }
        source = observe(file, directory: false)
        if source == nil {
            // Only while the file is absent, watch for its return. Never list
            // the directory or inspect a sibling. Recheck after subscribing.
            source = observe(file.deletingLastPathComponent(), directory: true)
            if let restored = observe(file, directory: false) {
                source?.cancel()
                source = restored
            } else {
                if !missing { changed(false) }
                missing = true
                return
            }
        }
        missing = false
    }

    private func schedule() {
        guard pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pending = nil
            attach()
            if !missing { changed(FinderFile.canPreview(file)) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(170), execute: work)
    }
}
