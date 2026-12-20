import Foundation

/// The request sent by the shared browser runtime.
public struct BrowserEvent: Decodable, Sendable {
    public static let header = "X-SwiftCrossUI-Event"
    /// Largest configurable HTML maxlength, measured in UTF-16 code units.
    public static let maximumTextLength = 20_000
    /// Limit collection before decoding. A JSON escape can occupy six bytes
    /// per UTF-16 unit, plus the action path and other event metadata.
    public static let maximumBodyBytes = 128 * 1_024
    /// Verify the complete body against this limit after decoding the event.
    public var bodyByteLimit: Int {
        event == "input" || event == "submit" ? Self.maximumBodyBytes : 8_192
    }
    /// Hosts must accept this event only over HTTPS. Its value is a password.
    public static let passwordSubmit = "password-submit"
    /// Render the current revision in the requested scheme without dispatching an action.
    public static let colorScheme = "color-scheme"
    /// Read the current state after an interrupted request without replaying the action.
    public static let resync = "resync"

    public let action: String
    public let event: String
    public let value: String
    public let revision: Int
    public let dark: Bool
    /// Identifies a single mutation across delivery attempts and recovery reads.
    public let requestID: UUID?

    public init(action: String, event: String, value: String, revision: Int, dark: Bool, requestID: UUID? = nil) {
        self.action = action
        self.event = event
        self.value = value
        self.revision = revision
        self.dark = dark
        self.requestID = requestID
    }
}

/// The document and fragment format shared by apps using the HTML backend.
public enum BrowserPage {
    public static let scriptName = "browser-runtime.js"
    public static let baseStylesheetName = "base.css"

    public static func script() throws -> Data {
        try resource(scriptName)
    }

    /// Serve this resource as CSS alongside the browser script.
    public static func baseStylesheet() throws -> Data {
        try resource(baseStylesheetName)
    }

    private static func resource(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }

    /// Supply the rendered scheme if the host handles read-only `BrowserEvent.colorScheme` requests.
    /// Enable recovery only for hosts that check revisions and support `BrowserEvent.resync`.
    public static func fragment(_ html: String, revision: Int, scope: String = "", dark: Bool? = nil,
        supportsResync: Bool = false
    ) -> String {
        let scheme = dark.map { " data-browser-scheme=\"\($0 ? "dark" : "light")\"" } ?? ""
        let recovery = supportsResync ? " data-browser-resync" : ""
        return """
        <div data-revision="\(revision)" data-browser-scope="\(escapeHTML(scope))"\(scheme)\(recovery)>\(html)</div>
        """
    }

    /// To support different initial views, pass a light `fragment` and a
    /// `darkFragment` marked with their respective schemes at the same revision.
    public static func document(title: String, heading: String, eventPath: String,
        stylesheet: String? = nil, fragment: String, darkFragment: String? = nil
    ) -> String {
        let stylesheetLink = stylesheet.map { "<link rel=\"stylesheet\" href=\"\(escapeHTML($0))\">" } ?? ""
        let initialSchemes = darkFragment == nil ? "" : " data-browser-initial-schemes"
        return """
        <!doctype html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <meta name="color-scheme" content="light dark">
          <title>\(escapeHTML(title))</title>
          <link rel="icon" href="data:,">
          <link rel="stylesheet" href="./\(baseStylesheetName)">
          \(stylesheetLink)
          <script src="./\(scriptName)" defer></script>
        </head>
        <body>
          <main>
            <h1>\(escapeHTML(heading))</h1>
            <noscript><p>Enable JavaScript for live updates.</p></noscript>
            <div data-browser-root="\(escapeHTML(eventPath))"\(initialSchemes)>\(fragment)\(darkFragment ?? "")</div>
            <p data-browser-status role="status"></p>
          </main>
        </body>
        </html>
        """
    }
}

func escapeHTML(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}
