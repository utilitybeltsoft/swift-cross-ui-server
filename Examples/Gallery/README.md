# SwiftCrossUI Web Phoenix Approach

This package contains the six-pane [live gallery](https://utilitybelt.software/apps/swiftcrossui/web-phoenix-demo/).
Its views and assets are in [Sources/GalleryDemo](Sources/GalleryDemo).
It uses the reusable libraries from the repository root.

## Deploy this gallery on the shared Linux host

Double-click **deploy.command** in the `phoenix-approach` folder in Finder.
It installs any missing Swift build tools, builds the gallery, and previews
the server changes. The first run may download about 2 GB.

Review the lines marked `*deleting`. Type **y** and press Return to publish,
or press Return alone to cancel. Cleanup applies only to the public demo
folder. Your saved sessions and signing key stay private.

## Run locally

The gallery uses Swift tools 6.2 and has been tested on macOS with Swift
6.2.4. SwiftPM fetches SwiftCrossUI 0.11.0 automatically. Run the following
command from this directory.

```sh
swift run --build-system native --disable-experimental-prebuilts GalleryServer
```

Open [the local gallery](http://127.0.0.1:8781/). Run
`swift test --build-system native --disable-experimental-prebuilts` here
to check gallery interactions, session isolation, and stale requests.

Both hosts allow up to 128 KiB for `input` and `submit` events and 8,192
bytes for other events, including JSON metadata. Individual controls also
enforce their [text limits](../../README.md#text-length). After the debug build, run
`bash IntegrationTests/event-limits.sh` to check CGI and both fixed-length
and chunked Vapor requests. The test uses curl and a private Unix socket.

## Follow a request

[GalleryServer.swift](Sources/GalleryServer/GalleryServer.swift) starts
Vapor and handles events at `/events`.
[GalleryCGI.swift](Sources/GalleryCGI/GalleryCGI.swift) uses the shared
CGI handler. Apache runs it through the generated `gallery.cgi` wrapper
on the public host.

Both wire up [GallerySession.swift](Sources/GalleryDemo/GallerySession.swift),
which supplies the state and view to the shared session handler.
For example, the [Button editor](Sources/GalleryDemo/ButtonStyleEditor.swift)
binds its Corner radius slider to a Swift setting. The browser sends
the slider value, the backend invokes the Swift callback, and the browser
applies the resulting HTML. The gallery's sample password field sends
only a character count. Session snapshots expire 24 hours after the
last successful edit. The local Vapor server also removes its temporary
session directory on graceful shutdown. The CGI host keeps its session
directory across requests and deployments.

Both hosts use the default [snapshot limits](../../README.md#snapshot-storage)
of 1 MiB per session and 64 MiB across all saved sessions. To change these
limits for the gallery, set `maximumSnapshotBytes` and `maximumStorageBytes`
in [GallerySession.open](Sources/GalleryDemo/GallerySession.swift) before
building. Deploy the matching browser script with the executable to show
visitors a specific message when a save exceeds either limit.
