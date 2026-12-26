"""Run only on a dedicated 1440x960 Xvfb with xclip, xdotool and Adwaita."""
from contextlib import contextmanager, closing
from pathlib import Path
from shutil import copytree
from subprocess import Popen, run, PIPE, STDOUT
from tempfile import TemporaryDirectory
from time import sleep, monotonic
import os
import sqlite3
import sys

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
BIN = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "dist/Bloodslide").resolve()
OUT = Path(os.environ.get("LEAF_READING_OUT", ROOT / "dist/reading"))
OUT.mkdir(parents=True, exist_ok=True)
BODY = (300, 85, 1040, 875)


def x(*args):
    return run(["xdotool", *map(str, args)], stdout=PIPE, check=True, timeout=8).stdout.decode().strip()


def key(combo):
    x("key", "--clearmodifiers", combo)
    sleep(.23)


def click(a, b):
    x("mousemove", "--window", window, a, b, "click", 1)
    sleep(.23)


def expect(name):
    assert x("getwindowname", window) == "Bloodslide · " + name


def shot(tag):
    x("mousemove", 1400, 930)
    sleep(.38)
    path = OUT / (tag + ".png")
    run(["import", "-window", window, path], check=True, timeout=8)
    with Image.open(path) as im:
        assert im.size == (1290, 906)
        return im.convert("RGB")


def delta(a, b, region=BODY):
    diff = ImageChops.difference(a.crop(region), b.crop(region)).convert("L")
    return sum(diff.histogram()[12:])


def rows(sql):
    assert db.is_file()
    with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)) as conn:
        return conn.execute(sql).fetchall()


def prefs():
    return dict(rows("SELECT key,value FROM prefs"))


@contextmanager
def launch(*args):
    with Popen([BIN, *args], cwd=base, stdout=PIPE, stderr=STDOUT) as app:
        try:
            wid = x("search", "--sync", "--onlyvisible", "--all", "--pid", app.pid, "--name", "^Bloodslide · ").splitlines()[0]
            x("windowfocus", "--sync", wid)
            sleep(.65)
            yield wid
            key("ctrl+q")
            assert app.wait(timeout=6) == 0
        finally:
            if app.poll() is None:
                app.terminate()
            log = app.communicate(timeout=6)[0]
            assert not log, log.decode(errors="replace")


