#!/bin/bash
# Exercise the real packager and rsync against a disposable local server tree.
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d /tmp/phoenix-deploy.XXXXXX)
work=$(cd "$work" && pwd -P)
trap 'rm -rf -- "$work"' EXIT
export HOME="$work/home" TMPDIR="$work" REAL_RSYNC="$(type -P rsync)"
repo="$work/repo"
gallery=Examples/Gallery
public=html/apps/swiftcrossui/web-phoenix-demo
private=swiftcrossui-phoenix-demo
bundle="$repo/Deploy/Gallery"

# Rewrite the target in copies only. The test PATH contains no SSH client.
mkdir -p "$work/bin" "$repo/$gallery/Sources/GalleryDemo" "$repo/Sources/ServerBackend"
cp "$gallery"/Sources/GalleryDemo/{gallery.css,sample.png} "$repo/$gallery/Sources/GalleryDemo/"
cp Sources/ServerBackend/{base.css,browser-runtime.js} "$repo/Sources/ServerBackend/"
cp -R "$gallery/Deploy" "$repo/$gallery/"
for script in "$gallery/Deploy/"*.sh; do
    sed -e "s|/home/ut/utilitybelt\\.software|$HOME|g" \
        -e 's/utilitybelt\.software@utilitybelt\.software/gallery.invalid/g' "$script" > "$repo/$script"
done
for tool in cat chmod cmp cp diff dirname grep install ln mkdir mktemp mv rm sh touch; do
    ln -s "$(type -P "$tool")" "$work/bin/$tool"
done
cat > "$work/bin/ssh" <<'EOF'
#!/bin/bash
set -eu
while [[ $1 == -o ]]; do shift 2; done
[[ $1 == gallery.invalid ]]
shift
cd "$HOME"
exec /bin/sh -c "$*"
EOF
cat > "$work/bin/rsync" <<'EOF'
#!/bin/bash
set -eu
args=("$@")
last=$(( $# - 1 ))
dest=${args[last]#gallery.invalid:}
[[ $dest == "$TMPDIR/"* && $dest != */../* ]]
args[last]=$dest
exec "$REAL_RSYNC" "${args[@]}"
EOF
cat > "$work/bin/file" <<'EOF'
#!/bin/sh
echo 'ELF 64-bit LSB executable, x86-64, statically linked'
EOF
cat > "$work/GalleryCGI" <<'EOF'
#!/bin/sh
set -eu
test "$REQUEST_METHOD" = GET
if [ "${CHECK_WRAPPER:-}" = 1 ]; then
    test "$GALLERY_SESSION_DIRECTORY" = "$HOME/swiftcrossui-phoenix-demo/gallery-sessions"
    exit
fi
test "$GALLERY_SESSION_DIRECTORY" != "$HOME/swiftcrossui-phoenix-demo/gallery-sessions"
echo checked > "$TMPDIR/smoked"
test ! -e "$TMPDIR/fail"
printf 'Status: 200 OK\r\n\r\nTry this button\n'
EOF
chmod +x "$work/bin/"{file,rsync,ssh} "$work/GalleryCGI"
export PATH="$work/bin"
cd "$repo"
"$gallery/Deploy/build-gallery.sh" "$work/GalleryCGI"
touch "$bundle/$public/gallery.js"
"$gallery/Deploy/build-gallery.sh" "$work/GalleryCGI"
test ! -e "$bundle/$public/gallery.js"
for asset in .htaccess base.css browser-runtime.js gallery.css gallery.cgi sample.png; do
    test -s "$bundle/$public/$asset"
done
test -x "$bundle/$public/gallery.cgi"

mkdir -p "$HOME/$public/old" "$HOME/$private/gallery-sessions"
touch "$HOME/$public/"{.obsolete,gallery.js,old/obsolete}
echo wrapper > "$HOME/$public/gallery.cgi"
echo sibling > "$HOME/$public/../other-app"
echo previous > "$HOME/$private/GalleryCGI"
echo private > "$HOME/$private/gallery-sessions/session-cookie.key"
echo saved > "$HOME/$private/gallery-sessions/session.json"
cp -R "$HOME" "$work/before"

"$gallery/Deploy/deploy-gallery.sh" --dry-run "$work/GalleryCGI" > "$work/preview"
grep -q 'gallery.js' "$work/preview"
cd "$bundle"
./deploy.sh --dry-run > "$work/preview"
grep -q 'gallery.js' "$work/preview"
test ! -e "$work/smoked"
diff -r "$work/before" "$HOME"
mv "$public/base.css" "$work/base.css"
if ./deploy.sh; then echo 'Incomplete bundle accepted' >&2; exit 1; fi
mv "$work/base.css" "$public/base.css"
mv "$HOME/$public" "$work/elsewhere"
ln -s "$work/elsewhere" "$HOME/$public"
if ./deploy.sh; then echo 'Symlinked target accepted' >&2; exit 1; fi
rm "$HOME/$public"
mv "$work/elsewhere" "$HOME/$public"
diff -r "$work/before" "$HOME"
touch "$work/fail"
if ./deploy.sh; then echo 'Bad CGI accepted' >&2; exit 1; fi
test -f "$work/smoked"
diff -r "$work/before" "$HOME"

rm "$work/fail"
touch "$public/.DS_Store"
./deploy.sh
rm "$public/.DS_Store"
diff -r "$public" "$HOME/$public"
test -x "$HOME/$public/gallery.cgi"
test -x "$HOME/$private/GalleryCGI"
CHECK_WRAPPER=1 REQUEST_METHOD=GET "$HOME/$public/gallery.cgi"
cmp "$work/GalleryCGI" "$HOME/$private/GalleryCGI"
cmp "$work/before/$public/../other-app" "$HOME/$public/../other-app"
diff -r "$work/before/$private/gallery-sessions" "$HOME/$private/gallery-sessions"
echo 'Local deployment checks passed.'
