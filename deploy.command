#!/bin/bash
# Double-click this file in Finder to build, preview and publish the gallery.
set -euo pipefail
umask 022

root="$(cd "$(dirname "$0")" && pwd)"
gallery="$root/Examples/Gallery"
output="$root/Deploy/Gallery"
public=html/apps/swiftcrossui/web-phoenix-demo
runtime=swiftcrossui-phoenix-demo
host=utilitybelt.software@utilitybelt.software
home=/home/ut/utilitybelt.software
ssh_options=(-o BatchMode=yes -o StrictHostKeyChecking=yes)
ssh_command="ssh ${ssh_options[*]}"

preview_only=false
if [ "${1:-}" = --dry-run ]; then
    preview_only=true
    shift
fi
if [ "$#" -gt 1 ] || [[ ${1:-} == -* ]]; then
    echo "Usage: $0 [--dry-run] [path/to/static-linux/GalleryCGI]" >&2
    exit 2
fi

mkdir -p "$root/Deploy"
work="$(mktemp -d "$root/Deploy/.gallery-build.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT

prepare_mac() {
    local release=swift-6.2.4-RELEASE
    local base=https://download.swift.org/swift-6.2.4-release
    local toolchain="$HOME/Library/Developer/Toolchains/$release.xctoolchain"
    local sdk="${release}_static-linux-0.1.0"
    local checksum=24bdf84495dd31a6de2eb679647c1982b747bfbfe1a2060c779d84dcecd902a4
    local package="$work/$release-osx.pkg" signature installed linker

    if ! xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1; then
        xcode-select --install
        read -r -p "Click Install in the Mac dialog. Press Return here when it finishes. "
        xcrun --sdk macosx --show-sdk-path >/dev/null
    fi

    if [ ! -x "$toolchain/usr/bin/swift" ]; then
        echo "Installing Swift 6.2.4 for your Mac account..."
        curl --fail --location --retry 3 --progress-bar --proto '=https' \
            --output "$package" "$base/xcode/$release/$release-osx.pkg"
        if ! signature="$(pkgutil --check-signature "$package")" ||
            [[ "$signature" != *"Developer ID Installer: Swift Open Source (V9AUD2URP3)"* ]]; then
            echo "Could not verify the Swift installer. Installation stopped." >&2
            exit 1
        fi
        installer -pkg "$package" -target CurrentUserHomeDirectory
        test -x "$toolchain/usr/bin/swift"
        rm -f -- "$package"
    fi

    # SwiftPM links package manifests and build tools on the Mac. Keep Swift's
    # Linux tools first, then use the SDK's linker ahead of any other ld.
    linker="$(xcrun --toolchain XcodeDefault --sdk macosx --find ld)"
    test -x "$linker"
    export PATH="$toolchain/usr/bin:${linker%/*}:$PATH"
    installed="$(swift sdk list)"
    if ! grep -Fxq "$sdk" <<< "$installed"; then
        echo "Installing the matching Linux build tools..."
        swift sdk install "$base/static-sdk/$release/$sdk.artifactbundle.tar.gz" --checksum "$checksum"
    fi
}

build_gallery() {
    local scratch="$gallery/.build/linux"
    local checkout="$scratch/checkouts/swift-cross-ui"
    local patch="$root/Docs/Patches/swiftcrossui-musl.patch"
    local common=(--package-path "$gallery" --scratch-path "$scratch"
        --disable-automatic-resolution --disable-experimental-prebuilts)
    local build=(swift build "${common[@]}" --build-system native --swift-sdk x86_64-swift-linux-musl)
    local bin_dir

    echo "Building the gallery. The first build may take several minutes."
    # Apply the Linux patch only to the build's private checkout.
    unset SWIFTCROSSUI_SOURCE
    bin_dir="$("${build[@]}" --show-bin-path)"
    swift package "${common[@]}" --quiet resolve
    if ! git -C "$checkout" apply --reverse --check "$patch" 2>/dev/null; then
        git -C "$checkout" apply "$patch"
    fi
    "${build[@]}" --quiet --product GalleryCGI -Xlinker -s
    binary="$bin_dir/GalleryCGI"
}

