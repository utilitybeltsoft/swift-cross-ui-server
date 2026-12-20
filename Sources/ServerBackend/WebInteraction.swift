@_spi(Backends) import SwiftCrossUI

public enum BrowserMetric: String, Sendable {
    case containerWidth = "container-width"
    case colorScheme = "color-scheme"
}

/// Controls what a web `SecureField` delivers to its binding.
public enum WebSecureFieldMode: Sendable {
    /// Keep edits in the browser. On submission, send the password over
    /// same-origin HTTPS, set the binding, run `onSubmit`, then clear the binding.
    case submit
    /// Send only a character count. The binding receives one bullet per character.
    case lengthOnly
}

enum BrowserDragAction {
    case source(group: String, action: () -> Void)
    case target(group: String, action: () -> Void)
}

extension EnvironmentValues {
    @Entry var webTextLimit: Int? = nil
    @Entry var webSecureFieldMode: WebSecureFieldMode? = nil
    @Entry var browserPasswordSubmitButton = false
    @Entry var browserMetric: BrowserMetric? = nil
    @Entry var browserFocusRequest: Int? = nil
    @Entry var browserDismissButton = false
    @Entry var browserTextClass: String? = nil
    @Entry var browserDragAction: BrowserDragAction? = nil
}

@MainActor
extension SecureField {
    /// A field with an `onSubmit` handler (including an inherited handler)
    /// defaults to `.submit`. Other fields default to `.lengthOnly`.
    /// Read a submitted password synchronously in the handler. Do not copy
    /// it into session state, rendered content, or logs.
    public func webSecureFieldMode(_ mode: WebSecureFieldMode) -> some View {
        environment(\.webSecureFieldMode, mode)
    }

    /// Places a button below this field. Clicking it or pressing Enter in the
    /// field submits the password over same-origin HTTPS. Read the binding
    /// inside `action`. It is cleared as soon as the submit handlers return.
    public func webSubmitButton(_ title: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading) {
            self.webSecureFieldMode(.submit).onSubmit(perform: action)
            Button(title).environment(\.browserPasswordSubmitButton, true)
        }
    }
}

extension View {
    /// Limits TextField and TextEditor input in UTF-16 code units, like HTML
    /// `maxlength`. Defaults are 4,096 for fields and 10,000 for editors.
    /// Values are clamped to 0...20,000. SecureField has separate limits.
    public func webTextLimit(_ length: Int) -> some View {
        environment(\.webTextLimit, min(max(0, length), BrowserEvent.maximumTextLength))
    }

    /// Focuses an existing control when the request number changes.
    public func webFocusRequest(_ request: Int) -> some View {
        environment(\.browserFocusRequest, request)
    }

    /// Uses this button's Swift action when the user presses Escape in a dialog.
    public func webDialogDismissButton() -> some View {
        environment(\.browserDismissButton, true)
    }

    /// Runs a Swift action when a native drag starts. Matching targets use the same group.
    public func webDragSource(group: String, onStart: @escaping () -> Void) -> some View {
        environment(\.browserDragAction, .source(group: group, action: onStart))
    }

    /// Runs a Swift action when a source in this group is dropped on this button.
    public func webDropTarget(group: String, onDrop: @escaping () -> Void) -> some View {
        environment(\.browserDragAction, .target(group: group, action: onDrop))
    }
}

@MainActor
extension Text {
    /// Applies a CSS class to the HTML element rendered for this text.
    public func webTextClass(_ name: String) -> some View {
        environment(\.browserTextClass, name)
    }

    /// Displays a value measured by the browser, with this text as the initial value.
    public func webBrowserMetric(_ metric: BrowserMetric) -> some View {
        environment(\.browserMetric, metric)
    }
}

/// Displays a browser-served image with dimensions available during Swift layout.
public struct WebImage: View {
    private let source: String
    private let alt: String
    private let width: Int
    private let height: Int
    public let body = EmptyView()
    public init(source: String, alt: String, width: Int, height: Int) {
        self.source = source
        self.alt = alt
        self.width = width
        self.height = height
    }

    public func asWidget<Backend: BaseAppBackend>(
        _ children: any ViewGraphNodeChildren, backend: Backend
    ) -> Backend.Widget {
        let image = HTMLWidget("img")
        image.attributes = ["src": source, "alt": alt, "width": String(width), "height": String(height)]
        return AnyWidget(image).into()
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget, children: any ViewGraphNodeChildren, proposedSize: ProposedViewSize,
        environment: EnvironmentValues, backend: Backend
    ) -> ViewLayoutResult {
        .leafView(size: ViewSize(Double(width), Double(height)))
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget, children: any ViewGraphNodeChildren, layout: ViewLayoutResult,
        environment: EnvironmentValues, backend: Backend
    ) {}
}
