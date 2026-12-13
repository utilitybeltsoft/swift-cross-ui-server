@_spi(Backends) import SwiftCrossUI

public enum WebScrollAppearance: Equatable, Sendable {
    case standard
    case navigation
    case pane(id: String)
    case dialog(title: String, alert: Bool = false)
}

private enum WebScrollAppearanceKey: EnvironmentKey {
    static let defaultValue: WebScrollAppearance? = nil
}

private enum WebPaneSelectionKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var webScrollAppearance: WebScrollAppearance? {
        get { self[WebScrollAppearanceKey.self] }
        set { self[WebScrollAppearanceKey.self] = newValue }
    }

    var webPaneSelection: Bool? {
        get { self[WebPaneSelectionKey.self] }
        set { self[WebPaneSelectionKey.self] = newValue }
    }
}

extension View {
    public func webScrollAppearance(_ appearance: WebScrollAppearance) -> some View {
        environment(\.webScrollAppearance, appearance)
    }

    public func webPaneButton(isSelected: Bool) -> some View {
        environment(\.webPaneSelection, isSelected)
    }
}
