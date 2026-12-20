# Phoenix Approach

Phoenix runs SwiftCrossUI apps on a web server. The browser displays HTML
and uses JavaScript to send clicks and edits back to Swift.

With CGI, the Swift app starts for each request and exits after sending its
response. A session file keeps each visitor’s changes between requests.

## Where the code lives

- `Examples/Gallery/Sources/GalleryDemo` contains the example app.
  `GalleryPage.swift` defines its screens and session data.
- `Sources/ServerBackend` turns SwiftCrossUI views into HTML. It also supplies
  `base.css` for layout and `browser-runtime.js` for browser interactions.
- `Sources/ServerHosting` handles CGI requests in `CGIHost.swift` and manages
  saved sessions in `BrowserSession.swift`.

## What happens when you click a button?

In the gallery’s **Button editor**, click **Try this button**. The first
click changes `Clicks: 0` to `Clicks: 1`.

1. **Send the click.** Swift gives each button a `data-action` identifier in
   the HTML. `browser-runtime.js` sends that identifier, the event type and the
   page version in a POST request to `/events` locally or `gallery.cgi` on a CGI host.
2. **Restore the view.** The server verifies the session cookie.
   `BrowserSession.swift` loads the visitor’s saved values or starts with
   defaults. It checks that the page is still current and rebuilds the view.
3. **Run the Swift action.** `ServerView.swift` uses the identifier to find
   the button. Its action in `ButtonStyleEditor.swift` runs `clicks += 1`.
4. **Show the new count.** Swift saves the session and returns fresh HTML.
   `browser-runtime.js` updates the changed parts of the page without a reload.

The counter survives because `GalleryPage.swift` binds it to the session’s
`previewClicks` value. A local `@State` counter would reset each time
`BrowserSession` creates a fresh view.

## Try the gallery on your Mac

1. Open Terminal in `Examples/Gallery` and run this command with Swift 6.2.

   ```sh
   swift run --build-system native --disable-experimental-prebuilts GalleryServer
   ```

2. Open `http://127.0.0.1:8781/` in your browser. `GalleryServer.swift` runs
   the local server using Vapor.
3. Press **Control-C** in Terminal to stop the gallery.

## Build the gallery for x86-64 Linux

Double-click **deploy.command** in the repository folder on your Mac.
It installs any missing Swift build tools and puts the Linux executable
and public files in `Deploy/Gallery/`. Nothing is uploaded.

On the server, Apache uses `.htaccess` to launch `gallery.cgi`. This small
script starts `GalleryCGI`, the Swift program that handles the request.
Keep `GalleryCGI` and its `gallery-sessions/` folder outside the public site.
