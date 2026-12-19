import Foundation
import ServerBackend
import ServerHosting
import SwiftCrossUI
import Testing

private struct Counter: Codable {
    var count = 0
    var step = 1
}

@MainActor
@Test(arguments: [
    #"{"revision":3,"state":{"count":8}}"#, // Saved before step was added.
    #"{"revision":3,"state":"#, // Truncated JSON.
])
func recoversFromUndecodableSnapshots(_ saved: String) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { Counter() }
    ) { counter in
        Button("Count: \(counter.wrappedValue.count)") {
            counter.wrappedValue.count += counter.wrappedValue.step
        }
    }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    try Data(saved.utf8).write(to: file)

    let page = try session.document(for: id)
    #expect(page.contains("Count: 0"))
    #expect(page.contains(#"data-revision="0""#))
    let attribute = try #require(page.range(of: "data-action=\""))
    let action = String(page[attribute.upperBound...].prefix { $0 != "\"" })
    func click(revision: Int) throws -> BrowserResult {
        try session.send(BrowserEvent(action: action, event: "click", value: "", revision: revision,
            dark: false), session: id)
    }

    guard case .stale(let current) = try click(revision: 3) else {
        Issue.record("An event from the old page should receive the reset state.")
        return
    }
    #expect(current.contains("Count: 0"))
    #expect(current.contains(#"data-revision="0""#))
    #expect(try Data(contentsOf: file) == Data(saved.utf8))

    guard case .fragment = try click(revision: 0) else {
        Issue.record("An event from the reset page should succeed.")
        return
    }
    let reloaded = try session.document(for: id)
    #expect(reloaded.contains("Count: 1"))
    #expect(reloaded.contains(#"data-revision="1""#))
}

@MainActor
@Test func propagatesSnapshotReadErrors() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { Counter() }
    ) { _ in Text("Counter") }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)

    #expect(throws: CocoaError.self) { try session.document(for: id) }
}
