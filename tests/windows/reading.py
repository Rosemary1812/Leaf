"""Bloodslide regression tests for moving, reloading, and returning to a link."""
import argparse
import time
from pathlib import Path

from PIL import ImageChops, ImageStat

from gui import Session, W, until
from longread import body


def difference(a, b):
    return ImageStat.Stat(ImageChops.difference(a, b)).mean[0]


def follow_top_link(app):
    # At the bottom of our fixture the only underline spans seven CJK characters.
    frame = app.shot("last-line").convert("L")
    for y in reversed(range(int(frame.height*.55), frame.height)):
        run = 0
        for x in range(int(frame.width*.23), int(frame.width*.78)):
            run = run + 1 if frame.getpixel((x, y)) < 150 else 0
            if run > 75*app.scale:
                app.click(x-run//2, y-round(7*app.scale))
                return
    raise AssertionError("Internal link was not drawn")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    s = Session(args.exe, args.out)
    folder = s.out/"测试 文集"
    folder.mkdir()
    first, second = folder/"00.md", folder/"01.md"
    first.write_text("# Index\n\nThis is the other file.", encoding="utf8")
    text = "\n\n".join(["# Start", "needle 这是第一处。"] +
                       [f"## Section {i}\n\n行号 {i}，阅读测试。" for i in range(16)] +
                       ["这里是另外一处 needle。", "[回到第一节开头位置](#start)"])
    second.write_text(text, encoding="utf8")
    with s.launch("initial", folder) as app:
        app.key(W.VK_RIGHT, ctrl=True)
        until(lambda: app.has_document(second.name), "Could not open the second document")
        start = body(app.shot("top"))
        app.key(W.VK_END, ctrl=True)
        end = body(app.shot("bottom"))
        assert difference(start, end) > 2
        follow_top_link(app)
        assert difference(body(app.shot("follow-top")), start) < 1, "Block zero was not reached"
        app.key(W.VK_LEFT, alt=True)
        assert difference(body(app.shot("back")), end) < 1
        app.key("F", ctrl=True)
        app.type_ascii("needle")
        one = body(app.shot("first-result"))
        app.key(W.VK_F3)
        two = body(app.shot("second-result"))
        assert difference(one, two) > 2
        app.key(W.VK_ESCAPE)
        app.key("F", ctrl=True)
        assert difference(body(app.shot("resumed-find")), two) < 1, "Find lost its position"
        app.key(W.VK_ESCAPE)
        s.log("first-heading-and-find", passed=True)

        token = s.query("SELECT token FROM selection")
        assert token
        for label, payload in [("truncated", b""), ("binary", b"a\0b"),
                               ("invalid-utf8", b"\xff\xfe")]:
            second.write_bytes(payload)
            time.sleep(.85)
            app.shot(label)
            assert app.has_document(second.name), app.title
            assert s.query("SELECT token FROM selection") == token
            assert s.query("SELECT count(*) FROM pages") == [(2,)]
        replacement = folder/"editor.tmp"
        replacement.write_text(text+"\n\nRecovered successfully.", encoding="utf8")
        replacement.replace(second)
        until(lambda: s.query("SELECT count(*) FROM pages WHERE body LIKE '%recovered successfully%'") == [(1,)],
              "Recovery after replacing the active document failed", timeout=10)
        assert app.has_document(second.name), app.title
        app.shot("recovered")
        app.key("D", ctrl=True)
        until(lambda: s.query("SELECT path FROM history WHERE star=1") == [(second.name,)],
              "Could not mark the second document")
        second.rename(folder/"moved.backup")
        until(lambda: app.has_document(first.name), "Real removal was missed", timeout=10)
        assert s.query("SELECT count(*) FROM pages") == [(1,)]
        app.shot("moved")
        s.log("external-edit", truncated=True, binary=True, invalid_utf8=True, replaced=True, moved=True)
    previous = s.query("SELECT * FROM history ORDER BY path")
    with s.launch("no-argument") as app:
        assert app.has_document("阅读指南.md"), app.title
        app.shot("recent")
    assert s.query("SELECT * FROM history ORDER BY path") == previous
    s.log("passed", output=str(s.out))


if __name__ == "__main__":
    main()
