"""Run in an isolated 1440×960 Xvfb, 96 dpi, GTK 3 Adwaita and Noto Sans CJK SC."""
import os
from contextlib import contextmanager
from pathlib import Path
from subprocess import Popen, run, PIPE, STDOUT
from tempfile import TemporaryDirectory
from time import monotonic, sleep
from shutil import which
import sys

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
BIN = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "dist/Bloodslide").resolve()
OUT = Path(os.environ.get("LEAF_GUI_OUT", ROOT / "dist/gui"))
OUT.mkdir(exist_ok=True, parents=True)


def x(*args):
    return run(["xdotool", *map(str, args)], check=True, timeout=6, stdout=PIPE).stdout.decode().strip()


def expect(name):
    deadline = monotonic() + 5
    while True:
        actual = x("getwindowname", window)
        if actual == "Bloodslide · " + name:
            sleep(.15)  # Allow GTK's queued layout and scroll restoration to finish.
            return
        if monotonic() >= deadline:
            raise AssertionError((name, actual))
        sleep(.06)


def click(a, b):
    x("mousemove", "--window", window, a, b, "click", 1)
    sleep(.22)


def shot(tag):
    x("mousemove", 1390, 925)
    sleep(.38)
    path = OUT / (tag + ".png")
    run(["import", "-window", window, str(path)], check=True, timeout=6)
    return Image.open(path).convert("RGB")


def changed(a, b, box, threshold=200):
    diff = ImageChops.difference(a.crop(box), b.crop(box)).convert("L")
    assert sum(diff.histogram()[15:]) > threshold, (box, threshold, "no visual change")


@contextmanager
def launch(*args):
    with Popen([BIN, *args], cwd=work, stdout=PIPE, stderr=STDOUT) as app:
        try:
            wid = x("search", "--sync", "--onlyvisible", "--all", "--pid", app.pid, "--name", "^Bloodslide · ").splitlines()[0]
            x("windowfocus", "--sync", wid)
            sleep(.6)
            yield wid
            x("key", "ctrl+q")
            assert app.wait(timeout=5) == 0
        finally:
            if app.poll() is None:
                app.terminate()
            log = app.communicate(timeout=5)[0]
            if log:
                print(log.decode(errors="replace"), file=sys.stderr)
            assert not log, "Bloodslide should not emit GTK or application warnings"


with TemporaryDirectory(prefix="leaf-gui-") as work:
    base = Path(work)
    for directory in ("runtime", "config", "cache", "data", "state"):
        (base / directory).mkdir(mode=0o700)
    os.environ.pop("DBUS_SESSION_BUS_ADDRESS", None)
    os.environ.update(HOME=work, GSETTINGS_BACKEND="memory", NO_AT_BRIDGE="1", GTK_THEME="Adwaita",
                      GDK_BACKEND="x11", GDK_SCALE="1", GDK_DPI_SCALE="1", LC_ALL="C.UTF-8",
                      XDG_RUNTIME_DIR=str(base / "runtime"), XDG_CACHE_HOME=str(base / "cache"),
                      XDG_CONFIG_HOME=str(base / "config"), XDG_DATA_HOME=str(base / "data"),
                      XDG_STATE_HOME=str(base / "state"))
    with launch() as window:
        expect("排版示例.md")
        neutral = shot("mono")
        assert neutral.size == (1290, 906), "This interaction test uses a fixed Xvfb geometry"
        assert all(lo == hi == 0 for lo, hi in [ImageChops.difference(neutral.getchannel("R"),
                   neutral.getchannel(k)).getextrema() for k in ("G", "B")])
        click(172, 834)
        plum = shot("plum")
        assert neutral.size == plum.size
        for x0 in [273, 697, 1034]:
            assert neutral.getpixel((x0, 84)) == (255, 255, 255)
            assert plum.getpixel((x0, 84)) == (253, 249, 251)
        changed(neutral, plum, (10, 60, 241, 890), 1000)
        changed(neutral, plum, (320, 100, 1002, 870), 1000)
        click(1145, 263)
        table = shot("table")
        changed(plum, table, (320, 100, 1002, 800), 15000)
        x("key", "ctrl+k")
        x("type", "--delay", 45, "Blood")
        q = shot("query")
        changed(table, q, (15, 118, 241, 485), 2000)
        x("key", "Return")
        q2 = shot("next-hit")
        changed(q, q2, (320, 575, 1002, 813), 800)
        click(190, 135)
        previous = shot("previous-hit")
        changed(q2, previous, (320, 575, 1002, 813), 800)
        x("key", "Escape")
        sleep(.32)
        click(1101, 30)
        dark = shot("dark")
        assert dark.getpixel((275, 84)) == (37, 25, 31)
        click(78, 834)
        assert shot("mono-night").getpixel((275, 84)) == (28, 28, 28)
        click(1101, 30)
        click(1159, 160)
        click(369, 365)
        expect("溪谷漫步.md")
        click(92, 287)
        expect("阅读指南.md")
        if which("xclip"):
            # Only run this test on a dedicated Xvfb. Do not read any existing clipboard.
            with Popen(["xclip", "-quiet", "-selection", "clipboard"], stdin=PIPE,
                       stdout=PIPE, stderr=PIPE) as clip:
                try:
                    clip.stdin.write("凤尾蕨".encode())
                    clip.stdin.close()
                    x("key", "ctrl+k")
                    sleep(.2)
                    x("key", "ctrl+v")
                    sleep(.48)
                    x("key", "Return")
                    expect("排版示例.md")
                    x("key", "Escape")
                    sleep(.35)
                    click(92, 287)
                    expect("阅读指南.md")
                    print("PASS pasted Chinese search across documents")
                finally:
                    clip.terminate()
        else:
            print("SKIP clipboard test (missing xclip)")
        regular = shot("guide")
        x("key", "ctrl+equal")
        changed(regular, shot("larger"), (320, 100, 1002, 800), 5000)
        x("key", "ctrl+minus")
        x("windowsize", window, 710, 770)
        narrow = shot("narrow")
        assert narrow.width < 760 and narrow.getpixel((18, 90)) == (255, 255, 255)
        x("key", "ctrl+k")
        focused = shot("focus")
        changed(narrow, focused, (12, 80, 236, 700), 2000)
        assert min(focused.getpixel((x0, 96))[0] for x0 in range(16, 25)) < 80
        print("PASS themes, night mode, TOC, search, hit navigation, local link, sidebar, font controls, responsive layout and keyboard focus")

    fixture = Path(work) / "中文手记.md"
    text = "# 中文手记\n\n## 重复\n\n" + "安全的本地段落。\n\n" * 14
    text += "## 很长很长的中文段落标题用于检查目录栏中省略号和排版在不同宽度下的表现\n\n"
    text += "~~~blood\nlet x = 1 & 2\n~~~\n\n<script>alert(1)</script>\n\n"
    text += "[外部](javascript:alert(1)) ![图片](https://invalid.example/a.png)\n\n"
    text += "## 重复\n\n" + "终点\n\n" * 18
    fixture.write_text(text, encoding="utf-8")
    with launch(fixture) as window:
        expect("中文手记.md")
        first = shot("long")
        assert first.size == neutral.size
        click(1145, 226)
        second = shot("middle")
        changed(first, second, (320, 100, 1002, 800), 4000)
        click(1145, 262)
        third = shot("duplicate")
        changed(second, third, (320, 100, 1002, 800), 4000)
        print("PASS explicit Markdown path, long Chinese TOC, duplicate heading jumps, escaped HTML fixture")
