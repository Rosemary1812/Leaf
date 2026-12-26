"""Windows filesystem adapter integration tests. Run with Python 3 and clang/lld.

Set BLOOD_CC to clang.exe if it is not on PATH. All files, including the
compiled DLL, live in a temporary directory. No reader window or DB is used.
"""
import ctypes as C
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import time


SOURCE = Path(__file__).resolve().parents[2] / "app" / "winfs.c"
EXPORTS = ("leaf_scan", "leaf_key", "leaf_read", "leaf_release", "leaf_stamp", "leaf_watch_stop",
           "leaf_absolute", "leaf_asset")
FAILED = C.c_uint64(-1).value


def compile_and_run():
    with TemporaryDirectory(prefix="Bloodslide-watch-") as tmp:
        dll = Path(tmp) / "winfs.dll"
        subprocess.run([
            os.environ.get("BLOOD_CC", "clang"), "-fuse-ld=lld", "-O2", "-shared",
            "-Wall", "-Wextra", "-Werror", "-Wno-deprecated-declarations",
            str(SOURCE), "-o", str(dll), *("-Wl,/export:" + entry for entry in EXPORTS),
        ], check=True, cwd=tmp)
        # The child releases the loaded DLL before TemporaryDirectory cleans up.
        subprocess.run([sys.executable, str(Path(__file__).resolve()), str(dll)],
                       check=True, timeout=60, cwd=tmp)


def path_bytes(path):
    return path.as_posix().encode("utf-8")


def bind(dll):
    lib = C.CDLL(str(dll))
    lib.leaf_scan.argtypes = [C.c_char_p, C.c_size_t, C.c_int]
    lib.leaf_stamp.argtypes = [C.c_char_p, C.POINTER(C.c_bool), C.c_bool]
    lib.leaf_read.argtypes = lib.leaf_key.argtypes = [C.c_uint64, C.c_void_p, C.c_size_t]
    lib.leaf_absolute.argtypes = [C.c_char_p, C.c_size_t, C.c_void_p, C.c_size_t]
    lib.leaf_asset.argtypes = [C.c_char_p, C.c_char_p, C.c_char_p, C.POINTER(C.c_size_t), C.c_size_t]
    for name in EXPORTS:
        getattr(lib, name).restype = None if name in ("leaf_release", "leaf_watch_stop") else C.c_uint64
    lib.leaf_asset.restype = C.c_void_p
    return lib


def scan(lib, path, single=False):
    raw = path_bytes(path)
    n = lib.leaf_scan(raw, len(raw), single)
    buf = C.create_string_buffer(4097)
    try:
        keys = []
        for i in range(n):
            size = lib.leaf_key(i, buf, len(buf))
            keys.append(buf.raw[:size].decode("utf-8"))
        return keys
    finally:
        lib.leaf_release()


def absolute(lib, name):
    raw = str(name).encode("utf-8")
    buf = C.create_string_buffer(4097)
    n = lib.leaf_absolute(raw, len(raw), buf, len(buf))
    return buf.raw[:n].decode("utf-8")


class Watch:
    def __init__(self, lib):
        self.lib = lib
        self.folder = C.c_bool()

    def start(self, path):
        self.path = path_bytes(path)
        self.version = self.lib.leaf_stamp(self.path, C.byref(self.folder), True)
        assert self.folder.value == path.is_dir()

    def poll(self):
        return self.lib.leaf_stamp(self.path, C.byref(self.folder), False)

    def expect(self, desc, timeout=3):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.poll() != self.version:
                # One save can emit several records. Drain before the next case.
                time.sleep(0.2)
                self.version = self.poll()
                print("PASS", desc, flush=True)
                return
            time.sleep(0.01)
        raise AssertionError(f"{desc}: no notification within {timeout}s")

    def steady(self, desc):
        time.sleep(0.4)
        assert self.poll() == self.version, f"{desc}: unexpected notification"
        print("PASS", desc, flush=True)


