"""Turn dist/Bloodslide into a relocatable, ad-hoc signed Apple Silicon app."""
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXE = ROOT / "dist/Bloodslide"
APP = EXE.with_suffix(".app")
BREW = Path("/opt/homebrew")
SYSTEM = ("/usr/lib/", "/System/Library/")
FRAMEWORKS = "@executable_path/../Frameworks"


def run(*args):
    return subprocess.check_output(args, text=True).strip()


def mach_info(path):
    """Inspect actual load commands, distinguishing dylib IDs from imports."""
    commands = run("otool", "-arch", "arm64", "-l", path)
    if "LC_SEGMENT_64" not in commands:
        raise ValueError(f"Not an arm64 Mach-O image: {path}")
    # The linked SDK may be newer than the minimum deployment target.
    version = re.search(
        r"(?:\bplatform\s+(?:1|macosx?)\s+minos|\bLC_VERSION_MIN_MACOSX\s+cmdsize \d+\s+version)"
        r"\s+(\d+\.\d+(?:\.\d+)?)\b", commands, re.IGNORECASE)
    if not version:
        raise ValueError(f"Missing macOS deployment target: {path}")
    imports, rpaths, library_id = [], [], None
    for cmd, name in re.findall(
            r"\bcmd (LC_\w+)\s+cmdsize \d+\s+(?:name|path) (.+?) \(offset \d+\)", commands):
        if cmd == "LC_ID_DYLIB":
            library_id = name
        elif cmd == "LC_RPATH":
            rpaths.append(name)
        elif cmd.endswith("_DYLIB") and not name.startswith(SYSTEM):
            imports.append(name)
    return imports, rpaths, library_id, tuple(map(int, version[1].split(".")))


def resolve(name, source, rpaths):
    """Resolve Homebrew's original references before flattening the libraries."""
    def expand(path):
        return Path(path.replace("@loader_path", str(source.parent))
                        .replace("@executable_path", str(EXE.parent)))

    if name.startswith("@rpath/"):
        search = [expand(p) for p in rpaths] + [source.parent, BREW / "lib"]
        candidates = [p / name[len("@rpath/"):] for p in search]
    else:
        candidates = [expand(name)]
    for candidate in candidates:
        if candidate.is_absolute() and candidate.is_file():
            path = candidate.resolve(strict=True)
            if path.is_relative_to(BREW / "Cellar"):
                return path
    raise ValueError(f"{source} requires a missing or non-Homebrew library: {name}")


def copy_images(contents, modules):
    """Copy private libraries exactly once, including GTK's dlopen-only modules."""
    frameworks = contents / "Frameworks"
    frameworks.mkdir()
    (contents / "MacOS").mkdir()
    sources = {}

    def copy(source):
        main = source == EXE
        target = (contents / "MacOS" if main else frameworks) / source.name
        if target in sources:
            if sources[target] != source:
                raise ValueError(f"Conflicting libraries: {sources[target]} and {source}")
            return
        sources[target] = source
        deps, rpaths, library_id, _ = mach_info(source)
        if main and not any("libgtk-3." in dep for dep in deps):
            raise ValueError("Missing GTK 3 load command in the reader")
        shutil.copyfile(source, target)
        target.chmod(0o755)
        changes = []
        for path in dict.fromkeys(rpaths):
            changes += ["-delete_rpath", path]
        if library_id:
            changes += ["-id", "@rpath/" + target.name]
        for name in dict.fromkeys(deps):
            library = resolve(name, source, rpaths)
            copy(library)
            prefix = FRAMEWORKS if main else "@loader_path"
            changes += ["-change", name, prefix + "/" + library.name]
        if changes:
            run("install_name_tool", *changes, target)

    copy(EXE)
    for module in modules:
        copy(module)
    # Even a dlopen-only module can require a newer OS than Blood itself.
    minimum = (15, 0)
    for path in sources:
        deps, rpaths, library_id, target = mach_info(path)
        minimum = max(minimum, target)
        if rpaths or library_id not in (None, "@rpath/" + path.name):
            raise ValueError(f"Unexpected search path or install name in {path}")
        prefix = FRAMEWORKS if path.parent.name == "MacOS" else "@loader_path"
        for dep in deps:
            name = Path(dep).name
            if dep != prefix + "/" + name or frameworks / name not in sources:
                raise ValueError(f"Unbundled dependency in {path}: {dep}")
        if path.parent == frameworks:
            run("codesign", "--force", "--sign", "-", "--timestamp=none", path)
    if len(minimum) == 3 and minimum[2] == 0:
        minimum = minimum[:2]
    return set(sources.values()) - {EXE}, ".".join(map(str, minimum))


