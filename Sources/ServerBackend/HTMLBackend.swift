import Foundation
@_spi(Backends) import SwiftCrossUI

@MainActor
final class HTMLBackend: BackendFeatures.BaseStubs {
    struct Window {}
    typealias Widget = HTMLWidget
    var deviceClass: DeviceClass { .desktop }
    var scrollBarWidth: Int { 0 }

    nonisolated func runInMainThread(action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { action() }
    }

    func show(widget: Widget) {}

    // Use committed measurements for spacing, leaving remaining space to CSS.
    func setSize(of widget: Widget, to size: SIMD2<Int>) { widget.size = size }

    func setPosition(ofChildAt index: Int, in container: Widget, to position: SIMD2<Int>) {
        container.children[index].position = position
    }

    func createContainer() -> Widget {
        let widget = Widget("div")
        widget.isContainer = true
        return widget
    }

    func insert(_ child: Widget, into container: Widget, at index: Int) {
        container.children.insert(child, at: index)
    }

    func removeAllChildren(of container: Widget) { container.children.removeAll() }

    func swap(childAt firstIndex: Int, withChildAt secondIndex: Int, in container: Widget) {
        container.children.swapAt(firstIndex, secondIndex)
    }

    func remove(childAt index: Int, from container: Widget) { container.children.remove(at: index) }

    func createTextView() -> Widget { Widget("span") }

    func updateTextView(_ widget: Widget, content: String, environment: EnvironmentValues) {
        widget.text = content
        widget.attributes["data-browser-metric"] = environment.browserMetric?.rawValue
        widget.attributes["class"] = environment.browserTextClass
        switch environment.webTextRole {
            case .heading(let level): widget.tag = "h\(level)"
            case .status: widget.attributes["role"] = "status"
            case nil: break
        }
        if environment.webButtonAppearance == nil {
            applyTypography(to: widget, environment: environment)
        }
    }

    func size(
        of text: String,
        whenDisplayedIn widget: Widget,
        proposedWidth: Int?,
        proposedHeight: Int?,
        environment: EnvironmentValues
    ) -> SIMD2<Int> {
        let font = environment.resolvedFont
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let estimatedWidth = Int((Double(lines.map(\.count).max() ?? 0) * font.pointSize * 0.6).rounded(.up))
        return SIMD2(min(estimatedWidth, proposedWidth ?? estimatedWidth),
                     Int(font.lineHeight.rounded(.up)) * max(lines.count, 1))
    }

    func createButton(wrapping label: Widget) -> Widget { Widget("button", children: [label]) }

    func updateButton(_ button: Widget, environment: EnvironmentValues, action: @escaping () -> Void) {
        let submitsPassword = environment.browserPasswordSubmitButton
        button.click = environment.isEnabled && !submitsPassword ? action : nil
        updateControl(button, environment: environment)
        button.setFlag("data-browser-password-submit", submitsPassword)
        if submitsPassword {
            // The pair's label and focus requests belong to the password field.
            button.attributes["aria-label"] = nil
            button.attributes["data-browser-focus"] = nil
        }
        button.setFlag("data-browser-dismiss", environment.browserDismissButton && button.click != nil)
        button.attributes["draggable"] = nil
        button.attributes["data-browser-drag-source"] = nil
        button.attributes["data-browser-drop-target"] = nil
        button.events["dragstart"] = nil
        button.events["drop"] = nil
        if button.click != nil {
            switch environment.browserDragAction {
                case .source(let group, let action):
                    button.attributes["draggable"] = "true"
                    button.attributes["data-browser-drag-source"] = group
                    button.events["dragstart"] = { _ in
                        action()
                        return true
                    }
                case .target(let group, let action):
                    button.attributes["data-browser-drop-target"] = group
                    button.events["drop"] = { _ in
                        action()
                        return true
                    }
                case nil: break
            }
        }
        button.attributes["aria-pressed"] = environment.webButtonPressed.map { String($0) }
        if let appearance = environment.webButtonAppearance {
            applyTypography(to: button, environment: environment, family: appearance.fontFamily)
            applyAppearance(to: button, environment: environment, fill: appearance.fill,
                border: appearance.border, width: appearance.borderWidth, radius: appearance.cornerRadius,
                horizontal: appearance.horizontalPadding, vertical: appearance.verticalPadding)
        }
    }

    func defaultButtonStyle() -> ButtonStyle { .bordered }
    func buttonPadding(in environment: EnvironmentValues) -> SIMD2<Int> { SIMD2(16, 12) }

    func applyTypography(to widget: Widget, environment: EnvironmentValues, family: WebFontFamily? = nil) {
        let font = environment.resolvedFont
        widget.style["font-family"] = (family ?? (font.design == .monospaced ? .monospaced : .system)).css
        widget.style["font-size"] = "\(font.pointSize)px"
        widget.style["font-weight"] = String(((Font.Weight.allCases.firstIndex(of: font.weight) ?? 3) + 1) * 100)
        widget.style["font-style"] = font.isItalic ? "italic" : nil
        widget.style["color"] = environment.foregroundColor?.resolve(in: environment).cssColor
    }

    func applyAppearance(to widget: Widget, environment: EnvironmentValues, fill: Color, border: Color,
        width: Int, radius: Int, horizontal: Int, vertical: Int
    ) {
        widget.style["background-color"] = fill.resolve(in: environment).cssColor
        widget.style["border"] = "\(width)px solid \(border.resolve(in: environment).cssColor)"
        widget.style["border-radius"] = "\(radius)px"
        widget.style["padding"] = "\(vertical)px \(horizontal)px"
    }
}
