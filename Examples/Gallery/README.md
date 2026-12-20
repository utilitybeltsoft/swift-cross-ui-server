# SwiftCrossUI Web Phoenix Approach

This package contains the six-pane [live gallery](https://utilitybelt.software/apps/swiftcrossui/web-phoenix-demo/).
Its views and assets are in [Sources/GalleryDemo](Sources/GalleryDemo).
It uses the reusable libraries from the repository root.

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

## Deploy this gallery on the shared Linux host

Run these commands from the **repository root**. The
[build script](Deploy/build-gallery.sh) uses the Swift.org toolchain and
its matching [Static Linux SDK](../../Docs/SwiftServerDeployment.md#build-for-the-server).
Check the installed SDKs with `swift sdk list`. The upload also needs
`rsync` and SSH access to the existing host with a trusted host key.

### Build and inspect

```sh
./Examples/Gallery/Deploy/build-gallery.sh
ls -la Deploy/Gallery/html/apps/swiftcrossui/web-phoenix-demo/
```

The build uses the pinned dependencies and applies the
[musl import patch](../../Docs/Patches/swiftcrossui-musl.patch) in the
dedicated `Examples/Gallery/.build/linux` checkout. It ignores the
development override `SWIFTCROSSUI_SOURCE`. To package a matching static
x86-64 Linux executable you have already built, run
`./Examples/Gallery/Deploy/build-gallery.sh /path/to/GalleryCGI` instead.

Each build refreshes the following Git-ignored folder, removing stale
output. Keep your edits in the source files. Building does not contact
the deployment host.

```text
Deploy/Gallery/
├── deploy.sh
├── html/apps/swiftcrossui/web-phoenix-demo/
│   ├── .htaccess
│   ├── base.css
│   ├── browser-runtime.js
│   ├── gallery.cgi
│   ├── gallery.css
│   └── sample.png
└── swiftcrossui-phoenix-demo/
    └── GalleryCGI
```

The shared stylesheet and browser script come from
[ServerBackend](../../Sources/ServerBackend). The gallery stylesheet and
image come from [GalleryDemo](Sources/GalleryDemo). The build copies
[.htaccess](Deploy/.htaccess) and generates the `gallery.cgi` shell
wrapper that starts the private Swift executable.

### Preview and upload

**Deployment deletes every obsolete file and subdirectory in
`~/html/apps/swiftcrossui/web-phoenix-demo/`**, including hidden files
and old scripts such as `gallery.js`. Keep unrelated content elsewhere.
Preview the changes to the server and check the `*deleting` lines.

```sh
./Deploy/Gallery/deploy.sh --dry-run
```

To upload that same build, run the following command.

```sh
./Deploy/Gallery/deploy.sh
```

The [upload script](Deploy/deploy.sh) verifies the destination and checks
the new executable with a CGI GET using temporary session data. It mirrors
the six public files, then activates the executable. Only the public demo
directory is mirrored. The private `~/swiftcrossui-phoenix-demo/gallery-sessions/`
directory, signing key and saved sessions stay on the server.

For a one-step build and upload, run
`./Examples/Gallery/Deploy/deploy-gallery.sh`. This command also accepts an
existing binary path. Put `--dry-run` first to preview the new build.

Run `./Examples/Gallery/IntegrationTests/deployment.sh` to test the scripts
against disposable local directories without connecting to the server.
