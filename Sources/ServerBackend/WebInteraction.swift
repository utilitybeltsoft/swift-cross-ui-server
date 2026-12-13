@_spi(Backends) import SwiftCrossUI

private enum ControlMarkerKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var controlMarker: String? {
        get { self[ControlMarkerKey.self] }
        set { self[ControlMarkerKey.self] = newValue }
    }
}

extension View {
    /// Identifies the few controls that participate in native browser interactions.
    public func webControlMarker(_ marker: String) -> some View {
        environment(\.controlMarker, marker)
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
