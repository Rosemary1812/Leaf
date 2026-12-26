"""Run under a private 1440x960 Xvfb. Exercise Bloodslide's actual GTK entry point."""
from contextlib import contextmanager
from io import BytesIO
import os
from pathlib import Path
from subprocess import Popen, run, PIPE, STDOUT
import sys
from tempfile import TemporaryDirectory
from time import sleep

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[1]
BIN = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "dist/Bloodslide").resolve()
RED = (224, 52, 77)
GREEN = (0, 163, 72)
CHART = """# 图表

![River](assets/river%20green.png)

![Lake](assets/lake.jpg)

```mermaid
flowchart LR
A[选择文件] --> B{类型}
B -->|支持| C(阅读)
B -->|其他| D[预览源码]
```
"""


def x(*args):
    return run(["xdotool", *map(str, args)], stdout=PIPE, check=True, timeout=6).stdout.decode().strip()


def snapshot(delay=1.15):
    sleep(delay)
    image = run(["import", "-window", win, "png:-"], stdout=PIPE, check=True, timeout=6)
    return Image.open(BytesIO(image.stdout)).convert("RGB")


def color_count(image, color, tolerance=0):
    return sum(count for count, rgb in image.getcolors(1 << 16)
               if all(abs(c - v) <= tolerance for c, v in zip(color, rgb)))


def changed(a, b, box):
    delta = ImageChops.difference(a.crop(box), b.crop(box)).convert("L")
    return sum(delta.histogram()[12:]) > 150


@contextmanager
def launch(selection):
    with Popen([BIN, selection], cwd=work, stdout=PIPE, stderr=STDOUT) as app:
        try:
            wid = x("search", "--sync", "--onlyvisible", "--all", "--pid", app.pid, "--name", "^Bloodslide · ").splitlines()[0]
            x("windowfocus", "--sync", wid)
            yield wid
            x("key", "ctrl+q")
            assert app.wait(timeout=5) == 0
        finally:
            if app.poll() is None:
                app.terminate()
            log = app.communicate(timeout=5)[0]
            assert not log, log.decode(errors="replace")


with TemporaryDirectory(prefix="leaf-media-") as work:
    base = Path(work)
    os.environ.update(HOME=work, XDG_STATE_HOME=work, XDG_CACHE_HOME=work, XDG_DATA_HOME=work, XDG_CONFIG_HOME=work,
                      GTK_THEME="Adwaita", GSETTINGS_BACKEND="memory", NO_AT_BRIDGE="1", LC_ALL="C.UTF-8")
    shelf = base / "shelf"
    assets = shelf / "assets"
    assets.mkdir(parents=True)
    doc = shelf / "A.md"
    png = assets / "river green.png"
    Image.new("RGB", (400, 56), RED).save(png)
    Image.new("RGB", (400, 56), GREEN).save(assets / "lake.jpg", quality=99)
    doc.write_text(CHART, encoding="utf-8")
    with launch(doc) as win:
        first = snapshot(.6)
        assert color_count(first, RED) == 400 * 56
        assert color_count(first, GREEN, 3) >= 400 * 55
        assert color_count(first.crop((315, 405, 1030, 600)), (245,)*3) > 14000
        x("key", "ctrl+b")
        wide = snapshot(.5)
        assert changed(first, wide, (0, 60, 250, 500))
        x("windowsize", win, 640, 760)
        narrow = snapshot(.55)
        assert color_count(narrow, RED) == 400 * 56
        assert color_count(narrow.crop((25, 400, 615, 610)), (245,)*3) > 10000
        print("PASS native PNG, JPEG and flowchart after sidebar toggle and narrow resize")
        doc.unlink()
        missing = snapshot()
        assert color_count(missing, RED) == 400 * 56
        assert changed(narrow, missing, (20, 61, 600, 190))
        doc.write_bytes(b"\xff")
        assert color_count(snapshot(), RED) == 400 * 56
        temp = shelf / "atomic.tmp"
        temp.write_text("# Restored\n\n![Lake](assets/lake.jpg)", encoding="utf-8")
        temp.replace(doc)
        restored = snapshot()
        assert not color_count(restored, RED) and color_count(restored, GREEN, 3) >= 400 * 55
        print("PASS single-file removal, invalid UTF-8, retained view and atomic recovery")

    outside = base / "private.png"
    outside.write_bytes(png.read_bytes())
    (shelf / "link.png").symlink_to(outside)
    (shelf / "nested").symlink_to(base, target_is_directory=True)
    os.link(outside, shelf / "hard.png")
    (shelf / ".hidden.png").write_bytes(png.read_bytes())
    (shelf / "huge.png").write_bytes(png.read_bytes() + bytes(8 * 1024 * 1024))
    oversized = Image.new("P", (4001, 4000), color=1)
    oversized.putpalette([0, 0, 0, *RED])
    oversized.save(shelf / "pixels.png")
    oversized.close()
    (shelf / "fake.png").write_bytes(b"<svg><script>throw 1</script></svg>")
    os.mkfifo(shelf / "pipe.png")
    blocked = ["pixels.png", "link.png", "nested/private.png", "hard.png", ".hidden.png", "../private.png", "huge.png",
               "fake.png", "pipe.png", "https://example.invalid/test.jpg", "file:///tmp/no.jpg"]
    doc.write_text("# Unsafe\n\n" + "\n\n".join(f"![No]({s})" for s in blocked), encoding="utf-8")
    with launch(shelf) as win:
        assert not color_count(snapshot(.65), RED)
        print("PASS traversal, links, hidden files, byte/pixel limits, special files and invalid references")
        doc.write_text(CHART, encoding="utf-8")
        assert color_count(snapshot(), RED) == 400 * 56
        Image.new("RGB", (400, 56), GREEN).save(png)
        refreshed = snapshot()
        assert not color_count(refreshed, RED)
        child = shelf / "sub" / "B.md"
        child.parent.mkdir()
        child.write_text("# Child", encoding="utf-8")
        added = snapshot()
        assert changed(refreshed, added, (15, 168, 245, 370))
        doc.unlink()
        before = snapshot()
        assert x("getwindowname", win) == "Bloodslide · B.md"
        child.write_text("# Changed\n\nNew contents", encoding="utf-8")
        after = snapshot()
        assert changed(before, after, (300, 105, 1030, 350))
        child.rename(child.with_name("C.md"))
        snapshot()
        assert x("getwindowname", win) == "Bloodslide · C.md"
        print("PASS directory refresh, raster update, nested creation, deletion and rename")
