# Building and hosting a Swift server executable

The starting point is a Swift package with an executable product, such as
`MyServer`. The executable can use any Swift libraries that support its
target platform.

## Build for the server

If you build on the same operating system and processor architecture as
the server, use its native Swift toolchain.

```sh
swift build -c release --product MyServer
swift build -c release --show-bin-path
```

For a Linux deployment from a Mac, use the Swift.org toolchain and the
matching Static Linux SDK on the build machine. Pick the SDK target that
matches the server processor. This example targets x86-64 Linux. For an
ARM64 Linux server, use `aarch64-swift-linux-musl`.
[Swift Static Linux SDK guide](https://www.swift.org/documentation/articles/static-linux-getting-started.html)

```sh
swift build -c release --swift-sdk x86_64-swift-linux-musl --product MyServer
swift build -c release --swift-sdk x86_64-swift-linux-musl --show-bin-path
```

Copy the executable to the server along with any files the app needs at
runtime, such as templates, static assets, or SwiftPM resource bundles.
Run it on the target host as part of verification. A typical package
uses the same build commands for a native macOS or Windows executable
with the corresponding Swift toolchain and compatible dependencies.
[Swift installation guides](https://www.swift.org/install/)

## Choose how requests reach the program

| What the host allows | How to run the app |
| --- | --- |
| A persistent HTTP server | Run the executable as a service. Configure the host's web server to forward requests to it when needed. Vapor is one Swift HTTP server option. |
| CGI executables | Configure the web server to launch a CGI-compatible executable or a wrapper script for each request. Save session state somewhere the next request can read. |
| Static files | Publish HTML, CSS, JavaScript, or a browser WASM bundle. An app that processes requests in Swift needs a separate host that can run the executable. |

Keep private state and configuration outside the directory that serves
public files. Your hosting provider determines which executable formats
and process models it supports.

## Use this repository with a SwiftCrossUI web app

The `ServerBackend` product connects SwiftCrossUI views to HTML and
browser events. The optional `ServerHosting` product includes file-backed
sessions and a CGI adapter. Its file-locking implementation is verified
on macOS and Linux. To use another storage mechanism, implement
`BrowserSessionHandling` and connect it to CGI or to your own HTTP server.
The [custom session handler guide](../README.md#custom-session-handlers)
covers the signing key, event methods and HTTP host changes.

See the [gallery package](../Examples/Gallery/README.md) for the executable
entry points and the gallery's deployment instructions.

## Gallery build details

Double-click **deploy.command** in the repository root to build the gallery
locally. It installs Swift 6.2.4 and its
matching Linux SDK for the current Mac account if needed. It checks the
installer signature and SDK checksum and leaves the shell profile alone.

The build uses the pinned dependencies, ignores `SWIFTCROSSUI_SOURCE`, and
applies the [musl patch](Patches/swiftcrossui-musl.patch) only to the
checkout in `Examples/Gallery/.build/linux`.

Each build refreshes the following Git-ignored folder, removing stale
output. Keep edits in the source files.

```text
Deploy/Gallery/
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
[ServerBackend](../Sources/ServerBackend). The gallery stylesheet and
image come from [GalleryDemo](../Examples/Gallery/Sources/GalleryDemo). The build copies
[.htaccess](../Examples/Gallery/Deploy/.htaccess) and generates the `gallery.cgi` shell
wrapper that starts the private Swift executable.

## Upload the gallery

The build stops on your Mac. Start in `Deploy/Gallery/` and update only
these two folders on the server. Neither parent folder needs write access.

1. **Private** — Copy `swiftcrossui-phoenix-demo/GalleryCGI` into
   `~/swiftcrossui-phoenix-demo/`. Replace only that executable and keep its
   permissions at `0700`. Leave `gallery-sessions/` in place. It holds the
   signing key and saved sessions.
2. **Public** — Copy the contents of `html/apps/swiftcrossui/web-phoenix-demo/`
   into `~/html/apps/swiftcrossui/web-phoenix-demo/`. Include the hidden
   `.htaccess` file and keep `gallery.cgi` executable (`0755`). Remove obsolete
   files only inside this public demo folder.

The generated `gallery.cgi` finds the private folder by walking up from the
public folder. If your host stores the public files elsewhere and links
them into your home folder, that lookup can fail. Have your uploader set
`runtime` in the upload copy of `gallery.cgi` to the full server path of
`swiftcrossui-phoenix-demo`. Keep the local build unchanged.

The CGI reads `SCRIPT_NAME` to scope the cookie to the gallery's URL directory.
