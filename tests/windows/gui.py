"""Bloodslide's Windows test driver. Run in a fresh, single-threaded Python process.

The driver never switches the visible desktop. Only the process it launches on
a private Win32 desktop receives window messages. All test files and the SQLite
library live below the output directory. Requires pywin32 and Pillow.
"""
import ctypes as C
import hashlib
import json
import msvcrt
import os
import sqlite3
import struct
import subprocess
import tempfile
import time
from contextlib import closing, contextmanager
from pathlib import Path
from uuid import uuid4

from PIL import Image

if not __debug__:
    raise RuntimeError("Run UI tests with Python assertions enabled")

PRODUCT = "Bloodslide"
EXE_NAME = PRODUCT + ".exe"
PROFILE = "Leaf"  # Retain the original library and font cache across upgrades.

# Establish isolation before importing win32ui or creating any windows.
user = C.WinDLL("user32", use_last_error=True)
user.SetProcessDpiAwarenessContext(C.c_void_p(-4))
desktop_name = PRODUCT + "-test-" + uuid4().hex
user.CreateDesktopW.restype = C.c_void_p
desktop = C.c_void_p(user.CreateDesktopW(desktop_name, None, None, 0, 0x1FF, None))
if not desktop.value or not user.SetThreadDesktop(desktop):
    raise C.WinError(C.get_last_error())

import win32api
import win32con as W
import win32event
import win32gui as G
import win32job
import win32process
import win32ui


def until(check, message, timeout=6):
    deadline = time.monotonic() + timeout
    while True:
        result = check()
        if result:
            return result
        if time.monotonic() >= deadline:
            raise AssertionError(message)
        time.sleep(.06)


class Session:
    def __init__(self, exe, dest=None, *, allow_legacy=False):
        self.allow_legacy = allow_legacy
        self.exe = exe
        if dest:
            self.out = Path(dest).resolve()
            self.out.mkdir(parents=True, exist_ok=False)
        else:
            self.out = Path(tempfile.mkdtemp(prefix="bloodslide-ui-"))
        self.state = self.out / "data"
        self.state.mkdir()
        self.db = self.state / PROFILE / "library.sqlite3"
        # Do not let GTK development paths or compiler DLLs mask a packaging bug.
        prefixes = ("GTK", "GDK", "GIO_", "GI_", "GSETTINGS", "PANGO", "FONTCONFIG_", "XDG_")
        self.env = {k: v for k, v in os.environ.items() if not k.upper().startswith(prefixes)}
        root = os.environ["SystemRoot"]
        self.env.update(LOCALAPPDATA=str(self.state), APPDATA=str(self.state),
                        HOME=str(self.state), GSETTINGS_BACKEND="memory",
                        PATH=os.pathsep.join((os.path.join(root, "System32"), root)))
        self.log("session", exe=str(self.exe), dpi=user.GetDpiForSystem(),
                 sha256=hashlib.sha256(self.exe.read_bytes()).hexdigest())

    @property
    def exe(self):
        return self._exe

    @exe.setter
    def exe(self, value):
        # An upgrade test may replace the executable on an existing profile.
        # Only an explicit baseline can use the old executable and title.
        path = Path(value).resolve(strict=True)
        if path.name.casefold() == EXE_NAME.casefold():
            product = PRODUCT
        elif self.allow_legacy and path.name.casefold() == "leaf.exe":
            product = "Leaf"
        else:
            raise ValueError(f"Expected {EXE_NAME}, got {path.name}")
        self._exe = path
        self.title_prefix = product + " · "

    def log(self, event, **data):
        entry = json.dumps(dict(event=event, **data), ensure_ascii=False)
        with (self.out / "results.jsonl").open("a", encoding="utf-8") as stream:
            print(entry, file=stream)
        print(entry, flush=True)

    def query(self, sql, params=()):
        # Read only this run's library and never create an empty SQLite file.
        if not self.db.exists():
            return []
        with closing(sqlite3.connect(self.db.as_uri() + "?mode=ro", uri=True)) as con:
            return con.execute(sql, params).fetchall()

    @contextmanager
    def launch(self, label, *args):
        startup = win32process.STARTUPINFO()
        startup.lpDesktop = desktop_name
        cmd = subprocess.list2cmdline([str(self.exe), *map(str, args)])
        # Bind the child before it starts so a killed test runner cannot leave
        # a hidden app running on its private desktop.
        job = win32job.CreateJobObject(None, desktop_name + "-" + label)
        info = win32job.QueryInformationJobObject(job, win32job.JobObjectExtendedLimitInformation)
        info["BasicLimitInformation"]["LimitFlags"] |= win32job.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        win32job.SetInformationJobObject(job, win32job.JobObjectExtendedLimitInformation, info)
        with (self.out / f"{label}.log").open("wb") as output:
            startup.dwFlags = W.STARTF_USESTDHANDLES
            handle = msvcrt.get_osfhandle(output.fileno())
            os.set_handle_inheritable(handle, True)
            startup.hStdInput = 0
            startup.hStdError = startup.hStdOutput = handle
            start = time.monotonic()
            proc, thread, pid, _ = win32process.CreateProcess(
                str(self.exe), cmd, None, None, True,
                W.CREATE_SUSPENDED | W.CREATE_UNICODE_ENVIRONMENT | subprocess.CREATE_NO_WINDOW,
                self.env, str(self.out), startup)
            try:
                win32job.AssignProcessToJobObject(job, proc)
            except Exception:
                win32process.TerminateProcess(proc, 1)
                thread.Close()
                proc.Close()
                job.Close()
                raise
            try:
                win32process.ResumeThread(thread)
                app = getattr(self, "window_class", Window)(self, pid)
                app.hwnd = until(app.main_window, f"Missing window with prefix {self.title_prefix!r}",
                                 getattr(self, "window_timeout", 20))
                app.ready()
                self.log(label, pid=pid, rect=app.rect, client=app.size, work=app.work,
                         dpi=user.GetDpiForWindow(app.hwnd),
                         open_ms=round((time.monotonic()-start)*1000))
                time.sleep(.55)
                if label == "open-folder":
                    modules = [Path(win32process.GetModuleFileNameEx(proc, module))
                               for module in win32process.EnumProcessModules(proc)]
                    expected = {"libgtk-3-0.dll", "libgdk-3-0.dll", "libsqlite3-0.dll"}
                    found = {path.name.lower() for path in modules if path.parent == self.exe.parent}
                    assert expected <= found, f"DLLs not loaded from package: {expected - found}"
                    self.log("package", local_dlls=sorted(expected))
                yield app
                if G.IsWindow(app.hwnd):
                    app.post(W.WM_CLOSE)
                assert win32event.WaitForSingleObject(proc, 8000) == 0, "Exit timed out"
                code = win32process.GetExitCodeProcess(proc)
                assert code == 0, f"{self.exe.name} exit code {code}"
                self.log("closed", pid=pid, exit_code=code)
            finally:
                # Closing the job also cleans up a child left on assertion failure.
                # Avoid racing TerminateProcess against an application crash.
                job.Close()
                if win32event.WaitForSingleObject(proc, 3000) == 0:
                    code = win32process.GetExitCodeProcess(proc)
                    if code:
                        self.log("abnormal-exit", pid=pid, code=hex(code & 0xffffffff))
                thread.Close()
                proc.Close()


