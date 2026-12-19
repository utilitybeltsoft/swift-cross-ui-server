# SwiftCrossUI server backend

This repository contains a reusable SwiftCrossUI HTML backend and a separate
[gallery demo](Examples/Gallery/README.md).

> **Using `BrowserSession`?** Keep values that must survive a click in the
> session's `Codable` state. `BrowserSession` builds a fresh view for the event
> response, so a counter stored in view-local `@State` will show its initial
> value again. Update the binding passed to the content closure instead.
> A `ServerView` that you keep alive across events retains its local `@State`.

| Location | What it contains |
| --- | --- |
| [Sources/ServerBackend](Sources/ServerBackend) | SwiftCrossUI widgets rendered as HTML, the browser event format, and one shared browser script. |
| [Sources/ServerHosting](Sources/ServerHosting) | Optional hosting support for rebuilding a SwiftCrossUI view from saved session state on each request. It also provides a CGI request handler. |
| [Examples/Gallery](Examples/Gallery) | An independent Swift package that uses the two libraries. It contains the gallery views, assets, Vapor and CGI executables, and its own deploy script. |
| [Docs/SwiftServerDeployment.md](Docs/SwiftServerDeployment.md) | How to build and host an ordinary Swift server executable or a SwiftCrossUI web app. |

## Use the backend in another SwiftCrossUI app

Add this package as a dependency and import `ServerBackend` in the app's
target. Use [ServerView](Sources/ServerBackend/ServerView.swift) to render a
SwiftCrossUI view as HTML and dispatch events to its controls. Use
[BrowserPage](Sources/ServerBackend/BrowserPage.swift) to wrap the HTML in a
document and serve the bundled browser script.

For requests that start a fresh process, add the `ServerHosting` product.
[BrowserSession](Sources/ServerHosting/BrowserSession.swift) takes a
`Codable` state value and a Swift view that receives a binding to it.
[CGIHost](Sources/ServerHosting/CGIHost.swift) reads the CGI request and
writes the response. An app can also connect the session handler to its
own HTTP server. The gallery shows both entry points.

For example, this counter saves each click in the session. In a child view,
accept the same binding with `@Binding var count: Int`.

```swift
let session = try BrowserSession(
    directory: directory, eventPath: "/events", title: "Counter",
    initialState: { 0 }
) { count in
    Button("Count: \(count.wrappedValue)") { count.wrappedValue += 1 }
}
```

In debug builds, `BrowserSession` warns on standard error when an event
updates view-local `@State`. The warning identifies the view and property
and omits the stored value.

## Test the backend

Use Swift 6.4 and an upstream SwiftCrossUI checkout at
`../swift-cross-ui-main`. Set `SWIFTCROSSUI_SOURCE` to an absolute path to
use another checkout.

```sh
swift test --build-system native --disable-experimental-prebuilts
```

Vapor is a dependency of the gallery package. The two library products
can be built independently of the demo.
