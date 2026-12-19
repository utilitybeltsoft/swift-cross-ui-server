#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
bin=.build/debug
if [ ! -x "$bin/GalleryServer" ] || [ ! -x "$bin/GalleryCGI" ]; then
    echo "Build both debug executables with swift test first." >&2
    exit 1
fi
work="$(mktemp -d /tmp/phoenix-hosts.XXXXXX)"
socket="$work/gallery.sock"
server=
export GALLERY_SESSION_DIRECTORY="$work/cgi"

cleanup() {
    if [ -n "$server" ]; then
        kill -TERM "$server" 2>/dev/null || true
        wait "$server" || true
    fi
    rm -rf -- "$work"
}
trap cleanup EXIT

"$bin/GalleryServer" serve --unix-socket "$socket" >"$work/server.log" 2>&1 &
server=$!
for ((i=0; i<100; i++)); do
    if [ -S "$socket" ]; then break; fi
    sleep 0.1
done
if [ ! -S "$socket" ]; then cat "$work/server.log" >&2; exit 1; fi

http=(curl --disable --silent --show-error --max-time 10 --noproxy '*' --unix-socket "$socket" --output /dev/null)
"${http[@]}" --fail --cookie-jar "$work/cookies" http://localhost/
cookie=$(REQUEST_METHOD=GET "$bin/GalleryCGI" | awk -F '[ ;]' '/^Set-Cookie:/ {print $2}')
test -n "$cookie"

# Pad a valid read-only event so only the size changes across requests.
for bytes in 8191 8192 8193; do
    printf -v body '%-*s' "$bytes" '{"action":"","event":"color-scheme","value":"","revision":0,"dark":false}'
    response=$(REQUEST_METHOD=POST HTTP_COOKIE="$cookie" HTTP_X_SWIFTCROSSUI_EVENT=1 \
        CONTENT_LENGTH="$bytes" "$bin/GalleryCGI" < <(printf '%s' "$body"))
    cgi=$(awk 'NR == 1 {print $2}' <<<"$response")
    post=("${http[@]}" --cookie "$work/cookies" --write-out '%{http_code}'
        --header 'Content-Type: application/json' --header 'X-SwiftCrossUI-Event: 1'
        --data-binary "$body" http://localhost/events)
    fixed=$("${post[@]}")
    chunked=$("${post[@]}" --header 'Transfer-Encoding: chunked')
    echo "$bytes bytes, CGI $cgi, Vapor $fixed, chunked Vapor $chunked"
    if [ "$bytes" -le 8192 ]; then
        test "$cgi $fixed $chunked" = "200 200 200"
    else
        test "$cgi $fixed $chunked" = "400 413 413"
    fi
done
