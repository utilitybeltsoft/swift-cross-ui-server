import ServerBackend
import SwiftCrossUI

/// An independent app that uses the shared browser runtime.
public struct CounterExample: View {
    @State private var count = 0
    @State private var step = 1
    @State private var note = ""
    @State private var submitted = ""
    @State private var focusRequest = 0
    @State private var showingReset = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Count: \(count)").webStatus()
            Button("Increment") { count += step }
            Text("Step: \(step)")
            Slider(value: $step, in: 1...5).webControlLabel("Increment step")
            TextField("Write a note", text: $note)
                .webControlLabel("Counter note")
                .webFocusRequest(focusRequest)
                .onSubmit { submitted = note }
            Button("Focus note") { focusRequest += 1 }
            Text("Submitted: \(submitted)").webStatus()
            Button("Reset count") { showingReset = true }
            if showingReset {
                ScrollView {
                    VStack {
                        Text("Reset the counter?").webHeading(level: 2)
                        Button("Reset") {
                            count = 0
                            showingReset = false
                        }
                        Button("Cancel") { showingReset = false }.webDialogDismissButton()
                    }
                }
                .webScrollAppearance(.dialog(title: "Reset the counter?", alert: true))
            }
        }
    }
}
