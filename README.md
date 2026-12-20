# SwiftCrossUI server backend

This repository contains a reusable SwiftCrossUI HTML backend and a separate
[gallery demo](Examples/Gallery/README.md). If you use an unversioned
checkout, see [Migrating to 0.1.0](#migrating-to-010).

On a Mac, double-click **deploy.command** to build the Linux gallery
in `Deploy/Gallery/`. The script finishes locally without uploading anything.

> **Using `BrowserSession`?** Keep values that must survive a click in the
> session's `Codable` state. `BrowserSession` builds a fresh view for the event
> response, so a counter stored in view-local `@State` will show its initial
> value again. Update the binding passed to the content closure instead.
> A `ServerView` that you keep alive across events retains its local `@State`.

| Location | What it contains |
| --- | --- |
| [Sources/ServerBackend](Sources/ServerBackend) | SwiftCrossUI widgets rendered as HTML, the browser event format, the base stylesheet, and the browser script. |
| [Sources/ServerHosting](Sources/ServerHosting) | Optional hosting support for rebuilding a SwiftCrossUI view from saved session state on each request. It also provides a CGI request handler. |
| [Examples/Gallery](Examples/Gallery) | An independent Swift package with the gallery views, assets, Vapor and CGI executables, and [instructions for building the gallery](Examples/Gallery/README.md#build-the-linux-gallery-on-a-mac). |
| [Docs/SwiftServerDeployment.md](Docs/SwiftServerDeployment.md) | How to build and host an ordinary Swift server executable or a SwiftCrossUI web app. |

## Use the backend in another SwiftCrossUI app

Both packages use Swift tools 6.2 and have been tested on macOS with Swift
6.2.4. SwiftPM fetches SwiftCrossUI 0.11.0. Use that same version in your
app because the backend uses SwiftCrossUI's `@_spi(Backends)` interfaces.

Add this package as a dependency and import `ServerBackend` in the app's
target. Use [ServerView](Sources/ServerBackend/ServerView.swift) to render a
SwiftCrossUI view as HTML and dispatch events to its controls. Use
[BrowserPage](Sources/ServerBackend/BrowserPage.swift) to wrap the HTML in a
document. Serve both bundled assets relative to the document URL.

| URL | Data | Content type |
| --- | --- | --- |
| `./base.css` | `try BrowserPage.baseStylesheet()` | `text/css; charset=utf-8` |
| `./browser-runtime.js` | `try BrowserPage.script()` | `text/javascript; charset=utf-8` |

Register routes using `BrowserPage.baseStylesheetName` and `BrowserPage.scriptName`,
or copy the files from `Sources/ServerBackend` into your static directory.
The optional `stylesheet:` argument to `BrowserPage.document` or `BrowserSession`
loads your app's CSS after the defaults. The gallery stylesheet is optional
and specific to that example.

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

`BrowserSession` writes a warning to the server's standard error in both
debug and release builds when an event updates an app view's local `@State`.
It names the view and property once per event and omits the stored value.
SwiftCrossUI's own internal state is excluded. To keep the change across
requests, move the property into the session state and bind the view to it.

## Recovering interrupted events

`BrowserSession` remembers the last saved request ID alongside the session
revision. After a network failure or temporary server error, the browser
can retry an `input` or `change` event once with the same ID and revision.
If the first attempt already saved, the server returns the saved result.
Keep edit handlers safe to repeat in case the action ran but saving failed.

For clicks, submissions (including passwords), and other actions, the
browser requests the current state without replaying the action. If recovery
also fails, the browser pauses the queue and offers **Retry** and **Reload**.
Reconnecting resumes recovery. Unsaved edits are held in memory and are lost
on reload. A conflicting revision from another tab replaces the page state
and clears queued actions.

For custom hosts, the browser makes one delivery attempt per queued event
by default. If an update fails, it shows a warning and continues at the last
confirmed revision. A lost reply can leave the outcome of the failed
action unknown. HTTP 409 still stops the queue and replaces the page with
the server's current view, or offers **Reload** if that view is unavailable.

Custom hosts can opt into recovery with `supportsResync: true` on
`BrowserPage.fragment`. They must enforce revisions, recognize the last
committed `requestID`, and handle `BrowserEvent.resync` as a read-only
request. See [BrowserSession](Sources/ServerHosting/BrowserSession.swift).

## Color scheme

`BrowserSession` renders the same snapshot in light and dark modes on the
initial GET. If the HTML is identical, it sends one copy. Otherwise,
`base.css` uses `prefers-color-scheme` to show the matching view before
JavaScript runs. The runtime keeps that view and removes the other one.
There is no startup POST. This costs a second render on the server and can
increase the size of the initial page. Keep view construction free of side
effects and deploy the matching `base.css` and `browser-runtime.js` together.

Later theme changes can trigger a read-only `color-scheme` event. The server
renders the current state with `event.dark` without running a control action,
saving a snapshot or advancing the revision.

Custom hosts can supply two `BrowserPage.fragment` results with the same
revision and scope to `BrowserPage.document`. Pass the light one as
`fragment:` and the dark one as `darkFragment:`, setting `dark:` on each
fragment accordingly. Hosts serving a single marked fragment still get a
read-only refresh if the browser's preference differs on load.

## Text length

`TextField` defaults to 4,096 UTF-16 code units and `TextEditor` to 10,000.
Use `.webTextLimit(_:)` on a field, editor or parent view to set a limit
from 0 through 20,000. Values outside that range are clamped to it.

```swift
TextField("Title", text: $title).webTextLimit(120)
TextEditor(text: $notes).webTextLimit(16_000)
```

The browser's `maxlength` and the server both count UTF-16 code units.
For example, `a` counts as one and `🙂` counts as two. Swift checks edits
and submissions before updating the binding or running `onSubmit`.
`SecureField` has separate limits.

Custom hosts should cap collection at `BrowserEvent.maximumBodyBytes`
(128 KiB) and check the complete JSON size against `event.bodyByteLimit`
after decoding. This allows for JSON escapes in `input` and `submit`
events. Other events keep the 8,192-byte limit.

## Password submission

Use `.webSubmitButton` on a `SecureField` to place a button below it.
Clicking the button or pressing Enter in the field sends that field's
password once to the app's HTTPS event endpoint. Typing stays in the browser.
Read the binding during the synchronous callback. The backend clears it
before rendering or saving the next session snapshot.

```swift
VStack {
    TextField("Username", text: login.username)
    SecureField("Password", text: login.password)
        .webSubmitButton("Sign in") {
            login.wrappedValue.signedIn = authenticate(
                username: login.wrappedValue.username,
                password: login.wrappedValue.password
            )
        }
}
```

Here `login` is a binding to the app's state and `authenticate` is the app's
verification function. Keep the password property initially empty. Avoid
logging the event body or copying the password into other state. Ordinary
`Button` actions have no access to passwords waiting in the browser.

For Enter alone, use `.onSubmit { … }` in place of `.webSubmitButton`.
An inherited `onSubmit` also enables password submission. Fields without
a handler default to sending a character count and writing bullets to the
binding. To choose explicitly, apply `.webSecureFieldMode(.submit)` or
`.webSecureFieldMode(.lengthOnly)` directly to the field. The gallery uses
`.lengthOnly` for both edits and Enter.

Serve the page and event URL over HTTPS on the same origin without redirects.
On plain HTTP, both actions show a warning and leave the password in the browser.
Passwords over 1,024 UTF-8 bytes are rejected. `CGIHost` checks the web
server's `HTTPS` variable (`on` or `1`). Custom hosts must reject
`BrowserEvent.passwordSubmit` on insecure requests before dispatch.

## Date pickers

`DatePicker` uses a native date, time, or combined input based on
`displayedComponents`. The browser checks the visible range before sending
an edit, and Swift enforces the full range. A date-only edit keeps the time
of day. If a daylight-saving change skips the hidden time, it moves forward
by the length of the gap. If the hidden time would cross a range boundary
on the chosen day, the picker uses that boundary.

`DatePicker` takes a nonoptional `Binding<Date>`, so the input is required.
If a visitor leaves it empty, the browser restores the last server value
when the field loses focus. For an optional date, store a `Date?` and
provide a separate control to set or clear it.

`ServerView` defaults to UTC. Pickers that show a clock display its time zone
beside the input, including the UTC offset for the selected date. Set
`.environment(\.timeZone, zone)` on a picker or its parent to display and
interpret clock times in another zone. The browser sends the displayed
fields without converting them to the visitor's time zone.

## Session cookies and storage

Give each app a private session directory outside the web root. All processes
serving the same app must share that directory. `BrowserSession` creates a
32-byte signing key in `session-cookie.key` with permissions `0600`. Preserve
the key across deployments. The filesystem must support hard links and
POSIX file locks.

`CGIHost` and the gallery's Vapor server issue HMAC-SHA256 signed cookies.
A page load replaces a missing, unsigned or invalid cookie with a new session.
An event with such a cookie gets HTTP 400 and the visitor must reload.
When upgrading from unsigned cookies, old snapshots still count toward the
limit until they expire 24 hours after the last successful edit.

### Session limits

A session takes a slot on its first successful save. Page loads, read-only
requests and updates to existing sessions don't take additional slots.
`BrowserSession` checks for expired snapshots before refusing a new session
at capacity. The following limits are configurable in its initializer.

| Setting | Default | Response when full |
| --- | --- | --- |
| `maximumSessions` | 1,000 snapshots per directory | HTTP 503 |
| `maximumSessionsPerClient` | 10% of the slots per address, rounded down with a minimum of one | HTTP 429 |
| `maximumNewSessionsPerMinute` | 10 new sessions per address in the past 60 seconds | HTTP 429 |
| `maximumSnapshotBytes` | 1 MiB per encoded snapshot | HTTP 413 |
| `maximumStorageBytes` | 64 MiB of snapshots per directory | HTTP 507 |

Both hosts check session counts and rates before running the action.
Existing sessions can still save after an address change, subject to the
[byte limits](#snapshot-storage). The private `session-admissions` file
holds a shared count. Up to 256 numbered files group creation times
by a keyed hash of the client address. A typical first save reads the count
and one group. A client at its limit gets an expiry check on its own
snapshots. Sessions created without an address still count toward
the directory and storage limits.

All processes should use the same version and share the entire session
directory. On upgrade, the first scan imports the previous client records.
After five minutes, the next admission or periodic cleanup refreshes the
count. A missing or malformed count, reuse of an expired ID, or an admission
attempt at the directory limit also triggers a scan. These scans hold the
admission lock and take longer with more snapshots.

`CGIHost` uses `REMOTE_ADDR` and the Vapor gallery uses the socket's remote
address. Visitors sharing an address share both per-address limits. If you
run behind a proxy, configure your host to obtain the verified client address
from a trusted proxy. Ignore forwarding headers supplied directly by visitors.
Many different addresses can still fill the directory.

[Custom HTTP hosts](#custom-http-hosts) should pass the trusted peer address
to `forClient(at:)`. Without an address the per-client checks are skipped.
Map `clientLimitReached` to HTTP 429 with `Retry-After: 60`,
`capacityReached` to HTTP 503, `snapshotTooLarge` to HTTP 413 and
`storageLimitReached` to HTTP 507.

### Snapshot storage

Every save checks the UTF-8 byte count of the complete JSON snapshot,
including the revision and request ID. Both byte limits must be positive.
For example, to set a 256 KiB limit per snapshot and a 32 MiB total budget,
pass both limits to the session initializer.

```swift
let session = try BrowserSession(
    directory: directory, eventPath: "/events", title: "Notes",
    maximumSnapshotBytes: 256 * 1_024,
    maximumStorageBytes: 32 * 1_024 * 1_024,
    initialState: { "" }
) { text in
    TextEditor(text: text)
}
```

A replacement only needs room for its increase in size. At the total limit,
same-size or smaller saves can still succeed within the per-snapshot limit.
The shared `session-storage` file records reserved bytes. The server counts
existing snapshots when this file is missing or malformed and rechecks
actual usage, including expired files it can reclaim, before refusing growth.
Use the same limits and server version for all processes sharing a directory.
If restoring snapshots from backup, stop writers and remove the cached
`session-storage` and `session-admissions` totals so the next saves recount
the restored files.

The action runs before the server can measure the new state. If a save
exceeds either limit, the previous snapshot and revision remain intact.
The browser asks `BrowserSession` for the saved state and reports the
error without replaying the action. The server cannot undo external
work the handler already performed.

Leave room in the hosting account for the signing key, locks, admission
records, filesystem overhead and a temporary copy during atomic replacement.
These are outside the snapshot budget. Lowering a limit keeps existing
snapshots readable and does not automatically delete active sessions.

## Migrating to 0.1.0

`0.1.0` is the first Git tag for the PhoenixApproach package. To pin this
version in your app's `Package.swift`, replace the example URL below with
the URL of your Git repository.

```swift
.package(url: "file:///absolute/path/to/phoenix-approach", exact: "0.1.0")
```

A `.package(path:)` dependency follows your working copy. When upgrading,
deploy the matching [browser script and stylesheet](#use-the-backend-in-another-swiftcrossui-app).

### Custom session handlers

The built-in `BrowserSession` already implements the updated
[BrowserSessionHandling](Sources/ServerHosting/BrowserSession.swift) protocol.
For your own conforming type, keep `document(for:)` and apply these changes.

| Previous implementation | Migrating to 0.1.0 |
| --- | --- |
| No cookie signer | Add `let cookieSigner: SessionCookieSigner` and initialize it with `try SessionCookieSigner(key: secret)`. Use a private 32-byte random key shared across requests, processes and deployments. |
| Synchronous `send(_:session:)` | Keep it for CGI. Swift accepts it for both the synchronous and asynchronous requirements. Implement the `async throws` overload separately if waiting for storage would block the main actor. |
| No `forClient(at:)` | The default returns `self`. Implement or forward this method to enforce per-address limits. |

The [synchronous store test](Tests/ServerHostingTests/BrowserSessionHandlingTests.swift)
shows a minimal conformer called through both entry points.

### Custom HTTP hosts

`CGIHost` handles cookies and client addresses automatically. In your own
request handlers, replace parsing a UUID from the cookie with these steps.

1. On GET or HEAD, use `session.cookieSigner.session(for: cookieValue, name: cookieName)`.
   Return its `cookie` to the browser and use its `id` for `document(for:)` on GET.
2. On POST, require an ID from `session.cookieSigner.verifiedID(for: cookieValue, name: cookieName)`.
   Reject missing, invalid or unsigned cookies with HTTP 400. The visitor
   can reload to start a new session.
3. In async code calling `BrowserSession` or `any BrowserSessionHandling`, use
   `try await session.forClient(at: peerIP).send(event, session: id)`.
   Synchronous callers use `try` without `await`.

See the [Vapor example](Examples/Gallery/Sources/GalleryServer/GalleryServer.swift)
for request validation, [password submission](#password-submission) for
HTTPS requirements and [session limits](#session-limits) for error responses.

### Migrating from the gallery helpers

| Previous API | Reusable API |
| --- | --- |
| `.webScrollAppearance(.navigation)` | `.webScrollAppearance(.navigation(label: "Main menu"))` |
| `.webScrollAppearance(.pane(id: id))` | `.webScrollAppearance(.section(key: id))` |
| `.webPaneButton(isSelected: selected)` | `.webButtonPressed(selected)` |
| `.webFocusIndicator(whenFocused: true)` | Use `.webTextClass("field-focused")` and define the focus rule in your app's CSS. |

Changing a section's key replaces its contents in the browser. The
[gallery](Examples/Gallery/Sources/GalleryDemo) uses this to switch panes
and keeps its focus indicator rules in [gallery.css](Examples/Gallery/Sources/GalleryDemo/gallery.css).

## Test the backend

Run the tests from the repository root. To test local SwiftCrossUI changes,
set `SWIFTCROSSUI_SOURCE` to the absolute path of a checkout. Both packages
honor this override. Unset it to return to the pinned release.

```sh
swift test --build-system native --disable-experimental-prebuilts
```

Open the [custom host](Tests/BrowserRuntimeTests/custom-host.html),
[initial color scheme](Tests/BrowserRuntimeTests/initial-color-scheme.html),
[event recovery](Tests/BrowserRuntimeTests/event-recovery.html),
[field synchronization](Tests/BrowserRuntimeTests/field-sync.html),
[password submission](Tests/BrowserRuntimeTests/password-submit.html), and
[modal dialog](Tests/BrowserRuntimeTests/modal-dialogs.html) tests locally
in a browser. Run the color scheme test once in light mode and once in
dark mode. The password test checks refusal on file and HTTP URLs. Serve
it over HTTPS to also test submission and recovery with a simulated host.
Each page displays `PASS` when its checks succeed.

Vapor is a dependency of the gallery package. The two library products
can be built independently of the demo.
