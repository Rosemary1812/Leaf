#!/usr/bin/env bash
# Use a dedicated X11 display at 1440x960 or larger, 96 dpi, no window manager.
# Example: xvfb-run -a -s '-screen 0 1440x960x24 -dpi 96' bash tests/dialogs.sh
set -euo pipefail
: "${DISPLAY:?Run under an isolated Xvfb display}"
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
binary=${1:-"$here/../dist/Bloodslide"}
[[ -x "$binary" ]] || { echo "Missing executable: $binary" >&2; exit 2; }
umask 077
tmp=$(mktemp -d /tmp/leaf-dialogs-XXXXXXXX)
pid=''
cleanup() {
    if [[ -n "$pid" ]]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    if [[ -s "$tmp/gtk.log" ]]; then cat "$tmp/gtk.log" >&2; fi
    rm -rf -- "$tmp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp -- "$binary" "$tmp/Bloodslide"
export HOME="$tmp/home" XDG_STATE_HOME="$tmp/state"
export XDG_CACHE_HOME="$HOME/.cache" XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share" XDG_RUNTIME_DIR="$tmp/runtime"
export GDK_BACKEND=x11 GDK_SCALE=1 GDK_DPI_SCALE=1 GTK_THEME=Adwaita
export GSETTINGS_BACKEND=memory NO_AT_BRIDGE=1 LC_ALL=C.UTF-8
unset DBUS_SESSION_BUS_ADDRESS
mkdir -p "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR" "$XDG_CACHE_HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$HOME/shelf/notes"
cd "$HOME"
printf '# Single document\n\nPrivate fixture.\n' > solo.md
printf '# Alder\n\n[Browse Birch](notes/Birch.md)\n' > shelf/Alder.md
printf '# Birch\n\nAn exact specimen.\n' > shelf/notes/Birch.md
"$tmp/Bloodslide" >"$tmp/gtk.log" 2>&1 &
pid=$!

# Match only Bloodslide's own visible windows. No window manager is needed for focus.
window() {
    timeout 10s xdotool search --sync --onlyvisible --all --pid "$pid" --name "$1" | sed -n '1p'
}
expect_title() {
    local title=''
    for ((i=0; i<60; i++)); do
        title=$(xdotool getwindowname "$main")
        if [[ "$title" == "Bloodslide · $1" ]]; then
            echo "OK  $2 → $title"
            sleep .2
            return
        fi
        sleep .1
    done
    echo "Expected $1 after $2, saw $title" >&2
    return 1
}
choose() {
    local dialog width height
    xdotool windowfocus --sync "$main"
    xdotool key "$1"
    dialog=$(window "$2")
    xdotool windowfocus --sync "$dialog"
    sleep .3
    # The private HOME contains only the shelf folder and solo.md.
    xdotool key alt+Home
    sleep .4
    xdotool key "$3"
    sleep .15
    read -r width height < <(xdotool getwindowgeometry --shell "$dialog" |
        awk -F= '$1=="WIDTH"{w=$2} $1=="HEIGHT"{print w,$2}')
    xdotool mousemove --window "$dialog" "$((width-50))" "$((height-22))" click 1
}

main=$(window '^Bloodslide · ')
sleep .3
choose ctrl+o '^打开 Markdown' End
expect_title solo.md 'file picker'
choose ctrl+shift+o '^打开文件夹' Home
expect_title Alder.md 'folder picker'

# Click the rendered Markdown link and return through the first sidebar row.
xdotool windowfocus --sync "$main"
xdotool mousemove --window "$main" 362 218 click 1
expect_title Birch.md 'relative link'
xdotool mousemove --window "$main" 82 218 click 1
expect_title Alder.md 'sidebar'
xdotool key ctrl+k
xdotool type --delay 30 specimen
sleep .4
xdotool key Return
expect_title Birch.md 'full-text search'
xdotool key ctrl+q
for ((i=0; i<50; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep .1; done
if kill -0 "$pid" 2>/dev/null; then echo 'Ctrl+Q failed' >&2; exit 1; fi
wait "$pid"
pid=''
if grep -Eq 'CRITICAL|ERROR' "$tmp/gtk.log"; then exit 1; fi
echo 'Bloodslide native dialog smoke passed'
