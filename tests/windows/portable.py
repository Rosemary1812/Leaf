"""Test Bloodslide.exe, a fresh profile and argument forwarding."""
import argparse
import ctypes as C
import os
import shutil
import subprocess
from pathlib import Path

from gui import (EXE_NAME, PROFILE, G, W, Session, Window, desktop, desktop_name, until, user,
                 win32api, win32event, win32job, win32process)


def child(job, expected, title_prefix):
    found = []

    @C.WINFUNCTYPE(C.c_int, C.c_void_p, C.c_void_p)
    def visit(hwnd, _):
        if not G.IsWindowVisible(hwnd) or not G.GetWindowText(hwnd).startswith(title_prefix):
            return True
        pid = win32process.GetWindowThreadProcessId(hwnd)[1]
        proc = win32api.OpenProcess(W.PROCESS_QUERY_INFORMATION | W.PROCESS_VM_READ |
                                    W.SYNCHRONIZE, False, pid)
        if not win32job.IsProcessInJob(proc, job):
            proc.Close()
            return True
        found.append((pid, hwnd, proc))
        return True

    user.EnumDesktopWindows(desktop, visit, 0)
    if found:
        assert len(found) == 1
        assert expected.samefile(win32process.GetModuleFileNameEx(found[0][2], 0))
        return found[0]


def launch(s, args, name):
    startup = win32process.STARTUPINFO()
    startup.lpDesktop = desktop_name
    job = win32job.CreateJobObject(None, desktop_name)
    info = win32job.QueryInformationJobObject(job, win32job.JobObjectExtendedLimitInformation)
    info["BasicLimitInformation"]["LimitFlags"] |= win32job.JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    win32job.SetInformationJobObject(job, win32job.JobObjectExtendedLimitInformation, info)
    proc, thread, _, _ = win32process.CreateProcess(
        str(s.exe), subprocess.list2cmdline([str(s.exe), *map(str, args)]),
        None, None, False, W.CREATE_SUSPENDED | W.CREATE_UNICODE_ENVIRONMENT,
        s.env, str(s.out), startup)
    reader = None
    try:
        win32job.AssignProcessToJobObject(job, proc)
        win32process.ResumeThread(thread)
        assert win32event.WaitForSingleObject(proc, 6000) == 0
        assert win32process.GetExitCodeProcess(proc) == 0
        exe = s.exe.parent/"bin"/EXE_NAME
        pid, hwnd, reader = until(lambda: child(job, exe, s.title_prefix), "No reader from launcher", 35)
        window = Window(s, pid)
        window.hwnd = hwnd
        window.ready()
        assert window.has_document(name), (window.title, name)
        assert user.GetDpiForWindow(hwnd) == user.GetDpiForSystem()
        icon = G.SendMessage(hwnd, W.WM_GETICON, W.ICON_SMALL, 0)
        assert icon, "Missing application icon"
        window.shot(name)
        s.log("launched", title=window.title, client=window.size,
              path=str(exe), rect=window.rect, icon=bool(icon))
        window.post(W.WM_CLOSE)
        assert win32event.WaitForSingleObject(reader, 8000) == 0
        assert win32process.GetExitCodeProcess(reader) == 0
    finally:
        if reader:
            reader.Close()
        proc.Close()
        thread.Close()
        job.Close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("launcher", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    s = Session(args.launcher, args.out)
    for dep in ["bin/" + EXE_NAME, "bin/vcruntime140.dll", "etc/fonts/fonts.conf", "bin/libfontconfig-1.dll"]:
        assert (s.exe.parent/dep).is_file(), dep
    folder = shutil.copytree(s.exe.parent/"examples/技术手记", s.out/"笔记 示例")
    launch(s, [], "阅读指南.md")
    launch(s, [folder], "排版与字距.md")
    file = folder/"中文 有空格 🍃.md"
    file.write_text("# 入口验证\n\n来自相对路径。\n", encoding="utf-8")
    launch(s, [os.path.relpath(file, s.out)], file.name)
    assert s.query("SELECT count(*) FROM pages") == [(1,)]
    assert s.query("SELECT count(*) FROM pages WHERE body LIKE '%来自相对路径%'") == [(1,)]
    assert any((s.state/PROFILE/"fontconfig").glob("*cache*"))
    s.log("passed", output=str(s.out))


if __name__ == "__main__":
    main()
