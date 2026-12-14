import ServerBackend
import SwiftCrossUI

struct ControlGallery: View {
    @Binding var values: Values

    private enum Row: String, CaseIterable {
        case button = "Button"
        case textField = "Text field"
        case checkbox = "Checkbox"
        case slider = "Slider"
        case picker = "Picker"
        case progress = "Progress"
        case image = "Image"
        case dragAndDrop = "Drag and drop"
        case list = "Selectable list"
    }

    struct Values: Codable {
        var count = 0
        var name = ""
        var checked = false
        var level = 35
        var color: String? = "Ocean"
        var selectedItem: String? = "Alpine"
        var drops = 0
        var pickedUp = false
    }

    private let colors = ["Ocean", "Forest", "Sunset"]
    private let destinations = ["Alpine", "Canyon", "Coast", "Forest", "Lake", "Prairie", "River", "Summit"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Control gallery").webHeading(level: 2).font(.title2)
            ScrollView {
                Table(Row.allCases) {
                    TableColumn("Control", value: \Row.rawValue)
                    TableColumn("Try it") { row in
                        control(for: row)
                    }
                    TableColumn("Current value") { row in
                        Text(value(for: row))
                    }
                }
                .frame(height: 700.0)
            }
            .webScrollAppearance(.standard)
            .frame(height: 410.0)
        }
    }

    @ViewBuilder
    private func control(for row: Row) -> some View {
        switch row {
            case .button:
                Button("Increment") {
                    values.count += 1
                }
            case .textField:
                TextField("Type a name", text: $values.name)
                    .webControlLabel("Name")
            case .checkbox:
                Toggle("Enabled", isOn: $values.checked).toggleStyle(.checkbox)
                    .webControlLabel("Enabled")
            case .slider:
                Slider(value: $values.level, in: 0...100)
                    .webControlLabel("Progress level")
            case .picker:
                Picker(of: colors, selection: $values.color)
                    .webControlLabel("Color")
            case .progress:
                ProgressView(value: Double(values.level) / 100)
                    .webControlLabel("Sample progress")
            case .image:
                WebImage(source: "./sample.png", alt: "Sample PNG", width: 64, height: 48)
            case .dragAndDrop:
                HStack(spacing: 8) {
                    Button(values.pickedUp ? "Picked up" : "Drag me") {
                        values.pickedUp.toggle()
                    }
                    .webDragSource(group: "gallery-sample") { values.pickedUp = true }
                    .webPaneButton(isSelected: values.pickedUp)
                    Button("Drop here", action: drop)
                        .webDropTarget(group: "gallery-sample", onDrop: drop)
                }
            case .list:
                ScrollView {
                    List(destinations, id: \.self, selection: $values.selectedItem)
                }
                .frame(height: 116.0)
        }
    }

    private func drop() {
        guard values.pickedUp else { return }
        values.drops += 1
        values.pickedUp = false
    }

    private func value(for row: Row) -> String {
        switch row {
            case .button: "\(values.count)"
            case .textField: values.name.isEmpty ? "—" : values.name
            case .checkbox: values.checked ? "On" : "Off"
            case .slider, .progress: "\(values.level)%"
            case .picker: values.color ?? "—"
            case .image: "64 × 48 PNG"
            case .dragAndDrop: "\(values.drops)"
            case .list: values.selectedItem ?? "—"
        }
    }
}
