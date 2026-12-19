@_spi(Backends) import SwiftCrossUI

/// Stores a color's light and dark appearances, sharing one RGBA value when they match.
@propertyWrapper
public struct StoredColor: Codable, Sendable {
    @MainActor private static let lightEnvironment = EnvironmentValues(backend: HTMLBackend())
        .with(\.colorScheme, .light)
    @MainActor private static let darkEnvironment = lightEnvironment.with(\.colorScheme, .dark)

    private var rgba: Color.Resolved
    private var darkRGBA: Color.Resolved?

    public init(_ rgba: Color.Resolved) { self.rgba = rgba }

    @MainActor public init(color: Color) {
        rgba = color.resolve(in: Self.lightEnvironment)
        let dark = color.resolve(in: Self.darkEnvironment)
        darkRGBA = dark == rgba ? nil : dark
    }

    @MainActor public var wrappedValue: Color {
        get {
            guard let darkRGBA else { return Color(rgba) }
            return .adaptive(light: Color(rgba), dark: Color(darkRGBA))
        }
        set { self = StoredColor(color: newValue) }
    }
}
