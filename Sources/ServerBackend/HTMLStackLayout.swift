@_spi(Backends) import SwiftCrossUI

enum HTMLStackLayout {
    case row
    case column
    case overlay(Alignment)

    var isOverlay: Bool {
        if case .overlay = self { return true }
        return false
    }
}

@MainActor
private protocol StackView {
    var htmlLayout: HTMLStackLayout { get }
}

extension HStack: StackView {
    fileprivate var htmlLayout: HTMLStackLayout { .row }
}

extension VStack: StackView {
    fileprivate var htmlLayout: HTMLStackLayout { .column }
}

extension ZStack: StackView {
    fileprivate var htmlLayout: HTMLStackLayout { .overlay(alignment) }
}

// These wrappers can sit between a stack and its spacer without imposing a frame.
private protocol TransparentContainer {}
extension TupleView1: TransparentContainer {}
extension OptionalView: TransparentContainer {}
extension EitherView: TransparentContainer {}
extension Group: TransparentContainer {}
extension AnyView: TransparentContainer {}
extension ForEach: TransparentContainer {}

// SwiftCrossUI creates the same generic container for stacks and spacers.
// Read the committed views so Group and ForEach inherit their enclosing layout.
struct StackLayoutReader: ErasedViewGraphNodeTransformer {
    var inherited: HTMLStackLayout = .column

    func transform<V: View, Backend: BaseAppBackend>(node: ViewGraphNode<V, Backend>) {
        let explicit = (node.view as? any StackView)?.htmlLayout
        let layout = explicit ?? inherited
        let reader = StackLayoutReader(inherited: layout)
        for child in node.children.erasedNodes {
            child.transform(with: reader)
        }

        guard let widget = node.widget as? HTMLWidget, let result = node.currentLayout else { return }
        widget.participatesInStack = result.participatesInStackLayouts
        guard widget.isContainer else { return }

        if let spacer = node.view as? Spacer {
            // Spacer.commit never calls setSize. Its length must be subtracted
            // from the distance to its next sibling when measuring the gap.
            widget.size = result.size.vector
            widget.spacerMinimum = max(0, spacer.minLength ?? 0)
        } else if node.view is any TransparentContainer {
            widget.spacerMinimum = widget.children.count == 1 ? widget.children[0].spacerMinimum : nil
        }
        widget.stackLayout = widget.children.count > 1 || widget.spacerMinimum != nil ? layout : explicit
    }
}

extension HTMLWidget {
    func applyStackLayout(attributes: inout [String: String], style: inout [String: String]) {
        guard let stackLayout else { return }
        if let spacerMinimum {
            attributes["aria-hidden"] = "true"
            style["flex"] = "1"
            if case .row = stackLayout { style["min-width"] = "\(spacerMinimum)px" }
            if case .column = stackLayout { style["min-height"] = "\(spacerMinimum)px" }
            return
        }

        let axis: Int
        switch stackLayout {
            case .overlay(let alignment):
                attributes["class"] = "stack overlay"
                style["display"] = "grid"
                style["place-items"] = alignment.cssPlacement
                return
            case .row:
                attributes["class"] = "stack row"
                axis = 0
            case .column:
                attributes["class"] = "stack column"
                style["flex-direction"] = "column"
                if children.contains(where: { $0.spacerMinimum != nil }) {
                    style["min-height"] = "\(size.y)px"
                }
                axis = 1
        }

        style["display"] = "flex"
        // Spacing is uniform. Ignore empty conditional branches, which SwiftCrossUI
        // omits when positioning siblings.
        var visible = children.lazy.filter(\.participatesInStack).makeIterator()
        if let first = visible.next(), let next = visible.next() {
            let gap = next.position[axis] - first.position[axis] - first.size[axis]
            style["gap"] = "\(max(0, gap))px"
        }
    }
}

private extension Alignment {
    var cssPlacement: String {
        let row = switch vertical {
            case .top: "start"
            case .center: "center"
            case .bottom: "end"
        }
        let column = switch horizontal {
            case .leading: "start"
            case .center: "center"
            case .trailing: "end"
        }
        return "\(row) \(column)"
    }
}
