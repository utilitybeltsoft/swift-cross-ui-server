import Foundation
@_spi(Backends) import SwiftCrossUI

/// Implements the SwiftCrossUI backend features used by the counter.
@MainActor
final class HTMLBackend: BackendFeatures.BaseStubs {
    struct Window {}
    typealias Widget = HTMLWidget
    var deviceClass: DeviceClass { .desktop }

    nonisolated func runInMainThread(action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async {
            action()
        }
    }

    func show(widget: Widget) {}

    // SwiftCrossUI still performs a layout pass. The browser places and sizes
    // the counter's HTML in normal document flow.
    func setSize(of widget: Widget, to size: SIMD2<Int>) {}
    func setPosition(ofChildAt index: Int, in container: Widget, to position: SIMD2<Int>) {}

    func createContainer() -> Widget {
        HTMLWidget(.container)
    }

    func insert(_ child: Widget, into container: Widget, at index: Int) {
        container.children.insert(child, at: index)
    }

    func createTextView() -> Widget {
        HTMLWidget(.text)
    }

    func updateTextView(_ widget: Widget, content: String, environment: EnvironmentValues) {
        widget.text = content
    }

    func size(
        of text: String,
        whenDisplayedIn widget: Widget,
        proposedWidth: Int?,
        proposedHeight: Int?,
        environment: EnvironmentValues
    ) -> SIMD2<Int> {
        let font = environment.resolvedFont
        let estimatedWidth = Int((Double(text.count) * font.pointSize * 0.6).rounded(.up))
        let lineHeight = Int(font.lineHeight.rounded(.up))
        return SIMD2(min(estimatedWidth, proposedWidth ?? estimatedWidth), lineHeight)
    }

    func createButton(wrapping label: Widget) -> Widget {
        let button = HTMLWidget(.button)
        button.children = [label]
        return button
    }

    func updateButton(
        _ button: Widget,
        environment: EnvironmentValues,
        action: @escaping () -> Void
    ) {
        button.action = environment.isEnabled ? action : nil
    }

    func defaultButtonStyle() -> ButtonStyle { .bordered }
    func buttonPadding(in environment: EnvironmentValues) -> SIMD2<Int> { SIMD2(16, 12) }
}