package_gallery() {
    local stage="$work/files" site="$work/files/$public" name
    if [ ! -f "$binary" ] || [ ! -x "$binary" ] ||
        ! file -Lb "$binary" | grep -Eq 'ELF 64-bit.*x86-64.*statically linked'; then
        echo "Expected a static x86-64 Linux executable at $binary" >&2
        exit 1
    fi

    mkdir -p "$site" "$stage/$runtime"
    install -m 700 "$binary" "$stage/$runtime/GalleryCGI"
    install -m 644 "$gallery/Deploy/.htaccess" "$gallery"/Sources/GalleryDemo/{gallery.css,sample.png} \
        "$root"/Sources/ServerBackend/{base.css,browser-runtime.js} "$site/"
    cat > "$site/gallery.cgi" <<WRAPPER
#!/bin/sh
umask 077
export GALLERY_SESSION_DIRECTORY='$home/$runtime/gallery-sessions'
exec '$home/$runtime/GalleryCGI'
WRAPPER
    chmod 755 "$site/gallery.cgi"
    for name in .htaccess base.css browser-runtime.js gallery.cgi gallery.css sample.png; do
        if [ ! -s "$site/$name" ]; then
            echo "Missing or empty gallery file: $name" >&2
            exit 1
        fi
    done

    # Keep an inspectable local copy. Upload only the freshly assembled files,
    # so edits or a second build during the preview cannot change this upload.
    if [ -L "$output" ] || { [ -e "$output" ] && [ ! -f "$output/$public/gallery.cgi" ]; }; then
        echo "Refusing to replace an unrecognized deployment folder at $output" >&2
        exit 1
    fi
    rsync -rcp --delete-after -- "$stage/" "$output/"
    echo "Built $output"
}

check_destination() {
    ssh "${ssh_options[@]}" "$host" sh -s -- "$home" "$public" "$runtime" <<'CHECK'
        set -eu
        test "$HOME" = "$1"
        test "$2" = html/apps/swiftcrossui/web-phoenix-demo
        cd "$HOME/$2"
        test "$(pwd -P)" = "$HOME/$2"
        test ! -L "$HOME/$3"
CHECK
}

mirror_public() {
    # This is the only remote directory where obsolete files are deleted.
    rsync -rcptzi --delay-updates --delete-after "$@" -e "$ssh_command" -- \
        "$work/files/$public/" "$host:$home/$public/"
}

publish_gallery() {
    # Recheck after the prompt. Never mirror the private runtime directory.
    check_destination
    ssh "${ssh_options[@]}" "$host" '
        set -eu
        umask 077
        mkdir -p "$HOME/swiftcrossui-phoenix-demo/gallery-sessions"
    '
    rsync -cptz -e "$ssh_command" -- "$work/files/$runtime/GalleryCGI" "$host:$home/$runtime/GalleryCGI.new"
    ssh "${ssh_options[@]}" "$host" sh -s -- "$runtime" <<'SMOKE'
        set -eu
        umask 077
        runtime="$HOME/$1"
        probe="$(mktemp -d "$runtime/.smoke.XXXXXXXX")"
        trap 'rm -rf -- "$probe"' EXIT
        if ! output=$(GALLERY_SESSION_DIRECTORY="$probe" REQUEST_METHOD=GET "$runtime/GalleryCGI.new") ||
            ! printf "%s\n" "$output" | grep -q "Try this button"; then
            rm -f -- "$runtime/GalleryCGI.new"
            echo "The new gallery failed its test. The current gallery is unchanged." >&2
            exit 1
        fi
SMOKE
    mirror_public
    ssh "${ssh_options[@]}" "$host" '
        set -eu
        cd "$HOME/swiftcrossui-phoenix-demo"
        mv GalleryCGI.new GalleryCGI
    '
    echo "Gallery deployed."
}

if [ "$#" -eq 1 ]; then
    binary=$1
else
    if [ "$(uname -s)" = Darwin ]; then prepare_mac; fi
    build_gallery
fi
package_gallery
check_destination
echo "Proposed changes on utilitybelt.software. Lines marked *deleting will be removed."
rsync -cptzi --dry-run -e "$ssh_command" -- "$work/files/$runtime/GalleryCGI" "$host:$home/$runtime/GalleryCGI"
mirror_public --dry-run
if [ "$preview_only" = true ]; then
    echo "Preview complete. No server files changed."
    exit 0
fi

printf 'Update the gallery on utilitybelt.software? [y/N] '
if read -r answer && [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]; then
    publish_gallery
else
    echo "Cancelled. No server files changed."
fi