class Window:
    def __init__(self, session, pid):
        self.session, self.pid = session, pid

    def visible(self):
        windows = {}

        @C.WINFUNCTYPE(C.c_int, C.c_void_p, C.c_void_p)
        def visit(hwnd, _):
            if G.IsWindowVisible(hwnd) and win32process.GetWindowThreadProcessId(hwnd)[1] == self.pid:
                windows[hwnd] = G.GetWindowText(hwnd)
            return True

        C.set_last_error(0)
        if not user.EnumDesktopWindows(desktop, visit, 0) and C.get_last_error():
            raise C.WinError(C.get_last_error())
        return windows

    def main_window(self):
        return next((h for h, title in self.visible().items()
                     if title.startswith(self.session.title_prefix)), None)

    def has_document(self, name):
        return self.title == self.session.title_prefix + name

    def ready(self):
        G.SendMessageTimeout(self.hwnd, W.WM_NULL, 0, 0, W.SMTO_ABORTIFHUNG, 5000)

    def post(self, msg, wparam=0, lparam=0):
        assert win32process.GetWindowThreadProcessId(self.hwnd)[1] == self.pid
        G.PostMessage(self.hwnd, msg, wparam, lparam)

    @property
    def title(self):
        return G.GetWindowText(self.hwnd)

    @property
    def rect(self):
        return G.GetWindowRect(self.hwnd)

    @property
    def size(self):
        return G.GetClientRect(self.hwnd)[2:]

    @property
    def scale(self):
        return user.GetDpiForWindow(self.hwnd) / 96

    @property
    def work(self):
        return win32api.GetMonitorInfo(win32api.MonitorFromWindow(self.hwnd))["Work"]

    @contextmanager
    def modifiers(self, ctrl=False, shift=False, alt=False):
        """Modifier state belongs only to this private desktop's joined queues."""
        own = C.windll.kernel32.GetCurrentThreadId()
        target, pid = win32process.GetWindowThreadProcessId(self.hwnd)
        assert self.pid == pid and self.hwnd in self.visible()
        if not user.AttachThreadInput(own, target, True):
            raise C.WinError(C.get_last_error())
        try:
            states = (C.c_ubyte * 256)()
            for key, enabled in [(W.VK_CONTROL, ctrl), (W.VK_SHIFT, shift), (W.VK_MENU, alt)]:
                if enabled:
                    states[key] = 128
            if not user.SetKeyboardState(states):
                raise C.WinError(C.get_last_error())
            yield
            time.sleep(.1)
        finally:
            user.SetKeyboardState((C.c_ubyte * 256)())
            # Ctrl+Q can destroy the target thread before key release.
            if not user.AttachThreadInput(own, target, False) and G.IsWindow(self.hwnd):
                raise C.WinError(C.get_last_error())
        time.sleep(.12)

    def key(self, vk, ctrl=False, shift=False, alt=False):
        if isinstance(vk, str):
            vk = ord(vk.upper())
        with self.modifiers(ctrl, shift, alt):
            scan = win32api.MapVirtualKey(vk, 0) << 16
            self.post(W.WM_KEYDOWN, vk, scan + 1)
            time.sleep(.055)
            if G.IsWindow(self.hwnd):
                self.post(W.WM_KEYUP, vk, scan + 1 - (1 << 30))

    def wheel(self, ticks, ctrl=False):
        cx, cy = [v // 2 for v in self.size]
        x, y = G.ClientToScreen(self.hwnd, (cx, cy))
        flags = W.MK_CONTROL if ctrl else 0
        with self.modifiers(ctrl):
            self.post(W.WM_MOUSEMOVE, flags, cx + (cy << 16))
            # GDK updates the widget under the pointer before dispatching scrolls.
            time.sleep(.17)
            self.post(W.WM_MOUSEWHEEL, (ticks*120 << 16) + flags,
                      (x & 0xffff) + ((y & 0xffff) << 16))
            time.sleep(.2)

    def drop(self, *paths):
        """Send the shell's Unicode DROPFILES payload to this window only."""
        assert G.GetWindowLong(self.hwnd, W.GWL_EXSTYLE) & W.WS_EX_ACCEPTFILES
        x, y = [v // 2 for v in self.size]
        names = "\0".join(str(path.resolve(strict=True)) for path in paths)
        payload = struct.pack("<IiiII", 20, x, y, 0, 1) + (names + "\0\0").encode("utf-16le")
        kernel = C.WinDLL("kernel32", use_last_error=True)
        kernel.GlobalAlloc.restype = kernel.GlobalLock.restype = C.c_void_p
        block = C.c_void_p(kernel.GlobalAlloc(0x42, len(payload)))  # GHND
        if not block.value:
            raise C.WinError(C.get_last_error())
        try:
            data = kernel.GlobalLock(block)
            if not data:
                raise C.WinError(C.get_last_error())
            C.memmove(data, payload, len(payload))
            kernel.GlobalUnlock(block)
            self.post(W.WM_DROPFILES, block.value)  # ownership passes to the receiver
        except Exception:
            kernel.GlobalFree(block)
            raise

    def type_ascii(self, value):
        with self.modifiers():
            for char in value:
                assert char.isascii() and char.isalnum()
                key = ord(char.upper())
                scan = win32api.MapVirtualKey(key, 0) << 16
                self.post(W.WM_KEYDOWN, key, scan + 1)
                self.post(W.WM_KEYUP, key, scan + 1 - (1 << 30))
                time.sleep(.04)
        time.sleep(.5)

    def click(self, x, y):
        assert 0 <= x < self.size[0] and 0 <= y < self.size[1]
        for msg, flags in [(W.WM_MOUSEMOVE, 0), (W.WM_LBUTTONDOWN, W.MK_LBUTTON),
                           (W.WM_LBUTTONUP, 0)]:
            self.post(msg, flags, x + (y << 16))
            time.sleep(.08)
        time.sleep(.4)

    def shot(self, label):
        time.sleep(.22)
        self.ready()
        l, t, r, b = self.rect
        width, height = r-l, b-t
        dc = G.GetWindowDC(self.hwnd)
        source = win32ui.CreateDCFromHandle(dc)
        memory = source.CreateCompatibleDC()
        bitmap = win32ui.CreateBitmap()
        bitmap.CreateCompatibleBitmap(source, width, height)
        previous = memory.SelectObject(bitmap)
        try:
            ok = user.PrintWindow(self.hwnd, memory.GetSafeHdc(), 2)
            if not ok:
                raise C.WinError(C.get_last_error())
            image = Image.frombytes("RGB", (width, height), bitmap.GetBitmapBits(True),
                                    "raw", "BGRX", 0, 1)
        finally:
            memory.SelectObject(previous)
            G.DeleteObject(bitmap.GetHandle())
            memory.DeleteDC()
            source.DeleteDC()
            G.ReleaseDC(self.hwnd, dc)
        image.save(self.session.out / (label + ".png"))
        x, y = G.ClientToScreen(self.hwnd, (0, 0))
        cw, ch = self.size
        client = image.crop((x-l, y-t, x-l+cw, y-t+ch))
        low, high = client.convert("L").getextrema()
        assert high-low > 32, f"Blank window captured: {label}"
        return client
