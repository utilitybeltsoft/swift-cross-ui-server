import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

private func fieldAction(_ html: String) throws -> String {
    let attribute = try #require(html.range(of: "data-action=\""))
    return String(html[attribute.upperBound...].prefix { $0 != "\"" })
}

@MainActor
@Test func lengthOnlySecureFieldValidatesCountsOnInputAndEnter() throws {
    var text = ""
    var submitted: [String] = []
    let binding = Binding(get: { text }, set: { text = $0 })
    let view = ServerView(SecureField("Sample", text: binding)
        .webSecureFieldMode(.lengthOnly)
        .onSubmit { submitted.append(text) })
    let html = view.render()
    #expect(html.contains(#"data-events="input submit""#))
    let action = try fieldAction(html)
    #expect(view.dispatch(action, event: "input", value: "3"))
    #expect(text == "•••")
    #expect(!view.dispatch(action, event: BrowserEvent.passwordSubmit, value: "example"))
    for value in ["", "-1", "257", "bad", "+3"] {
        #expect(!view.dispatch(action, event: "input", value: value))
        #expect(!view.dispatch(action, event: "submit", value: value))
    }
    #expect(submitted.isEmpty)
    #expect(view.dispatch(action, event: "submit", value: "4"))
    #expect(submitted == ["••••"])
    #expect(!view.render().contains("••"))
}

@MainActor
@Test func explicitPasswordSubmissionNeverRendersTheBinding() throws {
    var text = "initial-secret"
    var writes: [String] = []
    let binding = Binding(get: { text }, set: { text = $0; writes.append($0) })
    let view = ServerView(SecureField("Password", text: binding).webSecureFieldMode(.submit))
    let html = view.render()
    #expect(!html.contains(text))
    let action = try fieldAction(html)
    let response = try #require(view.send(action, event: BrowserEvent.passwordSubmit, value: "12345"))
    #expect(writes == ["12345", ""])
    #expect(!response.contains("12345"))
    let disabled = ServerView(SecureField("Password", text: binding).webSecureFieldMode(.submit).disabled(true))
    #expect(!disabled.render().contains("data-action"))
    let ordinary = ServerView(TextField("Name", text: binding))
    let ordinaryAction = try fieldAction(ordinary.render())
    #expect(!ordinary.dispatch(ordinaryAction, event: BrowserEvent.passwordSubmit, value: "example"))
    #expect(text.isEmpty)
}
