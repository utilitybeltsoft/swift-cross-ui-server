#!/bin/bash
set -euo pipefail

if [ "$#" -ne 1 ]; then
    printf 'Usage: %s /path/to/static-linux/GalleryCGI\n' "$0" >&2
    exit 2
fi

binary="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$(dirname "$0")/.."
test -x "$binary"
file "$binary" | grep -E 'ELF 64-bit.*x86-64.*statically linked'

host=utilitybelt.software@utilitybelt.software
ssh_options=(-o BatchMode=yes -o StrictHostKeyChecking=yes)
ssh_command='ssh -o BatchMode=yes -o StrictHostKeyChecking=yes'
remote_home="$(ssh "${ssh_options[@]}" "$host" 'printf "%s" "$HOME"')"
test "$remote_home" = /home/ut/utilitybelt.software
runtime="$remote_home/swiftcrossui-phoenix-demo"
public="$remote_home/html/apps/swiftcrossui/web-phoenix-demo"

ssh "${ssh_options[@]}" "$host" '
    set -eu
    umask 077
    mkdir -p "$HOME/swiftcrossui-phoenix-demo/gallery-sessions"
    test -d "$HOME/html/apps/swiftcrossui/web-phoenix-demo"
'
rsync -rtz --chmod=F700 -e "$ssh_command" -- "$binary" "$host:$runtime/GalleryCGI.new"
ssh "${ssh_options[@]}" "$host" '
    set -eu
    runtime="$HOME/swiftcrossui-phoenix-demo"
    output=$(GALLERY_SESSION_DIRECTORY="$runtime/gallery-sessions" REQUEST_METHOD=GET "$runtime/GalleryCGI.new")
    printf "%s\n" "$output" | grep -q "Try this button"
'

stage="$(mktemp -d /tmp/phoenix-gallery.XXXXXX)"
trap 'rm -rf -- "$stage"' EXIT
cp Sources/GalleryDemo/{gallery.css,sample.png} ../../Sources/ServerBackend/{base.css,browser-runtime.js} "$stage/"
cat > "$stage/gallery.cgi" <<WRAPPER
#!/bin/sh
umask 077
export GALLERY_SESSION_DIRECTORY='$runtime/gallery-sessions'
exec '$runtime/GalleryCGI'
WRAPPER
chmod 755 "$stage/gallery.cgi"
rsync -rltz --delay-updates -e "$ssh_command" -- "$stage/" "$host:$public/"
ssh "${ssh_options[@]}" "$host" '
    set -eu
    runtime="$HOME/swiftcrossui-phoenix-demo"
    mv "$runtime/GalleryCGI.new" "$runtime/GalleryCGI"
'
rsync -rtz -e "$ssh_command" -- Deploy/.htaccess "$host:$public/.htaccess"
