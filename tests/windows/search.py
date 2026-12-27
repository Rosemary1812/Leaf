"""Rapid collection search must change both the title and the rendered article.

Run on an isolated Windows desktop with a default profile. The timing for the
article includes the screenshot, so it is an observation bound, not paint time.
"""
import argparse
from pathlib import Path
import tempfile
import time

from benchmark import CASES, Trial, make
from gui import W, until, win32api


def send_key(window, key):
    scan = win32api.MapVirtualKey(key, 0) << 16
    window.post(W.WM_KEYDOWN, key, scan + 1)
    window.post(W.WM_KEYUP, key, scan + 1 - (1 << 30))


def highlighted(image):
    # The fixture starts with a single-line match. Exclude the toolbar, file
    # selection and outline so a changed title or sidebar cannot pass alone.
    w, h = image.size
    body = image.crop((round(.33*w), round(.09*h), round(.68*w), round(.50*h)))
    return body.convert("L").histogram()[222]  # #dedede in the default theme


def run(exe, out, case):
    s = Trial(exe, out/case)
    folder = make(s.out/"技术笔记", case)
    count = CASES[case][0]
    target = f"{count-1:03d}.md"
    with s.launch("start", folder) as app:
        assert app.has_document("000.md"), app.title
        assert s.query("SELECT count(*) FROM pages") == [(count,)]
        assert s.query("SELECT name FROM pages WHERE body LIKE '%violet%'") == [(target,)]
        baseline = highlighted(app.shot("initial"))
        app.key("K", ctrl=True)
        with app.modifiers():
            start = time.perf_counter()
            for ch in "VIOLET":
                send_key(app, ord(ch))
                time.sleep(.012)
            enter = time.perf_counter()
            send_key(app, W.VK_RETURN)
            until(lambda: app.has_document(target), "Search did not open " + target, timeout=10)
            title = time.perf_counter()
        before = time.perf_counter()
        hit = highlighted(app.shot("matched"))
        observed = time.perf_counter()
        assert app.has_document(target), app.title
        assert hit > baseline+4000, f"No highlighted article for {target}: {baseline} -> {hit}"
        s.log("rapid-search", case=case, document=target, typed_ms=round((enter-start)*1000,1),
              title_ms=round((title-enter)*1000,1), observed_ms=round((observed-enter)*1000,1),
              capture_ms=round((observed-before)*1000,1), before_pixels=baseline, after_pixels=hit)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    out = args.out or Path(tempfile.mkdtemp(prefix="bloodslide-search-"))
    if args.out:
        out.mkdir(parents=True, exist_ok=False)
    for case in ("set256", "set32plus"):
        run(args.exe, out, case)
    print("Both rapid search cases passed.", out)


if __name__ == "__main__":
    main()
