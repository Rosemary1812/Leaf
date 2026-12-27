"""Test Ctrl+wheel and native resizing on a packaged, unmodified Windows reader.

    python -m pip install pywin32 Pillow
    python tests/windows/wheel.py dist/Bloodslide/Bloodslide.exe [--out NEW_DIRECTORY]

The shared driver creates a private desktop and a new local library. Nothing is
sent to the active desktop. The screen's actual DPI and settings are unchanged.
"""
import argparse
import time
from pathlib import Path

from gui import EXE_NAME, G, W, Session, Window, until


def font_size(app: Window):
    rows = app.session.query("SELECT value FROM prefs WHERE key='font-size'")
    return rows[0][0] if rows else 17


def check_wheel(app: Window, deltas, expected, ctrl=True):
    """Deliver raw Windows wheel units to just this HWND, including partial ticks."""
    frame = app.rect
    x, y = (n // 2 for n in app.size)
    sx, sy = G.ClientToScreen(app.hwnd, (x, y))
    coords = (sx & 0xffff) | ((sy & 0xffff) << 16)
    flags = W.MK_CONTROL if ctrl else 0
    with app.modifiers(ctrl=ctrl):
        app.post(W.WM_MOUSEMOVE, flags, x | (y << 16))
        for delta in deltas:
            app.post(W.WM_MOUSEWHEEL, (delta << 16) | flags, coords)
    # A partial notch should still be pending well past the 30 ms merge window.
    # Confirm the final value so a duplicate GTK dispatch cannot go unnoticed.
    until(lambda: font_size(app) == expected, f"Expected size {expected} for {deltas}")
    time.sleep(.09)
    actual = font_size(app)
    app.session.log("wheel", ctrl=ctrl, units=deltas, expected=expected, actual=actual)
    assert actual == expected, (deltas, expected, actual)
    assert app.rect == frame, f"Wheel changed window geometry for {deltas}"


def resize(app: Window, target_width):
    """Drive a series of real client-size changes across the sidebar breakpoints."""
    before = font_size(app)
    start, height = app.size
    left, top, right, bottom = app.rect
    border = right - left - start
    outer_height = bottom - top
    work_left, _, work_right, _ = app.work
    target = min(target_width, work_right - work_left - border)
    x = max(work_left, min(left, work_right - max(start, target) - border))
    samples = []
    app.post(0x0231)  # WM_ENTERSIZEMOVE
    try:
        for i in range(1, 17):
            width = round(start + (target - start) * i / 16)
            G.SetWindowPos(app.hwnd, None, x, top, width + border, outer_height,
                           W.SWP_NOZORDER | W.SWP_NOACTIVATE)
            time.sleep(.035)
            samples.append((app.size[0], font_size(app)))
    finally:
        app.post(0x0232)  # WM_EXITSIZEMOVE
    time.sleep(.4)
    app.ready()
    app.session.log("resize", start=start, target=target, samples=samples, final=app.size)
    assert abs(app.size[0] - target) <= 1 and app.size[1] == height, (target, app.size)
    assert all(size == before for _, size in samples) and font_size(app) == before


def first_notch(app: Window, label):
    assert font_size(app) == 17
    app.shot(label + "-start")
    check_wheel(app, [120], 18)
    app.shot(label + "-larger")
    check_wheel(app, [-120], 17)
    check_wheel(app, [60], 17)
    check_wheel(app, [60], 18)
    check_wheel(app, [-60], 18)
    check_wheel(app, [-60], 17)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path, help="Packaged Bloodslide.exe or bin/Bloodslide.exe")
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    # The portable launcher exits after starting the application. Track the
    # reader directly so the job and every window message belong to its PID.
    child = args.exe.parent / "bin" / EXE_NAME
    exe = child if args.exe.name.casefold() == EXE_NAME.casefold() and child.is_file() else args.exe
    session = Session(exe, args.out)
    with session.launch("default") as app:
        initial_width = app.size[0]
        first_notch(app, "default")
        check_wheel(app, [120], 17, ctrl=False)
        # Exercise every exact division of one notch. Converting units to
        # fractions before adding them previously lost e.g. six 20-unit inputs.
        for units in (60, 40, 30, 24, 20, 15, 12, 10, 8, 6, 5, 4, 3, 2, 1):
            count = 120 // units
            check_wheel(app, [units] * count, 18)
            check_wheel(app, [-units] * count, 17)
        check_wheel(app, [240], 19)
        check_wheel(app, [-240], 17)
        check_wheel(app, [120, 120, 120], 20)
        check_wheel(app, [-120, -120, -120], 17)
        check_wheel(app, [120, -120], 17)
        check_wheel(app, [120, 120, -120], 18)
        resize(app, round(390 * app.scale))
        app.shot("resized-narrow")
        check_wheel(app, [-120], 17)
        narrow_width = app.size[0]
    with session.launch("narrow") as app:
        assert abs(app.size[0] - narrow_width) <= 1, (narrow_width, app.size)
        first_notch(app, "narrow")
        check_wheel(app, [120], 18)
        resize(app, initial_width)
        app.shot("resized-wide")
        check_wheel(app, [-120], 17)
    session.log("passed", output=str(session.out))


if __name__ == "__main__":
    main()