def gtk_modules(resources):
    # Homebrew builds PNG and JPEG into GdkPixbuf. SVG and Quartz input are
    # separate modules. Query the real modules rather than copy global caches.
    for formula, glob, tool, cache, kind in [
        ("librsvg", "gdk-pixbuf-*/*/loaders/*svg*",
         "gdk-pixbuf-query-loaders", "loaders.cache", "svg"),
        ("gtk+3", "gtk-3.0/*/immodules/im-quartz.*",
         "gtk-query-immodules-3.0", "immodules.cache", "quartz"),
    ]:
        lib = BREW / "opt" / formula / "lib"
        matches = {p.resolve(strict=True) for p in lib.glob(glob)
                   if p.suffix in (".dylib", ".so")}
        if len(matches) != 1:
            raise ValueError(f"Expected one {kind} module below {lib}, got {matches}")
        module = matches.pop()
        data = run(tool, module)
        if f'"{module}"' not in data or f'"{kind}"' not in data:
            raise ValueError(f"Cannot query {module}")
        data = data.replace(str(module), FRAMEWORKS + "/" + module.name)
        # Quartz's optional gettext directory describes the input method name.
        data = re.sub(r'"/opt/homebrew/[^"]*/share/locale"', '""', data)
        if str(BREW) in data:
            raise ValueError(f"Non-relocatable paths in {cache}")
        (resources / cache).write_text(data + "\n\n", encoding="utf-8")
        yield module


def gtk_data(resources):
    share = resources / "share"
    schemas = share / "glib-2.0/schemas"
    schemas.mkdir(parents=True)
    for name in ("gtk+3", "gsettings-desktop-schemas"):
        keg = (BREW / "opt" / name).resolve(strict=True)
        for path in (keg / "share/glib-2.0/schemas").glob("*.xml"):
            shutil.copyfile(path, schemas / path.name)
        yield keg
    run("glib-compile-schemas", "--strict", schemas)
    if not (schemas / "gschemas.compiled").is_file():
        raise ValueError("Missing GTK settings schemas")
    for formula, theme in [("adwaita-icon-theme", "Adwaita"), ("hicolor-icon-theme", "hicolor")]:
        keg = (BREW / "opt" / formula).resolve(strict=True)
        src = keg / "share/icons" / theme
        dest = share / "icons" / theme
        if not (src / "index.theme").is_file():
            raise ValueError(f"Missing icon theme: {src}")
        shutil.copytree(src, dest, ignore=shutil.ignore_patterns("icon-theme.cache"))
        yield keg
    # Pango's optional Thai line breaker otherwise looks inside the build Mac's Cellar.
    thai = (BREW / "opt/libthai").resolve()
    dictionary = thai / "share/libthai/thbrk.tri"
    if dictionary.is_file():
        (share / "libthai").mkdir()
        shutil.copyfile(dictionary, share / "libthai/thbrk.tri")
        yield thai


