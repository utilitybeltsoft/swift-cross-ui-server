#!/bin/bash
# Run once on the Mac used to build the gallery. No server access is needed.
set -euo pipefail

if [ "$(uname -s)" != Darwin ] || [ "$#" -ne 0 ]; then
    echo "Run ./Examples/Gallery/Deploy/setup-mac.sh on your Mac." >&2
    exit 2
fi
if ! xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1; then
    echo "Run xcode-select --install, click Install, then repeat step 1." >&2
    exit 1
fi

release=swift-6.2.4-RELEASE
base=https://download.swift.org/swift-6.2.4-release
toolchain="$HOME/Library/Developer/Toolchains/$release.xctoolchain"
sdk="${release}_static-linux-0.1.0"
# Swift.org release metadata for Swift 6.2.4, platform static-sdk.
checksum=24bdf84495dd31a6de2eb679647c1982b747bfbfe1a2060c779d84dcecd902a4

if [ ! -x "$toolchain/usr/bin/swift" ]; then
    echo "Downloading Swift 6.2.4 for your Mac account..."
    work="$(mktemp -d "${TMPDIR:-/tmp}/gallery-swift.XXXXXXXX")"
    trap 'rm -rf -- "$work"' EXIT
    package="$work/$release-osx.pkg"
    curl --fail --location --retry 3 --progress-bar --proto '=https' \
        --output "$package" "$base/xcode/$release/$release-osx.pkg"
    if ! signature="$(pkgutil --check-signature "$package")" ||
        [[ "$signature" != *"Developer ID Installer: Swift Open Source (V9AUD2URP3)"* ]]; then
        echo "Could not verify the Swift installer. Installation stopped." >&2
        exit 1
    fi
    installer -pkg "$package" -target CurrentUserHomeDirectory
fi

if [ ! -x "$toolchain/usr/bin/swift" ]; then
    echo "Swift installation did not finish. Expected Swift in $toolchain/usr/bin." >&2
    exit 1
fi
export PATH="$toolchain/usr/bin:$PATH"
installed="$(swift sdk list)"
if ! grep -Fxq "$sdk" <<< "$installed"; then
    echo "Installing the matching Linux build tools..."
    swift sdk install "$base/static-sdk/$release/$sdk.artifactbundle.tar.gz" --checksum "$checksum"
fi

cd "$(dirname "$0")/.."
swift build --build-system native --swift-sdk x86_64-swift-linux-musl --show-bin-path >/dev/null
echo "Setup complete. Continue with step 2."
