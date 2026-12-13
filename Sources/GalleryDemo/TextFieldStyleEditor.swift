import SwiftCrossUI
import ServerBackend

struct TextFieldStyleEditor: View {
    nonisolated static let sampleText = "Sample text"

    struct Settings: Codable {
        var appearance: WebTextFieldAppearance
        @StoredColor(.init(red: 0.08, green: 0.18, blue: 0.22)) var textColor: Color
        var fontFamily: WebFontFamily? = .system
        var fontSize = 18
        var fontWeight: EditorFontWeight? = .regular
        var italic = false

        @MainActor init() {
            appearance = WebTextFieldAppearance(
                fill: Color(white: 1),
                border: Color(red: 0.60, green: 0.73, blue: 0.72),
                placeholder: Color(red: 0.37, green: 0.44, blue: 0.49),
                focusRing: Color(red: 0.0, green: 0.43, blue: 0.38)
            )
        }
    }

    @Binding var settings: Settings
    @Binding var text: String
    @Binding var submitted: String?

    private var previewAppearance: WebTextFieldAppearance {
        var appearance = settings.appearance
        appearance.fontFamily = settings.fontFamily ?? .system
        return appearance
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Field editor").webHeading(level: 2).font(.title2)
            preview
            colors
            typography
            spacing
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Live preview").font(.headline)
                HStack(spacing: 10) {
                    Button(text.isEmpty ? "Show sample" : "Clear preview") {
                        text = text.isEmpty ? Self.sampleText : ""
                        submitted = nil
                    }
                    Button("Reset field style") { settings = Settings() }
                }
            }
            TextField("Type here to try the field", text: $text)
                .webControlLabel("Preview text field")
                .font(.system(size: Double(settings.fontSize), weight: settings.fontWeight?.fontWeight)
                    .italic(settings.italic))
                .foregroundColor(settings.textColor)
                .webTextFieldAppearance(previewAppearance)
                .onSubmit { submitted = text }
            Text(submitted.map { "Submitted: \($0)" } ?? previewHint)
                .webStatus()
                .font(.callout)
        }
    }

    private var previewHint: String {
        text.isEmpty
            ? "Use Placeholder to color the hint inside the empty field."
            : "Press Enter to submit. Clear the sample to see the placeholder."
    }

    private var colors: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Colors").font(.headline)
            HStack(spacing: 10) {
                colorPicker("Fill", value: $settings.appearance.fill)
                colorPicker("Typed text", value: $settings.textColor, width: 116)
                colorPicker("Border", value: $settings.appearance.border)
            }
            HStack(spacing: 10) {
                colorPicker("Placeholder", value: $settings.appearance.placeholder, width: 140)
                colorPicker("Focus ring", value: $settings.appearance.focusRing, width: 130)
            }
        }
    }

    private var typography: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Font").font(.headline)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Family")
                    Picker(of: WebFontFamily.allCases, selection: $settings.fontFamily)
                        .webControlLabel("Field font family")
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Weight")
                    Picker(of: EditorFontWeight.allCases, selection: $settings.fontWeight)
                        .webControlLabel("Field font weight")
                }
                Toggle("Italic", isOn: $settings.italic)
                    .toggleStyle(.checkbox)
                    .webControlLabel("Field italic")
            }
            EditorSlider(title: "Font size", value: $settings.fontSize, limits: 12...32)
        }
    }

    private var spacing: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Border and spacing").font(.headline)
            EditorSlider(title: "Corner radius", value: $settings.appearance.cornerRadius, limits: 0...32)
            EditorSlider(title: "Border width", value: $settings.appearance.borderWidth, limits: 0...8)
            EditorSlider(title: "Horizontal padding", value: $settings.appearance.horizontalPadding, limits: 0...28)
            EditorSlider(title: "Vertical padding", value: $settings.appearance.verticalPadding, limits: 0...20)
        }
    }

    private func colorPicker(_ title: String, value: Binding<Color>, width: Double = 100) -> some View {
        ColorPicker(title, selection: value, supportsOpacity: false)
            .webControlLabel("Field \(title.lowercased()) color")
            .frame(width: width, alignment: .leading)
    }
}
