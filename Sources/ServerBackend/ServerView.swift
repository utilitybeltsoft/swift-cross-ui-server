@_spi(Backends) import SwiftCrossUI

/// Hosts one SwiftCrossUI view graph on the main actor for a browser session.
@MainActor
public final class ServerView<Content: View> {
    private let root: ViewGraphNode<Content, HTMLBackend>
    private let environment: EnvironmentValues
    private let eventPath: String

    public init(_ content: Content, eventPath: String = "/events") {
        self.eventPath = eventPath
        let backend = HTMLBackend()
        let environment = EnvironmentValues(backend: backend).with(\.window, HTMLBackend.Window())
        let root = ViewGraphNode(for: content, backend: backend, environment: environment)
        self.root = root
        // A browser session has no parent window to commit a root size change.
        self.environment = environment.with(\.onResize) { [weak root] _ in
            _ = root?.commit()
        }
    }

    public func render() -> String {
        _ = root.computeLayout(proposedSize: ProposedViewSize(nil, nil), environment: environment)
        _ = root.commit()
        return root.widget.html(path: "0", eventPath: eventPath)
    }

    public func click(_ id: String) -> String? {
        let path = id.split(separator: ".", omittingEmptySubsequences: false)
        guard path.first == "0", let action = root.widget.action(for: path.dropFirst()) else {
            return nil
        }
        action()
        // Complete this request from the current view state. The observation
        // callback can run on a later turn of the main actor.
        return render()
    }
}
