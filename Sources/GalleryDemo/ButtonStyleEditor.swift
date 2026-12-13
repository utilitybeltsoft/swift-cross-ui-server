import SwiftCrossUI
import ServerBackend

struct ButtonStyleEditor: View {
    private nonisolated static let teal = Color(red: 0.04, green: 0.45, blue: 0.42)
    private static let violet = Color(red: 0.35, green: 0.20, blue: 0.64)
    private static let blue = Color(red: 0.10, green: 0.36, blue: 0.66)

    struct Settings: Codable {
        var appearance: WebButtonAppearance
        @StoredColor(.init(red: 1, green: 1, blue: 1)) var textColor: Color
        var fontFamily: WebButtonAppearance.FontFamily? = .system
        var fontSize = 20
        var fontWeight: EditorFontWeight? = .semibold
        var italic = false

        @MainActor init() {
            appearance = WebButtonAppearance(
                fill: ButtonStyleEditor.teal,
                border: Color(red: 0.02, green: 0.34, blue: 0.32)
            )
        }
    }

    @Binding var settings: Settings
    @Binding var clicks: Int

    private var previewAppearance: WebButtonAppearance {
        var appearance = settings.appearance
        appearance.fontFamily = settings.fontFamily ?? .system
        return appearance
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Button editor").webHeading(level: 2).font(.title2)
            preview
            editor
        }
    }

    private var preview: some View {
        VStack(spacing: 10) {
            Button("Try this button") {
                clicks += 1
            }
            .font(.system(
                size: Double(settings.fontSize),
                weight: settings.fontWeight?.fontWeight
            ).italic(settings.italic))
            .foregroundColor(settings.textColor)
            .webButtonAppearance(previewAppearance)

            HStack(spacing: 14) {
                Text("Clicks: \(clicks)").webStatus()
                Button("Reset style") {
                    settings = Settings()
                }
            }

            HStack(spacing: 8) {
                presetButton("Teal", fill: Self.teal)
                presetButton("Violet", fill: Self.violet)
                presetButton("Blue", fill: Self.blue)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 112.0)
    }

    private func presetButton(_ title: String, fill: Color) -> some View {
        Button(title) {
            settings.appearance.fill = fill
        }
        .foregroundColor(.white)
        .webButtonAppearance(WebButtonAppearance(
            fill: fill,
            border: fill,
            horizontalPadding: 12,
            verticalPadding: 6
        ))
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Colors").font(.headline)
            HStack(spacing: 12) {
                ColorPicker("Fill", selection: $settings.appearance.fill, supportsOpacity: false)
                    .webControlLabel("Button fill")
                    .frame(width: 106.0)
                ColorPicker("Text", selection: $settings.textColor, supportsOpacity: false)
                    .webControlLabel("Button text color")
                    .frame(width: 106.0)
                ColorPicker("Border", selection: $settings.appearance.border, supportsOpacity: false)
                    .webControlLabel("Button border color")
                    .frame(width: 106.0)
            }

            Text("Font").font(.headline)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Family")
                    Picker(of: WebButtonAppearance.FontFamily.allCases, selection: $settings.fontFamily)
                        .webControlLabel("Font family")
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Weight")
                    Picker(of: EditorFontWeight.allCases, selection: $settings.fontWeight)
                        .webControlLabel("Font weight")
                }
                Toggle("Italic", isOn: $settings.italic).toggleStyle(.checkbox)
                    .webControlLabel("Italic")
                    .frame(width: 84.0)
            }
            EditorSlider(title: "Font size", value: $settings.fontSize, limits: 12...36)

            Text("Border and spacing").font(.headline)
            EditorSlider(title: "Corner radius", value: $settings.appearance.cornerRadius, limits: 0...36)
            EditorSlider(title: "Border width", value: $settings.appearance.borderWidth, limits: 0...8)
            EditorSlider(title: "Horizontal padding", value: $settings.appearance.horizontalPadding, limits: 0...36)
            EditorSlider(title: "Vertical padding", value: $settings.appearance.verticalPadding, limits: 0...24)
        }
        .padding(14)
    }

}
