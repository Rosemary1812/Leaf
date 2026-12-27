"""Long-article benchmark and navigation regression test on a private desktop.

    python tests/windows/longread.py dist/Bloodslide/bin/Bloodslide.exe --baseline old/bin/Leaf.exe

Each build gets separate settings, library and font cache. The first launch
is reported separately. Later launches alternate order. See results.jsonl and
the screenshots in the output directory. Requires pywin32 and Pillow.
"""
import argparse
import tempfile
import time
from pathlib import Path
from statistics import median

from PIL import ImageChops, ImageStat
from benchmark import Trial, make
from gui import W, until, win32api, win32process


def measure(session, file, label):
    with session.launch(label, file) as app:
        assert app.has_document(file.name), app.title
        assert session.query("SELECT count(*) FROM pages") == [(1,)]
        handle = win32api.OpenProcess(W.PROCESS_QUERY_INFORMATION | W.PROCESS_VM_READ, False, app.pid)
        try:
            usage = win32process.GetProcessMemoryInfo(handle)
        finally:
            handle.Close()
        if label == "cold":
            body(app.shot("first-page"))
    sample = dict(open_ms=session.ms, rss_mib=round(usage["WorkingSetSize"]/1048576, 2))
    session.log("sample", label=label, **sample)
    return sample


def body(image):
    w, h = image.size
    crop = image.crop((round(.28*w), round(.15*h), round(.72*w), round(.92*h))).convert("L")
    assert ImageStat.Stat(crop).stddev[0] > 6, "Article area is blank"
    return crop


def progress(session, file):
    rows = session.query("SELECT pct FROM history WHERE path=?", (file.name,))
    assert rows, f"No saved position for {file.name}"
    return rows[0][0]


def navigate(session, file):
    with session.launch("navigate", file) as app:
        app.key("F", ctrl=True)
        app.type_ascii("0584")
        body(app.shot("found-0584"))
        app.key(W.VK_ESCAPE)
        found = body(app.shot("after-find"))
        app.key(W.VK_NEXT)
        changed = body(app.shot("next-page"))
        assert ImageStat.Stat(ImageChops.difference(found, changed)).mean[0] > 2
        app.key(W.VK_PRIOR)
        app.key(W.VK_END, ctrl=True)
        end = body(app.shot("end"))
        app.key(W.VK_HOME, ctrl=True)
        home = body(app.shot("home"))
        for earlier in (found, end):
            assert ImageStat.Stat(ImageChops.difference(home, earlier)).mean[0] > 2
        for _ in range(8):
            app.key(W.VK_NEXT)
        body(app.shot("scrolled"))
    saved = progress(session, file)
    assert 0 < saved < 10000
    with session.launch("resume", file) as app:
        body(app.shot("resumed"))
    restored = progress(session, file)
    assert abs(restored-saved) <= 1, (saved, restored)
    session.log("restore", saved=saved, restored=restored)


def cross_document(session):
    folder = session.out / "多篇跳转"
    folder.mkdir()
    first = folder / "00.md"
    target = folder / "01.md"
    first.write_text("# 文章索引\n\n[跳到长列表末尾](01.md#destination)\n", encoding="utf-8")
    items = [f"- [ ] {i:04d} 待完成事项，**留意**换行位置。" for i in range(960)]
    content = ["# 长列表", *items, "## Destination", "末尾的独有标记。",
               "~~~txt\n仅测试代码块可见性\n~~~", "返回首页"]
    target.write_text("\n\n".join(content), encoding="utf-8")
    with session.launch("link", folder) as app:
        assert app.has_document(first.name), app.title
        image = app.shot("cross-start").convert("L")
        # Find the underline of the only link. The article column varies with
        # the screen size and whether the shelf is visible.
        threshold = round(75*app.scale)
        pos = None
        for y in range(round(140*app.scale), round(255*app.scale)):
            run = 0
            for x in range(round(20*app.scale), image.width-round(20*app.scale)):
                run = run+1 if image.getpixel((x, y)) < 150 else 0
                if run >= threshold:
                    pos = (x-run//2, y-round(7*app.scale))
                    break
            if pos:
                break
        assert pos, "Could not locate the internal link"
        app.click(*pos)
        until(lambda: app.has_document(target.name), "Cross-document link did not open the target")
        time.sleep(.5)
        linked = body(app.shot("cross-end"))
        app.key(W.VK_END, ctrl=True)
        end = body(app.shot("cross-end-confirmed"))
        delta = ImageStat.Stat(ImageChops.difference(linked, end)).mean[0]
        assert delta < 1, f"Anchor differs from Ctrl+End by {delta}"
    assert progress(session, target) == 10000
    with session.launch("link-resume", folder) as app:
        # Opening a folder selects its first document. Switch to the target
        # without using its link so only the saved position can take us there.
        if app.has_document(first.name):
            app.key(W.VK_RIGHT, ctrl=True)
        until(lambda: app.has_document(target.name), "Could not revisit the linked document")
        time.sleep(.5)
        restored = body(app.shot("cross-restored"))
        assert ImageStat.Stat(ImageChops.difference(end, restored)).mean[0] < 1
    assert progress(session, target) == 10000
    session.log("cross-document", anchor="destination", delta=round(delta, 2), pct=10000)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--baseline", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    root = args.out.resolve() if args.out else Path(tempfile.mkdtemp(prefix="bloodslide-long-"))
    if args.out:
        root.mkdir(parents=True, exist_ok=False)
    print(f"Output {root}", flush=True)
    file = make(root / "技术笔记", "singlelong")
    sessions = [Trial(args.exe, root / "candidate")]
    if args.baseline:
        sessions.append(Trial(args.baseline, root / "baseline", allow_legacy=True))
    samples = {s: [] for s in sessions}
    for i in range(args.runs+1):
        order = sessions if i % 2 else reversed(sessions)
        for session in order:
            result = measure(session, file, f"warm-{i}" if i else "cold")
            if i:
                samples[session].append(result)
    for s, runs in samples.items():
        medians = {key: median(r[key] for r in runs) for key in runs[0]}
        s.log("warm-median", build=s.out.name, runs=len(runs), size_bytes=file.stat().st_size, **medians)
    navigate(sessions[0], file)
    cross_document(sessions[0])
    sessions[0].log("passed", output=str(root))


if __name__ == "__main__":
    main()
