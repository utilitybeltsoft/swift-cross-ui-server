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
@Test func passwordButtonAndEnterShareOneFieldAction() throws {
    var text = ""
    var submitted: [String] = []
    let binding = Binding(get: { text }, set: { text = $0 })
    let field = SecureField("Password", text: binding)
        .webSubmitButton("Sign in & continue") { submitted.append(text) }
        .webControlLabel("Account password")
        .webFocusRequest(1)
    let view = ServerView(field)
    let html = view.render()
    #expect(html.contains(#"class="stack column""#))
    #expect(html.contains(#"data-events="password-submit""#))
    #expect(html.contains("Sign in &amp; continue"))
    #expect(html.components(separatedBy: "data-action=").count == 2)
    let button = try #require(html.range(of: "<button "))
    let attributes = html[button.upperBound...].prefix { $0 != ">" }
    #expect(attributes.contains("data-browser-password-submit"))
    #expect(attributes.contains(#"type="button""#))
    #expect(html.components(separatedBy: #"aria-label="Account password""#).count == 2)
    #expect(html.components(separatedBy: #"data-browser-focus="1""#).count == 2)
    #expect(!attributes.contains("aria-label") && !attributes.contains("data-browser-focus"))
    let action = try fieldAction(html)
    #expect(!view.dispatch(action, event: "click", value: ""))
    #expect(view.dispatch(action, event: BrowserEvent.passwordSubmit, value: "secret"))
    #expect(submitted == ["secret"])
    #expect(text.isEmpty)
    #expect(!view.render().contains("secret"))
    let disabled = ServerView(field.disabled(true)).render()
    #expect(disabled.components(separatedBy: "disabled=").count == 3)
    #expect(!disabled.contains("data-action"))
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