def notices(resources, paths):
    """Retain the installed packages' notices and identify their exact kegs."""
    dest = resources / "Licenses"
    dest.mkdir()
    for item in (ROOT / "vendor").iterdir():
        if item.is_file():
            shutil.copyfile(item, dest / item.name)
    packages = {p.relative_to(BREW / "Cellar").parts[:2] for p in paths}
    lines = ["Blood 0.0.22   https://github.com/anomalyco/blood/tree/v0.0.22", "",
             "Portions of this software are copyright © 2026 The FreeType Project "
             "(https://freetype.org). All rights reserved. See freetype/FTL.TXT.",
             "This software is based in part on the work of the Independent JPEG Group. "
             "See jpeg-turbo/IJG.txt.",
             "GLib uses LGPL-2.1-or-later. The LGPL 2.1 text is in cairo/COPYING-LGPL-2.1.", "",
             "Dynamic libraries, modules and data from Homebrew", ""]
    for name, version in sorted(packages):
        keg = BREW / "Cellar" / name / version
        target = dest / name
        target.mkdir()
        for path in keg.iterdir():
            if path.is_file() and path.name.upper().startswith(
                    ("LICENSE", "LICENCE", "NOTICE", "COPYING", "COPYRIGHT", "AUTHORS")):
                shutil.copyfile(path, target / path.name)
        # Homebrew's license indexes refer to files it may not install.
        extra = {"freetype": "FTL.TXT", "jpeg-turbo": "IJG.txt"}.get(name)
        if extra and not (target / extra).exists():
            shutil.copyfile(ROOT / "macos/licenses" / extra, target / extra)
        # The installed formula records the source URL, hash, license and patches.
        formula = keg / ".brew" / (name + ".rb")
        if formula.is_file():
            shutil.copyfile(formula, target / "formula.rb.txt")
        lines.append(f"{name} {version}   https://formulae.brew.sh/formula/{name}")
    (dest / "Sources.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")


def metadata(contents, temp, minimum):
    iconset = temp / "Bloodslide.iconset"
    iconset.mkdir()
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            suffix = "@2x" if scale == 2 else ""
            image = iconset / f"icon_{size}x{size}{suffix}.png"
            pixels = str(size * scale)
            run("rsvg-convert", "-w", pixels, "-h", pixels, "-o", image, ROOT / "docs/bloodslide.svg")
    run("iconutil", "-c", "icns", iconset, "-o", contents / "Resources/Bloodslide.icns")
    markdown = "net.daringfireball.markdown"
    info = {
        "CFBundleName": "Bloodslide",
        "CFBundleDisplayName": "Bloodslide",
        "CFBundleIdentifier": "org.rosemary1812.Bloodslide",
        "CFBundleExecutable": "Bloodslide",
        "CFBundleIconFile": "Bloodslide.icns",
        "CFBundlePackageType": "APPL",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleShortVersionString": "0.1.0",
        "CFBundleVersion": "1",
        "LSMinimumSystemVersion": minimum,
        "NSHighResolutionCapable": True,
        "NSPrincipalClass": "NSApplication",
        "CFBundleDocumentTypes": [{
            "CFBundleTypeName": "Markdown",
            "CFBundleTypeRole": "Viewer",
            "LSHandlerRank": "Alternate",
            "LSItemContentTypes": [markdown],
        }],
        "UTImportedTypeDeclarations": [{
            "UTTypeIdentifier": markdown,
            "UTTypeConformsTo": ["public.plain-text"],
            "UTTypeTagSpecification": {
                "public.filename-extension": ["md", "markdown"],
                "public.mime-type": "text/markdown",
            },
        }],
    }
    (contents / "Info.plist").write_bytes(plistlib.dumps(info))
    run("plutil", "-lint", contents / "Info.plist")


def main():
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise SystemExit("Bundling requires macOS on Apple Silicon.")
    if not EXE.is_file() or EXE.is_symlink():
        raise SystemExit(f"Build {EXE} first.")
    if os.path.lexists(APP):
        raise SystemExit(f"Refusing to overwrite {APP}. Move it before rebuilding.")
    with tempfile.TemporaryDirectory(dir=APP.parent) as scratch:
        temp = Path(scratch)
        app = temp / APP.name
        contents = app / "Contents"
        resources = contents / "Resources"
        resources.mkdir(parents=True)
        kegs = set(gtk_data(resources))
        paths, minimum = copy_images(contents, list(gtk_modules(resources)))
        metadata(contents, temp, minimum)
        notices(resources, paths | kegs)
        run("codesign", "--force", "--sign", "-", "--timestamp=none", app)
        run("codesign", "--verify", "--deep", "--strict", app)
        app.rename(APP)
    print(f"Built {APP} with {len(paths)} private libraries and modules (macOS {minimum}+)")


if __name__ == "__main__":
    main()
