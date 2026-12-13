import Foundation

@MainActor
final class HTMLWidget {
    enum Kind {
        case container
        case text
        case button
    }

    let kind: Kind
    var children: [HTMLWidget] = []
    var text = ""
    var action: (() -> Void)?

    init(_ kind: Kind) {
        self.kind = kind
    }

    func html(path: String, eventPath: String) -> String {
        switch kind {
            case .container:
                return "<div>" + childHTML(path: path, eventPath: eventPath) + "</div>"
            case .text:
                // Text supplied by a SwiftCrossUI view is data, even if it contains markup.
                return "<span>\(Self.escape(text))</span>"
            case .button:
                let label = childHTML(path: path, eventPath: eventPath)
                let disabled = action == nil ? " disabled" : ""
                return """
                    <form method="post" action="\(Self.escape(eventPath))">
                      <input type="hidden" name="action" value="\(path)">
                      <button type="submit"\(disabled)>\(label)</button>
                    </form>
                    """
        }
    }

    func action(for path: ArraySlice<Substring>) -> (() -> Void)? {
        guard let component = path.first else { return action }
        guard let index = Int(component), children.indices.contains(index) else {
            return nil
        }
        return children[index].action(for: path.dropFirst())
    }

    private func childHTML(path: String, eventPath: String) -> String {
        children.enumerated().map { index, child in
            child.html(path: "\(path).\(index)", eventPath: eventPath)
        }.joined()
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
