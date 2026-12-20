# Phoenix Approach

Build web apps with SwiftCrossUI. `ServerBackend` turns Swift views into HTML.
A small JavaScript file sends clicks and edits back to Swift and updates the page.

With `ServerHosting` and CGI, the Swift app starts for each request, restores
the visitor’s session, sends the response and exits.

**Keep changes between clicks.** `BrowserSession` creates a fresh view for each
request, so `@State` resets. Store values you want to keep in the session.

## Try the gallery on your Mac

1. Open Terminal in `Examples/Gallery` and run this command with Swift 6.2.

   ```sh
   swift run --build-system native --disable-experimental-prebuilts GalleryServer
   ```

2. Open `http://127.0.0.1:8781/` in your browser.
3. Press **Control-C** in Terminal to stop the gallery.

## Build the gallery for x86-64 Linux

Double-click **deploy.command** in the repository folder on your Mac.
It installs any missing Swift build tools and puts the Linux executable
and public files in `Deploy/Gallery/`. Nothing is uploaded.
