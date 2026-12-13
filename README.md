# SwiftCrossUI server counter

This prototype runs a SwiftCrossUI counter in a native Swift server. The first
HTTP response contains the button and count as HTML. The browser runs a small
JavaScript file that sends button clicks to the server and replaces the counter
with the updated HTML. Without JavaScript, the same button submits a form and
redirects back to the counter.

## Run locally

The package expects the upstream SwiftCrossUI source in the sibling folder
`../swift-cross-ui-main`. Use Swift 6.4 to match the toolchain used for the
prototype.

```sh
swift run --build-system native CounterServer
```

Open [http://127.0.0.1:8780/](http://127.0.0.1:8780/). The server binds to
localhost by default. Counts live in memory, one per browser session, and reset
when the server restarts.

## Follow a click through the code

1. [CounterView](Sources/CounterDemo/CounterView.swift) defines the
   SwiftCrossUI button and its `@State` counter.
2. [HTMLBackend](Sources/ServerBackend/HTMLBackend.swift) gives SwiftCrossUI
   server-side widgets. [HTMLWidget](Sources/ServerBackend/HTMLWidget.swift)
   writes the HTML and gives each button an ID.
3. [The browser script](Sources/CounterDemo/counter.js) sends the button ID to
   [the server route](Sources/CounterServer/CounterServer.swift). The route
   looks up the view graph for the browser's session.
4. [ServerView](Sources/ServerBackend/ServerView.swift) calls the registered
   Swift action and commits the SwiftCrossUI view graph before returning the
   HTML for the current count.

The prototype implements the backend operations exercised by `VStack`,
`Text`, and `Button`. SwiftCrossUI computes the view graph, while the browser
lays out the generated HTML in normal document flow. The server keeps the
graphs on the main actor so updates run serially.

Run `swift test --build-system native` to verify the render and button action,
including repeated updates through the change from one to two digits.

## Shared-hosting demo

Open the [live server counter](https://utilitybelt.software/apps/swiftcrossui/web-phoenix-demo/).

[CounterCGI](Sources/CounterCGI/CounterCGI.swift) is a second entry point for
hosts that run programs per HTTP request. It uses the same counter, HTML
backend, and JavaScript as the local Vapor app. The host starts the Swift
executable for each request. The executable restores the counter from a signed
cookie and recreates its SwiftCrossUI view graph. The cookie belongs to the
browser, so a fresh browser session starts at zero.

The CGI executable targets x86-64 Linux. Apache serves the page through
[the demo's directory configuration](Deploy/.htaccess). The executable and
its cookie-signing key live outside the public web directory. The local Vapor
server demonstrates a resident view graph. CGI demonstrates what this
particular shared host supports.

For the static Linux SDK, apply [the musl import patch](Deploy/swiftcrossui-musl.patch)
to a disposable copy of `swift-cross-ui-main`. Set `SWIFTCROSSUI_SOURCE` to
that copy when building `CounterCGI`. The patch imports `memcmp` for musl.
It leaves the original SwiftCrossUI source available for the local build.
