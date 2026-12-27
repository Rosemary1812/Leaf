"""Windows acceptance test against an unmodified, packaged Bloodslide.exe.

    python -m pip install pywin32 Pillow
    python tests/windows/smoke.py dist/Bloodslide/bin/Bloodslide.exe --out path/to/new-directory

Runs on an isolated Win32 desktop with the current display settings, a private
database and a writable copy of the example collection. The --out directory
must be new. Without it the run creates a unique directory beneath %TEMP%.
No changes to system DPI, no global input and no use of the system clipboard.
"""
import argparse
import re
import shutil
import time
from pathlib import Path

import _winapi
from PIL import ImageChops, ImageStat

from gui import G, W, Session, Window, until, user


def body(image):
    width, height = image.size
    return image.crop((round(width*.27), round(height*.15),
                       round(width*.73), round(height*.90))).convert("L")


def change(a, b):
    delta = ImageChops.difference(body(a), body(b))
    return sum(delta.histogram()[24:]) / (delta.width*delta.height)


def expect_layout(app, label, expected):
    # Win32 reports restored geometry before GTK has finished laying out the page.
    # Preserve the last frame if the client never catches up to its native bounds.
    def matches():
        image = app.shot(label)
        return image.size == expected.size and change(expected, image) < .025
    until(matches, f"Text shifted after {label}", timeout=4)


def zoom(app):
    def size(n):
        until(lambda: app.session.query("SELECT value FROM prefs WHERE key='font-size'") == [(n,)],
              f"Expected font size {n}")

    app.key(0xBB, ctrl=True)  # VK_OEM_PLUS
    size(18)
    app.shot("larger")
    app.key("0", ctrl=True)
    size(17)
    app.wheel(1, ctrl=True)
    size(18)
    app.wheel(-1, ctrl=True)
    size(17)
    app.session.log("zoom", default=17, keyboard=18, wheel=18, restored=17)