with TemporaryDirectory(prefix="leaf-reading-") as work:
    base = Path(work)
    for folder in ("runtime", "cache", "data", "config", "state"):
        (base / folder).mkdir(mode=0o700)
    os.environ.pop("DBUS_SESSION_BUS_ADDRESS", None)
    os.environ.update(HOME=work, XDG_STATE_HOME=str(base / "state"), XDG_CONFIG_HOME=str(base / "config"),
                      XDG_DATA_HOME=str(base / "data"), XDG_RUNTIME_DIR=str(base / "runtime"),
                      XDG_CACHE_HOME=str(base / "cache"), GDK_BACKEND="x11", GTK_THEME="Adwaita",
                      GSETTINGS_BACKEND="memory", NO_AT_BRIDGE="1", LC_ALL="C.UTF-8",
                      GDK_SCALE="1", GDK_DPI_SCALE="1")
    db = base / "state/leaf/library.sqlite3"
    notes = copytree(ROOT / "examples/技术手记", base / "技术手记")
    single = notes / "本地搜索.md"
    with launch(notes) as window:
        expect("排版与字距.md")
        assert db.stat().st_mode & 0o777 == 0o600
        assert db.parent.stat().st_mode & 0o777 == 0o700
        assert rows("SELECT count(*) FROM pages") == [(3,)]
        key("ctrl+d")
        key("ctrl+Right")
        expect("本地搜索.md")
        key("ctrl+Right")
        expect("版本笔记.md")
        key("ctrl+End")
        key("ctrl+Left")
        expect("本地搜索.md")
        click(1016, 30)
        key("Escape")
        assert rows("SELECT count(*) FROM history WHERE star=1") == [(2,)]
        mono = shot("mono")
        click(184, 836)
        key("Escape")
        plum = shot("plum")
        click(1100, 30)
        key("Escape")
        night = shot("plum-dark")
        click(75, 836)
        key("Escape")
        gray = shot("mono-dark")
        for im, paper in ((mono, (255, 255, 255)), (plum, (253, 249, 251)),
                          (night, (37, 25, 31)), (gray, (28, 28, 28))):
            assert im.getpixel((307, 305)) == paper
        click(1100, 30)
        key("Escape")
        assert delta(mono, shot("restored-mono")) < 100
        click(990, 444)
        raw = run(["xclip", "-o", "-selection", "clipboard"], check=True, timeout=4, stdout=PIPE).stdout
        assert b"fn matches(text: str" in raw and b"body.contains(query)" in raw and b"<span" not in raw
        print("PASS same-document light/dark palettes, keyboard navigation, star and code copy")
        click(184, 836)
        key("Escape")
        key("ctrl+t")
        click(1153, 103)
        click(1153, 143)
        click(1038, 183)
        shot("settings")
        key("Escape")
        tuned = shot("tuned")
        assert delta(plum, tuned) > 8000
        assert prefs() == {"plum": 1, "dark": 0, "font-size": 18, "column-width": 650, "line-spacing": 3}
    with launch(notes) as window:
        key("ctrl+3")
        # Most recent star scrolls to the top of the list on reopening a collection.
        click(97, 276)
        expect("本地搜索.md")
        assert delta(tuned, shot("tuned-restart")) < 100
        key("ctrl+0")
        assert prefs() == {"plum": 1, "dark": 0, "font-size": 17, "column-width": 700, "line-spacing": 2}
        assert delta(plum, shot("reset")) < 100
        print("PASS persisted native typography, visible reflow and exact default restoration")
        click(1152, 263)
        key("Escape")
        key("ctrl+2")
        library = shot("library")
        assert delta(library, plum) > 5000
        state = rows("SELECT pct,star FROM history WHERE path='本地搜索.md'")
        assert len(state) == 1 and 4000 < state[0][0] < 8400 and state[0][1] == 1, state
        assert rows("SELECT count(*) FROM history WHERE seen>0") == [(3,)]
        key("ctrl+1")
        formula = shot("formula")
        key("ctrl+r")
        assert delta(formula, shot("manual-refresh")) < 100
    with launch() as window:
        expect("排版示例.md")
        key("ctrl+3")
        click(90, 223)
        expect("本地搜索.md")
        assert delta(formula, shot("restored-position")) < 100
        assert rows("SELECT root FROM selection") == [(str(notes),)]
        print("PASS recent items, reopening favorites from another library and restoring exact scroll position")
        other = notes / "版本笔记.md"
        fresh = notes / "new.tmp"
        fresh.write_text(other.read_text(encoding="utf-8") + "\n\n唯一 Match**Phrase**782 验证\n", encoding="utf-8")
        fresh.replace(other)
        deadline = monotonic() + 5
        while not rows("SELECT slot FROM pages WHERE instr(body,'matchphrase782')>0"):
            assert monotonic() < deadline, "Automatic reindexing failed"
            sleep(.12)
        key("ctrl+k")
        x("type", "--delay", 18, "MatchPhrase782")
        sleep(.45)
        key("Return")
        expect("版本笔记.md")
        shot("search")
        key("Escape")
        key("ctrl+2")
        shot("before-clear")
        # Four entries, including the built-in welcome document.
        count = rows("SELECT count(*) FROM history WHERE seen>0")[0][0]
        click(110, 235 + 51 * count)
        assert not rows("SELECT root FROM selection")
        assert not rows("SELECT slot FROM pages")
        assert rows("SELECT count(*) FROM history WHERE star=1 AND seen=0 AND pct=0") == [(2,)]
        other.write_text("# 重新保存后仍应保持清空状态", encoding="utf-8")
        sleep(1.25)
        key("ctrl+r")
        assert not rows("SELECT slot FROM pages")
    assert not rows("SELECT path FROM history WHERE seen>0")
    print("PASS automatic atomic replacement, indexed cross-file search and clear history retaining favorites")
    with launch(single) as window:
        expect(single.name)
        key("ctrl+End")
        single.rename(notes / "saved.md")
        single.mkdir()
        (single / "unselected.md").write_text("# Do not load\n", encoding="utf-8")
        sleep(1.25)
        key("ctrl+r")
        expect(single.name)
        assert rows("SELECT name FROM pages") == [("本地搜索.md",)]
    print("PASS a file replaced by a folder cannot expand the selected scope")
