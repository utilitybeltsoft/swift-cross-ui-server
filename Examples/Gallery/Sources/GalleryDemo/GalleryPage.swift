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

public struct GalleryPage: View {
    @Binding var state: GalleryState

    public init(state: Binding<GalleryState>) { _state = state }

    public var body: some View {
        let pane = state.pane
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Pane.allCases, id: \.self) { item in
                        Button(item.rawValue) { state.pane = item }
                            .webPaneButton(isSelected: pane == item)
                    }
                }
            }
            .webScrollAppearance(.navigation(label: "Demo panes"))

            ScrollView {
                activePane(pane)
            }
            .webScrollAppearance(.section(key: pane.rawValue))
        }
    }

    @ViewBuilder
    private func activePane(_ pane: Pane) -> some View {
        switch pane {
            case .buttons:
                ButtonStyleEditor(settings: $state.buttonSettings,
                    clicks: $state.previewClicks)
            case .fields:
                TextFieldStyleEditor(settings: $state.fieldSettings, text: $state.fieldText,
                    submitted: $state.submittedFieldText)
            case .gallery: ControlGallery(values: $state.controls)
            case .inputs: InputsPane(values: $state.inputs)
            case .appearance: AppearancePane(values: $state.appearance)
            case .behavior: BehaviorPane(values: $state.behavior)
        }
    }
}

private extension View {
    func webPaneButton(isSelected: Bool) -> some View {
        font(.system(size: 14, weight: .semibold))
            .webButtonPressed(isSelected)
    }
}