def regions(data, max_gap):
    groups = []
    for i, present in enumerate(data):
        if present:
            if not groups or i-groups[-1][1] > max_gap:
                groups.append([i, i])
            else:
                groups[-1][1] = i
    return [(a+b)//2 for a, b in groups if b-a > 2]


def toolbar_target(light, scale, index_from_right):
    # Group actual glyphs in the client toolbar, excluding the native title
    # bar, whose height depends on the Windows theme and scaling.
    left = int(light.width*.72)
    strip = light.crop((left, round(5*scale), light.width, round(44*scale)))
    strip = strip.convert("L").point(lambda p: 255 if p < 185 else 0)
    columns, _ = strip.getprojection()
    icons = regions(columns, round(5*scale))
    assert len(icons) >= index_from_right, ("toolbar", icons)
    return left+icons[-index_from_right], round(25*scale)


def toc_target(light, scale):
    # The example's six heading rows end with 更新与校验. Locate the third
    # row from the bottom (衡量检索质量), without hardcoded screen pixels.
    left = light.width-round(165*scale)
    top = round(75*scale)
    region = light.crop((left, top, light.width-round(20*scale), round(410*scale)))
    _, rows = region.convert("L").point(lambda p: 255 if p < 145 else 0).getprojection()
    positions = regions(rows, round(4*scale))
    assert len(positions) >= 6, ("TOC", positions)
    return left+round(24*scale), top+positions[-3]


def column_width(light):
    # Horizontal solid backing behind the sample's code. Unlike the window
    # bounds alone, this catches CSS remaining at 100% while the frame grows.
    pixels = light.convert("L").tobytes()
    width, height = light.size
    lengths = []
    for y in range(height//5, height*4//5):
        for span in re.finditer(rb"[\xD0-\xFC]{100,}", pixels[y*width:(y+1)*width]):
            if span.start() < width//2 < span.end() and span.end()-span.start() < width*.85:
                lengths.append(span.end()-span.start())
    assert lengths, "Missing code block backing on screen"
    return max(lengths)


def compact(app, page):
    # In a compact window either panel should replace the document temporarily.
    title = app.title
    app.key("K", ctrl=True)
    app.type_ascii("sqlite")
    files = app.shot("compact-search")
    assert change(page, files) > .015, "Missing compact search"
    app.key(W.VK_ESCAPE)
    expect_layout(app, "compact-search-escape", page)
    app.click(*toolbar_target(page, app.scale, 1))
    outline = app.shot("compact-outline")
    assert change(page, outline) > .015, "Missing compact outline"
    app.key(W.VK_ESCAPE)
    expect_layout(app, "compact-outline-escape", page)
    app.key("K", ctrl=True)
    app.type_ascii("sqlite")
    app.key(W.VK_RETURN)
    until(lambda: app.has_document("本地搜索.md"), "Cannot open a document in compact mode")
    opened = app.shot("compact-opened")
    margin = (0, opened.height//4, round(10*app.scale), opened.height*3//4)

    def background(image):
        return ImageStat.Stat(image.crop(margin)).median

    assert background(opened) == background(page) != background(files), \
        "Selecting a result did not close the compact sidebar"
    app.key(W.VK_ESCAPE)
    app.key(W.VK_LEFT, alt=True)
    until(lambda: app.title == title, "Cannot return to the original document in compact mode")
    expect_layout(app, "compact-back", page)
    assert app.size == page.size, "Opening navigation enlarged the compact window"
    app.session.log("compact", client=app.size, restored=app.title)


def sizes(app):
    l, t, r, b = original = app.rect
    wl, wt, wr, wb = app.work
    scale = app.scale
    assert user.GetDpiForWindow(app.hwnd) == user.GetDpiForSystem()
    assert wl <= l < r <= wr and wt <= t < b <= wb, (original, app.work)
    assert abs((r+l-wl-wr)/2) < 36*scale, "First launch not horizontally centered"
    assert abs((b+t-wt-wb)/2) < 36*scale, "First launch not vertically centered"
    assert app.size[0] >= min(1040*scale, (wr-wl)*.75), "Initial window too narrow"
    before = app.shot("first")
    assert body(before).getextrema()[0] < 128
    flags = W.SWP_NOZORDER | W.SWP_NOACTIVATE
    sizes = []
    # Shrink in steps, as the toolbar hides controls during a drag.
    for name, logical_width in (("narrow", 650), ("small", 540), ("compact", 430), ("medium", 910)):
        width = min(round(logical_width*scale), wr-wl)
        height = min(round(550*scale), wb-wt)
        G.SetWindowPos(app.hwnd, None, wl+(wr-wl-width)//2, wt+(wb-wt-height)//2,
                       width, height, flags)
        time.sleep(.5)
        shot = app.shot(name)
        assert body(shot).getextrema()[0] < 128
        assert abs(app.rect[2]-app.rect[0]-width) <= 8, f"{name} layout has excessive minimum width"
        sizes.append(app.size)
        if name == "compact":
            compact(app, shot)
    G.SetWindowPos(app.hwnd, None, l, t, r-l, b-t, flags)
    time.sleep(.5)
    G.ShowWindow(app.hwnd, W.SW_MAXIMIZE)
    until(lambda: G.GetWindowPlacement(app.hwnd)[1] == W.SW_MAXIMIZE, "Maximize failed")
    app.shot("maximized")
    maximized = app.size
    assert maximized[0] >= (wr-wl)*.97 and maximized[1] >= (wb-wt)*.85
    G.ShowWindow(app.hwnd, W.SW_RESTORE)
    until(lambda: app.rect == original, "Could not restore the exact initial bounds")
    expect_layout(app, "restored-window", before)
    app.session.log("window-layout", resized=sizes, maximized=maximized, restored=app.rect)
    app.key(W.VK_F11)
    until(lambda: app.size[0] >= wr-wl and app.size[1] >= wb-wt, "F11 failed")
    full = app.shot("fullscreen")
    app.key(W.VK_ESCAPE)
    until(lambda: app.rect == original, "Escape did not restore initial bounds")
    expect_layout(app, "exit-fullscreen", before)
    app.session.log("fullscreen", size=full.size, restored=app.rect)


def dialogs(app):
    original = app.title
    captions = []
    for shift in (False, True):
        app.key("O", ctrl=True, shift=shift)
        dialog, title = until(
            lambda: next(((h, name) for h, name in app.visible().items()
                          if h != app.hwnd and name), None), "Missing file picker", 10)
        captions.append(title)
        app.session.log("dialog", shift=shift, caption=title, kind=G.GetClassName(dialog))
        assert G.GetClassName(dialog) == "#32770", "Expected Windows native file picker"
        until(lambda: not G.IsWindowEnabled(app.hwnd), "File chooser not modal")
        time.sleep(.35)
        G.PostMessage(dialog, W.WM_KEYDOWN, W.VK_ESCAPE, 1)
        G.PostMessage(dialog, W.WM_KEYUP, W.VK_ESCAPE, 1-(1<<30))
        until(lambda: dialog not in app.visible() and G.IsWindowEnabled(app.hwnd),
              "Escape failed to dismiss dialog", 5)
        time.sleep(.25)
        assert app.title == original
    assert captions[0] != captions[1], "Ctrl+O and Ctrl+Shift+O opened the same picker"


def search(app):
    app.key("K", ctrl=True)
    app.type_ascii("sqlite")
    app.shot("matching-document")
    app.key(W.VK_RETURN)
    until(lambda: app.has_document("本地搜索.md"), "Cross-document search did not open target")
    # Keep the collection filter active while finding a different term in the
    # article. F3 should advance to the second hit and Shift+F3 return to the first.
    app.key("F", ctrl=True)
    app.type_ascii("leafmark")
    first = app.shot("first-match")
    app.key(W.VK_F3)
    second = app.shot("next-match")
    assert change(first, second) > .015, "F3 did not advance to the second match"
    app.key(W.VK_F3, shift=True)
    previous = app.shot("previous-match")
    assert change(first, previous) < .01, "Shift+F3 did not return to the first match"
    app.key(W.VK_ESCAPE)
    preserved = app.shot("preserved-filter")
    box = tuple(round(n*app.scale) for n in (24, 66, 215, 99))
    assert not ImageChops.difference(first.crop(box), preserved.crop(box)).getbbox(), \
        "Leaving local find discarded the collection filter"
    app.key(W.VK_ESCAPE)
    app.session.log("search", collection="sqlite", document="leafmark", f3=True, shift_f3=True)


def check(app):
    session = app.session
    assert app.has_document("排版与字距.md"), app.title
    assert session.query("SELECT count(*) FROM pages") == [(3,)]
    sizes(app)
    dialogs(app)
    search(app)
    app.key(W.VK_LEFT, alt=True)
    until(lambda: app.has_document("排版与字距.md"), "Alt+Left did not navigate back")
    app.key(W.VK_RIGHT, alt=True)
    until(lambda: app.has_document("本地搜索.md"), "Alt+Right did not navigate forward")
    session.log("navigation", title=app.title)
    app.key(W.VK_HOME, ctrl=True)
    top = app.shot("article")
    app.key("F", ctrl=True)
    app.type_ascii("leaflastline")
    result = app.shot("find-in-document")
    assert change(top, result) > .015, "Find did not move to the last paragraph"
    shelf = (0, round(50*app.scale), round(220*app.scale), round(300*app.scale))
    assert not ImageChops.difference(top.crop(shelf), result.crop(shelf)).getbbox(), \
        "Ctrl+F changed the collection sidebar"
    session.log("find", scope="document", sidebar_unchanged=True)
    app.key(W.VK_ESCAPE)
    app.key(W.VK_HOME, ctrl=True)
    app.key("D", ctrl=True)
    assert session.query("SELECT star FROM history WHERE path='本地搜索.md'") == [(1,)]
    zoom(app)
    app.key(W.VK_HOME, ctrl=True)
    light = app.shot("top")
    column = column_width(light)
    assert column >= min(570*app.scale, light.width*.43), f"Reading column too narrow: {column}"
    session.log("text-layout", column_px=column, scale=app.scale)
    app.click(*toc_target(light, app.scale))
    heading = app.shot("heading")
    assert change(light, heading) > .015, "TOC click did not scroll the article"
    app.key(W.VK_LEFT, alt=True)
    back = app.shot("heading-back")
    assert change(light, back) < .01, "Alt+Left did not restore the source paragraph"
    app.key(W.VK_RIGHT, alt=True)
    forward = app.shot("heading-forward")
    assert change(heading, forward) < .01, "Alt+Right did not return to the selected heading"
    session.log("outline-navigation", back=change(light, back), forward=change(heading, forward))
    app.click(*toolbar_target(heading, app.scale, 3))  # moon, fullscreen, outline
    dark = app.shot("dark")
    assert session.query("SELECT value FROM prefs WHERE key='dark'") == [(1,)]
    assert ImageStat.Stat(body(dark)).median[0] < 100
    return dark


def refresh(app, article, saved):
    app.key(W.VK_RIGHT, ctrl=True)
    until(lambda: app.has_document("本地搜索.md"), "Next article shortcut failed")
    time.sleep(.55)
    restored = app.shot("restored-bookmark")
    difference = change(saved, restored)
    app.session.log("reading-restored", changed_fraction=difference)
    assert difference < .08, "Saved reading position or theme did not restore"
    temp = article.with_suffix(".tmp")
    temp.write_text("# 自动刷新成功\n\nleafreloadcheck\n", encoding="utf-8")
    temp.replace(article)
    until(lambda: app.session.query("SELECT count(*) FROM pages WHERE body LIKE '%leafreloadcheck%'")
          == [(1,)], "Atomic save did not refresh the index")
    time.sleep(.4)
    updated = app.shot("updated")
    assert change(updated, restored) > .015, "File changed but article did not repaint"


def drops(app, file):
    folder = file.parent
    other = folder / "本地搜索.md"

    def opened(path, count):
        return app.has_document(path.name) and app.session.query("SELECT count(*) FROM pages") == [(count,)]

    app.drop(other)
    until(lambda: opened(other, 1), "Dropping one document failed")
    app.shot("drop-file")
    app.drop(folder)
    until(lambda: opened(file, 3), "Dropping a folder failed")
    before = app.shot("drop-folder")
    app.drop(other, file)
    invalid = app.shot("drop-multiple")
    assert opened(file, 3), "Multiple paths unexpectedly replaced the existing collection"
    assert change(before, invalid) > .01, "Missing feedback for multiple paths"
    app.session.log("drop-files", file=True, folder=True, rejected_multiple=True)


def remember_size(session, file):
    with session.launch("single", file) as app:
        assert app.has_document(file.name), app.title
        until(lambda: session.query("SELECT count(*) FROM pages") == [(1,)],
              "Single-file open indexed other files")
        app.shot("single")
        drops(app, file)
        left, top, right, bottom = app.rect
        border = right-left-app.size[0]
        for logical_width in (650, 535, 450, 380):
            width = round(logical_width*app.scale) + border
            G.SetWindowPos(app.hwnd, None, left, top, width, round((bottom-top)*.8),
                           W.SWP_NOZORDER | W.SWP_NOACTIVATE)
            time.sleep(.35)
        app.shot("close-compact")
        saved = app.size
        assert abs(saved[0]-380*app.scale) <= 1, "Could not reduce the window to 380 DIP"
    with session.launch("remember-size", file) as app:
        assert max(abs(a-b) for a, b in zip(app.size, saved)) <= 1, (app.size, saved)
        G.ShowWindow(app.hwnd, W.SW_MAXIMIZE)
        until(lambda: G.GetWindowPlacement(app.hwnd)[1] == W.SW_MAXIMIZE, "Maximize failed")
        app.shot("close-maximized")
    with session.launch("remember-maximized", file) as app:
        until(lambda: G.GetWindowPlacement(app.hwnd)[1] == W.SW_MAXIMIZE, "Maximized state lost")
        G.ShowWindow(app.hwnd, W.SW_RESTORE)
        until(lambda: max(abs(a-b) for a, b in zip(app.size, saved)) <= 1, "Normal size lost")
        app.shot("remembered-size")
        session.log("window-restored", saved=saved, restored=app.size)


def check_clear(parent, examples):
    # A separate profile keeps the main run's evidence and benchmarks intact.
    session = Session(parent.exe, parent.out / "privacy")
    folder = shutil.copytree(examples / "技术手记", session.out / "中文 测试")
    sources = {p: p.read_bytes() for p in folder.rglob("*") if p.is_file()}
    tables = ("history", "selection", "pages", "prefs")

    def snapshot():
        return {name: session.query(f"SELECT * FROM {name} ORDER BY 1") for name in tables}

    with session.launch("default") as app:
        assert app.has_document("阅读指南.md"), app.title
        first = app.shot("default")
        app.key(W.VK_NEXT)
        assert change(first, app.shot("page-down")) > .015
        app.key(W.VK_PRIOR)
        expect_layout(app, "page-up", first)
        app.drop(folder)
        until(lambda: app.has_document("排版与字距.md"), "Dropping into the sample library failed")
        # The caption is published before GTK has finished replacing the sample.
        until(lambda: session.query("SELECT count(*) FROM pages") == [(3,)],
              "Dropped collection was not indexed")
        app.shot("opened-collection")
        app.key(W.VK_RIGHT, ctrl=True)
        until(lambda: app.has_document("本地搜索.md"), "Could not move to the second document")
        app.key("D", ctrl=True)
        app.key(W.VK_NEXT)
        app.key(0xBB, ctrl=True)
        app.key(W.VK_LEFT, ctrl=True)
        app.key("2", ctrl=True)
        recent = app.shot("recent")
        before = snapshot()
        assert len(before["pages"]) == 3 and len(before["history"]) >= 2
        assert session.query("SELECT count(*) FROM history WHERE star=1 AND pct>0") == [(1,)]
        # Clear is the last text row in the recent list, above the theme selector.
        top = round(168*app.scale)
        files = recent.crop((round(30*app.scale), top, round(215*app.scale),
                             recent.height-round(142*app.scale)))
        _, rows = files.convert("L").point(lambda p: 255 if p < 175 else 0).getprojection()
        y = top + regions(rows, round(3*app.scale))[-1]
        for choice in (W.IDNO, W.IDYES):
            app.click(round(126*app.scale), y)
            dialog = until(lambda: next((h for h, title in app.visible().items()
                                         if title == session.title_prefix + "清空阅读记录"), None),
                           "Missing clear-history confirmation")
            assert G.GetClassName(dialog) == "#32770" and not G.IsWindowEnabled(app.hwnd)
            no = G.GetDlgItem(dialog, W.IDNO)
            assert G.GetWindowLong(no, W.GWL_STYLE) & 15 == W.BS_DEFPUSHBUTTON
            if choice == W.IDNO:
                modal = Window(session, app.pid)
                modal.hwnd = dialog
                modal.shot("confirmation")
            button = G.GetDlgItem(dialog, choice)
            assert dialog in app.visible() and G.IsChild(dialog, button)
            G.PostMessage(button, W.BM_CLICK, 0, 0)
            until(lambda: dialog not in app.visible() and G.IsWindowEnabled(app.hwnd),
                  "Clear-history confirmation did not close")
            app.shot("cancelled" if choice == W.IDNO else "cleared")
            if choice == W.IDNO:
                assert snapshot() == before, "Cancel changed the library"
        after = snapshot()
        assert not after["pages"] and not after["selection"] and after["prefs"] == before["prefs"]
        assert not session.query("SELECT name FROM sqlite_master WHERE name='page_fts'")
        app.key("Q", ctrl=True)
        until(lambda: not G.IsWindow(app.hwnd), "Ctrl+Q did not close the window")
    assert session.query("SELECT path, star, seen, pct FROM history") == [("本地搜索.md", 1, 0, 0)]
    assert all(p.read_bytes() == original for p, original in sources.items())
    parent.log("clear-history", cancel_preserved=True, pages=0, kept_stars=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--examples", type=Path)
    args = parser.parse_args()
    session = Session(args.exe, args.out)
    examples = args.examples or session.exe.parents[1] / "examples"
    folder = shutil.copytree(examples / "技术手记", session.out / "中文 测试")
    article = folder / "本地搜索.md"
    text = article.read_text(encoding="utf-8").replace("SQLite", "SQLite leafmark", 1)
    article.write_text(text + "\n\n末段查找目标 leaflastline leafmark\n", encoding="utf-8")
    junction = folder / "junction"
    _winapi.CreateJunction(str((examples / "工具箱").resolve()), str(junction))
    try:
        with session.launch("open-folder", folder) as app:
            dark = check(app)
        progress = session.query("SELECT pct FROM history WHERE path='本地搜索.md'")
        assert progress and 0 < progress[0][0] <= 10000, progress
        session.log("reading-saved", pct_x100=progress[0][0])
        with session.launch("reopen-folder", folder) as app:
            refresh(app, article, dark)
        remember_size(session, folder / "排版与字距.md")
    finally:
        junction.rmdir()
    check_clear(session, examples)
    session.log("passed", output=str(session.out))


if __name__ == "__main__":
    main()
