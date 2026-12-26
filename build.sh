#!/bin/sh
set -eu
cd "$(dirname "$0")"
export BLOOD_OFFLINE=1
mkdir -p dist
# Some distributions only install the unversioned linker names with GTK development packages.
# Use the existing system runtime files, without requiring system-wide changes.
target="$(pwd)/dist/lib"
mkdir -p "$target"
for lib in gtk-3 gdk-3 glib-2.0 gobject-2.0 pango-1.0 sqlite3 gdk_pixbuf-2.0 cairo pangocairo-1.0; do
    version=0
    if [ "$lib" = cairo ]; then version=2; fi
    file=$(cc -print-file-name=lib"$lib".so."$version")
    [ -f "$file" ] || { echo "Missing GTK 3 runtime library lib$lib.so.$version" >&2; exit 1; }
    ln -sf "$(realpath "$file")" "$target/lib$lib.so"
done
cat >dist/leaf-cc <<'CC'
#!/bin/sh
exec clang -L"$(dirname "$0")/lib" "$@"
CC
chmod +x dist/leaf-cc
export BLOOD_CC="$(pwd)/dist/leaf-cc"
blood build leaf.main "$@" -o dist/Bloodslide
