import Foundation
import ServerBackend
import ServerHosting
import SwiftCrossUI
import Testing

private struct ThemedCounter: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var count: Int

    var body: some View {
        VStack {
            Text(scheme == .dark ? "Night" : "Day")
                .foregroundColor(.adaptive(light: .black, dark: .white))
            Button("Count: \(count)") { count += 1 }
        }
    }
}

@MainActor
@Test func schemeRefreshRendersWithoutCreatingOrUpdatingASnapshot() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        maximumSessions: 1, initialState: { 0 }, scope: { "counter-\($0)" }
    ) { counter in
        ThemedCounter(count: counter)
    }
    let id = UUID()
    let file = directory.appendingPathComponent(id.uuidString).appendingPathExtension("json")
    let page = try session.document(for: id)
    #expect(page.contains("data-browser-initial-schemes"))
    #expect(page.contains(#"data-browser-scheme="light""#))
    #expect(page.contains(">Day</span>"))
    #expect(page.contains(#"data-browser-scheme="dark""#))
    #expect(page.contains(">Night</span>"))
    #expect(!FileManager.default.fileExists(atPath: file.path))
    let invalid = BrowserEvent(action: "0", event: BrowserEvent.colorScheme, value: "", revision: 0, dark: true)
    guard case .invalid = try session.send(invalid, session: id) else {
        Issue.record("A scheme refresh cannot run an action.")
        return
    }
    let refresh = BrowserEvent(action: "", event: BrowserEvent.colorScheme, value: "", revision: 0, dark: true)
    guard case .fragment(let dark) = try session.send(refresh, session: id) else {
        Issue.record("Expected a dark render.")
        return
    }
    #expect(dark.contains(#"data-browser-scheme="dark""#))
    #expect(dark.contains(#"data-browser-scope="counter-0""#))
    #expect(dark.contains(#"data-revision="0""#))
    #expect(dark.contains(">Night</span>"))
    #expect(dark.contains("color:rgba(255, 255, 255, 1.0)"))
    #expect(page.contains(dark))
    #expect(!FileManager.default.fileExists(atPath: file.path))

    let attribute = try #require(dark.range(of: "data-action=\""))
    let action = String(dark[attribute.upperBound...].prefix { $0 != "\"" })
    let click = BrowserEvent(action: action, event: "click", value: "", revision: 0, dark: true)
    guard case .fragment(let updated) = try session.send(click, session: id) else {
        Issue.record("A scheme refresh should leave the first action usable.")
        return
    }
    #expect(updated.contains("Count: 1"))
    #expect(updated.contains(#"data-revision="1""#))
    let saved = try Data(contentsOf: file)
    let modified = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 300)
    try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: file.path)
    let light = BrowserEvent(action: "", event: BrowserEvent.colorScheme, value: "", revision: 1, dark: false)
    guard case .fragment(let current) = try session.send(light, session: id),
        case .stale(let stale) = try session.send(refresh, session: id),
        case .fragment = try session.send(refresh, session: UUID()) else {
        Issue.record("Refreshes should respect revisions and work at capacity.")
        return
    }
    #expect(current.contains(">Day</span>"))
    #expect(current.contains(#"data-browser-scope="counter-1""#))
    #expect(current.contains(#"data-revision="1""#))
    #expect(stale.contains(">Night</span>"))
    #expect(stale.contains("Count: 1"))
    let reloaded = try session.document(for: id)
    #expect(reloaded.contains(current))
    #expect(reloaded.contains(stale))
    #expect(try Data(contentsOf: file) == saved)
    #expect(try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == modified)
}

@MainActor
@Test func identicalSchemesShareOneInitialFragment() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    var starts = 0
    let session = try BrowserSession(directory: directory, eventPath: "/events", title: "Counter",
        initialState: { starts += 1; return starts }
    ) { counter in
        Button("Count: \(counter.wrappedValue)") { counter.wrappedValue += 1 }
    }
    let page = try session.document(for: UUID())
    #expect(starts == 1)
    #expect(page.components(separatedBy: "data-revision=").count == 2)
    #expect(page.contains("Count: 1"))
    #expect(page.contains("data-browser-resync"))
    #expect(!page.contains("data-browser-initial-schemes"))
    #expect(!page.contains("data-browser-scheme="))
}
