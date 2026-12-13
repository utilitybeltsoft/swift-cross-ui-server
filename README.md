# SwiftCrossUI server-driven gallery

This repository runs the six-pane gallery from the WebAssembly demo through
a server-side SwiftCrossUI backend. Open the
[live gallery](https://utilitybelt.software/apps/swiftcrossui/web-phoenix-demo/).
The counter from the first prototype remains available locally as `CounterServer`.

## Run locally

Use Swift 6.4 and the upstream SwiftCrossUI checkout at
`../swift-cross-ui-main`. Set `SWIFTCROSSUI_SOURCE` to use another checkout.

```sh
swift run --build-system native --disable-experimental-prebuilts GalleryServer
```

Open [the local gallery](http://127.0.0.1:8781/).
Run `swift test --build-system native --disable-experimental-prebuilts` to
check Swift actions, HTML escaping, session isolation, and stale requests.

## Follow one interaction

1. [ButtonStyleEditor](Sources/GalleryDemo/ButtonStyleEditor.swift) creates a
   SwiftCrossUI slider bound to the preview button's corner radius.
2. [HTMLBackend](Sources/ServerBackend/HTMLBackend+Controls.swift) renders
   that slider as an HTML range input and registers a Swift callback for it.
3. [gallery.js](Sources/GalleryDemo/gallery.js) sends the input's identifier
   and value to the server. It also uses browser APIs for focus, dialogs,
   and drag-and-drop. CSS handles the responsive layout.
4. [GallerySession](Sources/GalleryDemo/GallerySession.swift) loads the
   session's state and recreates the SwiftCrossUI view. It looks up the
   callback by the input's identifier. The callback changes the Swift state
   through the binding.
5. Swift renders the updated HTML and the browser applies it in place. The
   slider stays in the page so it can keep focus during updates.

[GalleryPage](Sources/GalleryDemo/GalleryPage.swift) owns the choice of pane
and binds the editors to the session state. [HTMLWidget](Sources/ServerBackend/HTMLWidget.swift)
serializes backend widgets into HTML. The shared backend implements the
SwiftCrossUI features used by the gallery.

## Deploy on the shared host

Vapor serves the local gallery. On the shared host, Apache starts
[GalleryCGI](Sources/GalleryCGI/GalleryCGI.swift) for each request. Both use
the same session handler and Swift views. The browser gets initial HTML,
CSS, a small event script, and the sample PNG. Each gallery action makes an
HTTP request. The CGI process saves the session in a private directory
outside the web root. The sample password field sends only the character
count. Session snapshots expire 24 hours after the last successful edit.

For the static Linux SDK, apply [the musl import patch](Deploy/swiftcrossui-musl.patch)
to a disposable copy of the upstream SwiftCrossUI source. Point
`SWIFTCROSSUI_SOURCE` at that copy and build the Linux executable.

```sh
SWIFTCROSSUI_SOURCE=/path/to/patched/swift-cross-ui-main \
swift build --build-system native --scratch-path .build/linux \
    --swift-sdk x86_64-swift-linux-musl --disable-experimental-prebuilts \
    --product GalleryCGI -Xlinker -s
Deploy/deploy-gallery.sh .build/linux/x86_64-swift-linux-musl/debug/GalleryCGI
```

The deploy script uploads the executable outside the web root, checks it
with a CGI GET, and publishes the wrapper and browser assets in the
existing `web-phoenix-demo` directory.
