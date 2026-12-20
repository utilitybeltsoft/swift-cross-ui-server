import Foundation
import GalleryDemo
import ServerBackend
import Testing

@MainActor
@Test func galleryRendersAndPersistsEventsAcrossRequests() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let initial = try GallerySession.open(directory: directory, eventPath: "./events")
    let (id, cookie) = initial.cookieSigner.session(for: nil, name: GallerySession.cookieName)
    let otherID = UUID()
    var page = try initial.document(for: id)
    var revision = 0
    #expect(page.contains("src=\"./browser-runtime.js\""))
    #expect(page.contains(#"href="./base.css""#))
    #expect(page.contains(#"href="./gallery.css""#))
    #expect(page.contains(#"<nav aria-label="Demo panes""#))
    #expect(page.contains(#"<section data-browser-key="Button editor""#))
    #expect(page.contains(#"aria-pressed="true""#))
    #expect(page.contains("data-browser-root=\"./events\""))

    func action(before text: String, tag: String = "button") throws -> String {
        let closing = try #require(page.range(of: text))
        let markup = page[..<closing.lowerBound]
        let opening = try #require(markup.range(of: "<\(tag) ", options: .backwards))
        let element = markup[opening.lowerBound...]
        let attribute = try #require(element.range(of: "data-action=\""))
        return String(element[attribute.upperBound...].prefix { $0 != "\"" })
    }

    func event(_ action: String, _ event: String = "click", value: String = "") throws {
        let request = try GallerySession.open(directory: directory, eventPath: "./events")
        let verified = try #require(request.cookieSigner.verifiedID(for: cookie, name: GallerySession.cookieName))
        let response = try request.send(
            BrowserEvent(action: action, event: event, value: value, revision: revision, dark: false),
            session: verified
        )
        guard case .fragment(let html) = response else {
            Issue.record("The gallery event did not return a fragment.")
            return
        }
        page = html
        revision += 1
    }

    let preview = try action(before: "Try this button</span>")
    try event(preview)
    #expect(page.contains("Clicks: 1"))
    let request = try GallerySession.open(directory: directory, eventPath: "./events")
    let stale = try request.send(BrowserEvent(action: preview, event: "click", value: "", revision: 0, dark: false),
        session: id)
    guard case .stale(let current) = stale else {
        Issue.record("A stale action should return the current fragment.")
        return
    }
    #expect(current.contains("Clicks: 1"))
    #expect(try request.document(for: otherID).contains("Clicks: 0"))

    try event(action(before: "Field editor</span>"))
    let field = try action(before: "placeholder=\"Type here to try the field\"", tag: "input")
    try event(field, "submit", value: "<tag> & text")
    #expect(page.contains("Submitted: &lt;tag&gt; &amp; text"))
    #expect(page.contains("data-browser-key=\"Field editor\""))

    try event(action(before: "Control gallery</span>"))
    #expect(page.contains("<table"))
    #expect(page.contains("sample.png"))
    try event(action(before: "Increment</span>"))
    try event(action(before: "Coast</span>"))
    #expect(page.contains(">Coast</span>"))
    try event(action(before: "Drag me</span>"), "dragstart")
    #expect(page.contains("Picked up"))
    try event(action(before: "Drop here</span>"), "drop")
    #expect(page.contains("Drag me"))

    try event(action(before: "Inputs</span>"))
    let password = try action(before: "placeholder=\"Sample password\"", tag: "input")
    #expect(!page.contains("password-submit"))
    try event(password, "input", value: "5")
    #expect(page.contains("5 characters"))
    #expect(!page.contains("•••••"))
    try event(password, "submit", value: "7")
    #expect(page.contains("7 characters"))
    #expect(page.contains("type=\"date\""))
    let editor = try action(before: "First line", tag: "textarea")
    let notes = String(repeating: "Line 🙂\n文\n", count: 1_000)
    try event(editor, "input", value: notes)
    #expect(page.contains(notes))
    #expect(try request.document(for: id).contains(notes))

    try event(action(before: "Appearance</span>"))
    #expect(page.contains("linear-gradient"))
    try event(action(before: "Behavior</span>"))
    #expect(page.contains(#"class="field-focused""#))
    #expect(page.contains(#"class="field-unfocused""#))
    try event(action(before: "Show alert</span>"))
    #expect(page.contains("<dialog aria-label=\"Keep the sample change?\""))
    try event(action(before: "Keep</span>"))
    #expect(page.contains("Change kept"))
    #expect(!page.contains("<dialog"))

    try event(action(before: "Button editor</span>"))
    #expect(page.contains("Clicks: 1"))
}
