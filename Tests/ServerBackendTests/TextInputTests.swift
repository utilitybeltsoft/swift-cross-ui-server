import Foundation
import ServerBackend
import SwiftCrossUI
import Testing

private func action(in html: String) throws -> String {
    let attribute = try #require(html.range(of: "data-action=\""))
    return String(html[attribute.upperBound...].prefix { $0 != "\"" })
}

@MainActor
@Test func ordinaryTextInputsAcceptLongEditsAndExposeTheirLimits() throws {
    var text = ""
    let binding = Binding(get: { text }, set: { text = $0 })
    let field = ServerView(TextField("Name", text: binding))
    let html = field.render()
    #expect(html.contains(#"maxlength="4096""#))
    let fieldID = try action(in: html)
    let name = String(repeating: "a", count: 1_025)
    #expect(field.dispatch(fieldID, event: "input", value: name))
    #expect(text == name)
    #expect(!field.dispatch(fieldID, event: "submit", value: String(repeating: "a", count: 4_097)))
    #expect(text == name)

    let editor = ServerView(TextEditor(text: binding))
    let editorHTML = editor.render()
    #expect(editorHTML.contains(#"maxlength="10000""#))
    let editorID = try action(in: editorHTML)
    let notes = String(repeating: "🙂文\n", count: 2_500)
    #expect(editor.dispatch(editorID, event: "input", value: notes))
    #expect(!editor.dispatch(editorID, event: "input", value: notes + "x"))
    #expect(text == notes)
}

@MainActor
@Test func configuredTextLimitMatchesHTMLForEditsAndSubmissions() throws {
    var text = ""
    var submissions: [String] = []
    let binding = Binding(get: { text }, set: { text = $0 })
    let field = ServerView(TextField("Name", text: binding)
        .onSubmit { submissions.append(text) }
        .webTextLimit(3))
    let html = field.render()
    #expect(html.contains(#"maxlength="3""#))
    let id = try action(in: html)
    #expect(field.dispatch(id, event: "submit", value: "🙂a"))
    for event in ["input", "submit"] {
        #expect(!field.dispatch(id, event: event, value: "🙂🙂"))
    }
    #expect(text == "🙂a")
    #expect(submissions == ["🙂a"])

    let editor = ServerView(VStack { TextEditor(text: binding) }.webTextLimit(3))
    let editorHTML = editor.render()
    #expect(editorHTML.contains(#"maxlength="3""#))
    let editorID = try action(in: editorHTML)
    #expect(editor.dispatch(editorID, event: "input", value: "🙂\n"))
    #expect(!editor.dispatch(editorID, event: "input", value: "🙂\nx"))
    #expect(text == "🙂\n")
    let password = ServerView(SecureField("Secret", text: binding).webTextLimit(3))
    #expect(password.render().contains(#"maxlength="256""#))
}

@MainActor
@Test func largestEditorFitsEvenWhenEveryUnitIsEscapedInJSON() throws {
    var text = ""
    let binding = Binding(get: { text }, set: { text = $0 })
    let editor = ServerView(TextEditor(text: binding).webTextLimit(.max))
    let html = editor.render()
    let limit = BrowserEvent.maximumTextLength
    #expect(html.contains("maxlength=\"\(limit)\""))
    let id = try action(in: html)
    let escaped = String(repeating: #"\u0001"#, count: limit)
    let json = """
    {"action":"\(id)","event":"input","value":"\(escaped)","revision":0,"dark":false,"requestID":"\(UUID())"}
    """
    let body = Data(json.utf8)
    let event = try JSONDecoder().decode(BrowserEvent.self, from: body)
    #expect(body.count <= BrowserEvent.maximumBodyBytes)
    #expect(body.count <= event.bodyByteLimit)
    #expect(editor.dispatch(id, event: event.event, value: event.value))
    #expect(text.utf16.count == limit)
    #expect(!editor.dispatch(id, event: event.event, value: event.value + "x"))
}
