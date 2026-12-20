import Foundation
@_spi(Backends) import SwiftCrossUI

/// Hosts a SwiftCrossUI view graph and delivers browser events to its widgets.
@MainActor
public final class ServerView<Content: View> {
    private let root: ViewGraphNode<Content, HTMLBackend>
    private let environment: EnvironmentValues

    @available(*, deprecated, message: "Set the event path on BrowserPage.document instead.")
    public convenience init(_ content: Content, eventPath: String, dark: Bool = false) {
        self.init(content, dark: dark)
    }

    public init(_ content: Content, dark: Bool = false) {
        let backend = HTMLBackend()
        let environment = EnvironmentValues(backend: backend)
            .with(\.window, HTMLBackend.Window())
            // Keep web dates independent of the server's local time zone.
            .with(\.timeZone, .gmt)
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
        StackLayoutReader().transform(node: root)
        return root.widget.html(path: "0")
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

    package func observeLocalStateChanges(_ report: @escaping (String) -> Void) -> [Cancellable] {
        LocalStateObserver(report: report).transform(node: root)
    }
}

// Identify @State regardless of its value type, without observing other wrappers.
private protocol LocalState: ObservableProperty {}
extension SwiftCrossUI.State: LocalState {}

private struct LocalStateObserver: ErasedViewGraphNodeTransformer {
    let report: (String) -> Void

    func transform<V: View, Backend: BaseAppBackend>(node: ViewGraphNode<V, Backend>) -> [Cancellable] {
        var observations: [Cancellable] = []
        for (label, value) in Mirror(reflecting: node.view).children {
            guard let state = value as? any LocalState else { continue }
            // SwiftCrossUI modifiers like onChange keep their own @State.
            // Skip their properties, but still visit the app's child views.
            guard !String(reflecting: V.self).hasPrefix("SwiftCrossUI.") else { break }
            let field = label.map { $0.hasPrefix("_") ? String($0.dropFirst()) : $0 } ?? "?"
            var reported = false
            observations.append(state.didChange.observe {
                guard !reported else { return }
                reported = true
                report("\(V.self).\(field)")
            })
        }
        for child in node.children.erasedNodes {
            observations += child.transform(with: self)
        }
        return observations
    }
}
