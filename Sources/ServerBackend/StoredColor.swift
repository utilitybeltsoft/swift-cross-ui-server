@_spi(Backends) import SwiftCrossUI

/// Stores a fixed editor color as RGBA while exposing SwiftCrossUI's Color to views.
@propertyWrapper
public struct StoredColor: Codable, Sendable {
    private var rgba: Color.Resolved

    public init(_ rgba: Color.Resolved) { self.rgba = rgba }

    @MainActor public init(color: Color) {
        rgba = color.resolve(in: EnvironmentValues(backend: HTMLBackend()))
    }

    @MainActor public var wrappedValue: Color {
        get { Color(rgba) }
        set { rgba = newValue.resolve(in: EnvironmentValues(backend: HTMLBackend())) }
    }
}
