#!/bin/bash
# Copied into the generated folder. Only the public gallery is a mirror.
set -euo pipefail

if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != --dry-run ]; }; then
    echo "Usage: $0 [--dry-run]" >&2
    exit 2
fi
cd "$(dirname "$0")"
public=html/apps/swiftcrossui/web-phoenix-demo
runtime=swiftcrossui-phoenix-demo
binary="$runtime/GalleryCGI"
assets=(.htaccess base.css browser-runtime.js gallery.cgi gallery.css sample.png)

# An incomplete or misplaced bundle must never be a source for deletion.
if [ ! -f "$binary" ] || [ ! -x "$binary" ] || [ -L "$binary" ] ||
    ! file -Lb "$binary" | grep -Eq 'ELF 64-bit.*x86-64.*statically linked'; then
    echo "Missing or invalid Linux executable at $binary" >&2
    exit 1
fi
includes=()
for name in "${assets[@]}"; do
    if [ ! -f "$public/$name" ] || [ ! -s "$public/$name" ] || [ -L "$public/$name" ]; then
        echo "Missing or invalid deployment file at $public/$name" >&2
        exit 1
    fi
    includes+=("--include=/$name")
done
test -x "$public/gallery.cgi"

host=utilitybelt.software@utilitybelt.software
home=/home/ut/utilitybelt.software
ssh_options=(-o BatchMode=yes -o StrictHostKeyChecking=yes)
ssh_command='ssh -o BatchMode=yes -o StrictHostKeyChecking=yes'
# Check the exact directory that will receive --delete-after.
ssh "${ssh_options[@]}" "$host" sh -s -- "$home" "$public" "$runtime" <<'CHECK'
    set -eu
    test "$HOME" = "$1"
    test "$2" = html/apps/swiftcrossui/web-phoenix-demo
    cd "$HOME/$2"
    test "$(pwd -P)" = "$HOME/$2"
    test ! -L "$HOME/$3"
CHECK

# Keep the active executable and all private server state out of --delete.
if [ "$#" -eq 1 ]; then
    rsync -cptzi --dry-run -e "$ssh_command" -- "$binary" "$host:$home/$binary"
else
    ssh "${ssh_options[@]}" "$host" '
        set -eu
        umask 077
        mkdir -p "$HOME/swiftcrossui-phoenix-demo/gallery-sessions"
    '
    rsync -cptzi -e "$ssh_command" -- "$binary" "$host:$home/$binary.new"
    ssh "${ssh_options[@]}" "$host" sh -s -- "$runtime" <<'SMOKE'
        set -eu
        umask 077
        runtime="$HOME/$1"
        probe="$(mktemp -d "$runtime/.smoke.XXXXXXXX")"
        trap 'rm -rf -- "$probe"' EXIT
        if ! output=$(GALLERY_SESSION_DIRECTORY="$probe" REQUEST_METHOD=GET "$runtime/GalleryCGI.new") ||
            ! printf "%s\n" "$output" | grep -q "Try this button"; then
            rm -f -- "$runtime/GalleryCGI.new"
            echo "CGI smoke test failed. The current gallery is unchanged." >&2
            exit 1
        fi
SMOKE
fi

# Include the hidden Apache configuration in the same transfer. The allowlist
# keeps local extras such as Finder metadata off the server.
rsync -rcptzi --delay-updates --delete-after --delete-excluded \
    "${includes[@]}" --exclude='*' "$@" -e "$ssh_command" -- "$public/" "$host:$home/$public/"

if [ "$#" -eq 0 ]; then
    ssh "${ssh_options[@]}" "$host" '
        set -eu
        cd "$HOME/swiftcrossui-phoenix-demo"
        mv GalleryCGI.new GalleryCGI
    '
    echo "Gallery deployed."
else
    echo "Preview complete. No server files changed."
fi
