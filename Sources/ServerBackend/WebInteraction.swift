@_spi(Backends) import SwiftCrossUI

public enum BrowserMetric: String, Sendable {
    case containerWidth = "container-width"
    case colorScheme = "color-scheme"
}

enum BrowserDragAction {
    case source(group: String, action: () -> Void)
    case target(group: String, action: () -> Void)
}

extension EnvironmentValues {
    @Entry var browserMetric: BrowserMetric? = nil
    @Entry var browserFocusRequest: Int? = nil
    @Entry var browserDismissButton = false
    @Entry var browserFocusIndicator: Bool? = nil
    @Entry var browserDragAction: BrowserDragAction? = nil
}

extension View {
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
    /// Shows this text according to whether a control with a focus request is focused.
    public func webFocusIndicator(whenFocused: Bool) -> some View {
        environment(\.browserFocusIndicator, whenFocused)
    }

    /// Displays a value measured by the browser, with this text as the initial value.
    public func webBrowserMetric(_ metric: BrowserMetric) -> some View {
        environment(\.browserMetric, metric)
    }
}

public struct WebSampleImage: View {
    public let body = EmptyView()
    public init() {}

    public func asWidget<Backend: BaseAppBackend>(
        _ children: any ViewGraphNodeChildren, backend: Backend
    ) -> Backend.Widget {
        let image = HTMLWidget("img")
        image.attributes = ["src": "./sample.png", "alt": "Sample PNG", "width": "64", "height": "48"]
        return AnyWidget(image).into()
    }

    public func computeLayout<Backend: BaseAppBackend>(
        _ widget: Backend.Widget, children: any ViewGraphNodeChildren, proposedSize: ProposedViewSize,
        environment: EnvironmentValues, backend: Backend
    ) -> ViewLayoutResult {
        .leafView(size: ViewSize(64, 48))
    }

    public func commit<Backend: BaseAppBackend>(
        _ widget: Backend.Widget, children: any ViewGraphNodeChildren, layout: ViewLayoutResult,
        environment: EnvironmentValues, backend: Backend
    ) {}
}
