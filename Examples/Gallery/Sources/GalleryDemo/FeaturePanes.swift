import Foundation
import SwiftCrossUI
import ServerBackend

@MainActor
private extension Text {
    func webFocusIndicator(whenFocused: Bool) -> some View {
        webTextClass(whenFocused ? "field-focused" : "field-unfocused")
    }
}

struct InputsPane: View {
    struct Values: Codable {
        var passwordLength = 0
        var password: String {
            get { String(repeating: "•", count: passwordLength) }
            set { passwordLength = newValue.count }
        }
        var notes = "First line\nSecond line"
        var date = Date(timeIntervalSince1970: 1_798_329_600)
        var isOn = true
        var pinned = false
    }

    @Binding var values: Values

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Inputs").webHeading(level: 2).font(.title2)
            HStack(spacing: 12) {
                SecureField("Sample password", text: $values.password)
                    .webSecureFieldMode(.lengthOnly)
                    .webControlLabel("Sample password")
                    .frame(width: 180.0)
                Text("\(values.password.count) characters")
            }
            Text("Multiline editor").font(.headline)
            TextEditor(text: $values.notes)
                .webControlLabel("Multiline editor")
                .frame(height: 88.0)
            Text("\(values.notes.split(separator: "\n", omittingEmptySubsequences: false).count) lines")
            DatePicker("Date", selection: $values.date, displayedComponents: .date)
                .webControlLabel("Date")
            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    Toggle("Enabled", isOn: $values.isOn)
                        .toggleStyle(.switch)
                        .webControlLabel("Enabled")
                        .frame(width: 115.0)
                    Text(values.isOn ? "On" : "Off")
                }
                HStack(spacing: 10) {
                    Toggle("Pin", isOn: $values.pinned).toggleStyle(.button)
                    Text(values.pinned ? "Pinned" : "Unpinned")
                }
            }
            ProgressView("Loading preview")
        }
    }
}

struct AppearancePane: View {
    struct Values: Codable {
        var radius = 20
        var opacity = 75
    }

    @Binding var values: Values
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Appearance").webHeading(level: 2).font(.title2)
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.40, blue: 0.40), .blue, .purple],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(height: 112.0)
            .cornerRadius(values.radius)
            .opacity(Double(values.opacity) / 100)

            HStack(spacing: 10) {
                Text("Corner radius").frame(width: 96.0, alignment: .leading)
                Slider(value: $values.radius, in: 0...40).webControlLabel("Gradient radius")
                Text("\(values.radius) px").frame(width: 52.0, alignment: .trailing)
            }
            HStack(spacing: 10) {
                Text("Opacity").frame(width: 96.0, alignment: .leading)
                Slider(value: $values.opacity, in: 0...100).webControlLabel("Gradient opacity")
                Text("\(values.opacity)%").frame(width: 52.0, alignment: .trailing)
            }

            Text("Multiline text").font(.headline)
            Text("This line wraps when the pane gets narrower.\nThis sentence starts on a new line.")
                .frame(maxWidth: 280.0, alignment: .leading)
            HStack(spacing: 4) {
                Text("Browser theme:")
                Text(scheme == .dark ? "dark" : "light").webBrowserMetric(.colorScheme)
            }
            HStack(spacing: 4) {
                Text("Pane width:")
                Text("—").webBrowserMetric(.containerWidth)
                Text("px")
            }
        }
    }
}

struct BehaviorPane: View {
    struct Values: Codable {
        var hovering = false
        var taps = 0
        var focusText = ""
        var focusRequest = 0
        var showingAlert = false
        var showingSheet = false
        var response = "No dialog action yet"
    }

    @Binding var values: Values

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Behavior").webHeading(level: 2).font(.title2)
            HStack(spacing: 14) {
                Text(values.hovering ? "Pointer is inside" : "Hover here")
                    .onHover { values.hovering = $0 }
                Button("Tap here: \(values.taps)") { values.taps += 1 }
            }
            HStack(spacing: 12) {
                TextField("Focus target", text: $values.focusText)
                    .webControlLabel("Focus target")
                    .webFocusRequest(values.focusRequest)
                Button("Focus field") { values.focusRequest += 1 }
            }
            Text("Field focused").webFocusIndicator(whenFocused: true)
            Text("Field unfocused").webFocusIndicator(whenFocused: false)
            HStack(spacing: 12) {
                Button("Show alert") { values.showingAlert = true }
                Button("Show sheet") { values.showingSheet = true }
            }
            Text(values.response).webStatus()

            if values.showingAlert {
                ScrollView {
                    VStack(spacing: 12) {
                        Text("Keep the sample change?").webHeading(level: 3)
                        HStack(spacing: 8) {
                            Button("Keep") { finish("Change kept") }
                            Button("Cancel") { finish("Change cancelled") }.webDialogDismissButton()
                        }
                    }
                }
                .webScrollAppearance(.dialog(title: "Keep the sample change?", alert: true))
            }
            if values.showingSheet {
                ScrollView {
                    VStack(spacing: 12) {
                        Text("Sheet preview").webHeading(level: 2).font(.headline)
                        Text("This is a SwiftCrossUI view inside a browser dialog.")
                        HStack(spacing: 8) {
                            Button("Done") { finish("Sheet completed") }
                            Button("Dismiss") { finish("Sheet dismissed") }.webDialogDismissButton()
                        }
                    }
                }
                .webScrollAppearance(.dialog(title: "Sheet preview"))
            }
        }
    }

    private func finish(_ response: String) {
        values.showingAlert = false
        values.showingSheet = false
        values.response = response
    }
}
