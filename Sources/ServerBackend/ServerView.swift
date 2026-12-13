@_spi(Backends) import SwiftCrossUI

/// Hosts a SwiftCrossUI view graph and delivers browser events to its widgets.
@MainActor
public final class ServerView<Content: View> {
    private let root: ViewGraphNode<Content, HTMLBackend>
    private let environment: EnvironmentValues
    private let eventPath: String

    public init(_ content: Content, eventPath: String = "/events", dark: Bool = false) {
        self.eventPath = eventPath
        let backend = HTMLBackend()
        let environment = EnvironmentValues(backend: backend)
            .with(\.window, HTMLBackend.Window())
            .with(\.colorScheme, dark ? .dark : .light)
        let root = ViewGraphNode(for: content, backend: backend, environment: environment)
        self.root = root
        self.environment = environment.with(\.onResize) { [weak root] _ in
            _ = root?.commit()
        }
    }

    public func render() -> String {
        _ = root.computeLayout(proposedSize: ProposedViewSize(960, 720), environment: environment)
        _ = root.commit()
        return root.widget.html(path: "0", eventPath: eventPath)
    }

    public func click(_ id: String) -> String? { send(id, event: "click", value: "") }

    public func send(_ id: String, event: String, value: String) -> String? {
        guard dispatch(id, event: event, value: value) else { return nil }
        return render()
    }

    public func dispatch(_ id: String, event: String, value: String) -> Bool {
        let path = id.split(separator: ".", omittingEmptySubsequences: false)
        guard path.first == "0", let widget = root.widget.widget(at: path.dropFirst()) else { return false }
        if event == "click", let click = widget.click {
            click()
        } else {
            guard widget.events[event]?(value) == true else { return false }
        }
        return true
    }
}
