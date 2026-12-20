#!/bin/bash
# One-step build and upload, including the original prebuilt binary interface.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
preview=
if [ "${1:-}" = --dry-run ]; then
    preview=--dry-run
    shift
fi
"$here/build-gallery.sh" "$@"
exec "$here/../../../Deploy/Gallery/deploy.sh" ${preview:+"$preview"}