def exercise(dll):
    lib = bind(dll)
    watch = Watch(lib)
    kernel = C.WinDLL("kernel32")

    def handles():
        result = C.c_ulong()
        if not kernel.GetProcessHandleCount(C.c_void_p(-1), C.byref(result)):
            raise C.WinError()
        return result.value

    root = dll.parent / "中文 示例🍃"
    nested = root / "notes"
    nested.mkdir(parents=True)
    a, b = root / "a.md", nested / "子.MARKDOWN"
    a.write_bytes(b"# Bloodslide A")
    b.write_text("# 文档", encoding="utf-8")
    outside = dll.parent / "outside"
    outside.mkdir()
    other = outside / "other.md"
    other.write_bytes(b"outside")
    link = root / "alias"
    subprocess.run(["cmd", "/d", "/c", "mklink", "/J", str(link), str(outside)],
                   check=True, stdout=subprocess.DEVNULL)
    try:
        assert absolute(lib, b) == absolute(lib, b.relative_to(dll.parent)) == b.as_posix()
        for name in (str(a) + ".", str(a) + " ", str(a) + ":extra", root / ".." / "outside",
                     r"\\server\share\file.md", r"\\?\C:\file.md"):
            assert not absolute(lib, name), name
        print("PASS Unicode, relative paths and ambiguous path rejection")
        assert not scan(lib, root, single=True)
        assert not scan(lib, link) and not scan(lib, link / other.name)
        assert kernel.SetFileAttributesW(str(a), 2)  # FILE_ATTRIBUTE_HIDDEN
        assert not scan(lib, a) and scan(lib, root) == ["notes/子.MARKDOWN"]
        assert kernel.SetFileAttributesW(str(a), 128)
        # A file substituted between enumeration and reading must be rechecked.
        victim = root / "victim.md"
        victim.touch()
        raw = path_bytes(victim)
        assert lib.leaf_scan(raw, len(raw), 1) == 1
        victim.unlink()
        os.link(other, victim)
        buf = C.create_string_buffer(32)
        assert lib.leaf_read(0, buf, len(buf)) == FAILED
        lib.leaf_release()
        assert not scan(lib, victim)
        assert scan(lib, root) == ["a.md", "notes/子.MARKDOWN"]
        print("PASS hidden, hard links, junctions and file substitution")

        pending = root / "b.md"
        for n in (0, 1048577):
            with pending.open("wb") as stream:
                stream.truncate(n)
            assert scan(lib, root) == [a.name, pending.name, "notes/子.MARKDOWN"]
            raw = path_bytes(root)
            assert lib.leaf_scan(raw, len(raw), 0) == 3
            assert lib.leaf_read(1, buf, len(buf)) == 0
            lib.leaf_release()
        pending.unlink()
        assert scan(lib, root) == [a.name, "notes/子.MARKDOWN"]
        print("PASS distinguish empty or oversized documents from deleted files")

        hidden_image = nested / "image.png"
        hidden_image.write_bytes(b"hidden image")
        raw = path_bytes(root)
        assert lib.leaf_scan(raw, len(raw), 0) == 2
        assert kernel.SetFileAttributesW(str(nested), 2)
        try:
            size = C.c_size_t()
            assert not lib.leaf_asset(raw, b"a.md", b"notes/image.png", C.byref(size), 1024)
            assert size.value == 0
            assert lib.leaf_read(1, buf, len(buf)) == FAILED
        finally:
            lib.leaf_release()
            assert kernel.SetFileAttributesW(str(nested), 128)
        hidden_image.unlink()
        print("PASS refuse media and documents under newly hidden directories")
        assert scan(lib, root) == ["a.md", "notes/子.MARKDOWN"]
        tmp = root / "save.tmp"
        tmp.write_bytes(b"# Bloodslide B")
        st = a.stat()
        os.utime(tmp, ns=(st.st_atime_ns, st.st_mtime_ns))
        tmp.replace(a)
        assert (st.st_size, st.st_mtime_ns) == (a.stat().st_size, a.stat().st_mtime_ns)
        # Measure only the watcher, after subprocess and filesystem setup.
        start_handles = handles()
        watch.start(root)
        watch.expect("same-size, same-mtime replacement before observer startup")
        scan(lib, root)
        watch.start(root)
        (root / ".hidden.md").touch()
        for i in range(5):
            d = root / f"empty{i}"
            d.mkdir()
            (d / "ignore.txt").touch()
        watch.steady("ignore unrelated directories, text and dotfiles")
        assert kernel.SetFileAttributesW(str(nested), 2)
        try:
            watch.expect("hide nested collection")
            assert scan(lib, root) == [a.name]
            watch.start(root)
        finally:
            assert kernel.SetFileAttributesW(str(nested), 128)
        watch.expect("unhide nested collection")
        assert scan(lib, root) == [a.name, "notes/子.MARKDOWN"]
        watch.start(root)
        a.write_bytes(b"# edited")
        watch.expect("edit")
        tmp.write_bytes(b"# replacement")
        tmp.replace(a)
        watch.expect("atomic replacement")
        b.write_bytes(b"# nested")
        watch.expect("nested Unicode document")
        image = nested / "chart.PNG"
        image.touch()
        watch.expect("add image")
        image.write_bytes(b"updated")
        watch.expect("edit image")
        image.rename(nested / "chart.JPEG")
        watch.expect("rename image")
        scan(lib, root)
        watch.start(root)
        moved = root / "moved.txt"
        nested.rename(moved)
        watch.expect("rename nonempty directory")
        moved.rename(nested)
        watch.expect("restore directory")
        scan(lib, root)
        a.write_bytes(b"# changed while indexing")
        time.sleep(0.2)
        watch.start(root)
        watch.expect("edit while indexing")

        assert scan(lib, a, single=True) == [a.name]
        watch.start(a)
        b.write_bytes(b"unrelated")
        watch.steady("ignore sibling in single-file mode")
        a.unlink()
        watch.expect("delete selected file")
        a.write_bytes(b"# recreated")
        watch.expect("recreate selected file")
        tmp.write_bytes(b"# another")
        tmp.replace(a)
        watch.expect("replace selected file")

        link.rmdir()
        scan(lib, root)
        watch.start(root)
        watch.steady("switch selection")
        away = dll.parent / "away"
        root.rename(away)
        watch.expect("selected folder moved", 7)
        away.rename(root)
        watch.expect("selected folder restored", 7)
        a.write_bytes(b"# restored")
        watch.expect("monitoring recovered")
        for _ in range(25):
            watch.start(a)
            watch.start(root)
    finally:
        lib.leaf_release()
        lib.leaf_watch_stop()
        if link.exists():
            link.rmdir()

    deadline = time.monotonic() + 3
    while handles() > start_handles and time.monotonic() < deadline:
        time.sleep(0.05)
    final_handles = handles()
    assert final_handles <= start_handles, (start_handles, final_handles)
    print(f"PASS 50 switches and stop, handles {start_handles} -> {final_handles}")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O so assertions are enabled.")
    if len(sys.argv) == 1:
        compile_and_run()
    else:
        exercise(Path(sys.argv[1]))
