#!/bin/bash
# Build or package GalleryCGI without contacting the deployment host.
set -euo pipefail
umask 022

if [ "$#" -gt 1 ] || [[ ${1:-} == -* ]]; then
    echo "Usage: $0 [path/to/static-linux/GalleryCGI]" >&2
    exit 2
fi

here="$(cd "$(dirname "$0")" && pwd)"
gallery="$(cd "$here/.." && pwd)"
root="$(cd "$gallery/../.." && pwd)"
output="$root/Deploy/Gallery"

if [ "$#" -eq 1 ]; then
    binary=$1
else
    cd "$gallery"
    # Use the setup script's compiler for this build only.
    mac_bin="$HOME/Library/Developer/Toolchains/swift-6.2.4-RELEASE.xctoolchain/usr/bin"
    if [ -x "$mac_bin/swift" ]; then
        export PATH="$mac_bin:$PATH"
    fi
    # Keep the musl patch in a separate SwiftPM checkout. Use the versions
    # from Package.resolved even if a local development override is set.
    unset SWIFTCROSSUI_SOURCE
    scratch="$gallery/.build/linux"
    common=(--scratch-path "$scratch" --disable-automatic-resolution --disable-experimental-prebuilts)
    build=(swift build "${common[@]}" --build-system native --swift-sdk x86_64-swift-linux-musl)
    if ! bin_dir="$("${build[@]}" --show-bin-path)"; then
        echo "On your Mac, run ./Examples/Gallery/Deploy/setup-mac.sh from the repository root." >&2
        exit 1
    fi
    swift package "${common[@]}" resolve
    checkout="$scratch/checkouts/swift-cross-ui"
    patch="$root/Docs/Patches/swiftcrossui-musl.patch"
    if ! git -C "$checkout" apply --reverse --check "$patch" 2>/dev/null; then
        git -C "$checkout" apply "$patch"
    fi
    "${build[@]}" --product GalleryCGI -Xlinker -s
    binary="$bin_dir/GalleryCGI"
fi

if [ ! -f "$binary" ] || [ ! -x "$binary" ] ||
    ! file -Lb "$binary" | grep -Eq 'ELF 64-bit.*x86-64.*statically linked'; then
    echo "Expected a static x86-64 Linux executable at $binary" >&2
    exit 1
fi

# Assemble a complete replacement before touching a prior build.
mkdir -p "$root/Deploy"
stage="$(mktemp -d "$root/Deploy/.gallery-build.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
public="$stage/html/apps/swiftcrossui/web-phoenix-demo"
runtime="$stage/swiftcrossui-phoenix-demo"
mkdir -p "$public" "$runtime"
install -m 700 "$binary" "$runtime/GalleryCGI"
install -m 644 "$here/.htaccess" "$gallery"/Sources/GalleryDemo/{gallery.css,sample.png} \
    "$root"/Sources/ServerBackend/{base.css,browser-runtime.js} "$public/"
cat > "$public/gallery.cgi" <<'WRAPPER'
#!/bin/sh
umask 077
runtime=/home/ut/utilitybelt.software/swiftcrossui-phoenix-demo
export GALLERY_SESSION_DIRECTORY="$runtime/gallery-sessions"
exec "$runtime/GalleryCGI"
WRAPPER
chmod 755 "$public/gallery.cgi"
install -m 755 "$here/deploy.sh" "$stage/deploy.sh"

if [ -L "$output" ] || { [ -e "$output" ] && [ ! -f "$output/deploy.sh" ]; }; then
    echo "Refusing to replace an unrecognized deployment directory at $output" >&2
    exit 1
fi
rsync -rcp --delete-after -- "$stage/" "$output/"
printf 'Built %s\nPreview with "%s/deploy.sh" --dry-run\n' "$output" "$output"
