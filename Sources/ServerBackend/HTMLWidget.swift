import Foundation

/// The server-side counterpart of an HTML element. Only the backend chooses
/// tags and attribute names. Text and attribute values are escaped on output.
@MainActor
final class HTMLWidget {
    static let voidTags: Set<String> = ["input", "img", "hr"]

    var tag: String
    var children: [HTMLWidget] = []
    var text = ""
    var attributes: [String: String] = [:]
    var style: [String: String] = [:]
    var events: [String: (String) -> Bool] = [:]
    var size = SIMD2<Int>.zero
    var position = SIMD2<Int>.zero
    var usesStackLayout = false
    var click: (() -> Void)?

    init(_ tag: String, children: [HTMLWidget] = []) {
        self.tag = tag
        self.children = children
    }

    func setFlag(_ name: String, _ enabled: Bool) {
        attributes[name] = enabled ? "" : nil
    }

    func html(path: String, eventPath: String) -> String {
        var attributes = attributes
        var style = style
        if usesStackLayout, children.count > 1 {
            let pairs = Array(zip(children, children.dropFirst()))
            let isRow = pairs.allSatisfy { first, next in
                first.position.x < next.position.x && first.position.x + first.size.x <= next.position.x
            }
            let gaps = pairs.map { first, next in
                if isRow { return next.position.x - first.position.x - first.size.x }
                return next.position.y - first.position.y - first.size.y
            }
            let gap = min(24, max(0, gaps.min() ?? 0))
            attributes["class"] = isRow ? "stack row" : "stack column"
            style["gap"] = "\(gap)px"
        }
        if !style.isEmpty {
            attributes["style"] = style.sorted { $0.key < $1.key }
                .map { "\($0.key):\($0.value)" }.joined(separator: ";")
        }
        if !events.isEmpty || click != nil {
            attributes["data-action"] = path
            attributes["data-events"] = (Array(events.keys) + (click == nil ? [] : ["click"]))
                .sorted().joined(separator: " ")
        }
        if click != nil { attributes["type"] = "submit" }
        let serialized = attributes.sorted { $0.key < $1.key }.map { name, value in
            " \(name)=\"\(Self.escape(value))\""
        }.joined()
        let opening = "<\(tag)\(serialized)>"
        if Self.voidTags.contains(tag) { return opening }

        // The extra newline protects a leading newline in a textarea value
        // from HTML's rule that strips the first newline after its opening tag.
        let leadingNewline = tag == "textarea" ? "\n" : ""
        var content = leadingNewline + Self.escape(text)
        for (index, child) in children.enumerated() {
            content += child.html(path: "\(path).\(index)", eventPath: eventPath)
        }
        let element = opening + content + "</\(tag)>"
        if click != nil {
            return """
                <form method="post" action="\(Self.escape(eventPath))">
                <input type="hidden" name="action" value="\(path)">\(element)</form>
                """
        }
        return element
    }

    func widget(at path: ArraySlice<Substring>) -> HTMLWidget? {
        guard let component = path.first else { return self }
        guard let index = Int(component), children.indices.contains(index) else { return nil }
        return children[index].widget(at: path.dropFirst())
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
