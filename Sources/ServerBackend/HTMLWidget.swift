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
    var isContainer = false
    var stackLayout: HTMLStackLayout?
    var spacerMinimum: Int?
    var participatesInStack = true
    var click: (() -> Void)?

    init(_ tag: String, children: [HTMLWidget] = []) {
        self.tag = tag
        self.children = children
    }

    func setFlag(_ name: String, _ enabled: Bool) {
        attributes[name] = enabled ? "" : nil
    }

    func html(path: String, isLayer: Bool = false) -> String {
        var attributes = attributes
        var style = style
        applyStackLayout(attributes: &attributes, style: &style)
        if isLayer { style["grid-area"] = "1 / 1" }
        if !style.isEmpty {
            attributes["style"] = style.sorted { $0.key < $1.key }
                .map { "\($0.key):\($0.value)" }.joined(separator: ";")
        }
        if !events.isEmpty || click != nil {
            attributes["data-action"] = path
            attributes["data-events"] = (Array(events.keys) + (click == nil ? [] : ["click"]))
                .sorted().joined(separator: " ")
        }
        if tag == "button" { attributes["type"] = "button" }
        let serialized = attributes.sorted { $0.key < $1.key }.map { name, value in
            " \(name)=\"\(escapeHTML(value))\""
        }.joined()
        let opening = "<\(tag)\(serialized)>"
        if Self.voidTags.contains(tag) { return opening }

        // The extra newline protects a leading newline in a textarea value
        // from HTML's rule that strips the first newline after its opening tag.
        let leadingNewline = tag == "textarea" ? "\n" : ""
        var content = leadingNewline + escapeHTML(text)
        for (index, child) in children.enumerated() {
            if stackLayout != nil && !child.participatesInStack { continue }
            content += child.html(path: "\(path).\(index)", isLayer: stackLayout?.isOverlay == true)
        }
        return opening + content + "</\(tag)>"
    }

    func widget(at path: ArraySlice<Substring>) -> HTMLWidget? {
        guard let component = path.first else { return self }
        guard let index = Int(component), children.indices.contains(index) else { return nil }
        return children[index].widget(at: path.dropFirst())
    }
}
