import Foundation
@_spi(Backends) import SwiftCrossUI

extension HTMLBackend {
    var defaultPaddingAmount: Int { 10 }

    func createScrollContainer(for child: Widget) -> Widget { Widget("div", children: [child]) }

    func updateScrollContainer(_ widget: Widget, environment: EnvironmentValues, bounceHorizontally: Bool,
        bounceVertically: Bool, hasHorizontalScrollBar: Bool, hasVerticalScrollBar: Bool
    ) {
        // A retained view can change its scroll appearance between renders.
        for name in ["class", "aria-label", "data-browser-key", "data-browser-modal", "role"] {
            widget.attributes[name] = nil
        }
        widget.style["max-height"] = nil
        switch environment.webScrollAppearance {
            case .navigation(let label):
                widget.tag = "nav"
                widget.attributes["class"] = "navigation"
                widget.attributes["aria-label"] = label
            case .section(let key):
                widget.tag = "section"
                widget.attributes["data-browser-key"] = key
            case .dialog(let title, let alert):
                widget.tag = "dialog"
                widget.setFlag("data-browser-modal", true)
                widget.attributes["aria-label"] = title
                widget.attributes["role"] = alert ? "alertdialog" : nil
            default:
                widget.tag = "div"
                widget.attributes["class"] = "scroll"
                if bounceVertically { widget.style["max-height"] = "\(max(widget.size.y, 116))px" }
        }
    }

    func createSelectableListView() -> Widget { Widget("ul") }
    func baseItemPadding(ofSelectableListView listView: Widget) -> EdgeInsets { EdgeInsets() }
    func minimumRowSize(ofSelectableListView listView: Widget) -> SIMD2<Int> { SIMD2(100, 32) }

    func setItems(ofSelectableListView listView: Widget, to items: [Widget], withRowHeights: [Int]) {
        listView.children = items.map { Widget("li", children: [Widget("button", children: [$0])]) }
    }

    func updateSelectableListView(_ widget: Widget, environment: EnvironmentValues) {
        widget.attributes["class"] = "selectable-list"
        widget.setFlag("data-browser-selection-list", true)
        for row in widget.children {
            row.children[0].setFlag("disabled", !environment.isEnabled)
        }
    }

    func setSelectionHandler(forSelectableListView widget: Widget, to action: @escaping (Int) -> Void) {
        for (index, row) in widget.children.enumerated() {
            let button = row.children[0]
            button.click = button.attributes["disabled"] == nil ? { action(index) } : nil
        }
    }

    func setSelectedItem(ofSelectableListView widget: Widget, toItemAt index: Int?) {
        for (row, item) in widget.children.enumerated() {
            item.children[0].attributes["aria-pressed"] = String(row == index)
        }
    }
}

extension HTMLBackend: BackendFeatures.Tables {
    var defaultTableRowContentHeight: Int { 36 }
    var defaultTableCellVerticalPadding: Int { 12 }

    func createTable() -> Widget { Widget("table", children: [Widget("thead"), Widget("tbody")]) }
    func setRowCount(ofTable widget: Widget, to rows: Int) {}

    func setColumnLabels(ofTable widget: Widget, to labels: [String], environment: EnvironmentValues) {
        let columns = labels.map { label in
            let column = Widget("th")
            column.attributes["scope"] = "col"
            column.text = label
            return column
        }
        widget.children[0].children = [Widget("tr", children: columns)]
    }

    func setCells(ofTable widget: Widget, to cells: [Widget], withRowHeights: [Int]) {
        guard !withRowHeights.isEmpty else {
            widget.children[1].children = []
            return
        }
        let columns = cells.count / withRowHeights.count
        guard columns > 0 else { return }
        widget.children[1].children = stride(from: 0, to: cells.count, by: columns).map { start in
            let row = cells[start..<(start + columns)].map { Widget("td", children: [$0]) }
            return Widget("tr", children: row)
        }
    }
}

extension HTMLBackend: BackendFeatures.Colors, BackendFeatures.CornerRadius, BackendFeatures.ViewOpacity,
    BackendFeatures.LinearGradients, BackendFeatures.HoverGestures
{
    func createColorableRectangle() -> Widget { Widget("div") }

    func setColor(ofColorableRectangle widget: Widget, to color: Color.Resolved) {
        widget.style["background-color"] = color.cssColor
        widget.style["min-height"] = "1px"
    }

    func createCornerRadiusContainer(wrapping child: Widget) -> Widget {
        let widget = Widget("div", children: [child])
        widget.style["overflow"] = "hidden"
        return widget
    }

    func setCornerRadius(of widget: Widget, to radius: Int) { widget.style["border-radius"] = "\(radius)px" }

    func setOpacity(of widget: Widget, to opacity: Double) { widget.style["opacity"] = String(opacity) }

    func createLinearGradientWidget() -> Widget { Widget("div") }

    func updateLinearGradientWidget(_ widget: Widget, gradient: LinearGradient, withSize size: SIMD2<Int>,
        in environment: EnvironmentValues
    ) {
        let stops = gradient.gradient.stops.map {
            "\($0.color.resolve(in: environment).cssColor) \($0.location * 100)%"
        }.joined(separator: ", ")
        let dx = gradient.endPoint.x - gradient.startPoint.x
        let dy = gradient.startPoint.y - gradient.endPoint.y
        widget.style["background"] = "linear-gradient(\(atan2(dx, dy) * 180 / .pi)deg, \(stops))"
        widget.style["height"] = "\(size.y)px"
    }

    func createHoverTarget(wrapping child: Widget) -> Widget { Widget("div", children: [child]) }

    func updateHoverTarget(_ widget: Widget, environment: EnvironmentValues, action: @escaping (Bool) -> Void) {
        widget.events["hover"] = environment.isEnabled ? { value in
            guard let inside = Bool(value) else { return false }
            action(inside)
            return true
        } : nil
    }
}
