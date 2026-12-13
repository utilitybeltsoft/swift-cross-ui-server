import Foundation
import ServerBackend
import SwiftCrossUI

enum Pane: String, CaseIterable, Codable {
    case buttons = "Button editor"
    case fields = "Field editor"
    case gallery = "Control gallery"
    case inputs = "Inputs"
    case appearance = "Appearance"
    case behavior = "Behavior"
}

/// CGI launches a new Swift process per request. This is the small snapshot
/// that lets the next process reconstruct the same view and its bindings.
public struct GalleryState: Codable {
    var pane = Pane.buttons
    var buttonSettings: ButtonStyleEditor.Settings
    var previewClicks = 0
    var fieldSettings: TextFieldStyleEditor.Settings
    var fieldText = TextFieldStyleEditor.sampleText
    var submittedFieldText: String?
    var controls = ControlGallery.Values()
    var inputs = InputsPane.Values()
    var appearance = AppearancePane.Values()
    var behavior = BehaviorPane.Values()

    @MainActor public init() {
        buttonSettings = ButtonStyleEditor.Settings()
        fieldSettings = TextFieldStyleEditor.Settings()
    }
    public var currentPane: String { pane.rawValue }
}

@MainActor
public final class GalleryModel {
    public private(set) var state: GalleryState

    public init(_ state: GalleryState) { self.state = state }

    func binding<Value>(_ keyPath: WritableKeyPath<GalleryState, Value>) -> Binding<Value> {
        Binding(get: { self.state[keyPath: keyPath] }, set: { self.state[keyPath: keyPath] = $0 })
    }
}

public struct GalleryPage: View {
    let model: GalleryModel

    public init(model: GalleryModel) { self.model = model }

    public var body: some View {
        let pane = model.state.pane
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Pane.allCases, id: \.self) { item in
                        Button(item.rawValue) { model.binding(\.pane).wrappedValue = item }
                            .font(.system(size: 14, weight: .semibold))
                            .webPaneButton(isSelected: pane == item)
                            .webControlMarker("pane")
                    }
                }
            }
            .webScrollAppearance(.navigation)

            ScrollView {
                activePane(pane)
            }
            .webScrollAppearance(.pane(id: pane.rawValue))
        }
    }

    @ViewBuilder
    private func activePane(_ pane: Pane) -> some View {
        switch pane {
            case .buttons:
                ButtonStyleEditor(settings: model.binding(\.buttonSettings),
                    clicks: model.binding(\.previewClicks))
            case .fields:
                TextFieldStyleEditor(settings: model.binding(\.fieldSettings), text: model.binding(\.fieldText),
                    submitted: model.binding(\.submittedFieldText))
            case .gallery: ControlGallery(values: model.binding(\.controls))
            case .inputs: InputsPane(values: model.binding(\.inputs))
            case .appearance: AppearancePane(values: model.binding(\.appearance))
            case .behavior: BehaviorPane(values: model.binding(\.behavior))
        }
    }
}
