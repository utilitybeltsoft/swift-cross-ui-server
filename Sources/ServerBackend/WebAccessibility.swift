@_spi(Backends) import SwiftCrossUI

enum WebTextRole: Equatable, Sendable {
    case heading(level: Int)
    case status
}

private enum WebTextRoleKey: EnvironmentKey {
    static let defaultValue: WebTextRole? = nil
}

extension EnvironmentValues {
    var webTextRole: WebTextRole? {
        get { self[WebTextRoleKey.self] }
        set { self[WebTextRoleKey.self] = newValue }
    }
}

@MainActor
extension Text {
    /// Exposes this text as a heading in the browser without changing its font.
    public func webHeading(level: Int) -> some View {
        environment(\.webTextRole, .heading(level: min(max(level, 1), 6)))
    }

    /// Asks screen readers to announce changes to this text without moving focus.
    public func webStatus() -> some View {
        environment(\.webTextRole, .status)
    }
}
