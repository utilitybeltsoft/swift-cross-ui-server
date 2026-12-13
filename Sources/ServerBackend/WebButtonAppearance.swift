@_spi(Backends) import SwiftCrossUI

public enum WebFontFamily: String, CaseIterable, CustomStringConvertible, Codable, Sendable {
    case system = "System sans"
    case serif = "Serif"
    case monospaced = "Monospaced"

    public var description: String { rawValue }

    var css: String {
        switch self {
            case .system: "system-ui, sans-serif"
            case .serif: "Georgia, serif"
            case .monospaced: "ui-monospace, monospace"
        }
    }
}

/// Browser-specific decoration for an otherwise standard SwiftCrossUI button.
public struct WebButtonAppearance: Codable, Sendable {
    public typealias FontFamily = WebFontFamily

    @StoredColor public var fill: Color
    @StoredColor public var border: Color
    public var borderWidth: Int
    public var cornerRadius: Int
    public var horizontalPadding: Int
    public var verticalPadding: Int
    public var fontFamily: FontFamily

    @MainActor public init(
        fill: Color,
        border: Color,
        borderWidth: Int = 1,
        cornerRadius: Int = 10,
        horizontalPadding: Int = 18,
        verticalPadding: Int = 10,
        fontFamily: FontFamily = .system
    ) {
        self._fill = StoredColor(color: fill)
        self._border = StoredColor(color: border)
        self.borderWidth = borderWidth
        self.cornerRadius = cornerRadius
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.fontFamily = fontFamily
    }
}

private enum WebButtonAppearanceKey: EnvironmentKey {
    static let defaultValue: WebButtonAppearance? = nil
}

private enum WebControlLabelKey: EnvironmentKey {
    static let defaultValue: String? = nil
}

extension EnvironmentValues {
    var webButtonAppearance: WebButtonAppearance? {
        get { self[WebButtonAppearanceKey.self] }
        set { self[WebButtonAppearanceKey.self] = newValue }
    }

    var webControlLabel: String? {
        get { self[WebControlLabelKey.self] }
        set { self[WebControlLabelKey.self] = newValue }
    }
}

extension View {
    public func webButtonAppearance(_ appearance: WebButtonAppearance) -> some View {
        environment(\.webButtonAppearance, appearance)
    }

    public func webControlLabel(_ label: String) -> some View {
        environment(\.webControlLabel, label)
    }
}

extension Color.Resolved {
    private var rgbBytes: [Int] {
        [red, green, blue].map { component in
            Int((min(max(component, 0), 1) * 255).rounded())
        }
    }

    var cssColor: String {
        let channels = rgbBytes
        return "rgba(\(channels[0]), \(channels[1]), \(channels[2]), \(opacity))"
    }

    var htmlColor: String {
        "#" + rgbBytes.map { channel in
            let hex = String(channel, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }

    init?(htmlColor: String, opacity: Float) {
        guard htmlColor.first == "#", htmlColor.count == 7,
            let value = UInt32(htmlColor.dropFirst(), radix: 16)
        else { return nil }

        self.init(
            red: Float((value >> 16) & 255) / 255,
            green: Float((value >> 8) & 255) / 255,
            blue: Float(value & 255) / 255,
            opacity: opacity
        )
    }
}
