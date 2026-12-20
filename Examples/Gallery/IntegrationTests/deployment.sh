#!/bin/bash
# Exercise the real packager in a disposable local tree.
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

# Run the launcher unchanged. The test PATH contains no SSH client.
mkdir -p "$work/bin" "$repo/$gallery/Sources/GalleryDemo" "$repo/Sources/ServerBackend"
cp "$gallery"/Sources/GalleryDemo/{gallery.css,sample.png} "$repo/$gallery/Sources/GalleryDemo/"
cp Sources/ServerBackend/{base.css,browser-runtime.js} "$repo/Sources/ServerBackend/"
mkdir -p "$repo/$gallery/Deploy"
cp "$gallery/Deploy/.htaccess" "$repo/$gallery/Deploy/"
test -x deploy.command
cp deploy.command "$repo/"
for tool in cat chmod cmp cp dirname grep install ln mkdir mktemp mv rm sh touch; do
    ln -s "$(type -P "$tool")" "$work/bin/$tool"
done
cat > "$work/bin/ssh" <<'EOF'
#!/bin/sh
touch "$TMPDIR/remote"
echo "Unexpected SSH call" >&2
exit 1
EOF
cat > "$work/bin/rsync" <<'EOF'
#!/bin/bash
set -eu
if [[ "$*" == *:* || ${!#} != "$TMPDIR/"* || ${!#} == */../* ]]; then
    touch "$TMPDIR/remote"
    echo "Unexpected rsync destination" >&2
    exit 1
fi
exec "$REAL_RSYNC" "$@"
EOF
cat > "$work/bin/file" <<'EOF'
#!/bin/sh
echo 'ELF 64-bit LSB executable, x86-64, statically linked'
EOF
cat > "$work/GalleryCGI" <<'EOF'
#!/bin/sh
set -eu
test "$REQUEST_METHOD" = GET
test "$GALLERY_SESSION_DIRECTORY" = "$CHECK_WRAPPER"
EOF
chmod +x "$work/bin/"{file,rsync,ssh} "$work/GalleryCGI"
export PATH="$work/bin"
cd "$repo"
mkdir -p "$HOME"
./deploy.command "$work/GalleryCGI" <<<yes
for asset in .htaccess base.css browser-runtime.js gallery.css gallery.cgi sample.png; do
    test -s "$bundle/$public/$asset"
done
test -x "$bundle/$public/gallery.cgi"
test -x "$bundle/$private/GalleryCGI"
cmp "$work/GalleryCGI" "$bundle/$private/GalleryCGI"
for launcher in "$bundle"/*.sh "$bundle"/*.command; do test ! -e "$launcher"; done
touch "$bundle/$public/gallery.js" "$bundle/$public/.DS_Store"
./deploy.command "$work/GalleryCGI" <<<yes
test ! -e "$bundle/$public/gallery.js"
test ! -e "$bundle/$public/.DS_Store"

# An incomplete build must leave the previous bundle in place.
mv Sources/ServerBackend/base.css "$work/base.css"
if ./deploy.command "$work/GalleryCGI"; then echo 'Missing source accepted' >&2; exit 1; fi
cmp "$work/base.css" "$bundle/$public/base.css"
mv "$work/base.css" Sources/ServerBackend/base.css

# Check both relative and absolute invocation after moving the bundle.
mv "$bundle" "$work/Relocated site"
(
    cd "$work"
    export REQUEST_METHOD=GET CHECK_WRAPPER="$work/Relocated site/$private/gallery-sessions"
    "./Relocated site/$public/gallery.cgi"
    unset HOME
    "$work/Relocated site/$public/gallery.cgi"
)

mkdir "$bundle"
echo keep > "$bundle/unrelated"
if ./deploy.command "$work/GalleryCGI"; then echo 'Unrecognized output accepted' >&2; exit 1; fi
grep -qx keep "$bundle/unrelated"
mv "$bundle" "$work/Unrelated"
ln -s "$work/Relocated site" "$bundle"
if ./deploy.command "$work/GalleryCGI"; then echo 'Symlinked output accepted' >&2; exit 1; fi
test -L "$bundle"
rm "$bundle"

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
test ! -e "$bundle"
"$repo/deploy.command" <<<yes
test -x "$bundle/$private/GalleryCGI"
"$repo/deploy.command" </dev/null
test "$(cat "$work/setup")" = $'installed\nsdk'
test ! -e "$work/remote"
echo 'Local deployment checks passed.'
