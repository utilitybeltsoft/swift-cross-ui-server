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
mkdir -p "$repo/$gallery/Deploy"
cp "$gallery/Deploy/.htaccess" "$repo/$gallery/Deploy/"
test -x deploy.command
sed -e "s|/home/ut/utilitybelt\\.software|$HOME|g" \
    -e 's/utilitybelt\.software@utilitybelt\.software/gallery.invalid/g' deploy.command > "$repo/deploy.command"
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
if [[ ${args[last]} == gallery.invalid:* ]]; then
    if [[ " $* " == *" --dry-run "* ]]; then
        touch "$TMPDIR/previewed"
    else
        test -e "$TMPDIR/previewed"
    fi
fi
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
chmod +x "$work/bin/"{file,rsync,ssh} "$work/GalleryCGI" "$repo/deploy.command"
export PATH="$work/bin"
cd "$repo"
mkdir -p "$HOME/$public/old" "$HOME/$private/gallery-sessions"
touch "$HOME/$public/"{.obsolete,gallery.js,old/obsolete}
echo wrapper > "$HOME/$public/gallery.cgi"
echo sibling > "$HOME/$public/../other-app"
echo previous > "$HOME/$private/GalleryCGI"
echo private > "$HOME/$private/gallery-sessions/session-cookie.key"
echo saved > "$HOME/$private/gallery-sessions/session.json"
cp -R "$HOME" "$work/before"

./deploy.command --dry-run "$work/GalleryCGI" <<<y > "$work/preview"
grep -q 'gallery.js' "$work/preview"
for asset in .htaccess base.css browser-runtime.js gallery.css gallery.cgi sample.png; do
    test -s "$bundle/$public/$asset"
done
test -x "$bundle/$public/gallery.cgi"
for launcher in "$bundle"/*.sh "$bundle"/*.command; do test ! -e "$launcher"; done
touch "$bundle/$public/gallery.js"
./deploy.command "$work/GalleryCGI" <<<no > "$work/cancelled"
grep -q 'gallery.js' "$work/cancelled"
test ! -e "$bundle/$public/gallery.js"
./deploy.command "$work/GalleryCGI" </dev/null > "$work/eof"
grep -q 'gallery.js' "$work/eof"
test ! -e "$work/smoked"
diff -r "$work/before" "$HOME"

mv Sources/ServerBackend/base.css "$work/base.css"
if ./deploy.command "$work/GalleryCGI" <<<y; then echo 'Missing source accepted' >&2; exit 1; fi
mv "$work/base.css" Sources/ServerBackend/base.css
mv "$HOME/$public" "$work/elsewhere"
ln -s "$work/elsewhere" "$HOME/$public"
if ./deploy.command "$work/GalleryCGI" <<<y; then echo 'Symlinked target accepted' >&2; exit 1; fi
rm "$HOME/$public"
mv "$work/elsewhere" "$HOME/$public"
diff -r "$work/before" "$HOME"
touch "$work/fail"
if ./deploy.command "$work/GalleryCGI" <<<yes; then echo 'Bad CGI accepted' >&2; exit 1; fi
test -f "$work/smoked"
diff -r "$work/before" "$HOME"

rm "$work/fail" "$work/previewed" "$work/smoked"
touch "$bundle/$public/.DS_Store"

# Exercise the default Finder launch with a simulated Mac installer and
# compiler. All downloads, installations and builds stay inside this fixture.
mkdir -p "$work/Xcode Default/bin"
printf '#!/bin/sh\necho "Picked incompatible ld from PATH" >&2\nexit 1\n' > "$work/bin/ld"
printf '#!/bin/sh\nexit 0\n' > "$work/Xcode Default/bin/ld"
chmod +x "$work/bin/ld" "$work/Xcode Default/bin/ld"
cat > "$work/bin/mac-tool" <<'EOF'
#!/bin/bash
set -eu
bin="$HOME/Library/Developer/Toolchains/swift-6.2.4-RELEASE.xctoolchain/usr/bin"
case ${0##*/} in
    uname) echo Darwin ;;
    git) exit 0 ;;
    xcrun)
        case "$*" in
            "--sdk macosx --show-sdk-path") echo "$TMPDIR/MacOSX.sdk" ;;
            "--toolchain XcodeDefault --sdk macosx --find ld") echo "$TMPDIR/Xcode Default/bin/ld" ;;
            *) exit 2 ;;
        esac ;;
    curl)
        while [ "$1" != --output ]; do shift; done
        echo package > "$2" ;;
    pkgutil)
        test -s "$2"
        echo "Developer ID Installer: ${SIGNER:-Swift Open Source} (V9AUD2URP3)" ;;
    installer)
        test "$3 $4" = "-target CurrentUserHomeDirectory"
        mkdir -p "$bin"
        cp "$TMPDIR/bin/mac-tool" "$bin/swift"
        echo installed >> "$TMPDIR/setup" ;;
    swift)
        test "$0" = "$bin/swift" || { echo "Picked Xcode's Swift instead of Swift.org's" >&2; exit 1; }
        if [[ $1 == package || $1 == build ]]; then ld; fi
        case "$1 $2" in
            "sdk list") if [ -f "$TMPDIR/sdk" ]; then cat "$TMPDIR/sdk"; fi ;;
            "sdk install")
                test "$4" = --checksum && test "${#5}" = 64
                echo swift-6.2.4-RELEASE_static-linux-0.1.0 > "$TMPDIR/sdk"
                echo sdk >> "$TMPDIR/setup" ;;
            "package "*) test "${!#}" = resolve ;;
            "build "*)
                if [ "${!#}" = --show-bin-path ]; then
                    echo "$TMPDIR/product"
                else
                    test -f "$TMPDIR/sdk"
                    mkdir -p "$TMPDIR/product"
                    cp "$TMPDIR/GalleryCGI" "$TMPDIR/product/"
                fi ;;
            *) exit 2 ;;
        esac ;;
esac
EOF
chmod +x "$work/bin/mac-tool"
for tool in uname xcrun git curl pkgutil installer; do ln -s mac-tool "$work/bin/$tool"; done
ln -s "$work/bin/mac-tool" "$work/Xcode Default/bin/swift"
cd "$work"
if SIGNER=unknown "$repo/deploy.command" <<<y; then echo 'Bad signature accepted' >&2; exit 1; fi
test ! -e "$work/setup"
test ! -e "$work/previewed"
"$repo/deploy.command" <<<y
test -f "$work/smoked"
"$repo/deploy.command" <<<n > "$work/repeat"
test "$(cat "$work/setup")" = $'installed\nsdk'
test ! -e "$HOME/$public/.DS_Store"
diff -r "$bundle/$public" "$HOME/$public"
test -x "$HOME/$public/gallery.cgi"
test -x "$HOME/$private/GalleryCGI"
CHECK_WRAPPER=1 REQUEST_METHOD=GET "$HOME/$public/gallery.cgi"
cmp "$work/GalleryCGI" "$HOME/$private/GalleryCGI"
cmp "$work/before/$public/../other-app" "$HOME/$public/../other-app"
diff -r "$work/before/$private/gallery-sessions" "$HOME/$private/gallery-sessions"
echo 'Local deployment checks passed.'
