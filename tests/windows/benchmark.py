"""Compare packaged Bloodslide readers on a private Windows desktop.

python tests/windows/benchmark.py baseline/bin/Leaf.exe current/bin/Bloodslide.exe --out bench
Requires pywin32 and Pillow. Keep the machine idle for comparable results.
Each process gets a new, isolated library. Retain only the primed font cache.
"""
import argparse
import json
import random
import shutil
import sqlite3
import statistics
import time
from pathlib import Path

from gui import PROFILE, Session, Window, win32process, win32api, win32event, W, G

CASES = {
    "single": (1, 32, 0),
    "singlelong": (1, 768, 0),
    "set32": (32, 32, 0),
    "set256": (256, 32, 0),
    "set32plus": (32, 32, 1500),
}


def make(folder, kind):
    count, paragraphs, extra = CASES[kind]
    folder.mkdir()
    for i in range(count):
        content = [f"# 笔记 {i:03d}"]
        if i == count-1:
            content.append("独有词 violet 资料检索")
        for j in range(paragraphs):
            if j % 8 == 0:
                content.append(f"## 小节 {j//8}")
            content.append(f"记录 {i:03d} / {j:04d}，这里介绍 Markdown 阅读器的**本地搜索**和文档管理。"
                           f"使用 index 建立索引，依据标题跳转到目标。Open document {i} and navigate "
                           f"to the next heading. 数学示例 $a_i + b_i$。")
        (folder/f"{i:03d}.md").write_bytes(("\n\n".join(content)+"\n").encode())
    for i in range(extra):
        (folder/f"data-{i}.txt").touch()
    return folder/"000.md" if count == 1 else folder


class Probe(Window):
    # Measure even slow historical builds. The elapsed time includes this wait.
    def ready(self):
        G.SendMessageTimeout(self.hwnd, W.WM_NULL, 0, 0, W.SMTO_NORMAL, 45000)


class Trial(Session):
    window_class = Probe
    window_timeout = 60

    def log(self, event, **data):
        if "open_ms" in data:
            self.ms = data["open_ms"]
        super().log(event, **data)


def cpu(process):
    times = win32process.GetProcessTimes(process)
    return (times["KernelTime"] + times["UserTime"])/1e7


def idle(app, process):
    # A response probe every 80ms includes interference from periodic scans.
    delays = []
    start = time.perf_counter()
    used = cpu(process)
    while len(delays) < 100 and time.perf_counter()-start < 9:
        tick = time.perf_counter()
        app.ready()
        delays.append((time.perf_counter()-tick)*1000)
        time.sleep(.08)
    pct = (cpu(process)-used)*100/(time.perf_counter()-start)
    return dict(idle_core_pct=round(pct, 2), probes=len(delays),
                worst_message_ms=round(max(delays), 2))


def trial(root, exe, version, case, repeat, measure_idle=False):
    dest = root/f"{version}-{case}-{repeat}"
    session = Trial(exe, dest, allow_legacy=(version == "before"))
    cache = root/f"{version}-single-cold"/"data"/PROFILE/"fontconfig"
    if repeat != "cold" and cache.is_dir():
        shutil.copytree(cache, session.state/PROFILE/"fontconfig")
    doc = make(dest/"技术笔记", case)
    files = sorted((dest/"技术笔记").glob("*.md"))
    with session.launch("launch", doc) as app:
        result = dict(version=version, case=case, repeat=repeat, open_ms=session.ms,
                      bytes=sum(p.stat().st_size for p in files), documents=len(files))
        assert app.has_document("000.md"), app.title
        assert session.query("SELECT count(*) FROM pages") == [(len(files),)]
        process = win32api.OpenProcess(W.PROCESS_QUERY_INFORMATION | W.PROCESS_VM_READ | W.SYNCHRONIZE,
                                      False, app.pid)
        try:
            memory = win32process.GetProcessMemoryInfo(process)
            result["rss_mib"] = round(memory["WorkingSetSize"]/1048576, 2)
            if measure_idle:
                # Distinguish delayed startup work from steady reading. Retain
                # both samples for every build, including slow/hung windows.
                time.sleep(5)
                first = idle(app, process)
                result.update({"early_"+key: value for key, value in first.items()})
                time.sleep(2)
                result.update(idle(app, process))
            if repeat != "cold":
                token = session.query("SELECT token FROM selection")
                start = time.perf_counter()
                with files[-1].open("ab") as f:
                    f.write(b"\n\nRefreshed.\n")
                while time.perf_counter()-start < 35:
                    try:
                        if session.query("SELECT token FROM selection") != token:
                            break
                    except sqlite3.OperationalError:
                        pass
                    time.sleep(.025)
                else:
                    raise TimeoutError(f"{case} did not refresh")
                result["index_ms"] = round((time.perf_counter()-start)*1000)
                assert session.query("SELECT count(*) FROM pages WHERE body LIKE '%refreshed.%'") == [(1,)]
                time.sleep(.35)
            # Measure close separately: a queued reflow in an older build can
            # take longer than the GUI regression suite's 8 second threshold.
            start = time.perf_counter()
            app.post(W.WM_CLOSE)
            exited = win32event.WaitForSingleObject(process, 45000) == 0
            result["close_ms"] = round((time.perf_counter()-start)*1000)
            result["exit_slow"] = result["close_ms"] > 8000
            session.log("timings", **result)
            if not exited:
                raise TimeoutError(f"{case} failed to exit after 45s")
        finally:
            process.Close()
    with (root/"results.jsonl").open("a", encoding="utf-8") as out:
        print(json.dumps(result), file=out)
    print("measured", result, flush=True)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--cases", nargs="+", choices=CASES, default=list(CASES))
    parser.add_argument("--skip-idle", action="store_true")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("Need at least one repeat")
    root = args.out.resolve()
    root.mkdir(parents=True)
    versions = [(args.before, "before"), (args.after, "after")]
    for exe, version in versions:
        trial(root, exe, version, "single", "cold")
    rows = []
    for rep in range(args.runs):
        cases = list(args.cases)
        random.Random(rep+6).shuffle(cases)
        for i, case in enumerate(cases):
            for exe, version in versions[::(-1 if (rep+i) % 2 else 1)]:
                rows.append(trial(root, exe, version, case, rep,
                                  measure_idle=(rep == 0 and not args.skip_idle)))
    for case in args.cases:
        for exe, version in versions:
            group = [r for r in rows if r["version"] == version and r["case"] == case]
            print(case, version, {k: statistics.median(r[k] for r in group if k in r)
                  for k in ("open_ms", "index_ms", "close_ms", "rss_mib", "idle_core_pct", "worst_message_ms")
                  if k in group[0]})


if __name__ == "__main__":
    main()
