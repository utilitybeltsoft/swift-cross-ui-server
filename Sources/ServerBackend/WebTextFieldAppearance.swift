@_spi(Backends) import SwiftCrossUI

/// Browser-specific decoration for a standard SwiftCrossUI text field.
public struct WebTextFieldAppearance: Codable, Sendable {
    @StoredColor public var fill: Color
    @StoredColor public var border: Color
    @StoredColor public var placeholder: Color
    @StoredColor public var focusRing: Color
    public var borderWidth: Int
    public var cornerRadius: Int
    public var horizontalPadding: Int
    public var verticalPadding: Int
    public var fontFamily: WebFontFamily

    @MainActor public init(
        fill: Color,
        border: Color,
        placeholder: Color,
        focusRing: Color,
        borderWidth: Int = 1,
        cornerRadius: Int = 10,
        horizontalPadding: Int = 14,
        verticalPadding: Int = 10,
        fontFamily: WebFontFamily = .system
    ) {
        self._fill = StoredColor(color: fill)
        self._border = StoredColor(color: border)
        self._placeholder = StoredColor(color: placeholder)
        self._focusRing = StoredColor(color: focusRing)
        self.borderWidth = borderWidth
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.fontFamily = fontFamily
    }
}

private enum WebTextFieldAppearanceKey: EnvironmentKey {
    static let defaultValue: WebTextFieldAppearance? = nil
}

extension EnvironmentValues {
    var webTextFieldAppearance: WebTextFieldAppearance? {
        get { self[WebTextFieldAppearanceKey.self] }
        set { self[WebTextFieldAppearanceKey.self] = newValue }
    }
}

extension View {
    public func webTextFieldAppearance(_ appearance: WebTextFieldAppearance) -> some View {
        environment(\.webTextFieldAppearance, appearance)
    }
}
