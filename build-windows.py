"""Build and test a self-contained Windows x64 folder. See README for prerequisites."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess

import pefile
from windows.resources import embed

project = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("runtime", type=Path, help="MSYS2 UCRT64 installation prefix")
parser.add_argument("output", type=Path, nargs="?", default=project/"dist/Bloodslide",
                    help="New directory to create (default dist/Bloodslide)")
args = parser.parse_args()
runtime, dest = args.runtime.resolve(), args.output.resolve()
if dest.exists():
    parser.error(f"Choose a new output directory. {dest} already exists.")
if not (runtime/"bin/libgtk-3-0.dll").is_file():
    parser.error(f"No UCRT64 GTK 3 installation at {runtime}")
os.chdir(project)
libs = project/"dist/import"
libs.mkdir(parents=True, exist_ok=True)
base = runtime/"bin"


def run(*cmd, **kwargs):
    subprocess.run(cmd, check=True, **kwargs)


def imports():
    # MSYS2 supplies GNU import libraries. Blood's MSVC target needs .lib files.
    names = "gtk-3 gdk-3 gobject-2.0 glib-2.0 pango-1.0 sqlite3 gdk_pixbuf-2.0 cairo pangocairo-1.0"
    for name in names.split():
        dll = next(base.glob(f"lib{name}-[0-9].dll"))
        with pefile.PE(str(dll), fast_load=True) as pe:
            pe.parse_data_directories(directories=[0])
            symbols = [s.name.decode() for s in pe.DIRECTORY_ENTRY_EXPORT.symbols if s.name]
        definition = libs/(name+".def")
        definition.write_text(f"LIBRARY {dll.name}\nEXPORTS\n" + "\n".join(symbols), encoding="ascii")
        run("lib.exe", "/nologo", "/machine:x64", "/def:"+str(definition),
            "/out:"+str(libs/(name+".lib")))
        yield dll.name


def msvc_runtime(name):
    # Installed System32 redistributables cannot be assumed on the target PC.
    candidates = []
    if os.getenv("VCToolsRedistDir"):
        candidates += list(Path(os.environ["VCToolsRedistDir"]).glob("x64/Microsoft.VC*.CRT/"+name))
    root = Path(os.environ["ProgramFiles"])/"Microsoft Visual Studio"
    candidates += sorted(root.glob("*/*/VC/Redist/MSVC/*/x64/Microsoft.VC*.CRT/"+name), reverse=True)
    if not candidates:
        raise RuntimeError(f"Set VCToolsRedistDir to the MSVC redistributable folder for {name}")
    return candidates[0]


seen = set()


def dependencies(binary):
    key = binary.name.lower()
    if key in seen:
        return
    seen.add(key)
    with pefile.PE(str(binary), fast_load=True) as pe:
        pe.parse_data_directories(directories=[1])
        names = [i.dll.decode() for i in getattr(pe, "DIRECTORY_ENTRY_IMPORT", [])]
    for name in names:
        key = name.lower()
        if key in seen or key.startswith(("api-", "ext-")):
            continue
        if re.match(r"(vcruntime|msvcp|concrt)14\d", key):
            source = msvc_runtime(key)
        elif (base/name).is_file():
            source = base/name
        elif (Path(os.environ["SystemRoot"])/"System32"/name).is_file():
            continue
        else:
            raise RuntimeError(f"{binary.name} needs {name}")
        shutil.copy2(source, dest/"bin"/name)
        dependencies(source)


dlls = list(imports())
os.environ["LIB"] = str(libs)+";"+os.environ.get("LIB", "")
os.environ["PATH"] = str(base)+";"+os.environ["PATH"]
os.environ["BLOOD_OFFLINE"] = "1"
run("blood", "check")
# The native pure tests run without the desktop DLL search path.
testenv = dict(os.environ, BLOOD_NO_VERDICT_CACHE="1",
               CCC_OVERRIDE_OPTIONS="#+-ldelayimp "+" ".join("+-Wl,/delayload:"+d for d in dlls))
run("blood", "test", "--engine", "native", env=testenv)

(dest/"bin").mkdir(parents=True)
exe = dest/"bin/Bloodslide.exe"
run("blood", "build", "leaf.main", "-o", str(exe))
run("editbin", "/nologo", "/subsystem:windows", str(exe))
embed(exe)
dependencies(exe)
launcher = dest/"Bloodslide.exe"
run(os.getenv("BLOOD_CC", "clang"), "-O2", "-fno-stack-protector", "-fuse-ld=lld",
    "windows/launch.c", "-o", str(launcher),
    "-Wl,/subsystem:windows,/entry:start,/nodefaultlib,kernel32.lib,user32.lib")
embed(launcher)

pix = Path("lib/gdk-pixbuf-2.0/2.10.0")
loaders = dest/pix/"loaders"
loaders.mkdir(parents=True)
for f in (runtime/pix/"loaders").glob("*.dll"):
    if any(x in f.name for x in ("png", "jpeg", "svg")):
        shutil.copy2(f, loaders)
        dependencies(f)
cache = (runtime/pix/"loaders.cache").read_text(encoding="utf8")
blocks = [b for b in cache.split("\n\n") if any(f.name in b for f in loaders.iterdir())]
if len(blocks) != 3:
    raise RuntimeError("Run gdk-pixbuf-query-loaders --update-cache")
(dest/pix/"loaders.cache").write_bytes(("\n\n".join(blocks)+"\n\n").encode())
(dest/"etc/fonts").mkdir(parents=True)
shutil.copy2("app/fonts.conf", dest/"etc/fonts/fonts.conf")
for folder in ["icons/Adwaita", "icons/hicolor", "glib-2.0/schemas", "licenses",
               "locale/zh_CN", "locale/zh_TW", "libthai", "mime"]:
    if (runtime/"share"/folder).exists():
        shutil.copytree(runtime/"share"/folder, dest/"share"/folder)
run("glib-compile-schemas", str(dest/"share/glib-2.0/schemas"))
shutil.copytree("examples", dest/"examples")
for f in Path("vendor").glob("*.*"):
    shutil.copy2(f, dest)
shutil.copy2("vendor/LICENSE", dest/"Blood-LICENSE")
(dest/"使用说明.txt").write_text(
    "Bloodslide  ·  Windows x64  ·  本地 Markdown 阅读器\n\n"
    "完整解压后双击当前目录的 Bloodslide.exe。首次启动需要建立字体缓存。请保留所有子目录。\n"
    "可以直接拖入一份 UTF-8 Markdown 或一个本地文件夹。原文件始终只读。\n\n"
    "Ctrl+O  打开文件       Ctrl+Shift+O  打开文件夹\n"
    "Ctrl+F  查找本文       Ctrl+K  搜索文集       F3 / Shift+F3  下一处 / 上一处\n"
    "Ctrl+滚轮  缩放正文    Ctrl+0  恢复排版      Ctrl+T  字号、行距、栏宽\n"
    "Alt+← / →  后退和前进    Ctrl+D  收藏         F11  全屏阅读    Esc  返回\n"
    "Ctrl+1 / 2 / 3  文档、最近、收藏       Ctrl+R  重新加载\n\n"
    "示例在 examples 文件夹中。Bloodslide 沿用 Leaf 的书库、阅读进度和外观设置。\n"
    "本机书库 %LOCALAPPDATA%\\Leaf\\library.sqlite3 含明文路径和全文索引。\n"
    "在「最近」中可以清空阅读记录与索引，保留收藏和外观设置。字体缓存位于同目录的 fontconfig 文件夹。\n",
    encoding="utf-8-sig")
print("Built:", launcher)
