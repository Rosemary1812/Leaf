"""Run python3 tests/contrast.py [screenshot.png ...] from the native project."""
from itertools import product
from pathlib import Path
import re
import sys

THEME = Path(__file__).resolve().parents[1] / "app/theme.blood"
TEXT = ("fg", "ink", "detail", "emphasis")
SURFACES = ("paper", "side", "toolbar", "selected", "hover", "rule", "band")
# Include even uncommon overlaps such as highlighted text in quotes and tables.
PAIRS = list(product(TEXT, SURFACES)) + [("hit_text", "hit")]
MODES = {"plum && night": "plum dark", "night": "mono dark", "plum": "plum light", "": "mono light"}


def luminance(rgb):
    def linear(v):
        s = v / 255
        return s / 12.92 if s <= 0.04045 else ((s + 0.055) / 1.055) ** 2.4
    return sum(w * linear(c) for w, c in zip((0.2126, 0.7152, 0.0722), rgb))


def palettes():
    source = THEME.read_text(encoding="utf-8")
    syntax = (THEME.parents[1] / "book/syntax.blood").read_text(encoding="utf-8")
    media = (THEME.parent / "media.c").read_text(encoding="utf-8")
    pens = dict((cond.strip(), dict(re.findall(r'(\w+)\s*:\s*"#([0-9a-fA-F]{6})"', body)))
                for cond, body in re.findall(r'\b(?:if\s+([^{}]+?)|else)\s*\{\s*Ink\s*\{([^{}]*)\}', syntax))
    assert pens.keys() == MODES.keys()
    chart = {k: re.findall(r'0x([0-9a-f]{6})', values)
             for k, values in re.findall(r'd->(paper|fill|text|line)=plum\?([^;]+);', media)}
    assert chart.keys() == {"paper", "fill", "line", "text"}
    branches = re.findall(r'\b(?:if\s+([^{}]+?)|else)\s*\{\s*Palette\s*\{([^{}]*)\}', source)
    assert len(branches) == 4 and {k.strip() for k, _ in branches} == MODES.keys(), "Check palette branches"
    for condition, fields in branches:
        mode = MODES[condition.strip()]
        colors = {k: bytes.fromhex(v) for k, v in re.findall(r'(\w+)\s*:\s*"#([0-9a-fA-F]{6})"', fields)}
        assert colors.keys() == set(TEXT + SURFACES + ("hit", "hit_text")), (mode, colors.keys())
        code = pens[condition.strip()]
        assert code.keys() == {"keyword", "string", "number", "comment"}
        colors.update({key: bytes.fromhex(rgb) for key, rgb in code.items()})
        slot = ["plum dark", "plum light", "mono dark", "mono light"].index(mode)
        assert all(len(rgb) == 4 for rgb in chart.values())
        colors.update({"chart_" + k: bytes.fromhex(v[slot]) for k, v in chart.items()})
        assert colors["chart_paper"] == colors["paper"]
        pairs = PAIRS + list(product(code, ("band", "selected"))) + [
            ("chart_text", "chart_fill"), ("chart_text", "chart_paper")]
        for key, (r, g, b) in colors.items():
            assert g <= max(r, b), f"{mode} {key} is green-dominant"
            if mode.startswith("mono"):
                assert r == g == b, f"{mode} {key} is not gray"
        lum = {k: luminance(v) + 0.05 for k, v in colors.items()}
        ratios = {(a, b): max(lum[a], lum[b]) / min(lum[a], lum[b]) for a, b in pairs}
        weakest = min(ratios, key=ratios.get)
        print(f"{mode:10}  body {ratios['fg', 'paper']:.2f}:1  "
              f"minimum {ratios[weakest]:.2f}:1 ({'/'.join(weakest)}) across {len(ratios)} pairs")
        assert ratios[weakest] >= 4.5, (mode, weakest, ratios[weakest])


def screenshots(paths):
    try:
        from PIL import Image, ImageChops
    except ImportError:
        print("SKIP screenshot checks (Pillow unavailable)")
        return
    for path in paths:
        with Image.open(path) as image:
            rgba = image.convert("RGBA")
            rgb = Image.new("RGB", image.size, "white")
            rgb.paste(rgba, mask=rgba.getchannel("A"))
            r, g, b = rgb.split()
            green = ImageChops.subtract(g, ImageChops.lighter(r, b))
            count = sum(green.histogram()[1:])
            assert count == 0, f"{path} has {count} pixels with G > max(R, B)"
            print(f"PASS {path}  zero green-dominant pixels")


if __name__ == "__main__":
    palettes()
    if sys.argv[1:]:
        screenshots(sys.argv[1:])
