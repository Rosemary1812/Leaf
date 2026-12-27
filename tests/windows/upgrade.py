"""Check an in-place Leaf to Bloodslide upgrade on a private Windows desktop.

    python tests/windows/upgrade.py old/bin/Leaf.exe new/bin/Bloodslide.exe --out new-directory

Both builds use the same new, isolated profile. Only the running apps modify
the SQLite library. The test driver inspects it through read-only connections.
Requires pywin32 and Pillow.
"""
import argparse
import hashlib
from pathlib import Path

from benchmark import Trial
from gui import W, until


VK_OEM_PLUS, VK_OEM_MINUS = 0xBB, 0xBD
SAMPLE = "leaf:samples"
FIRST = "00 阅读.md"
SECOND = "01 资料.md"


def history(s):
    return s.query("SELECT root,path,pct,star,seen FROM history ORDER BY root,path")


def font_size(s):
    return dict(s.query("SELECT key,value FROM prefs")).get("font-size")


def cached_fonts(s):
    return sorted(p.name for p in (s.db.parent / "fontconfig").glob("*.cache-*"))


def star(s, root, path):
    return s.query("SELECT star FROM history WHERE root=? AND path=?", (root, path))


def open_next(app, title):
    app.key(W.VK_RIGHT, ctrl=True)
    until(lambda: app.title == title, f"Expected second document {title!r}", timeout=10)


def create_library(s):
    folder = s.out / "升级 文集"
    folder.mkdir()
    paragraphs = [f"第 {i:02d} 段。旧版书库中的中文与 English 内容，用于验证阅读进度。"
                  for i in range(48)]
    for name in (FIRST, SECOND):
        text = [f"# {name}", *paragraphs, f"末段 {name}"]
        (folder / name).write_text("\n\n".join(text), encoding="utf-8")

    assert not s.db.exists(), "Expected an empty test profile"
    with s.launch("old-sample") as app:
        assert app.title.startswith("Leaf · "), app.title
        app.key("D", ctrl=True)
        until(lambda: s.query("SELECT path FROM history WHERE root=? AND star=1", (SAMPLE,)),
              "Leaf did not save a built-in favorite")
        app.shot("old-sample-starred")

    with s.launch("old-folder", folder) as app:
        assert app.title == f"Leaf · {FIRST}", app.title
        for size in (18, 19):
            app.key(VK_OEM_PLUS, ctrl=True)
            until(lambda: font_size(s) == size, "Leaf did not change the font size")
            app.shot(f"old-font-{size}")
        app.key(W.VK_NEXT)
        app.key("D", ctrl=True)
        until(lambda: s.query("SELECT star FROM history WHERE path=?", (FIRST,)) == [(1,)],
              "Leaf did not star the external document")
        app.shot("old-first-partway")
        open_next(app, f"Leaf · {SECOND}")
        app.shot("old-second-start")
        app.key(W.VK_END, ctrl=True)
        app.shot("old-second-end")

    rows = history(s)
    docs = {path: (root, pct, favorite, seen) for root, path, pct, favorite, seen in rows
            if root != SAMPLE}
    assert set(docs) == {FIRST, SECOND}, rows
    root, pct, favorite, seen = docs[FIRST]
    assert Path(root).resolve() == folder.resolve(), root
    assert 0 < pct < 10000 and favorite == 1, rows
    assert docs[SECOND][:3] == (root, 10000, 0), rows
    assert docs[SECOND][3] > seen > 0, rows
    assert font_size(s) == 19
    s.log("legacy-library", db=str(s.db), history=rows, font_size=font_size(s),
          font_cache=cached_fonts(s))
    return folder, rows


def check_star(app, s, root, name):
    assert star(s, root, name) == [(1,)]
    for expected in (0, 1):
        app.key("D", ctrl=True)
        until(lambda: star(s, root, name) == [(expected,)],
              f"New app failed to toggle the original favorite {name}")


def check_upgrade(s, folder, original):
    old = {(root, path): (pct, favorite, seen) for root, path, pct, favorite, seen in original}
    sample = next(path for root, path in old if root == SAMPLE)
    root = next(root for root, path in old if path == FIRST)
    previous = s.query("SELECT token FROM selection")
    assert previous
    with s.launch("new-welcome") as app:
        assert app.title == "Bloodslide · 阅读指南.md", app.title
        app.shot("new-recent")
        assert history(s) == original, "Welcome view replaced the old reading history"
        # The welcome guide is the second built-in document.
        app.key(W.VK_LEFT, ctrl=True)
        until(lambda: app.title == f"Bloodslide · {Path(sample).name}",
              "The original built-in document is unavailable")
        app.shot("new-sample")
        check_star(app, s, SAMPLE, sample)

    with s.launch("new-folder", folder) as app:
        assert app.title == f"Bloodslide · {FIRST}", app.title
        app.shot("new-first-partway")
        assert s.query("SELECT token FROM selection") != previous
        assert s.query("SELECT count(*) FROM pages") == [(2,)]
        check_star(app, s, root, FIRST)
        # An increment must start at the legacy value, not at the default.
        for key, size in [(VK_OEM_PLUS, 20), (VK_OEM_MINUS, 19)]:
            app.key(key, ctrl=True)
            until(lambda: font_size(s) == size, "Bloodslide ignored Leaf's saved font size")
            app.shot(f"new-font-{size}")
        open_next(app, f"Bloodslide · {SECOND}")
        app.shot("new-second-end")
    rows = history(s)
    fresh = {(r, path): (pct, favorite, seen) for r, path, pct, favorite, seen in rows}
    assert fresh.keys() == old.keys(), (old, fresh)
    for key, (pct, favorite, seen) in old.items():
        new_pct, new_favorite, new_seen = fresh[key]
        assert new_favorite == favorite and new_seen > seen, (key, old[key], fresh[key])
        # Each build rounds the offset to an integer number of screen pixels.
        assert abs(new_pct-pct) <= 5, (key, pct, new_pct)
    assert s.query("PRAGMA integrity_check") == [("ok",)]
    assert s.db == s.state / "Leaf" / "library.sqlite3"
    assert list(s.state.rglob("library.sqlite3")) == [s.db]
    assert cached_fonts(s), "Fontconfig did not use the original Leaf profile"
    s.log("upgraded-library", history=rows, font_size=font_size(s), font_cache=cached_fonts(s))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("legacy", type=Path)
    parser.add_argument("current", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    # Trial includes a longer readiness timeout for a cold historical build.
    s = Trial(args.legacy, args.out, allow_legacy=True)
    folder, original = create_library(s)
    s.exe = args.current
    s.log("upgrade", exe=str(s.exe), sha256=hashlib.sha256(s.exe.read_bytes()).hexdigest())
    check_upgrade(s, folder, original)
    s.log("passed", output=str(s.out))


if __name__ == "__main__":
    main()
