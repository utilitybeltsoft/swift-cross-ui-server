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
entry points and the shared Linux host's deployment steps.
