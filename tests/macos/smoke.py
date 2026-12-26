"""Run the packaged UI in a disposable macOS VM, with a private library."""
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile

if not __debug__:
    raise RuntimeError("Run the UI tests with assertions enabled.")

app = Path(sys.argv[1]).resolve(strict=True)
module = Path(sys.argv[2]).resolve(strict=True)
out = Path(sys.argv[3]).resolve()
out.mkdir(parents=True)
source = Path(__file__).resolve().parents[2] / "examples" / "技术手记"
with tempfile.TemporaryDirectory(dir="/private/tmp") as temp:
    root = Path(temp)
    folder = shutil.copytree(source, root / "中文 笔记")
    doc = folder / "本地搜索.md"
    state = root / "state"
    state.mkdir(mode=0o700)
    env = dict(os.environ, XDG_STATE_HOME=str(state), GTK_MODULES=str(module),
               DYLD_PRINT_LIBRARIES="1", PATH="/usr/bin:/bin:/usr/sbin:/sbin")
    try:
        result = subprocess.run([app / "Contents/MacOS/Bloodslide", doc],
                                cwd=out, env=env, capture_output=True, timeout=45)
    except subprocess.TimeoutExpired as exc:
        print((exc.stderr or b"").decode(errors="replace")[-3500:], file=sys.stderr)
        raise
    log = result.stderr.decode(errors="replace")
    print("\n".join(line for line in log.splitlines() if not line.startswith("dyld[")))
    print("\n".join(line for line in log.splitlines() if "im-quartz" in line or "pixbufloader_svg" in line))
    result.check_returncode()
    assert "PASS Quartz window" in log
    if env.get("BLOODSLIDE_TEST_CLIPBOARD"):
        assert "PASS Command-C/X/V" in log
    for lib in ("libgtk-3", "im-quartz.so", "libpixbufloader_svg.dylib"):
        assert f"/Contents/Frameworks/{lib}" in log, f"Missing bundled {lib}"
    resources = app / "Contents/Resources"
    if "/Contents/Frameworks/libthai" in log:
        assert (resources / "share/libthai/thbrk.tri").stat().st_size > 0
    for notice in ("freetype/FTL.TXT", "jpeg-turbo/IJG.txt", "cairo/COPYING-LGPL-2.1"):
        assert (resources / "Licenses" / notice).stat().st_size > 0, notice
    assert "/opt/homebrew/" not in log, [line for line in log.splitlines() if "/opt/homebrew/" in line]
    assert "CRITICAL" not in log and "Failed to load module" not in log
    with sqlite3.connect((state / "leaf/library.sqlite3").as_uri() + "?mode=ro", uri=True) as conn:
        prefs = dict(conn.execute("SELECT key, value FROM prefs"))
        assert prefs["font-size"] == 18 and prefs["dark"] == 1, prefs
        assert prefs["window-width"] >= 350 and prefs["window-height"] >= 315, prefs
        assert conn.execute("SELECT star FROM history WHERE path=?", (doc.name,)).fetchall() == [(1,)]
        assert conn.execute("SELECT COUNT(*) FROM pages").fetchone() == (1,)
    assert doc.read_bytes() == (source / doc.name).read_bytes()
    assert all((out / f"{name}.png").stat().st_size > 10000 for name in ("reading", "search", "dark"))
    print("PASS bundled GTK, Command-D/=, clean quit, preferences, bookmarks and read-only document")
