@_spi(Backends) import SwiftCrossUI

public enum WebScrollAppearance: Equatable, Sendable {
    case standard
    case navigation(label: String)
    /// A section whose contents the browser replaces when the key changes.
    case section(key: String)
    case dialog(title: String, alert: Bool = false)
}

private enum WebScrollAppearanceKey: EnvironmentKey {
    static let defaultValue: WebScrollAppearance? = nil
}

private enum WebButtonPressedKey: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var webScrollAppearance: WebScrollAppearance? {
        get { self[WebScrollAppearanceKey.self] }
        set { self[WebScrollAppearanceKey.self] = newValue }
    }

    var webButtonPressed: Bool? {
        get { self[WebButtonPressedKey.self] }
        set { self[WebButtonPressedKey.self] = newValue }
    }
}

extension View {
    public func webScrollAppearance(_ appearance: WebScrollAppearance) -> some View {
        environment(\.webScrollAppearance, appearance)
    }

    /// Exposes a button's pressed state to assistive technology and CSS.
    public func webButtonPressed(_ isPressed: Bool) -> some View {
        environment(\.webButtonPressed, isPressed)
    }
}
