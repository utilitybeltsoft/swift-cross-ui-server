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
page=$(SCRIPT_NAME=/examples/gallery/gallery.cgi REQUEST_METHOD=GET "$bin/GalleryCGI")
grep -q '^Set-Cookie: .*; Path=/examples/gallery/; HttpOnly' <<<"$page"
cookie=$(awk -F '[ ;]' '/^Set-Cookie:/ {print $2}' <<<"$page")
test -n "$cookie"

post=("${http[@]}" --cookie "$work/cookies" --write-out '%{http_code}'
    --header 'Content-Type: application/json' --header 'X-SwiftCrossUI-Event: 1'
    --data-binary "@$work/body" http://localhost/events)

post_cgi() {
    REQUEST_METHOD=POST HTTP_COOKIE="$cookie" HTTP_X_SWIFTCROSSUI_EVENT=1 \
        CONTENT_LENGTH="$1" "$bin/GalleryCGI" < "$work/body"
}

# Pad the same valid event to isolate the inclusive size limit. Use a file
# because the largest body can exceed the platform's argument size limit.
check_limit() {
    local limit=$1 event=$2 bytes cgi fixed chunked
    for bytes in $((limit - 1)) "$limit" $((limit + 1)); do
        printf '%-*s' "$bytes" "$event" > "$work/body"
        cgi=$(post_cgi "$bytes" | awk 'NR == 1 {print $2}')
        fixed=$("${post[@]}")
        chunked=$("${post[@]}" --header 'Transfer-Encoding: chunked')
        echo "$bytes bytes, CGI $cgi, Vapor $fixed, chunked Vapor $chunked"
        if [ "$bytes" -le "$limit" ]; then
            test "$cgi $fixed $chunked" = "200 200 200"
        else
            test "$cgi $fixed $chunked" = "400 413 413"
        fi
    done
}

check_limit 8192 '{"action":"","event":"color-scheme","value":"","revision":0,"dark":false}'

# Open the same editor on both hosts. Reuse a request ID so repeated saves
# for the same revision are acknowledged without running the action again.
button=${page%%Inputs</span>*}
button=${button##*data-action=\"}
printf '{"action":"%s","event":"click","value":"","revision":0,"dark":false}' "${button%%\"*}" > "$work/body"
test "$("${post[@]}")" = 200
page=$(post_cgi "$(wc -c < "$work/body" | tr -d ' ')")
editor=${page#*<textarea }
editor=${editor#*data-action=\"}
printf -v text '%010000d' 0
printf -v edit '{"action":"%s","event":"input","value":"%s","revision":1,"dark":false,"requestID":"C528D828-9A47-43A8-9C54-6B0147C73817"}' "${editor%%\"*}" "$text"
check_limit 131072 "$edit"
